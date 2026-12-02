import Foundation

public struct Worktree: Hashable, Sendable, Identifiable {
    public let path: String
    public let branch: String?  // nil when HEAD is detached
    public let head: String
    public var id: String { path }
    public var name: String { branch ?? "detached \(head.prefix(7))" }
}

public struct Commit: Hashable, Sendable, Identifiable {
    public let hash: String
    public let subject: String
    public let author: String
    public let date: String
    public var id: String { hash }
}

public struct FileChange: Hashable, Sendable, Identifiable {
    public let code: String  // the two-letter porcelain code, for example " M", "??", "R "
    public let path: String
    public let oldPath: String?  // set for renames and copies
    public var id: String { path }
    public var isUntracked: Bool { code == "??" }
    /// All paths git must see for this change, so a rename keeps both sides together.
    public var paths: [String] { [path] + (oldPath.map { [$0] } ?? []) }
}

/// A repo on GitHub, as `gh repo list --json` gives it.
public struct RemoteRepo: Decodable, Hashable, Sendable, Identifiable {
    public let nameWithOwner: String
    public let description: String?
    public let isPrivate: Bool
    public var id: String { nameWithOwner }
}

/// A pull request, as `gh pr view --json` gives it, with the fields in `Git.pullRequestFields`.
public struct PullRequest: Decodable, Hashable, Sendable {
    public let number: Int
    public let title: String
    public let state: String  // OPEN, CLOSED or MERGED
    public let url: URL
    public let updatedAt: String
    public let headRefOid: String  // the last commit, which a line comment refers to
    public let isDraft: Bool
    public let mergeable: String  // MERGEABLE, CONFLICTING or UNKNOWN
    public let reviewDecision: String?  // APPROVED, CHANGES_REQUESTED, REVIEW_REQUIRED, or empty
    public let statusCheckRollup: [Check]
    public var isOpen: Bool { state == "OPEN" }

    /// The worst state of all checks, so a failed build shows first. Nil when there are no checks.
    public var checks: CheckState? {
        let states = statusCheckRollup.map(\.state)
        return [CheckState.failed, .pending, .passed, .skipped].first { states.contains($0) }
    }
}

public enum CheckState: Sendable {
    case passed, failed, pending, skipped

    /// Maps a GitHub check run (`status`, `conclusion`) or a commit status from another CI (`state`).
    init(status: String, conclusion: String, state: String) {
        switch state.isEmpty ? (status == "COMPLETED" ? conclusion : "PENDING") : state {
        case "SUCCESS": self = .passed
        case "NEUTRAL", "SKIPPED": self = .skipped
        case "PENDING", "EXPECTED", "QUEUED", "IN_PROGRESS", "WAITING", "REQUESTED": self = .pending
        default: self = .failed  // FAILURE, ERROR, TIMED_OUT, CANCELLED, ACTION_REQUIRED, STARTUP_FAILURE, STALE
        }
    }
}

/// One check of a pull request: a GitHub Actions job, or a commit status from another CI.
public struct Check: Decodable, Hashable, Sendable {
    public let name: String
    public let state: CheckState
    public let url: URL?

    enum Keys: String, CodingKey { case name, context, status, conclusion, state, detailsUrl, targetUrl }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func text(_ key: Keys) -> String { ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "" }
        name = text(.name).isEmpty ? text(.context) : text(.name)
        state = CheckState(status: text(.status), conclusion: text(.conclusion), state: text(.state))
        url = URL(string: text(.detailsUrl).isEmpty ? text(.targetUrl) : text(.detailsUrl))
    }
}

/// The branch and last commit of a merged pull request, as `gh pr list --json headRefName,headRefOid` gives it.
public struct PullRequestHead: Decodable, Hashable, Sendable {
    public let headRefName: String
    public let headRefOid: String
}

/// One line of a unified diff, with its file and line numbers.
public struct DiffLine: Hashable, Sendable, Identifiable {
    public let index: Int  // the position in the diff
    public let text: String
    public let path: String?  // nil outside a file
    public let old: Int?  // the line number in the old file, nil for an added line
    public let new: Int?  // the line number in the new file, nil for a removed line
    public var id: Int { index }
    /// True for a line of code, which can get a comment. False for a header line.
    public var isCode: Bool { path != nil && (old != nil || new != nil) }
}

/// How GitHub merges a pull request. The raw value is the gh flag.
public enum MergeMethod: String, CaseIterable, Sendable {
    case merge, squash, rebase
}

public enum SyncState: Sendable {
    case upToDate, behind, conflict, unknown
}

public struct WorktreeStatus: Sendable {
    public var ahead = 0
    public var behind = 0
    public var conflict = false
    public var changedFiles = 0
    public var redoCount = 0
    public var aheadCommits: [Commit] = []
    public var error: String?

    public init() {}

    public var state: SyncState {
        if error != nil { return .unknown }
        if conflict { return .conflict }
        return behind > 0 ? .behind : .upToDate
    }
}
