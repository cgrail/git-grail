import Foundation

/// Pull request operations for the branch of a worktree. Every call goes through the gh CLI.
extension Git {
    /// A test swaps in a fake gh for one task, so it runs without the network.
    @TaskLocal static var ghTool = "gh"

    @discardableResult
    static func gh(_ args: [String], _ wt: String) async throws -> String {
        try await Shell.run(ghTool, args, in: wt)
    }

    /// The pull request of the worktree's branch, or nil if the branch has none.
    public static func pullRequest(_ wt: String) async throws -> PullRequest? {
        do {
            return try Parse.pullRequest(try await gh(["pr", "view", "--json", "number,title,state,url,updatedAt"], wt))
        } catch let e as ShellError where e.output.contains("no pull requests found") {
            return nil
        }
    }

    /// Opens a pull request for the current branch with gh and returns its URL.
    public static func createPullRequest(_ wt: String) async throws -> String {
        try await gh(["pr", "create", "--fill"], wt).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func comment(_ wt: String, _ text: String) async throws {
        try await gh(["pr", "comment", "--body", text], wt)
    }

    /// Merges the pull request on GitHub. The local branch and worktree stay.
    public static func merge(_ wt: String, method: MergeMethod) async throws {
        try await gh(["pr", "merge", "--" + method.rawValue], wt)
    }
}
