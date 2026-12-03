import Testing
@testable import GrailCore

@Test func findsTheFixForMissingToolsAndLogins() {
    func command(_ error: String) -> String? { Fix.of(error)?.command }
    #expect(command("gh repo list failed (127): env: gh: No such file or directory") == "brew install gh")
    #expect(command("git fetch failed (127): env: git: No such file or directory") == "xcode-select --install")
    #expect(command("xcrun: error: invalid active developer path (/Library/Developer/CommandLineTools)") == "xcode-select --install")
    #expect(command("fatal: could not read Username for 'https://github.com': terminal prompts disabled") == "gh auth setup-git")
    #expect(command("To get started with GitHub CLI, please run:  gh auth login") == "gh auth login")
    #expect(command("HTTP 401: Bad credentials (https://api.github.com/graphql)") == "gh auth login")
    #expect(command("fatal: not a git repository") == nil)
}
