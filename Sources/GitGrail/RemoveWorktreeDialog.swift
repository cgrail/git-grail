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
            Button("Remove Worktree", role: .destructive) { Task { await model.removeWorktree(wt.path) } }
        } message: { _ in
            Text("The branch stays. Git refuses if the worktree has changes.")
        }
    }
}

extension View {
    func removeWorktreeDialog(_ target: Binding<Worktree?>) -> some View {
        modifier(RemoveWorktreeDialog(target: target))
    }
}
