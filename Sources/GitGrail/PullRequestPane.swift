import GrailCore
import SwiftUI
import WebKit

/// The pull request of a feature branch: create it, read its page and its diff, comment on it and merge it.
struct PullRequestPane: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let canCreate: Bool
    @State private var comment = ""
    @State private var line: DiffLine?  // the line to comment on, nil for the whole pull request
    @State private var showFiles = false
    @State private var mergeMethod: MergeMethod?
    @FocusState private var commentFocused: Bool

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
                .help(canCreate ? "Push and create a pull request with gh" : "Commit a change first")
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
                }
            }
            .padding(8)
            PullRequestStatus(pr: pr).padding([.horizontal, .bottom], 8)
            Picker("", selection: $showFiles) {
                Text("Page").tag(false)
                Text("Files").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().padding([.horizontal, .bottom], 8)
            Divider()
            if showFiles {
                PullRequestFiles(wt: wt, pr: pr) { line = $0; commentFocused = true }
            } else {
                WebPageView(url: pr.url, version: pr.updatedAt)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                if let line {
                    HStack {
                        Text("On \(line.path ?? "") line \(line.new ?? line.old ?? 0)").font(.caption).foregroundStyle(.secondary)
                        Button { self.line = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                            .help("Comment on the whole pull request")
                    }
                }
                HStack(alignment: .bottom) {
                    TextField("Comment", text: $comment, axis: .vertical).lineLimit(1...5).focused($commentFocused)
                    Button("Comment") { Task { if await send(pr) { (comment, line) = ("", nil) } } }
                        .disabled(comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
                }
            }
            .padding(8)
        }
        .confirmationDialog("Merge pull request #\(pr.number)?",
                            isPresented: Binding { mergeMethod != nil } set: { if !$0 { mergeMethod = nil } },
                            presenting: mergeMethod) { m in
            Button(m.label) { Task { await model.merge(wt, method: m) } }
        } message: { _ in
            Text("GitHub merges the branch into main. Then the app removes the worktree and the branch, if all your work is in the pull request.")
        }
    }

    private func send(_ pr: PullRequest) async -> Bool {
        if let line { return await model.comment(wt, on: line, of: pr, comment) }
        return await model.comment(wt, comment)
    }
}

/// The diff of a pull request, as GitHub shows it. Each line of code has a comment button.
struct PullRequestFiles: View {
    let wt: String
    let pr: PullRequest
    let onComment: (DiffLine) -> Void
    @State private var diff = ""
    @State private var error: String?

    var body: some View {
        DiffView(text: diff, placeholder: error ?? "Loading the diff…", onComment: onComment)
            .task(id: pr.headRefOid) {
                do { (diff, error) = (try await Git.pullRequestDiff(wt), nil) } catch { self.error = "\(error)" }
            }
    }
}

/// The state of a pull request: draft, review, conflicts, and each check. A failed check opens the list.
struct PullRequestStatus: View {
    let pr: PullRequest
    @State private var expanded: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if pr.isDraft { badge("Draft", .secondary) }
                switch pr.reviewDecision {
                case "APPROVED": badge("Approved", .green)
                case "CHANGES_REQUESTED": badge("Changes requested", .red)
                case "REVIEW_REQUIRED": badge("Review required", .orange)
                default: EmptyView()
                }
                if pr.mergeable == "CONFLICTING" { badge("Conflicts with the base branch", .red) }
            }
            if !pr.statusCheckRollup.isEmpty {
                DisclosureGroup(isExpanded: Binding { expanded ?? (pr.checks == .failed) } set: { expanded = $0 }) {
                    ForEach(pr.statusCheckRollup, id: \.self) { c in
                        HStack {
                            CheckIcon(state: c.state)
                            if let url = c.url { Link(c.name, destination: url) } else { Text(c.name) }
                        }
                    }
                } label: {
                    HStack { CheckIcon(state: pr.checks); Text("Checks: " + summary) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: String {
        [(CheckState.failed, "failed"), (.pending, "running"), (.passed, "passed"), (.skipped, "skipped")].compactMap { state, word in
            let n = pr.statusCheckRollup.filter { $0.state == state }.count
            return n > 0 ? "\(n) \(word)" : nil
        }.joined(separator: ", ")
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption.bold()).foregroundStyle(color)
            .padding(.horizontal, 6).background(color.opacity(0.15), in: Capsule())
    }
}

struct CheckIcon: View {
    let state: CheckState?

    var body: some View {
        switch state {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Passed")
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).help("Failed")
        case .pending: Image(systemName: "clock.fill").foregroundStyle(.orange).help("Running")
        case .skipped, nil: Image(systemName: "minus.circle").foregroundStyle(.secondary).help("Skipped")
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
