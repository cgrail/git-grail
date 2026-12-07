import AppKit
import GrailCore

/// User actions on a worktree. Each action goes to the log and refreshes the project.
extension AppModel {
    /// Runs `op`, logs the result, and refreshes. `op` can return a detail for the log.
    /// Returns false when `op` failed.
    @discardableResult
    func perform(_ action: String, on wt: String, _ op: @escaping @Sendable () async throws -> String?) async -> Bool {
        guard let (p, w) = worktree(wt) else { return false }
        busy = true
        defer { busy = false }
        var ok = true
        do {
            record(action, "\(p.name) / \(w.name)", ok: true, try await op() ?? "")
        } catch {
            fail(action, "\(p.name) / \(w.name)", error)
            ok = false
        }
        await refresh(p.path)
        return ok
    }

    func rebase(_ wt: String) async {
        guard let base = project(ofWorktree: wt)?.base else { return }
        await perform("Rebase on main", on: wt) { try await Git.rebase(wt, on: base); return nil }
    }

    func push(_ wt: String) async {
        await perform("Push", on: wt) { try await Git.push(wt); return nil }
    }

    /// Pushes the commits of the worktree to another existing branch of origin, for example main.
    func push(_ wt: String, to target: String) async {
        await perform("Push to \(target)", on: wt) { try await Git.push(wt, to: target); return nil }
    }

    func createPullRequest(_ wt: String) async {
        await perform("Create pull request", on: wt) {
            try await Git.push(wt)
            return try await Git.createPullRequest(wt)
        }
    }

    func comment(_ wt: String, _ text: String) async -> Bool {
        await perform("Comment on pull request", on: wt) { try await Git.comment(wt, text); return text }
    }

    /// Adds a review comment on one line of a file of the pull request.
    func commentLine(_ wt: String, path: String, _ anchor: DiffAnchor, _ text: String) async -> Bool {
        guard let pr = pullRequests[wt]?.pr else { return false }
        let ok = await perform("Comment on line", on: wt) {
            try await Git.commentLine(wt, pr: pr, path: path, at: anchor, text)
            return "\(path):\(anchor.line) \(text)"
        }
        if ok { await loadReviewComments(wt) }
        return ok
    }

    /// Merges the pull request, then syncs, so the worktree and its branch go, local and on origin.
    func merge(_ wt: String, method: MergeMethod) async {
        guard let (p, _) = worktree(wt),
              await perform("Merge pull request", on: wt, { try await Git.merge(wt, method: method); return method.rawValue }) else { return }
        await sync(p.path)
    }

    /// Removes the worktree and its local branch after the pull request is merged.
    func removeMerged(_ wt: String) async {
        guard let (p, _) = worktree(wt) else { return }
        if await perform("Remove merged worktree", on: wt, { try await Git.removeMerged(repo: p.path, wt: wt); return wt }) {
            selection = .project(p.path)
        }
    }

    func commit(_ wt: String, message: String) async {
        let skip = excluded[wt] ?? []
        await perform("Commit", on: wt) {
            try await Git.commit(wt, message: message, excluded: skip)
            return message
        }
    }

    /// Asks the claude CLI for a commit message for the files in the commit. Returns nil if it fails.
    func suggestCommitMessage(_ wt: String) async -> String? {
        let skip = excluded[wt] ?? []
        let target = worktree(wt).map { "\($0.0.name) / \($0.1.name)" } ?? wt
        do {
            let text = try await Git.suggestCommitMessage(wt, excluded: skip)
            record("Suggest commit message", target, ok: true, text)
            return text
        } catch {
            fail("Suggest commit message", target, error)
            return nil
        }
    }

    func resetFile(_ wt: String, _ file: FileChange) async {
        await perform("Reset file", on: wt) { try await Git.resetFile(wt, file: file); return file.path }
    }

    func ignore(_ wt: String, _ file: FileChange) async {
        await perform("Add to .gitignore", on: wt) { try Git.ignore(wt, file: file); return file.path }
    }

    /// The status of the selected worktree, for the menu commands. Nil if no worktree is selected.
    var selectedStatus: WorktreeStatus? {
        selectedWorktree.flatMap { wt in project(ofWorktree: wt).map { $0.status[wt] ?? WorktreeStatus() } }
    }

    /// The selected worktree if it has a feature branch, which you can push. Nil for main or a project.
    var selectedFeatureWorktree: String? {
        guard let wt = selectedWorktree, let (p, w) = worktree(wt), w.branch != p.main else { return nil }
        return wt
    }

    func undoAll(_ wt: String) async {
        await perform("Undo all changes", on: wt) { try await Git.undoAll(wt); return nil }
    }

    func redo(_ wt: String) async {
        await perform("Redo changes", on: wt) { try await Git.redo(wt); return nil }
    }

    /// With `fromMain`, the new worktree takes the changes and commits of the main worktree.
    func addWorktree(project path: String, branch: String, description: String, fromMain: Bool = false) async {
        guard let p = project(path) else { return }
        busy = true
        defer { busy = false }
        do {
            let wt = if fromMain, let main = p.mainWorktree {
                try await Git.moveToWorktree(repo: path, from: main.path, branch: branch, main: p.main, description: description)
            } else {
                try await Git.addWorktree(repo: path, branch: branch, main: p.main, description: description)
            }
            record("Create worktree", "\(p.name) / \(branch)", ok: true, wt)
            await refresh(path)
            selection = .worktree(wt)
        } catch {
            fail("Create worktree", "\(p.name) / \(branch)", error)
        }
    }

    /// With `force`, the changes of the worktree get lost.
    func removeWorktree(_ wt: String, force: Bool = false) async {
        guard let (p, _) = worktree(wt) else { return }
        let removed = await perform("Remove worktree", on: wt) {
            try await Git.removeWorktree(repo: p.path, path: wt, force: force)
            return wt
        }
        // The sidebar can remove a worktree that is not selected. Then the selection stays.
        if removed && selection == .worktree(wt) { selection = .project(p.path) }
    }

    func openInEditor(_ wt: String) {
        let target = worktree(wt).map { "\($0.0.name) / \($0.1.name)" } ?? wt
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") else {
            record("Open in VS Code", target, ok: false, "VS Code is not installed.")
            alert = "VS Code is not installed."
            return
        }
        NSWorkspace.shared.open([URL(fileURLWithPath: wt)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        record("Open in VS Code", target, ok: true)
    }

    func viewOnGitHub(_ wt: String) async {
        let target = worktree(wt).map { "\($0.0.name) / \($0.1.name)" } ?? wt
        do {
            try await Git.browse(wt)
            record("View on GitHub", target, ok: true)
        } catch {
            fail("View on GitHub", target, error)
        }
    }

    func showInFinder(_ wt: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: wt)])
    }
}
