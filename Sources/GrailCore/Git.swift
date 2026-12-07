import Foundation

/// Git operations. Every call goes through the git or gh CLI.
public enum Git {
    @discardableResult
    static func git(_ args: [String], _ dir: String) async throws -> String {
        try await Shell.run("git", args, in: dir)
    }

    // MARK: Project

    /// The default branch of `origin`, for example "main".
    public static func mainBranch(repo: String) async -> String {
        if let ref = try? await git(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"], repo) {
            let name = ref.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.hasPrefix("origin/") { return String(name.dropFirst(7)) }
        }
        for name in ["main", "master"] where (try? await git(["rev-parse", "--verify", "-q", "origin/\(name)"], repo)) != nil {
            return name
        }
        return "main"
    }

    /// The main repo folder for any folder inside a repo or one of its worktrees.
    public static func repoRoot(of dir: String) async throws -> String {
        let common = try await git(["rev-parse", "--path-format=absolute", "--git-common-dir"], dir)
        return URL(fileURLWithPath: common.trimmingCharacters(in: .whitespacesAndNewlines)).deletingLastPathComponent().path
    }

    /// The worktrees of the repo. The hub has no files, so it is not in the list.
    public static func worktrees(repo: String) async throws -> [Worktree] {
        Parse.worktrees(try await git(["worktree", "list", "--porcelain"], repo)).filter { !isHub($0.path) }
    }

    // MARK: Layout

    /// The repo folder of a clone. A clone uses this layout:
    /// `<project>/sparse-checkout` holds the repo with no files, `<project>/<project>-main` is the main worktree,
    /// and `<project>/worktrees/<project>-<branch>` are the feature worktrees.
    static let hub = "sparse-checkout"

    /// True when `repo` is the hub of a clone. A normal clone or an added repo has `<repo>.worktrees` next to it.
    public static func isHub(_ repo: String) -> Bool { URL(fileURLWithPath: repo).lastPathComponent == hub }

    /// The name of a project: the project folder for a clone, else the repo folder.
    public static func projectName(repo: String) -> String {
        let url = URL(fileURLWithPath: repo)
        return (isHub(repo) ? url.deletingLastPathComponent() : url).lastPathComponent
    }

    /// The folder name of a worktree: the project name and the branch, for example `git-grail-main`.
    /// So the name shows the repo, for example in the title of an editor window.
    static func folderName(repo: String, branch: String) -> String {
        projectName(repo: repo) + "-" + branch.replacingOccurrences(of: "/", with: "-")
    }

    /// The folder that holds the feature worktrees.
    public static func worktreeFolder(repo: String) -> String {
        let url = URL(fileURLWithPath: repo)
        let name = isHub(repo) ? "worktrees" : url.lastPathComponent + ".worktrees"
        return url.deletingLastPathComponent().appendingPathComponent(name).path
    }

    /// Removes all files from the working tree of a clone made with `--no-checkout`, so it can be the hub.
    /// HEAD becomes detached, so the main branch is free for the main worktree.
    public static func makeHub(_ repo: String) async throws {
        try await git(["sparse-checkout", "set", "--no-cone", "!/*"], repo)
        try await git(["checkout", "-q", "--detach"], repo)
    }

    /// Runs `git worktree add`. A new worktree copies the sparse checkout of the hub, so it must turn it off.
    static func worktreeAdd(_ args: [String], path: String, repo: String) async throws {
        try await git(["worktree", "add"] + args, repo)
        if isHub(repo) { try await git(["sparse-checkout", "disable"], path) }
    }

    /// Makes sure one worktree has the main branch. Creates it if not.
    @discardableResult
    public static func ensureMainWorktree(repo: String, main: String) async throws -> Worktree {
        if let wt = try await worktrees(repo: repo).first(where: { $0.branch == main }) { return wt }
        let folder = isHub(repo) ? URL(fileURLWithPath: repo).deletingLastPathComponent().path : worktreeFolder(repo: repo)
        let path = folder + "/" + folderName(repo: repo, branch: main)
        try await worktreeAdd([path, main], path: path, repo: repo)
        return try await worktrees(repo: repo).first { $0.branch == main }!
    }

    /// Adds a feature worktree. A new branch starts at `origin/<main>`.
    /// Git keeps the description in `branch.<branch>.description`. It becomes the title of the pull request.
    public static func addWorktree(repo: String, branch: String, main: String, description: String = "") async throws -> String {
        let path = worktreeFolder(repo: repo) + "/" + folderName(repo: repo, branch: branch)
        let exists = (try? await git(["rev-parse", "--verify", "-q", "refs/heads/\(branch)"], repo)) != nil
        let args = exists ? [path, branch] : ["--no-track", "-b", branch, path, "origin/\(main)"]
        try await worktreeAdd(args, path: path, repo: repo)
        if !description.isEmpty { try await git(["config", "branch.\(branch).description", description], repo) }
        return path
    }

    /// Moves the changes and the local commits of the main worktree `mainWt` to the new branch `branch` in a new worktree.
    /// Then it resets the main worktree to `origin/<main>`. If the new worktree fails, the changes go back to the main worktree.
    public static func moveToWorktree(repo: String, from mainWt: String, branch: String, main: String, description: String = "") async throws -> String {
        let head = try await git(["rev-parse", "HEAD"], mainWt).trimmingCharacters(in: .whitespacesAndNewlines)
        let dirty = try await !changes(mainWt).isEmpty
        if dirty { try await git(["stash", "push", "-u", "-q", "-m", "git-grail: move to \(branch)"], mainWt) }
        let path = worktreeFolder(repo: repo) + "/" + folderName(repo: repo, branch: branch)
        do {
            try await worktreeAdd(["-b", branch, path, head], path: path, repo: repo)
        } catch {
            if dirty { try await git(["stash", "pop", "-q"], mainWt) }
            throw error
        }
        if dirty { try await git(["stash", "pop", "-q"], path) }
        if !description.isEmpty { try await git(["config", "branch.\(branch).description", description], repo) }
        try await git(["reset", "--hard", "-q", "origin/\(main)"], mainWt)
        return path
    }

    /// Removes a worktree. Git refuses if the worktree has changes, so no work gets lost.
    /// With `force`, git removes it also with changes or conflicts, and the changes get lost.
    public static func removeWorktree(repo: String, path: String, force: Bool = false) async throws {
        try await git(["worktree", "remove"] + (force ? ["--force"] : []) + [path], repo)
    }

    public static func fetch(repo: String) async throws {
        try await git(["fetch", "--prune", "origin"], repo)
    }

    /// Clones `owner/name` from the GitHub server `host` with gh into `<parent>/<name>` and returns the repo path.
    /// With `sparse`, the repo is the hub of the worktree layout. Without it, the repo is a normal clone with its files.
    /// If `parent` does not exist, it creates it.
    public static func clone(_ nameWithOwner: String, host: String = "github.com", into parent: String, sparse: Bool = true) async throws -> String {
        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        let name = nameWithOwner.split(separator: "/").last.map(String.init) ?? nameWithOwner
        let path = ([parent, name] + (sparse ? [hub] : [])).joined(separator: "/")
        try await Shell.run(ghTool, ["repo", "clone", host + "/" + nameWithOwner, path] + (sparse ? ["--", "--no-checkout"] : []), in: parent)
        if sparse { try await makeHub(path) }
        return path
    }

    /// The GitHub servers that gh has a login for, for example "github.com".
    public static func servers() async throws -> [String] {
        try Parse.servers(try await Shell.run(ghTool, ["auth", "status", "--json", "hosts"], in: "/"))
    }

    // MARK: Worktree status

    /// The branch of the worktree, or "" when HEAD is detached.
    static func currentBranch(_ wt: String) async throws -> String {
        try await git(["branch", "--show-current"], wt).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func changes(_ wt: String) async throws -> [FileChange] {
        Parse.status(try await git(["status", "--porcelain=v1", "-z", "--untracked-files=all"], wt))
    }

    /// Compares the worktree with `base` and predicts if a rebase on `base` has conflicts.
    public static func status(_ wt: String, base: String) async -> WorktreeStatus {
        var s = WorktreeStatus()
        do {
            async let counts = git(["rev-list", "--left-right", "--count", "\(base)...HEAD"], wt)
            async let log = git(["log", Parse.logFormat, "\(base)..HEAD"], wt)
            async let files = changes(wt)
            async let redo = redoStack(wt)
            async let branch = currentBranch(wt)
            (s.behind, s.ahead) = Parse.counts(try await counts)
            s.aheadCommits = Parse.log(try await log)
            s.changedFiles = try await files.count
            s.largestFiles = try await largestFiles(wt, base: base, untracked: files.filter(\.isUntracked).map(\.path))
            s.redoCount = try await redo.count
            if let n = try? await git(["rev-list", "--count", "refs/remotes/origin/\(try await branch)..HEAD"], wt) {
                s.unpushed = Int(n.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if s.ahead > 0 && s.behind > 0 {
                // merge-tree merges without the worktree: exit 1 means a conflict, the worktree stays as it is.
                // No --quiet: it needs git 2.44, and the app supports git 2.38 and later.
                let r = try await Shell.exec("git", ["merge-tree", "--write-tree", "HEAD", base], in: wt)
                s.conflict = r.code == 1
            }
        } catch {
            s.error = "\(error)"
        }
        return s
    }

    /// The two files with the most changed lines, in commits and in the worktree, since the branch left `base`.
    static func largestFiles(_ wt: String, base: String, untracked: [String]) async throws -> [String] {
        let fork = try await git(["merge-base", base, "HEAD"], wt).trimmingCharacters(in: .whitespacesAndNewlines)
        let tracked = Parse.numstat(try await git(["diff", "--numstat", "--no-renames", fork], wt))
        // shortcut: counts the lines of the first 1 MB of an untracked file, so a large file stays fast.
        let new = untracked.map { path in
            (path: path, lines: FileHandle(forReadingAtPath: wt + "/" + path).map { h in
                defer { try? h.close() }
                return (try? h.read(upToCount: 1 << 20))?.filter { $0 == 10 }.count ?? 0
            } ?? 0)
        }
        return (tracked + new).sorted { $0.lines > $1.lines }.prefix(2).map(\.path)
    }

    /// The diff of one changed file. With `ignoreWhitespace`, a line with only whitespace changes does not show.
    public static func diff(_ wt: String, file: FileChange, ignoreWhitespace: Bool = false) async throws -> String {
        if file.isUntracked {
            // --no-index exits with 1 when the files differ, so read the output without the exit check.
            return try await Shell.exec("git", ["diff", "--no-color", "--no-index", "--", "/dev/null", file.path], in: wt).out
        }
        return try await git(["diff", "--no-color", "HEAD", "-M"] + (ignoreWhitespace ? ["-w"] : []) + ["--"] + file.paths, wt)
    }

    // MARK: Actions

    /// Resets the main worktree to `origin/<main>`. Skips the reset if the worktree has changes
    /// or commits that are not on origin, so no work gets lost. Returns false when it skipped.
    public static func syncMain(_ wt: String, main: String) async throws -> Bool {
        guard try await changes(wt).isEmpty,
              try await git(["rev-list", "--count", "origin/\(main)..HEAD"], wt).trimmingCharacters(in: .whitespacesAndNewlines) == "0"
        else { return false }
        try await git(["reset", "--hard", "-q", "origin/\(main)"], wt)
        return true
    }

    /// Rebases the worktree on `base`. If the rebase stops, it aborts so the worktree stays usable.
    public static func rebase(_ wt: String, on base: String) async throws {
        do {
            try await git(["rebase", "--autostash", base], wt)
        } catch {
            _ = try? await Shell.exec("git", ["rebase", "--abort"], in: wt)
            throw error
        }
    }

    /// Commits all changes except `excluded`.
    public static func commit(_ wt: String, message: String, excluded: Set<String>) async throws {
        let all = try await changes(wt)
        let included = all.filter { !excluded.contains($0.path) }.flatMap(\.paths)
        let skipped = all.filter { excluded.contains($0.path) && !$0.isUntracked }.flatMap(\.paths)
        guard !included.isEmpty else { throw ShellError(command: "commit", code: 1, output: "No files to commit") }
        try await git(["add", "-A", "--"] + included, wt)
        if !skipped.isEmpty { try await git(["reset", "-q", "--"] + skipped, wt) }
        try await git(["commit", "-q", "-m", message], wt)
    }

    /// Adds an untracked file to the .gitignore at the worktree root.
    public static func ignore(_ wt: String, file: FileChange) throws {
        guard file.isUntracked else {
            throw ShellError(command: "ignore", code: 1, output: "Only untracked files can be ignored. Git keeps tracking \(file.path).")
        }
        let url = URL(fileURLWithPath: wt).appendingPathComponent(".gitignore")
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        text += Parse.ignoreLine(file.path) + "\n"
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    public static func push(_ wt: String) async throws {
        try await git(["push", "-u", "origin", "HEAD"], wt)
    }

    /// The branches of origin from the last fetch, for example "main".
    public static func remoteBranches(repo: String) async throws -> [String] {
        try await git(["for-each-ref", "--format=%(refname:strip=3)", "refs/remotes/origin"], repo)
            .split(separator: "\n").map(String.init).filter { $0 != "HEAD" }
    }

    /// Pushes the commits of the worktree to the existing branch `target` of origin, for example "main".
    /// Git refuses when `target` has commits that the worktree does not have, so no work gets lost.
    public static func push(_ wt: String, to target: String) async throws {
        guard (try? await git(["rev-parse", "--verify", "-q", "refs/remotes/origin/\(target)"], wt)) != nil else {
            throw ShellError(command: "push", code: 1, output: "origin has no branch \(target).")
        }
        try await git(["push", "origin", "HEAD:refs/heads/\(target)"], wt)
    }

    // MARK: Undo and redo

    /// Each worktree has its own redo stack in `git stash`, found by this tag.
    static func tag(_ wt: String) -> String { "git-grail:" + wt }

    static func redoStack(_ wt: String) async throws -> [String] {
        Parse.stashes(try await git(["stash", "list", "--format=%gd%x1f%s"], wt), tag: tag(wt))
    }

    /// Removes all changes and saves them on the redo stack.
    public static func undoAll(_ wt: String) async throws {
        guard try await !changes(wt).isEmpty else { return }
        try await git(["stash", "push", "-u", "-q", "-m", tag(wt)], wt)
    }

    /// Removes the changes of one file and saves them on the redo stack.
    public static func resetFile(_ wt: String, file: FileChange) async throws {
        try await git(["stash", "push", "-u", "-q", "-m", tag(wt), "--"] + file.paths, wt)
    }

    /// Brings back the most recent undo or file reset.
    public static func redo(_ wt: String) async throws {
        guard let ref = try await redoStack(wt).first else { return }
        try await git(["stash", "pop", "-q", ref], wt)
    }
}
