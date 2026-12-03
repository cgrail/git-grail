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
    public var parents: [String] = []  // the short hashes of the parents
    public var refs: [String] = []  // the branches and tags at this commit, for example "HEAD -> main"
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

/// The diff of one file of a pull request.
public struct FileDiff: Hashable, Sendable, Identifiable {
    public let path: String
    public let diff: String
    public var id: String { path }
}

/// The place of a review comment, as the GitHub API wants it: a line number in the new file (RIGHT)
/// or, for a removed line, in the old file (LEFT).
public struct DiffAnchor: Hashable, Sendable {
    public let line: Int
    public let side: String
}

/// A review comment of a pull request, as the GitHub API gives it.
public struct ReviewComment: Decodable, Hashable, Sendable, Identifiable {
    public struct User: Decodable, Hashable, Sendable { public let login: String }
    public let id: Int
    public let path: String
    public let line: Int?  // nil when the comment is outdated or is on the whole file
    public let side: String?
    public let body: String
    public let user: User
    public let createdAt: Date
    public let inReplyToId: Int?
    /// The diff line of the comment, or nil if it has none.
    public var anchor: DiffAnchor? { line.map { DiffAnchor(line: $0, side: side ?? "RIGHT") } }
}

/// A repo on GitHub that you can clone.
public struct RemoteRepo: Hashable, Sendable, Identifiable {
    public let nameWithOwner: String
    public let description: String?
    public let isPrivate: Bool
    /// The time of your last change: your last push, the creation of the repo, or your last contribution to it.
    public let changed: Date
    public var id: String { nameWithOwner }
}

/// A pull request, as `gh pr view --json` gives it.
public struct PullRequest: Decodable, Hashable, Sendable {
    public let number: Int
    public let title: String
    public let state: String  // OPEN, CLOSED or MERGED
    public let url: URL
    public let updatedAt: String
    public let headRefOid: String  // the last commit of the pull request
    public let headRefName: String?  // the branch; only `gh pr list` asks for it
    public let isDraft: Bool
    public let reviewDecision: String  // APPROVED, CHANGES_REQUESTED, REVIEW_REQUIRED, or "" if no review is needed
    public let mergeable: String  // MERGEABLE, CONFLICTING or UNKNOWN
    public let statusCheckRollup: [Check]
    public var isOpen: Bool { state == "OPEN" }
    public var isMerged: Bool { state == "MERGED" }

    /// The worst result of all checks, or nil if the pull request has no checks.
    public var checkResult: CheckResult? {
        let results = statusCheckRollup.map(\.result)
        return [CheckResult.failed, .pending, .passed, .skipped].first(where: results.contains)
    }
}

public enum CheckResult: Sendable {
    case passed, failed, pending, skipped
}

/// One check of a pull request, for example a build.
/// GitHub Actions give a check run with `name`, `status` and `conclusion`.
/// Other services give a status with `context` and `state`.
public struct Check: Decodable, Hashable, Sendable {
    public let name: String?
    public let workflowName: String?
    public let status: String?  // QUEUED, IN_PROGRESS or COMPLETED
    public let conclusion: String?  // SUCCESS, FAILURE, CANCELLED, SKIPPED and more
    public let detailsUrl: String?
    public let context: String?
    public let state: String?  // SUCCESS, FAILURE, ERROR, PENDING or EXPECTED
    public let targetUrl: String?

    public var title: String {
        [workflowName, name ?? context].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " / ")
    }

    public var url: URL? { (detailsUrl ?? targetUrl).flatMap(URL.init(string:)) }

    public var result: CheckResult {
        if let state { return ["SUCCESS": .passed, "PENDING": .pending, "EXPECTED": .pending][state] ?? .failed }
        guard status == "COMPLETED" else { return .pending }
        return ["SUCCESS": .passed, "NEUTRAL": .skipped, "SKIPPED": .skipped][conclusion ?? ""] ?? .failed
    }
}

/// The branch and last commit of a merged pull request, as `gh pr list --json headRefName,headRefOid` gives it.
public struct PullRequestHead: Decodable, Hashable, Sendable {
    public let headRefName: String
    public let headRefOid: String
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
    public var largestFiles: [String] = []  // the two files with the most changed lines since the branch left the base
    public var unpushed: Int?  // commits that are not on origin; nil when origin does not have the branch
    public var error: String?

    public init() {}

    /// True when the worktree has changes or commits that are not on origin. Then sync does not reset the main worktree.
    public var hasLocalWork: Bool { changedFiles > 0 || (unpushed ?? 0) > 0 }

    public var state: SyncState {
        if error != nil { return .unknown }
        if conflict { return .conflict }
        return behind > 0 ? .behind : .upToDate
    }
}
