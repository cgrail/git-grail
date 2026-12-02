import Foundation

/// Suggests commit messages with the claude CLI. The CLI uses its own login.
extension Git {
    /// A test swaps in a fake claude for one task, so it runs without the network.
    @TaskLocal static var claudeTool = "claude"

    /// The largest diff that goes to claude. A larger diff gets cut, so the call stays fast.
    static let maxPromptDiff = 60_000

    /// Suggests a commit message for the changes that go into the commit: all changes except `excluded`.
    public static func suggestCommitMessage(_ wt: String, excluded: Set<String>) async throws -> String {
        var diff = ""
        for file in try await changes(wt) where !excluded.contains(file.path) && diff.count < maxPromptDiff {
            diff += try await self.diff(wt, file: file)
        }
        guard !diff.isEmpty else { throw ShellError(command: "suggest", code: 1, output: "No changes to describe") }
        let prompt = """
            Write a git commit message for this diff. Use an imperative subject of about 60 characters. \
            Add a short body only if the reason for the change is not clear from the subject. \
            Reply with the commit message only.


            """ + diff.prefix(maxPromptDiff)
        // No tools: claude only writes text and does not read or change the worktree.
        let out = try await Shell.run(claudeTool, ["-p", prompt, "--tools", "", "--no-session-persistence"], in: wt)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
