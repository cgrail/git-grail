import GrailCore
import SwiftUI

/// The commits of the worktree, newest first. Select a commit to see its changed files.
struct HistoryPane: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let head: String

    var body: some View {
        @Bindable var model = model
        VSplitView {
            List(model.history, selection: $model.selectedCommit) { c in
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.subject).lineLimit(1)
                    Text("\(c.author) · \(c.date) · \(c.hash)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .tag(c.hash)
            }
            .overlay { if model.history.isEmpty { Text("No commits").foregroundStyle(.secondary) } }
            .frame(minHeight: 120)
            List(model.commitFiles, selection: $model.selectedCommitFile) { f in
                Text(f.path).lineLimit(1).truncationMode(.head).tag(f.path)
            }
            .overlay { if model.commitFiles.isEmpty { Text("No files").foregroundStyle(.secondary) } }
            .frame(minHeight: 80)
        }
        .task(id: head) { await model.loadHistory(wt) }  // a new commit changes the history
        .onChange(of: model.selectedCommit) { Task { await model.loadCommitFiles(wt) } }
    }
}
