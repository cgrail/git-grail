import GrailCore
import SwiftUI

/// The commits of the worktree, newest first, and to their right the changed files of the selected commit.
/// The graph shows the branches of the project and how they merge. The user can hide branches.
struct HistoryPane: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let heads: [String]  // the last commit of each worktree, so a new commit loads the history again
    @AppStorage("historyGraph") private var graph = false

    var body: some View {
        @Bindable var model = model
        let hidden = model.hiddenBranches[model.project(ofWorktree: wt)?.path ?? wt] ?? []
        let rows = graph ? Parse.graph(model.history) : []
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Toggle("Graph", isOn: $graph).toggleStyle(.checkbox)
                        .help("Show the branches and how they merge")
                    Spacer()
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
                .padding(.horizontal, 8).padding(.bottom, 4)
                List(Array(model.history.enumerated()), id: \.element.hash, selection: $model.selectedCommit) { i, c in
                    HStack(spacing: 6) {
                        if graph { GraphCell(row: rows[i]) }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                // A label stays on one line and comes before the subject. If space is short, it truncates in the middle.
                                ForEach(graph ? RefLabel.labels(c.refs) : [], id: \.self) { ref in
                                    Text(ref.name).font(.caption2).fontWeight(ref.isHead ? .bold : nil)
                                        .lineLimit(1).truncationMode(.middle)
                                        .padding(.horizontal, 4).background(.quaternary, in: Capsule())
                                        .layoutPriority(1)
                                        .help(ref.isHead ? "HEAD -> \(ref.name)" : ref.name)
                                }
                                Text(c.subject).lineLimit(1)
                            }
                            Text("\(c.author) · \(c.date) · \(c.hash)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .listRowInsets(graph ? EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4) : nil)
                    .tag(c.hash)
                }
                .overlay { if model.history.isEmpty { Text("No commits").foregroundStyle(.secondary) } }
            }
            .frame(minWidth: 240, idealWidth: 340)
            List(model.commitFiles, selection: $model.selectedCommitFile) { f in
                Text(f.path).lineLimit(1).truncationMode(.head).tag(f.path)
            }
            .overlay { if model.commitFiles.isEmpty { Text("No files").foregroundStyle(.secondary) } }
            .frame(minWidth: 180, idealWidth: 280)
        }
        .task(id: "\(heads) \(graph)") { await model.loadHistory(wt, graph: graph) }
        .onChange(of: model.selectedCommit) { Task { await model.loadCommitFiles(wt) } }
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
