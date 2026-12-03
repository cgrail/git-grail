/// A command that fixes a failed call of the git or gh CLI, for example a missing login.
public struct Fix: Equatable, Sendable {
    public let problem: String
    public let command: String

    /// The fix for the text of an error, or nil if the app knows none.
    public static func of(_ error: String) -> Fix? {
        // /usr/bin/env runs each tool and prints this if the tool is not on the PATH.
        if error.contains("env: gh: No such file or directory") {
            return Fix(problem: "The gh command-line tool is not installed.", command: "brew install gh")
        }
        if error.contains("env: git: No such file or directory") || error.contains("invalid active developer path") {
            return Fix(problem: "The git command-line tool is not installed.", command: "xcode-select --install")
        }
        if error.contains("could not read Username") || error.contains("Authentication failed") {
            return Fix(problem: "Git has no login for GitHub. gh can give git its login.", command: "gh auth setup-git")
        }
        if error.contains("gh auth login") || error.contains("Bad credentials") {
            return Fix(problem: "gh is not logged in to GitHub.", command: "gh auth login")
        }
        return nil
    }
}
