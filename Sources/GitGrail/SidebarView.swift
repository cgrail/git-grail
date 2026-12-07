import GrailCore
import SwiftUI

struct StatusIcon: View {
    let state: SyncState

    var body: some View {
        switch state {
        case .upToDate: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Up to date with main")
        case .behind: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).help("Behind main")
        case .conflict: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red).help("Rebase on main has conflicts")
        case .unknown: Image(systemName: "questionmark.circle").foregroundStyle(.secondary).help("Status not known")
        }
    }
}

/// Shows "↑2 ↓5" for commits ahead of and behind main.
struct AheadBehind: View {
    let status: WorktreeStatus?

    var body: some View {
        if let s = status, s.ahead + s.behind > 0 {
            Text("\(s.ahead > 0 ? "↑\(s.ahead)" : "") \(s.behind > 0 ? "↓\(s.behind)" : "")")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

/// Shows if origin has all commits of the branch.
struct PushIcon: View {
    let unpushed: Int?

    var body: some View {
        switch unpushed {
        case nil: Image(systemName: "icloud.slash").foregroundStyle(.secondary).help("Not pushed")
        case 0: Image(systemName: "icloud").foregroundStyle(.secondary).help("Pushed")
        case let n?: Image(systemName: "icloud.and.arrow.up").foregroundStyle(.orange).help("\(n) commits not pushed")
        }
    }
}

/// The project row. As in VS Code, its action shows next to the name while the pointer is on the row.
/// Without `newWorktree`, the row has no action.
struct ProjectRow: View {
    let project: Project
    let newWorktree: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack {
            Label { Text(project.name).fontWeight(.semibold) } icon: { StatusIcon(state: project.state) }
            Spacer()
            if hovering, let newWorktree {
                Button(action: newWorktree) { Image(systemName: "plus.rectangle.on.folder") }
                    .buttonStyle(.borderless)
                    .help("New Worktree")
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Binding var newWorktreeFor: String?
    @State private var collapsed: Set<String> = []
    @State private var removeTarget: Worktree?
    @AppStorage("showChangedFiles") private var showChangedFiles = true

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            ForEach(model.projects) { p in
                DisclosureGroup(isExpanded: expanded(p.path)) {
                    ForEach(p.worktrees) { wt in row(p, wt).tag(Selection.worktree(wt.path)) }
                } label: {
                    ProjectRow(project: p, newWorktree: p.offersNewWorktree ? { newWorktreeFor = p.path } : nil)
                        .tag(Selection.project(p.path))
                        .contextMenu {
                            if p.offersNewWorktree { Button("New Worktree…") { newWorktreeFor = p.path } }
                            Button("Show in Finder") { model.showInFinder(p.path) }
                            Divider()
                            Button("Remove from List") { model.removeProject(p.path) }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .removeWorktreeDialog($removeTarget)
        .overlay {
            if model.projects.isEmpty {
                ContentUnavailableView("No projects", systemImage: "folder.badge.plus",
                                       description: Text("Add a git repo with the + button."))
            }
        }
    }

    private func row(_ p: Project, _ wt: Worktree) -> some View {
        let s = p.status[wt.path]
        let pr = wt.branch.flatMap { p.openPullRequests[$0] }
        return HStack {
            StatusIcon(state: s?.state ?? .unknown)
            Image(systemName: wt.branch == p.main ? "house" : "arrow.triangle.branch").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(pr.map { "\(wt.name) (\($0.number))" } ?? wt.name).lineLimit(1)
                if showChangedFiles, let files = s?.largestFiles, !files.isEmpty {
                    Text(files.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help(files.joined(separator: "\n"))
                }
            }
            if let result = pr?.checkResult { CheckIcon(result: result) }
            if wt.branch == p.main && p.mainHasChanges {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .help("The main worktree has changes or commits that are not on origin. Sync does not reset it.")
            }
            Spacer()
            if wt.branch != p.main, let s { PushIcon(unpushed: s.unpushed) }
            if let n = s?.changedFiles, n > 0 {
                Text("\(n)").font(.caption2.bold()).padding(.horizontal, 5).background(.quaternary, in: Capsule())
                    .help("\(n) changed files")
            }
            AheadBehind(status: s)
        }
        .contextMenu {
            Button("Open in VS Code") { model.openInEditor(wt.path) }
            Button("Show in Finder") { model.showInFinder(wt.path) }
            if wt.branch != p.main && wt.path != p.path {
                Divider()
                Button("Remove Worktree…", role: .destructive) { removeTarget = wt }.disabled(model.busy)
            }
        }
    }

    private func expanded(_ path: String) -> Binding<Bool> {
        Binding { !collapsed.contains(path) } set: { if $0 { collapsed.remove(path) } else { collapsed.insert(path) } }
    }
}
