import GrailCore
import SwiftUI

/// The changed files with a checkbox to leave a file out of the commit, and the commit box.
struct FilesPane: View {
    @Environment(AppModel.self) private var model
    let wt: String
    @State private var message = ""
    @State private var suggesting = false

    var body: some View {
        @Bindable var model = model
        let skip = model.excluded[wt] ?? []
        let included = model.files.filter { !skip.contains($0.path) }.count
        VStack(spacing: 0) {
            List(selection: $model.selectedFile) {
                ForEach(model.files) { f in
                    HStack(spacing: 6) {
                        Toggle("", isOn: Binding { !skip.contains(f.path) } set: { _ in model.toggleExcluded(wt, f.path) })
                            .labelsHidden()
                            .help("Include this file in the commit")
                        Text(f.code.trimmingCharacters(in: .whitespaces))
                            .font(.caption.monospaced().bold()).foregroundStyle(color(f.code)).frame(width: 20)
                        Text(f.path).lineLimit(1).truncationMode(.head)
                            .foregroundStyle(skip.contains(f.path) ? .secondary : .primary)
                        Spacer()
                        Button { Task { await model.resetFile(wt, f) } } label: { Image(systemName: "arrow.uturn.backward") }
                            .buttonStyle(.borderless)
                            .help("Reset this file. Edit → Redo Changes brings it back.")
                    }
                    .tag(f.path)
                    .contextMenu {
                        Button("Add to .gitignore") { Task { await model.ignore(wt, f) } }
                            .disabled(!f.isUntracked)
                        Button("Reset File") { Task { await model.resetFile(wt, f) } }
                    }
                }
            }
            .overlay { if model.files.isEmpty { Text("No changes").foregroundStyle(.secondary) } }
            .onChange(of: model.selectedFile) {
                // The diff shows one file. A changed file takes the place of a file of a commit.
                if model.selectedFile != nil { model.selectedCommitFile = nil }
                Task { await model.loadDiff(wt) }
            }
            Divider()
            VStack(alignment: .trailing, spacing: 6) {
                TextField("Commit message", text: $message, axis: .vertical).lineLimit(2...5)
                HStack {
                    Button {
                        suggesting = true
                        Task {
                            if let text = await model.suggestCommitMessage(wt) { message = text }
                            suggesting = false
                        }
                    } label: { Label("Suggest Message", systemImage: "sparkles") }
                    .help("Ask the claude CLI for a commit message. You can change it before you commit. To use it, clear the message box.")
                    .disabled(included == 0 || suggesting || !message.isEmpty)
                    if suggesting { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Commit \(included) of \(model.files.count) files") {
                        Task { await model.commit(wt, message: message); message = "" }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(message.trimmingCharacters(in: .whitespaces).isEmpty || included == 0 || model.busy)
                }
            }
            .padding(8)
        }
    }

    private func color(_ code: String) -> Color {
        if code == "??" || code.contains("A") { return .green }
        if code.contains("D") { return .red }
        if code.contains("U") { return .orange }
        return .blue
    }
}

/// The next steps in place of the diff, when the worktree has no changes.
struct NoChangesView: View {
    @Environment(AppModel.self) private var model
    let wt: String

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("No local changes").font(.largeTitle)
                Text("This worktree has no changes that are not committed. Here are some next steps.")
                    .foregroundStyle(.secondary)
            }
            GroupBox {
                row("Open the worktree in your editor") {
                    Button { model.openInEditor(wt) } label: {
                        Label { Text("Open in VS Code") } icon: { Image("VSCode").renderingMode(.original) }
                    }
                }
                Divider()
                row("Show the files of the worktree in Finder") { Button("Show in Finder") { model.showInFinder(wt) } }
                Divider()
                row("Open the repository page on GitHub in your browser") {
                    Button("View on GitHub") { Task { await model.viewOnGitHub(wt) } }
                }
            }
        }
        .frame(maxWidth: 560)
        .padding(.top, 40).padding(.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func row(_ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack {
            Text(text).fontWeight(.semibold)
            Spacer()
            button()
        }
        .padding(10)
    }
}

/// The files of the pull request on GitHub. Select a file to see its diff, its review comments, and comment on its lines.
struct PullRequestFiles: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let pr: PullRequest

    var body: some View {
        @Bindable var model = model
        let files = model.pullRequestFiles[wt] ?? []
        let comments = model.reviewComments[wt] ?? []
        List(files, selection: $model.selectedPullRequestFile) { f in
            HStack {
                Text(f.path).lineLimit(1).truncationMode(.head)
                Spacer()
                let count = comments.filter { $0.path == f.path }.count
                if count > 0 {
                    Label("\(count)", systemImage: "text.bubble").font(.caption).foregroundStyle(.secondary)
                        .help("\(count) review comments")
                }
            }
        }
        .overlay { if files.isEmpty { Text("No files").foregroundStyle(.secondary) } }
        .task(id: pr.headRefOid) { await model.loadPullRequestDiff(wt) }  // a new commit changes the diff
        .task(id: pr.updatedAt) { await model.loadReviewComments(wt) }  // a new comment changes the pull request
    }
}
