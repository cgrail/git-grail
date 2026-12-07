import GrailCore
import SwiftUI

/// What the file list of a worktree shows. The history shows below the changes.
enum FilesMode {
    case changes, pullRequest
}

/// One worktree: its state against main, its commits ahead, the changed files and their diff.
struct WorktreeView: View {
    @Environment(AppModel.self) private var model
    let wt: String
    @AppStorage("showPullRequest") private var showPullRequest = true
    @State private var mode = FilesMode.changes
    @State private var pushTarget: String?  // another branch of origin to push to, after the user confirms
    @AppStorage("hideWhitespace") private var hideWhitespace = false

    var body: some View {
        if let (p, w) = model.worktree(wt) {
            let s = p.status[wt] ?? WorktreeStatus()
            let isMain = w.branch == p.main
            let pr = isMain ? nil : model.pullRequests[wt]?.pr
            let shown = pr == nil && mode == .pullRequest ? FilesMode.changes : mode
            VStack(spacing: 0) {
                header(p, w, s, isMain: isMain)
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
                        Picker("Files", selection: $mode) {
                            Text("Changes").tag(FilesMode.changes)
                            if pr != nil { Text("Pull Request").tag(FilesMode.pullRequest) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize().padding(6)
                        // Leading, so the tabs stay put when you make the pane wider.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        switch shown {
                        case .changes:
                            SplitBelow(key: "historyHeight", height: 260, minPage: 150) {
                                FilesPane(wt: wt)
                            } pane: {
                                HistoryPane(wt: wt, heads: p.worktrees.map(\.head))
                            }
                        case .pullRequest: if let pr { PullRequestFiles(wt: wt, pr: pr) }
                        }
                    }
                    // The graph and the branch labels of the history need some room.
                    .frame(minWidth: 240, idealWidth: 360, maxWidth: 800)
                    Group {
                        switch shown {
                        case .changes:
                            if let f = model.selectedCommitFile {
                                DiffView(text: model.commitFiles[f.commit]?.first { $0.path == f.path }?.diff ?? "")
                            } else if model.files.isEmpty {
                                NoChangesView(wt: wt)
                            } else {
                                DiffView(text: model.diff)
                            }
                        case .pullRequest:
                            let path = model.selectedPullRequestFile ?? ""
                            DiffView(text: model.pullRequestFiles[wt]?.first(where: { $0.path == path })?.diff ?? "",
                                     reviewComments: model.reviewComments[wt]?.filter { $0.path == path } ?? []) {
                                await model.commentLine(wt, path: path, $0, $1)
                            }
                        }
                    }
                    .frame(minWidth: 300, maxWidth: .infinity)
                    if !isMain && showPullRequest {
                        PullRequestPane(wt: wt, canCreate: s.ahead > 0).frame(minWidth: 320, idealWidth: 480, maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(w.name)
            .navigationSubtitle(wt)
            .toolbar {
                // The VS Code brand guidelines ask for its blue icon next to "Open in VS Code", not a tinted symbol.
                Button { model.openInEditor(wt) } label: {
                    Label { Text("Open in VS Code") } icon: { Image("VSCode").renderingMode(.original) }
                }
                .toolbarLabels()
            }
            .task {
                model.selectedCommitFile = nil  // a new page shows the changes of its worktree first
                await model.loadFiles(wt)
            }
            .onChange(of: hideWhitespace) { Task { await model.loadDiff(wt); await model.loadCommitFiles(wt) } }
        } else {
            ContentUnavailableView("Worktree not found", systemImage: "questionmark.folder")
        }
    }

    private func header(_ p: Project, _ w: Worktree, _ s: WorktreeStatus, isMain: Bool) -> some View {
        HStack(spacing: 10) {
            StatusIcon(state: s.state).font(.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(message(s, isMain: isMain)).font(.headline)
                if isMain && p.mainHasChanges {
                    Label("This worktree has changes or commits that are not on origin. Sync does not reset it to \(p.base).",
                          systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                } else {
                    Text(isMain ? "Sync resets this worktree to \(p.base) every 90 seconds if it has no changes and no commits that are not on origin."
                                : "\(s.ahead) ahead · \(s.behind) behind \(p.base)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !isMain { branchActions(p, w).controlSize(.large) }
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

    /// Push and Pull Request, next to Rebase on main.
    @ViewBuilder
    private func branchActions(_ p: Project, _ w: Worktree) -> some View {
        Menu {
            ForEach(p.branches.filter { $0 != w.branch }, id: \.self) { b in
                Button("Push to \(b)…") { pushTarget = b }
            }
        } label: {
            Label("Push", systemImage: "arrow.up.circle")
        } primaryAction: {
            Task { await model.push(wt) }
        }
        .fixedSize()
        .help("Push this branch. Open the menu to push it to another branch of origin.")
        .disabled(model.busy)
        Toggle(isOn: $showPullRequest) { Label("Pull Request", systemImage: "arrow.triangle.merge") }
            .toggleStyle(.button)
            .help("Show or hide the pull request")
    }
}
