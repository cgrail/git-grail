import Foundation

/// Pull request operations for the branch of a worktree. Every call goes through the gh CLI.
extension Git {
    /// A test swaps in a fake gh for one task, so it runs without the network.
    @TaskLocal static var ghTool = "gh"

    @discardableResult
    static func gh(_ args: [String], _ wt: String) async throws -> String {
        try await Shell.run(ghTool, args, in: wt)
    }

    static let pullRequestFields = "number,title,state,url,updatedAt,headRefOid,isDraft,reviewDecision,mergeable,statusCheckRollup"

    /// Opens the repository page of the worktree in the browser.
    public static func browse(_ wt: String) async throws {
        try await gh(["browse"], wt)
    }

    /// The pull request of the worktree's branch, or nil if the branch has none.
    public static func pullRequest(_ wt: String) async throws -> PullRequest? {
        do {
            return try Parse.pullRequest(try await gh(["pr", "view", "--json", pullRequestFields], wt))
        } catch let e as ShellError where e.output.contains("no pull requests found") {
            return nil
        }
    }

    /// The open pull requests of the repo by branch name.
    public static func openPullRequests(repo: String) async throws -> [String: PullRequest] {
        // shortcut: only the last 100 open pull requests. Enough for the branches of one person.
        let prs = try Parse.pullRequests(try await gh(["pr", "list", "--state", "open", "--limit", "100",
                                                       "--json", pullRequestFields + ",headRefName"], repo))
        return Dictionary(prs.compactMap { pr in pr.headRefName.map { ($0, pr) } }) { a, _ in a }
    }

    /// Opens a pull request for the current branch with gh and returns its URL.
    /// The title is the branch description if the branch has one, else the commits give it.
    public static func createPullRequest(_ wt: String) async throws -> String {
        let branch = try await currentBranch(wt)
        let description = try await Shell.exec("git", ["config", "--get", "branch.\(branch).description"], in: wt).out
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = description.isEmpty ? [] : ["--title", description]
        return try await gh(["pr", "create", "--fill"] + title, wt).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func comment(_ wt: String, _ text: String) async throws {
        try await gh(["pr", "comment", "--body", text], wt)
    }

    /// The diff of the pull request on GitHub, one entry per file.
    public static func pullRequestDiff(_ wt: String) async throws -> [FileDiff] {
        Parse.fileDiffs(try await gh(["pr", "diff", "--color", "never"], wt))
    }

    /// The review comments on the lines of the pull request.
    public static func reviewComments(_ wt: String, pr: PullRequest) async throws -> [ReviewComment] {
        // shortcut: only the first 100 comments. With gh 2.48 or later, --paginate --slurp gets them all.
        try Parse.reviewComments(try await gh(["api", "repos/{owner}/{repo}/pulls/\(pr.number)/comments?per_page=100"], wt))
    }

    /// Adds a review comment on one line of a file of the pull request.
    /// gh fills in `{owner}` and `{repo}` from the remote of the worktree.
    public static func commentLine(_ wt: String, pr: PullRequest, path: String, at anchor: DiffAnchor, _ text: String) async throws {
        try await gh(["api", "repos/{owner}/{repo}/pulls/\(pr.number)/comments", "-f", "body=\(text)", "-f", "commit_id=\(pr.headRefOid)",
                      "-f", "path=\(path)", "-F", "line=\(anchor.line)", "-f", "side=\(anchor.side)"], wt)
    }

    /// Merges the pull request on GitHub. `removeMerged` then removes the local branch and worktree.
    public static func merge(_ wt: String, method: MergeMethod) async throws {
        try await gh(["pr", "merge", "--" + method.rawValue], wt)
    }

    /// Removes the worktree and its local branch when the pull request is merged.
    /// Refuses when the branch has commits that are not in the pull request, or the worktree has changes,
    /// so no work gets lost.
    public static func removeMerged(repo: String, wt: String) async throws {
        guard let pr = try await pullRequest(wt), pr.isMerged else {
            throw ShellError(command: "remove merged", code: 1, output: "The pull request is not merged.")
        }
        let branch = try await currentBranch(wt)
        // A squash merge leaves the commits out of main, so compare with the pull request, not with main.
        guard try await Shell.exec("git", ["merge-base", "--is-ancestor", "HEAD", pr.headRefOid], in: wt).code == 0 else {
            throw ShellError(command: "remove merged", code: 1, output: "The branch \(branch) has commits that are not in the pull request.")
        }
        try await removeWorktree(repo: repo, path: wt)
        try await git(["branch", "-D", branch], repo)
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
