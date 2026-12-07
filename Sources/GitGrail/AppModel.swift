import AppKit
import GrailCore
import Observation

struct Project: Identifiable {
    let path: String
    var main = "main"
    var worktrees: [Worktree] = []
    var branches: [String] = []  // the branches of origin
    var status: [String: WorktreeStatus] = [:]
    var openPullRequests: [String: PullRequest] = [:]  // branch -> its open pull request
    var error: String?
    var id: String { path }
    var name: String { Git.projectName(repo: path) }
    var base: String { "origin/\(main)" }
    var mainWorktree: Worktree? { worktrees.first { $0.branch == main } }
    /// Only the Worktrees layout offers New Worktree. A normal clone has the files in its own folder, so a worktree only adds a folder.
    var offersNewWorktree: Bool { Git.isHub(path) }
    /// The status comes from each refresh, so the warning shows at once and not only after the next sync.
    var mainHasChanges: Bool { mainWorktree.flatMap { status[$0.path] }?.hasLocalWork ?? false }

    /// The worst state of all worktrees, so a problem shows on the project row.
    var state: SyncState {
        if error != nil { return .unknown }
        let states = worktrees.compactMap { status[$0.path]?.state }
        for s in [SyncState.conflict, .behind, .unknown] where states.contains(s) { return s }
        return .upToDate
    }
}

/// The pull request of a worktree's branch. Both are nil when the branch has no pull request.
struct PullRequestInfo {
    var pr: PullRequest?
    var error: String?
}

enum Selection: Hashable {
    case project(String), worktree(String)
}

/// App state and glue. The git logic lives in GrailCore.
@MainActor @Observable
final class AppModel {
    static let syncInterval: Duration = .seconds(90)

    var projects: [Project] = []
    var selection: Selection?
    var log: [LogEntry]
    var files: [FileChange] = []
    var selectedFile: String?  // the diff scrolls to this file
    var diffs: [FileDiff] = []  // the diff of each changed file, in the order of `files`
    var excluded: [String: Set<String>] = [:]  // worktree path -> files to leave out of the commit
    var pullRequests: [String: PullRequestInfo] = [:]  // worktree path -> its pull request
    var pullRequestFiles: [String: [FileDiff]] = [:]  // worktree path -> the files of its pull request
    var reviewComments: [String: [ReviewComment]] = [:]  // worktree path -> the review comments of its pull request
    var selectedPullRequestFile: String?
    var history: [Commit] = []  // the commits of the selected worktree
    var openCommits: Set<String> = []  // the commits in the history that show their files
    var commitFiles: [String: [FileDiff]] = [:]  // commit -> its changed files
    var selectedCommitFile: CommitFile?  // when set, the diff shows this file in place of a changed file
    var localBranches: [String] = []  // the branches that the graph can show
    var hiddenBranches: [String: Set<String>] = [:]  // project path -> the branches that the graph does not show
    var busy = false
    var syncing = false
    var lastSync: Date?
    var alert: String?

    @ObservationIgnored private let actionLog = ActionLog.standard
    @ObservationIgnored private let savedKey = "projects"

    init() {
        log = actionLog.load()
        projects = (UserDefaults.standard.stringArray(forKey: savedKey) ?? []).map { Project(path: $0) }
        Task { await syncLoop() }
    }

    // MARK: Lookup

    func project(_ path: String) -> Project? { projects.first { $0.path == path } }

    func project(ofWorktree wt: String) -> Project? { projects.first { p in p.worktrees.contains { $0.path == wt } } }

    func worktree(_ wt: String) -> (Project, Worktree)? {
        guard let p = project(ofWorktree: wt), let w = p.worktrees.first(where: { $0.path == wt }) else { return nil }
        return (p, w)
    }

    var selectedWorktree: String? {
        if case .worktree(let wt) = selection { return wt }
        return nil
    }

    // MARK: Sync

    private func syncLoop() async {
        while !Task.isCancelled {
            await syncAll()
            try? await Task.sleep(for: Self.syncInterval)
        }
    }

    func syncAll() async {
        guard !syncing else { return }
        syncing = true
        await withTaskGroup(of: Void.self) { g in
            for p in projects { g.addTask { await self.sync(p.path) } }
        }
        syncing = false
        lastSync = .now
    }

    /// Fetches, resets the main worktree to origin, removes merged worktrees, and loads the status of all worktrees.
    func sync(_ path: String) async {
        if project(path)?.worktrees.isEmpty ?? false { await refresh(path) }
        guard var p = project(path) else { return }
        do {
            try await Git.fetch(repo: path)
            if let main = p.mainWorktree { _ = try await Git.syncMain(main.path, main: p.main) }
            p.error = nil
            // gh fails for a repo that is not on GitHub. The pull request pane shows that error, so stay quiet here.
            for wt in (try? await Git.removeMerged(repo: path, main: p.main)) ?? [] {
                record("Remove merged worktree and branch", "\(p.name) / \(wt.name)", ok: true, wt.path)
                if selectedWorktree == wt.path { selection = .project(path) }
            }
        } catch {
            p.error = "\(error)"
        }
        replace(p)
        await refresh(path)
    }

    func refresh(_ path: String) async {
        guard var p = project(path) else { return }
        do {
            p.main = await Git.mainBranch(repo: path)
            if try await !Git.worktrees(repo: path).contains(where: { $0.branch == p.main }) {
                let wt = try await Git.ensureMainWorktree(repo: path, main: p.main)
                record("Create main worktree", p.name, ok: true, wt.path)
            }
            p.worktrees = try await Git.worktrees(repo: path)
            p.branches = try await Git.remoteBranches(repo: path)
            async let prs = Git.openPullRequests(repo: path)
            let (wts, base) = (p.worktrees, p.base)
            p.status = await withTaskGroup(of: (String, WorktreeStatus).self) { g in
                for wt in wts { g.addTask { (wt.path, await Git.status(wt.path, base: base)) } }
                var result: [String: WorktreeStatus] = [:]
                for await (path, status) in g { result[path] = status }
                return result
            }
            // gh fails for a repo that is not on GitHub. Then the rows show no pull request.
            p.openPullRequests = (try? await prs) ?? [:]
        } catch {
            p.error = "\(error)"
        }
        replace(p)
        if let wt = selectedWorktree, p.worktrees.contains(where: { $0.path == wt }) {
            await loadFiles(wt)
            await loadPullRequest(wt)
        }
    }

    func refreshSelected() async {
        switch selection {
        case .project(let path): await refresh(path)
        case .worktree(let wt): if let p = project(ofWorktree: wt) { await refresh(p.path) }
        case nil: break
        }
    }

    private func replace(_ p: Project) {
        if let i = projects.firstIndex(where: { $0.path == p.path }) { projects[i] = p }
    }

    // MARK: Files and diff

    /// The "Hide Whitespace Changes" setting of the diff view.
    var hideWhitespace: Bool { UserDefaults.standard.bool(forKey: "hideWhitespace") }

    func loadFiles(_ wt: String) async {
        let list = (try? await Git.changes(wt)) ?? []
        let texts = await Git.diffs(wt, files: list, ignoreWhitespace: hideWhitespace)
        guard selectedWorktree == wt else { return }
        (files, diffs) = (list, texts)  // together, so the diff and the file list show the same files
        if selectedCommitFile == nil && !list.contains(where: { $0.path == selectedFile }) { selectedFile = list.first?.path }
    }

    /// Loads the diffs again, for example when Hide Whitespace Changes changes.
    func loadDiffs(_ wt: String) async {
        let texts = await Git.diffs(wt, files: files, ignoreWhitespace: hideWhitespace)
        if selectedWorktree == wt { diffs = texts }
    }

    /// Loads the pull request of a feature worktree with gh. The main worktree has none.
    func loadPullRequest(_ wt: String) async {
        guard let (p, w) = worktree(wt), w.branch != p.main else { return }
        do {
            pullRequests[wt] = PullRequestInfo(pr: try await Git.pullRequest(wt))
        } catch {
            pullRequests[wt] = PullRequestInfo(error: "\(error)")
        }
    }

    /// Loads the diff of the pull request from GitHub, one entry per file.
    func loadPullRequestDiff(_ wt: String) async {
        do {
            let files = try await Git.pullRequestDiff(wt)
            pullRequestFiles[wt] = files
            if !files.contains(where: { $0.path == selectedPullRequestFile }) { selectedPullRequestFile = files.first?.path }
        } catch {
            fail("Load pull request diff", worktree(wt).map { "\($0.0.name) / \($0.1.name)" } ?? wt, error)
        }
    }

    /// Loads the review comments of the pull request from GitHub.
    func loadReviewComments(_ wt: String) async {
        guard let pr = pullRequests[wt]?.pr else { return }
        do {
            reviewComments[wt] = try await Git.reviewComments(wt, pr: pr)
        } catch {
            fail("Load review comments", worktree(wt).map { "\($0.0.name) / \($0.1.name)" } ?? wt, error)
        }
    }

    func toggleExcluded(_ wt: String, _ file: String) {
        excluded[wt, default: []].formSymmetricDifference([file])
    }

    // MARK: Projects

    func addProject(at dir: String) async {
        do {
            let root = try await Git.repoRoot(of: dir)
            if project(root) == nil {
                projects.append(Project(path: root))
                save()
                record("Add project", root, ok: true)
            }
            selection = .project(root)
            await sync(root)
        } catch {
            alert = "This folder is not a git repo:\n\(error)"
        }
    }

    func clone(_ nameWithOwner: String, host: String, into parent: String, sparse: Bool) async {
        busy = true
        defer { busy = false }
        do {
            let path = try await Git.clone(nameWithOwner, host: host, into: parent, sparse: sparse)
            record("Clone", nameWithOwner, ok: true, path)
            await addProject(at: path)
        } catch {
            fail("Clone", nameWithOwner, error)
        }
    }

    func removeProject(_ path: String) {
        projects.removeAll { $0.path == path }
        selection = nil
        save()
        record("Remove project from list", path, ok: true)
    }

    private func save() { UserDefaults.standard.set(projects.map(\.path), forKey: savedKey) }

    // MARK: Log

    func record(_ action: String, _ target: String, ok: Bool, _ detail: String = "") {
        let e = LogEntry(target: target, action: action, ok: ok, detail: detail)
        log.insert(e, at: 0)
        actionLog.append(e)
    }

    func fail(_ action: String, _ target: String, _ error: Error) {
        record(action, target, ok: false, "\(error)")
        alert = "\(action) failed.\n\n\(error)"
    }
}
