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

    public static let logFormat = "--format=%h%x1f%s%x1f%an%x1f%ar%x1e"

    /// Parses `git log` output made with `logFormat`.
    public static func log(_ text: String) -> [Commit] {
        text.split(separator: "\u{1e}").compactMap { record in
            let f = record.trimmingCharacters(in: .newlines).components(separatedBy: "\u{1f}")
            guard f.count == 4 else { return nil }
            return Commit(hash: f[0], subject: f[1], author: f[2], date: f[3])
        }
    }

    /// Parses `gh repo list --json nameWithOwner,description,isPrivate`.
    public static func repos(_ text: String) throws -> [RemoteRepo] {
        try JSONDecoder().decode([RemoteRepo].self, from: Data(text.utf8))
    }

    /// Parses `gh pr view --json number,title,state,url,updatedAt,headRefOid`.
    public static func pullRequest(_ text: String) throws -> PullRequest {
        try JSONDecoder().decode(PullRequest.self, from: Data(text.utf8))
    }

    /// Parses `gh pr list --json headRefName,headRefOid`.
    public static func mergedHeads(_ text: String) throws -> [PullRequestHead] {
        try JSONDecoder().decode([PullRequestHead].self, from: Data(text.utf8))
    }

    /// Parses a unified diff from git or gh into lines with their file and line numbers.
    public static func diffLines(_ text: String) -> [DiffLine] {
        var path: String?, oldPath: String?, old = 0, new = 0, inHunk = false
        return text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { i, sub in
            let line = String(sub)
            var o: Int?, n: Int?
            if line.hasPrefix("diff ") {
                (path, oldPath, inHunk) = (nil, nil, false)
            } else if !inHunk && line.hasPrefix("--- ") {
                oldPath = filePath(line)
            } else if !inHunk && line.hasPrefix("+++ ") {
                path = filePath(line) ?? oldPath  // a deleted file has only the old path
            } else if line.hasPrefix("@@") {
                // "@@ -12,3 +14,5 @@": the first line of the hunk in the old and the new file
                let starts = line.split(separator: " ").dropFirst().prefix(2).map { Int($0.dropFirst().split(separator: ",")[0]) ?? 0 }
                (old, new, inHunk) = (starts.first ?? 0, starts.last ?? 0, true)
            } else if inHunk && line.hasPrefix("+") {
                n = new; new += 1
            } else if inHunk && line.hasPrefix("-") {
                o = old; old += 1
            } else if inHunk && line.hasPrefix(" ") {
                (o, n) = (old, new); old += 1; new += 1
            }
            return DiffLine(index: i, text: line, path: path, old: o, new: n)
        }
    }

    /// The path in a "--- a/x" or "+++ b/x" line, nil for /dev/null.
    static func filePath(_ line: String) -> String? {
        let p = line.dropFirst(4)
        return p == "/dev/null" ? nil : String(p.dropFirst(2))
    }

    /// Makes a feature branch name from a short description: "Add login button" becomes "feature/add-login-button".
    public static func branchName(_ description: String) -> String {
        let words = description.lowercased().split { !($0.isLetter || $0.isNumber) }
        var name = ""
        for w in words where name.count + w.count < 50 { name += (name.isEmpty ? "" : "-") + w }
        return name.isEmpty ? "" : "feature/" + name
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
