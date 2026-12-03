import Foundation

/// The commit history of a worktree.
extension Git {
    /// The commits of HEAD, newest first.
    public static func history(_ wt: String) async throws -> [Commit] {
        // shortcut: only the last 1000 commits, so a long history stays fast. Load more on scroll if people need it.
        Parse.log(try await git(["log", "--max-count=1000", Parse.logFormat], wt))
    }

    /// The changed files of one commit, one diff per file. A merge commit shows what it brought into its first parent.
    public static func commitFiles(_ wt: String, commit: String) async throws -> [FileDiff] {
        Parse.fileDiffs(try await git(["show", "--format=", "--no-color", "-M", "--diff-merges=first-parent", commit], wt))
    }
}
