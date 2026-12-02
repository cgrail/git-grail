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

/// A pull request, as `gh pr view --json number,title,state,url,updatedAt,headRefOid` gives it.
public struct PullRequest: Decodable, Hashable, Sendable {
    public let number: Int
    public let title: String
    public let state: String  // OPEN, CLOSED or MERGED
    public let url: URL
    public let updatedAt: String
    public let headRefOid: String  // the last commit, which a line comment refers to
    public var isOpen: Bool { state == "OPEN" }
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
