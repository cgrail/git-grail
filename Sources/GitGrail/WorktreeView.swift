import GrailCore
import SwiftUI

/// One worktree: its state against main, its commits ahead, the changed files and their diff.
struct WorktreeView: View {
    @Environment(AppModel.self) private var model
    let wt: String
    @State private var confirmRemove = false
    @AppStorage("showPullRequest") private var showPullRequest = true
    @State private var showPullRequestFiles = false
    @State private var pushTarget: String?  // another branch of origin to push to, after the user confirms

    var body: some View {
        if let (p, w) = model.worktree(wt) {
            let s = p.status[wt] ?? WorktreeStatus()
            let isMain = w.branch == p.main
            let pr = isMain ? nil : model.pullRequests[wt]?.pr
            VStack(spacing: 0) {
                header(p, s, isMain: isMain)
                    .confirmationDialog("Push \(w.name) to \(pushTarget ?? "")?",
                                        isPresented: Binding { pushTarget != nil } set: { if !$0 { pushTarget = nil } },
                                        presenting: pushTarget) { target in
                        Button("Push to \(target)") { Task { await model.push(wt, to: target) } }
                    } message: { target in
                        Text("The commits go to origin/\(target) without a pull request. Git refuses if origin/\(target) has commits that \(w.name) does not have.")
                    }
                if !s.aheadCommits.isEmpty {
                    DisclosureGroup("\(s.aheadCommits.count) commits ahead of main") {
                        ForEach(s.aheadCommits) { CommitRow(commit: $0) }
                    }
                    .padding(.horizontal).padding(.bottom, 8)
                }
                Divider()
                HSplitView {
                    VStack(spacing: 0) {
                        if pr != nil {
                            Picker("Files", selection: $showPullRequestFiles) {
                                Text("Changes").tag(false)
                                Text("Pull Request").tag(true)
                            }
                            .pickerStyle(.segmented).labelsHidden().padding(6)
                        }
                        if let pr, showPullRequestFiles { PullRequestFiles(wt: wt, pr: pr) } else { FilesPane(wt: wt) }
                    }
                    .frame(minWidth: 240, idealWidth: 320, maxWidth: 500)
                    if pr != nil && showPullRequestFiles {
                        let path = model.selectedPullRequestFile ?? ""
                        DiffView(text: model.pullRequestFiles[wt]?.first(where: { $0.path == path })?.diff ?? "",
                                 reviewComments: model.reviewComments[wt]?.filter { $0.path == path } ?? []) {
                            await model.commentLine(wt, path: path, $0, $1)
                        }
                        .frame(minWidth: 300, maxWidth: .infinity)
                    } else {
                        DiffView(text: model.diff).frame(minWidth: 300, maxWidth: .infinity)
                    }
                    if !isMain && showPullRequest {
                        PullRequestPane(wt: wt, canCreate: s.ahead > 0).frame(minWidth: 320, idealWidth: 480, maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(w.name)
            .navigationSubtitle(wt)
            .toolbar { actions(p, w, s, isMain: isMain) }
            .task { await model.loadFiles(wt) }
            .confirmationDialog("Remove the worktree \(w.name)?", isPresented: $confirmRemove) {
                Button("Remove Worktree", role: .destructive) { Task { await model.removeWorktree(wt) } }
            } message: {
                Text("The branch stays. Git refuses if the worktree has changes.")
            }
        } else {
            ContentUnavailableView("Worktree not found", systemImage: "questionmark.folder")
        }
    }

    private func header(_ p: Project, _ s: WorktreeStatus, isMain: Bool) -> some View {
        HStack(spacing: 10) {
            StatusIcon(state: s.state).font(.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(message(s, isMain: isMain)).font(.headline)
                Text(isMain ? "Sync resets this worktree to \(p.base) every 90 seconds if it has no changes and no commits that are not on origin."
                            : "\(s.ahead) ahead · \(s.behind) behind \(p.base)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !isMain && s.behind > 0 {
                Button { Task { await model.rebase(wt) } } label: {
                    Label("Rebase on main", systemImage: "arrow.triangle.pull")
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .tint(s.conflict ? .red : .accentColor)
                .help(s.conflict ? "The rebase has conflicts. The app stops it and keeps your branch as it is."
                                 : "Rebase this branch on \(p.base)")
                .disabled(model.busy)
            }
        }
        .padding()
    }

    private func message(_ s: WorktreeStatus, isMain: Bool) -> String {
        switch s.state {
        case .upToDate: return isMain ? "Main is up to date" : "Up to date with main"
        case .behind: return "\(s.behind) commits behind main. A rebase has no conflicts."
        case .conflict: return "\(s.behind) commits behind main. A rebase has conflicts. Fix them in VS Code."
        case .unknown: return s.error ?? "Status not known"
        }
    }

    @ToolbarContentBuilder
    private func actions(_ p: Project, _ w: Worktree, _ s: WorktreeStatus, isMain: Bool) -> some ToolbarContent {
        ToolbarItemGroup { Group {
            Button { Task { await model.undoAll(wt) } } label: { Label("Undo All", systemImage: "arrow.uturn.backward") }
                .help("Remove all changes. Redo brings them back.")
                .disabled(s.changedFiles == 0 || model.busy)
            Button { Task { await model.redo(wt) } } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                .help(s.redoCount > 0 ? "Bring back the last removed changes (\(s.redoCount) saved)" : "Nothing to redo")
                .disabled(s.redoCount == 0 || model.busy)
            Button { model.openInEditor(wt) } label: { Label("Open in VS Code", systemImage: "chevron.left.forwardslash.chevron.right") }
            if !isMain {
                Menu {
                    ForEach(p.branches.filter { $0 != w.branch }, id: \.self) { b in
                        Button("Push to \(b)…") { pushTarget = b }
                    }
                } label: {
                    Label("Push", systemImage: "arrow.up.circle")
                } primaryAction: {
                    Task { await model.push(wt) }
                }
                .help("Push this branch. Open the menu to push it to another branch of origin.")
                .disabled(model.busy)
                Toggle(isOn: $showPullRequest) { Label("Pull Request", systemImage: "arrow.triangle.merge") }
                    .help("Show or hide the pull request")
                Button(role: .destructive) { confirmRemove = true } label: { Label("Remove Worktree", systemImage: "trash") }
                    .disabled(wt == p.path || model.busy)
            }
        }.toolbarLabels() }
    }
}
