import GrailCore

/// The commit history of the selected worktree.
extension AppModel {
    func loadHistory(_ wt: String) async {
        let list = (try? await Git.history(wt)) ?? []
        guard selectedWorktree == wt else { return }
        history = list
        if !list.contains(where: { $0.hash == selectedCommit }) { selectedCommit = list.first?.hash }
        await loadCommitFiles(wt)
    }

    func loadCommitFiles(_ wt: String) async {
        guard let commit = selectedCommit else { commitFiles = []; return }
        let files = (try? await Git.commitFiles(wt, commit: commit)) ?? []
        guard selectedWorktree == wt, selectedCommit == commit else { return }
        commitFiles = files
        if !files.contains(where: { $0.path == selectedCommitFile }) { selectedCommitFile = files.first?.path }
    }
}
