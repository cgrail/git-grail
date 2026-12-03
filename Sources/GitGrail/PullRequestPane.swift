import GrailCore
import SwiftUI
import WebKit

/// The pull request of a feature branch: create it, read its page, comment on it and merge it.
struct PullRequestPane: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let canCreate: Bool
    @State private var comment = ""
    @State private var mergeMethod: MergeMethod?

    var body: some View {
        Group {
            if let info = model.pullRequests[wt] {
                if let pr = info.pr { details(pr) } else { empty(info.error) }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await model.loadPullRequest(wt) }
    }

    private func empty(_ error: String?) -> some View {
        VStack(spacing: 10) {
            Text(error ?? "This branch has no pull request.")
                .foregroundStyle(error == nil ? .secondary : Color.red)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            Button("Create Pull Request") { Task { await model.createPullRequest(wt) } }
                .help(canCreate ? "Push and create a pull request with gh. The branch description is the title." : "Commit a change first")
                .disabled(!canCreate || model.busy)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func details(_ pr: PullRequest) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("#\(pr.number)").foregroundStyle(.secondary)
                Text(pr.title).font(.headline).lineLimit(1)
                Spacer()
                Text(pr.state.capitalized).font(.caption.bold())
                    .padding(.horizontal, 6).background(.quaternary, in: Capsule())
                Link(destination: pr.url) { Image(systemName: "safari") }.help("Open in your browser")
                if pr.isOpen {
                    Menu("Merge") {
                        ForEach(MergeMethod.allCases, id: \.self) { m in Button(m.label) { mergeMethod = m } }
                    }
                    .fixedSize()
                    .disabled(model.busy)
                } else if pr.isMerged {
                    Button("Remove Worktree") { Task { await model.removeMerged(wt) } }
                        .help("Remove the worktree and its local branch")
                        .disabled(model.busy)
                }
            }
            .padding(8)
            PullRequestStatus(pr: pr).padding(.horizontal, 8).padding(.bottom, 8)
            Divider()
            WebPageView(url: pr.url, version: pr.updatedAt)
            Divider()
            HStack(alignment: .bottom) {
                TextField("Comment", text: $comment, axis: .vertical).lineLimit(1...5)
                Button("Comment") { Task { if await model.comment(wt, comment) { comment = "" } } }
                    .disabled(comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
            }
            .padding(8)
        }
        .confirmationDialog("Merge pull request #\(pr.number)?",
                            isPresented: Binding { mergeMethod != nil } set: { if !$0 { mergeMethod = nil } },
                            presenting: mergeMethod) { m in
            Button(m.label) { Task { await model.merge(wt, method: m) } }
        } message: { _ in
            Text("GitHub merges the branch into main. If all your work is in the pull request, the app then removes the worktree and the branch.")
        }
    }
}

extension MergeMethod {
    var label: String {
        switch self {
        case .merge: "Create a Merge Commit"
        case .squash: "Squash and Merge"
        case .rebase: "Rebase and Merge"
        }
    }
}

/// Shows a web page in the app and loads it again when `version` changes.
/// It uses the default web data store, so a GitHub login stays after a restart.
struct WebPageView: NSViewRepresentable {
    let url: URL
    let version: String

    func makeNSView(context: Context) -> WKWebView { WKWebView() }

    func updateNSView(_ view: WKWebView, context: Context) {
        let key = url.absoluteString + version
        guard context.coordinator.loaded != key else { return }
        context.coordinator.loaded = key
        view.load(URLRequest(url: url))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator { var loaded = "" }
}
