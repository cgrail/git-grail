import GrailCore
import SwiftUI

/// Asks before it removes a worktree. The sidebar and the worktree page share this dialog.
struct RemoveWorktreeDialog: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var target: Worktree?

    func body(content: Content) -> some View {
        content.confirmationDialog("Remove the worktree \(target?.name ?? "")?",
                                   isPresented: Binding { target != nil } set: { if !$0 { target = nil } },
                                   presenting: target) { wt in
            // Git refuses a worktree with changes, so the user must agree that the changes get lost.
            if changedFiles(wt) > 0 {
                Button("Remove Worktree and Changes", role: .destructive) { Task { await model.removeWorktree(wt.path, force: true) } }
            } else {
                Button("Remove Worktree", role: .destructive) { Task { await model.removeWorktree(wt.path) } }
            }
        } message: { wt in
            let n = changedFiles(wt)
            let files = n == 1 ? "1 changed file" : "\(n) changed files"
            Text(n > 0 ? "The worktree has \(files). The app deletes the changes with the worktree. The branch stays."
                       : "The branch stays.")
        }
    }

    private func changedFiles(_ wt: Worktree) -> Int {
        model.project(ofWorktree: wt.path)?.status[wt.path]?.changedFiles ?? 0
    }
}

extension View {
    func removeWorktreeDialog(_ target: Binding<Worktree?>) -> some View {
        modifier(RemoveWorktreeDialog(target: target))
    }
}
