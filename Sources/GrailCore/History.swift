import Foundation

/// The commit history of a worktree.
extension Git {
    /// The commits of HEAD, newest first. With `branches`, the commits of these branches for a graph, a child before its parents.
    public static func history(_ wt: String, branches: [String]? = nil) async throws -> [Commit] {
        guard branches != [] else { return [] }
        let revs = branches.map { ["--topo-order"] + $0.map { "refs/heads/" + $0 } } ?? ["HEAD"]
        // shortcut: only the last 1000 commits, so a long history stays fast. Load more on scroll if people need it.
        return Parse.log(try await git(["log", "--max-count=1000", Parse.logFormat] + revs + ["--"], wt))
    }

    /// The local branches, sorted by name.
    public static func localBranches(_ wt: String) async throws -> [String] {
        try await git(["for-each-ref", "--format=%(refname:short)", "refs/heads"], wt).split(separator: "\n").map(String.init)
    }

    /// The changed files of one commit, one diff per file. A merge commit shows what it brought into its first parent.
    /// With `ignoreWhitespace`, a file with only whitespace changes does not show.
    public static func commitFiles(_ wt: String, commit: String, ignoreWhitespace: Bool = false) async throws -> [FileDiff] {
        let w = ignoreWhitespace ? ["-w"] : []
        return Parse.fileDiffs(try await git(["show", "--format=", "--no-color", "-M", "--diff-merges=first-parent"] + w + [commit], wt))
    }
}
