import GrailCore

/// A file of a commit in the history.
struct CommitFile: Hashable {
    let commit: String
    let path: String
}

/// The commit history of the selected worktree.
extension AppModel {
    /// Loads the commits of HEAD. With `graph`, loads the commits of all branches that are not hidden.
    func loadHistory(_ wt: String, graph: Bool) async {
        let hidden = hiddenBranches[project(ofWorktree: wt)?.path ?? wt] ?? []
        let branches = graph ? (try? await Git.localBranches(wt)) ?? [] : []
        let list = (try? await Git.history(wt, branches: graph ? branches.filter { !hidden.contains($0) } : nil)) ?? []
        guard selectedWorktree == wt else { return }
        (history, localBranches) = (list, branches)
        let hashes = Set(list.map(\.hash))
        openCommits.formIntersection(hashes)
        commitFiles = commitFiles.filter { hashes.contains($0.key) }
        if let f = selectedCommitFile, !hashes.contains(f.commit) { selectedCommitFile = nil }
    }

    /// Shows or hides a branch in the graph of the project of `wt`.
    func toggleBranch(_ wt: String, _ branch: String) async {
        hiddenBranches[project(ofWorktree: wt)?.path ?? wt, default: []].formSymmetricDifference([branch])
        await loadHistory(wt, graph: true)
    }

    /// Opens or closes a commit in the history. An open commit shows its changed files.
    func openCommit(_ wt: String, _ commit: String, _ open: Bool) async {
        if open { openCommits.insert(commit) } else { openCommits.remove(commit) }
        if open && commitFiles[commit] == nil { await loadCommitFiles(wt, commit) }
    }

    /// Loads the files of the commits again, for example when Hide Whitespace Changes changes.
    func loadCommitFiles(_ wt: String) async {
        for commit in commitFiles.keys { await loadCommitFiles(wt, commit) }
    }

    private func loadCommitFiles(_ wt: String, _ commit: String) async {
        let files = (try? await Git.commitFiles(wt, commit: commit, ignoreWhitespace: hideWhitespace)) ?? []
        guard selectedWorktree == wt else { return }
        commitFiles[commit] = files
    }
}
