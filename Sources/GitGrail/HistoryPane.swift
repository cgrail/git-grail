import GrailCore
import SwiftUI

/// The commits of the worktree, newest first, below the changed files, as in VS Code.
/// Open a commit to see its changed files in a tree of folders. Select a file to see the diff of the commit at that file.
/// The graph shows the branches of the project and how they merge. The user can hide branches.
struct HistoryPane: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let heads: [String]  // the last commit of each worktree, so a new commit loads the history again
    @AppStorage("historyGraph") private var graph = false
    @State private var closedFolders: Set<CommitFile> = []  // a folder is open until the user closes it

    var body: some View {
        @Bindable var model = model
        let hidden = model.hiddenBranches[model.project(ofWorktree: wt)?.path ?? wt] ?? []
        let rows = graph ? Parse.graph(model.history) : []
        VStack(spacing: 0) {
            HStack {
                Text("History").font(.headline)
                Spacer()
                Toggle("Graph", isOn: $graph).toggleStyle(.checkbox)
                    .help("Show the branches and how they merge")
                if graph {
                    Menu("Branches") {
                        ForEach(model.localBranches, id: \.self) { b in
                            Toggle(b, isOn: Binding { !hidden.contains(b) } set: { _ in Task { await model.toggleBranch(wt, b) } })
                        }
                    }
                    .fixedSize()
                    .help("Show or hide branches in the graph")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            List(selection: $model.selectedCommitFile) {
                ForEach(Array(model.history.enumerated()), id: \.element.hash) { i, c in
                    let open = Binding { model.openCommits.contains(c.hash) } set: { o in Task { await model.openCommit(wt, c.hash, o) } }
                    DisclosureGroup(isExpanded: open) {
                        if let files = model.commitFiles[c.hash] {
                            FileTreeRows(nodes: FileNode.tree(files.map(\.path)), commit: c.hash, closed: $closedFolders)
                            if files.isEmpty { Text("No files").foregroundStyle(.secondary) }
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    } label: {
                        HistoryRow(commit: c, row: graph ? rows[i] : nil)
                            .contentShape(Rectangle())
                            .onTapGesture { open.wrappedValue.toggle() }
                    }
                }
            }
            .overlay { if model.history.isEmpty { Text("No commits").foregroundStyle(.secondary) } }
        }
        .task(id: "\(heads) \(graph)") { await model.loadHistory(wt, graph: graph) }
        .onChange(of: model.selectedCommitFile) {
            // The diff shows the files of a commit in place of the changes, and gives the changes back when no file is selected.
            if model.selectedCommitFile != nil {
                model.selectedFile = nil
            } else if model.selectedFile == nil {
                model.selectedFile = model.files.first?.path
            }
        }
    }
}

/// One commit in the history: its graph, its branches and tags, its subject, its author, date and hash.
private struct HistoryRow: View {
    let commit: Commit
    let row: GraphRow?  // nil without the graph

    var body: some View {
        HStack(spacing: 6) {
            if let row { GraphCell(row: row) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    // A label stays on one line and comes before the subject. If space is short, it truncates in the middle.
                    ForEach(row == nil ? [] : RefLabel.labels(commit.refs), id: \.self) { ref in
                        Text(ref.name).font(.caption2).fontWeight(ref.isHead ? .bold : nil)
                            .lineLimit(1).truncationMode(.middle)
                            .padding(.horizontal, 4).background(.quaternary, in: Capsule())
                            .layoutPriority(1)
                            .help(ref.isHead ? "HEAD -> \(ref.name)" : ref.name)
                    }
                    Text(commit.subject).lineLimit(1)
                }
                Text("\(commit.author) · \(commit.date) · \(commit.hash)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .listRowInsets(row == nil ? nil : EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }
}

/// The folders and files of one commit. Select a file to see its diff.
private struct FileTreeRows: View {
    let nodes: [FileNode]
    let commit: String
    @Binding var closed: Set<CommitFile>

    var body: some View {
        ForEach(nodes) { node in
            let key = CommitFile(commit: commit, path: node.path)
            if let children = node.children {
                DisclosureGroup(isExpanded: Binding { !closed.contains(key) } set: { closed = $0 ? closed.subtracting([key]) : closed.union([key]) }) {
                    FileTreeRows(nodes: children, commit: commit, closed: $closed)
                } label: {
                    Label(node.name, systemImage: "folder").lineLimit(1).truncationMode(.head)
                }
            } else {
                Label(node.name, systemImage: "doc").lineLimit(1).truncationMode(.head).help(node.path).tag(key)
            }
        }
    }
}

/// The lines and the dot of one commit in the graph. Each column has its own color.
struct GraphCell: View {
    let row: GraphRow
    static let step: CGFloat = 12
    static let colors: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .red, .brown]

    var body: some View {
        Canvas { ctx, size in
            let x = { (i: Int) in Self.step * (CGFloat(i) + 0.5) }
            let mid = size.height / 2
            // The lines go a little past the row, so no gap shows between two rows.
            for l in row.up { line(ctx, from: CGPoint(x: x(l.from), y: -2), to: CGPoint(x: x(l.to), y: mid), l.from) }
            for l in row.down { line(ctx, from: CGPoint(x: x(l.from), y: mid), to: CGPoint(x: x(l.to), y: size.height + 2), l.to) }
            ctx.fill(Path(ellipseIn: CGRect(x: x(row.column) - 4, y: mid - 4, width: 8, height: 8)), with: .color(color(row.column)))
        }
        .frame(width: Self.step * CGFloat(row.width), height: 36)
    }

    private func line(_ ctx: GraphicsContext, from: CGPoint, to: CGPoint, _ column: Int) {
        var p = Path()
        p.move(to: from)
        p.addLine(to: to)
        ctx.stroke(p, with: .color(color(column)), lineWidth: 2)
    }

    private func color(_ column: Int) -> Color { Self.colors[column % Self.colors.count] }
}
