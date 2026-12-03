import GrailCore

/// The commit history of the selected worktree.
extension AppModel {
    /// Loads the commits of HEAD. With `graph`, loads the commits of all branches that are not hidden.
    func loadHistory(_ wt: String, graph: Bool) async {
        let hidden = hiddenBranches[project(ofWorktree: wt)?.path ?? wt] ?? []
        let branches = graph ? (try? await Git.localBranches(wt)) ?? [] : []
        let list = (try? await Git.history(wt, branches: graph ? branches.filter { !hidden.contains($0) } : nil)) ?? []
        guard selectedWorktree == wt else { return }
        (history, localBranches) = (list, branches)
        if !list.contains(where: { $0.hash == selectedCommit }) { selectedCommit = list.first?.hash }
        await loadCommitFiles(wt)
    }

    /// Shows or hides a branch in the graph of the project of `wt`.
    func toggleBranch(_ wt: String, _ branch: String) async {
        hiddenBranches[project(ofWorktree: wt)?.path ?? wt, default: []].formSymmetricDifference([branch])
        await loadHistory(wt, graph: true)
    }

    func loadCommitFiles(_ wt: String) async {
        guard let commit = selectedCommit else { commitFiles = []; return }
        let files = (try? await Git.commitFiles(wt, commit: commit, ignoreWhitespace: hideWhitespace)) ?? []
        guard selectedWorktree == wt, selectedCommit == commit else { return }
        commitFiles = files
        if !files.contains(where: { $0.path == selectedCommitFile }) { selectedCommitFile = files.first?.path }
    }
}
