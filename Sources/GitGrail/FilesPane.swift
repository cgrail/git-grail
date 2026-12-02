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
                            .help("Reset this file. Redo brings it back.")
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
            .onChange(of: model.selectedFile) { Task { await model.loadDiff(wt) } }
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
                    .help("Ask the claude CLI for a commit message. You can change it before you commit.")
                    .disabled(included == 0 || suggesting)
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

/// The files of the pull request on GitHub. Select a file to see its diff and comment on its lines.
struct PullRequestFiles: View {
    @Environment(AppModel.self) private var model
    let wt: String
    let head: String  // a new commit in the pull request loads the diff again

    var body: some View {
        @Bindable var model = model
        let files = model.pullRequestFiles[wt] ?? []
        List(files, selection: $model.selectedPullRequestFile) { Text($0.path).lineLimit(1).truncationMode(.head) }
            .overlay { if files.isEmpty { Text("No files").foregroundStyle(.secondary) } }
            .task(id: head) { await model.loadPullRequestDiff(wt) }
    }
}

/// A fast diff view: it draws only the visible lines.
/// With `comment`, each code line of a pull request diff gets a button to add a review comment.
struct DiffView: View {
    let text: String
    var comment: (@MainActor (DiffAnchor, String) async -> Bool)?
    @State private var commentLine: Int?
    @State private var draft = ""
    static let maxLines = 20_000

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(Self.maxLines)
        let anchors = comment == nil ? [] : Parse.anchors(text)
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    HStack(spacing: 4) {
                        if comment != nil { commentButton(i, i < anchors.count ? anchors[i] : nil) }
                        Text(line.isEmpty ? " " : String(line))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(color(line))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(background(line))
                }
            }
            .textSelection(.enabled)
            .padding(8)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay { if text.isEmpty { Text("Select a file to see its diff").foregroundStyle(.secondary) } }
    }

    private func commentButton(_ i: Int, _ anchor: DiffAnchor?) -> some View {
        Button { commentLine = i } label: { Image(systemName: "plus.bubble").font(.system(size: 10)) }
            .buttonStyle(.borderless)
            .frame(width: 16)
            .help("Comment on this line")
            .opacity(anchor == nil ? 0 : 1)
            .disabled(anchor == nil)
            .popover(isPresented: Binding { commentLine == i } set: { if !$0 { commentLine = nil } }) {
                VStack(alignment: .trailing, spacing: 6) {
                    TextField("Comment", text: $draft, axis: .vertical).lineLimit(3...8)
                    Button("Comment") {
                        guard let anchor else { return }
                        Task { if await comment?(anchor, draft) == true { draft = ""; commentLine = nil } }
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
                .frame(width: 320)
            }
    }

    private func color(_ line: Substring) -> Color {
        if line.hasPrefix("@@") { return .purple }
        if line.hasPrefix("diff ") || line.hasPrefix("index ") || line.hasPrefix("+++") || line.hasPrefix("---") { return .secondary }
        if line.hasPrefix("+") { return .green }
        if line.hasPrefix("-") { return .red }
        return .primary
    }

    private func background(_ line: Substring) -> Color {
        if line.hasPrefix("+") && !line.hasPrefix("+++") { return .green.opacity(0.08) }
        if line.hasPrefix("-") && !line.hasPrefix("---") { return .red.opacity(0.08) }
        return .clear
    }
}
