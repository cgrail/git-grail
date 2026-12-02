import Foundation

/// Pull request operations for the branch of a worktree. Every call goes through the gh CLI.
extension Git {
    /// A test swaps in a fake gh for one task, so it runs without the network.
    @TaskLocal static var ghTool = "gh"

    @discardableResult
    static func gh(_ args: [String], _ wt: String) async throws -> String {
        try await Shell.run(ghTool, args, in: wt)
    }

    static let pullRequestFields = "number,title,state,url,updatedAt,headRefOid,isDraft,mergeable,reviewDecision,statusCheckRollup"

    /// The pull request of the worktree's branch, with its checks and review, or nil if the branch has none.
    public static func pullRequest(_ wt: String) async throws -> PullRequest? {
        do {
            return try Parse.pullRequest(try await gh(["pr", "view", "--json", pullRequestFields], wt))
        } catch let e as ShellError where e.output.contains("no pull requests found") {
            return nil
        }
    }

    /// Opens a pull request for the current branch with gh and returns its URL.
    /// The title is the branch description, if the branch has one. Else gh takes it from the commits.
    public static func createPullRequest(_ wt: String) async throws -> String {
        let branch = try await git(["branch", "--show-current"], wt).trimmingCharacters(in: .whitespacesAndNewlines)
        // git config exits with 1 when the branch has no description.
        let title = try? await git(["config", "branch.\(branch).description"], wt).trimmingCharacters(in: .whitespacesAndNewlines)
        let args = ["pr", "create", "--fill"] + (title.map { ["--title", $0] } ?? [])
        return try await gh(args, wt).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func comment(_ wt: String, _ text: String) async throws {
        try await gh(["pr", "comment", "--body", text], wt)
    }

    /// The diff of the pull request, as GitHub shows it.
    public static func pullRequestDiff(_ wt: String) async throws -> String {
        try await gh(["pr", "diff", "--color", "never"], wt)
    }

    /// Adds a review comment to one line of the pull request diff.
    public static func comment(_ wt: String, on line: DiffLine, of pr: PullRequest, _ text: String) async throws {
        guard let path = line.path, let n = line.new ?? line.old else {
            throw ShellError(command: "comment", code: 1, output: "Only a line of code can get a comment.")
        }
        try await gh(["api", "--hostname", pr.url.host() ?? "github.com", "repos/{owner}/{repo}/pulls/\(pr.number)/comments",
                      "-f", "body=" + text, "-f", "commit_id=" + pr.headRefOid, "-f", "path=" + path,
                      "-F", "line=\(n)", "-f", "side=" + (line.new == nil ? "LEFT" : "RIGHT")], wt)
    }

    /// Merges the pull request on GitHub. `removeMerged` then removes the worktree and the branch.
    public static func merge(_ wt: String, method: MergeMethod) async throws {
        try await gh(["pr", "merge", "--" + method.rawValue], wt)
    }

    /// Removes the worktree and the branch, local and on origin, of each merged pull request.
    /// Skips a worktree with changes or with commits that are not in the pull request, so no work gets lost.
    /// Returns the removed worktrees.
    public static func removeMerged(repo: String, main: String) async throws -> [Worktree] {
        // shortcut: only the last 100 merged pull requests, enough when the app syncs every 90 seconds.
        let merged = try Parse.mergedHeads(try await gh(["pr", "list", "--state", "merged", "--limit", "100",
                                                         "--json", "headRefName,headRefOid"], repo))
        var removed: [Worktree] = []
        for wt in try await worktrees(repo: repo) {
            guard let branch = wt.branch, branch != main else { continue }
            var inPullRequest: String?
            for pr in merged where pr.headRefName == branch {
                if await contains(pr.headRefOid, wt.head, repo) { inPullRequest = pr.headRefOid }
            }
            guard let oid = inPullRequest, try await changes(wt.path).isEmpty else { continue }
            try await removeWorktree(repo: repo, path: wt.path)
            try await git(["branch", "-D", branch], repo)
            if await contains(oid, "refs/remotes/origin/" + branch, repo) {
                // GitHub can refuse, for example for a protected branch. The local cleanup is done, so go on.
                _ = try? await git(["push", "-q", "origin", "--delete", branch], repo)
            }
            removed.append(wt)
        }
        return removed
    }

    /// True when `commit` is in the history of `tip`. False when git does not know one of them.
    static func contains(_ tip: String, _ commit: String, _ repo: String) async -> Bool {
        (try? await Shell.exec("git", ["merge-base", "--is-ancestor", commit, tip], in: repo).code) == 0
    }
}
