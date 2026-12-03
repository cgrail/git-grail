import Foundation

/// Parsers for machine-readable git output.
public enum Parse {
    /// Parses `git worktree list --porcelain`. Skips bare entries.
    public static func worktrees(_ text: String) -> [Worktree] {
        text.components(separatedBy: "\n\n").compactMap { block in
            var path: String?, head = "", branch: String?, bare = false
            for line in block.split(separator: "\n") {
                if line.hasPrefix("worktree ") { path = String(line.dropFirst(9)) }
                else if line.hasPrefix("HEAD ") { head = String(line.dropFirst(5)) }
                else if line.hasPrefix("branch refs/heads/") { branch = String(line.dropFirst(18)) }
                else if line == "bare" { bare = true }
            }
            guard let path, !bare else { return nil }
            return Worktree(path: path, branch: branch, head: head)
        }
    }

    /// Parses `git status --porcelain=v1 -z`. A rename or copy entry is followed by its old path.
    public static func status(_ text: String) -> [FileChange] {
        var parts = text.split(separator: "\0", omittingEmptySubsequences: true).makeIterator()
        var result: [FileChange] = []
        while let entry = parts.next() {
            guard entry.count > 3 else { continue }
            let code = String(entry.prefix(2))
            let path = String(entry.dropFirst(3))
            let old = (code.first == "R" || code.first == "C") ? parts.next().map(String.init) : nil
            result.append(FileChange(code: code, path: path, oldPath: old))
        }
        return result
    }

    /// Parses `git rev-list --left-right --count base...HEAD` into (behind, ahead).
    public static func counts(_ text: String) -> (behind: Int, ahead: Int) {
        let n = text.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        return n.count == 2 ? (n[0], n[1]) : (0, 0)
    }

    /// Parses `git diff --numstat` into the changed lines of each file. A binary file has 0 lines.
    public static func numstat(_ text: String) -> [(path: String, lines: Int)] {
        text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", maxSplits: 2)
            return f.count == 3 ? (String(f[2]), (Int(f[0]) ?? 0) + (Int(f[1]) ?? 0)) : nil
        }
    }

    public static let logFormat = "--format=%h%x1f%s%x1f%an%x1f%ar%x1f%p%x1f%D%x1e"

    /// Parses `git log` output made with `logFormat`.
    public static func log(_ text: String) -> [Commit] {
        text.split(separator: "\u{1e}").compactMap { record in
            let f = record.trimmingCharacters(in: .newlines).components(separatedBy: "\u{1f}")
            guard f.count == 6 else { return nil }
            return Commit(hash: f[0], subject: f[1], author: f[2], date: f[3],
                          parents: f[4].split(separator: " ").map(String.init),
                          refs: f[5].components(separatedBy: ", ").filter { !$0.isEmpty })
        }
    }

    /// Parses `gh auth status --json hosts` into the GitHub servers that gh has a login for, sorted by name.
    public static func servers(_ text: String) throws -> [String] {
        struct Login: Decodable {}
        struct Status: Decodable { let hosts: [String: [Login]] }
        return try JSONDecoder().decode(Status.self, from: Data(text.utf8)).hosts.keys.sorted()
    }

    /// Parses `gh pr view --json` with the fields of `PullRequest`.
    public static func pullRequest(_ text: String) throws -> PullRequest {
        try JSONDecoder().decode(PullRequest.self, from: Data(text.utf8))
    }

    /// Parses `gh pr list --json` with the fields of a pull request.
    public static func pullRequests(_ text: String) throws -> [PullRequest] {
        try JSONDecoder().decode([PullRequest].self, from: Data(text.utf8))
    }

    /// Parses `gh pr list --json headRefName,headRefOid`.
    public static func mergedHeads(_ text: String) throws -> [PullRequestHead] {
        try JSONDecoder().decode([PullRequestHead].self, from: Data(text.utf8))
    }

    /// Splits a diff of many files, as `gh pr diff` gives it, into one diff per file.
    public static func fileDiffs(_ text: String) -> [FileDiff] {
        var chunks: [[Substring]] = []
        for line in (text.hasSuffix("\n") ? text.dropLast() : Substring(text)).split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("diff --git ") { chunks.append([]) }
            if !chunks.isEmpty { chunks[chunks.count - 1].append(line) }
        }
        return chunks.map { lines in
            let header = lines.prefix { !$0.hasPrefix("@@") }
            let new = header.first { $0.hasPrefix("+++ b/") }?.dropFirst(6)
            let old = header.first { $0.hasPrefix("--- a/") }?.dropFirst(6)
            // A binary file has no ---/+++ lines, so take the path from "diff --git a/x b/x".
            let git = lines[0].range(of: " b/", options: .backwards).map { lines[0][$0.upperBound...] }
            return FileDiff(path: String(new ?? old ?? git ?? ""), diff: lines.joined(separator: "\n"))
        }
    }

    /// For each line of a file diff, the place of a review comment on it, or nil if the line is not code.
    public static func anchors(_ diff: String) -> [DiffAnchor?] { diffLines(diff).map(\.anchor) }

    /// Parses the review comments of a pull request from the GitHub API.
    public static func reviewComments(_ text: String) throws -> [ReviewComment] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([ReviewComment].self, from: Data(text.utf8))
    }

    /// Places the review comments of one file on the lines of its diff, oldest first.
    /// `lines` maps the index of a diff line to its comments. A reply goes with the comment it replies to.
    /// `other` has the comments with no line in the diff: outdated comments and comments on the whole file.
    public static func place(_ comments: [ReviewComment], in diff: String) -> (lines: [Int: [ReviewComment]], other: [ReviewComment]) {
        guard !comments.isEmpty else { return ([:], []) }  // the diff of a worktree has no comments, so skip the work
        var index: [DiffAnchor: Int] = [:]
        for (i, anchor) in anchors(diff).enumerated() { if let anchor, index[anchor] == nil { index[anchor] = i } }
        var lines: [Int: [ReviewComment]] = [:], other: [ReviewComment] = []
        var placed: [Int: Int] = [:]  // comment id -> diff line
        for c in comments.sorted(by: { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }) {
            let i = c.inReplyToId.map { placed[$0] } ?? c.anchor.flatMap { index[$0] }
            if let i { lines[i, default: []].append(c); placed[c.id] = i } else { other.append(c) }
        }
        return (lines, other)
    }

    /// Makes a feature branch name from a short description: "Fix the login!" becomes "feature/fix-the-login".
    public static func branchName(_ description: String) -> String {
        let ascii = description.applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false) ?? description
        let words = ascii.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.isEmpty ? "" : "feature/" + words.joined(separator: "-")
    }

    /// Makes a .gitignore line that matches only this exact path from the worktree root.
    public static func ignoreLine(_ path: String) -> String {
        var line = ""
        for c in path {
            if "*?[\\#!".contains(c) { line.append("\\") }
            line.append(c)
        }
        if line.hasSuffix(" ") { line.insert("\\", at: line.index(before: line.endIndex)) }  // git trims trailing spaces
        return "/" + line
    }

    /// Parses `git stash list --format=%gd%x1f%s` and returns the refs whose subject ends with `tag`.
    public static func stashes(_ text: String, tag: String) -> [String] {
        text.split(separator: "\n").compactMap { line in
            let f = line.components(separatedBy: "\u{1f}")
            return f.count == 2 && f[1].hasSuffix(tag) ? f[0] : nil
        }
    }
}
