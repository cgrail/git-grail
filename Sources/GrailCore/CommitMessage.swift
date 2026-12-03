import Foundation

/// Commit messages from the Claude CLI.
extension Git {
    /// A test swaps in a fake claude for one task, so it runs without the network.
    @TaskLocal static var claudeTool = "claude"

    static let commitPrompt = """
        Write a git commit message for the diff on stdin. \
        The first line is an imperative subject of about 60 characters, with no prefix. \
        Add a body only when the reason for the change is not clear from the diff. \
        Print only the commit message.
        """

    // shortcut: a very large diff is cut at this length, so the prompt stays small. Send a summary if messages get bad.
    static let maxDiff = 100_000

    /// Asks the claude CLI for a commit message for all changes except `excluded`.
    public static func suggestCommitMessage(_ wt: String, excluded: Set<String>) async throws -> String {
        var diff = ""
        for file in try await changes(wt) where !excluded.contains(file.path) {
            diff += try await self.diff(wt, file: file)
        }
        guard !diff.isEmpty else { throw ShellError(command: "suggest", code: 1, output: "No files to commit") }
        // No tools: claude only writes text and does not read or change the worktree.
        return try await Shell.run(claudeTool, ["-p", commitPrompt, "--tools", "", "--no-session-persistence"],
                                   in: wt, input: String(diff.prefix(maxDiff)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
