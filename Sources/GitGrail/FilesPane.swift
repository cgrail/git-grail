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
                TextField("Commit message", text: $message, axis: .vertical).lineLimit(2...8)
                HStack {
                    if suggesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { suggest() } label: { Label("Suggest", systemImage: "sparkles") }
                            .help(message.isEmpty ? "Ask claude for a commit message. You can edit it before you commit."
                                                  : "Clear the message to get a suggestion")
                            .disabled(!message.isEmpty || included == 0)
                    }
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

    private func suggest() {
        suggesting = true
        Task {
            // Keep what the user typed while claude was busy.
            if let text = await model.suggestCommitMessage(wt), message.isEmpty { message = text }
            suggesting = false
        }
    }

    private func color(_ code: String) -> Color {
        if code == "??" || code.contains("A") { return .green }
        if code.contains("D") { return .red }
        if code.contains("U") { return .orange }
        return .blue
    }
}

/// A fast diff view: it draws only the visible lines. With `onComment`, each line of code gets a comment button.
struct DiffView: View {
    let text: String
    var placeholder = "Select a file to see its diff"
    var onComment: ((DiffLine) -> Void)?
    static let maxLines = 20_000

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Parse.diffLines(text).prefix(Self.maxLines)) { DiffRow(line: $0, onComment: onComment) }
            }
            .textSelection(.enabled)
            .padding(8)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay { if text.isEmpty { Text(placeholder).foregroundStyle(.secondary) } }
    }
}

private struct DiffRow: View {
    let line: DiffLine
    let onComment: ((DiffLine) -> Void)?
    @State private var hover = false

    var body: some View {
        let s = Substring(line.text)
        HStack(spacing: 4) {
            if let onComment {
                Button { onComment(line) } label: { Image(systemName: "plus.bubble") }
                    .buttonStyle(.borderless)
                    .opacity(hover && line.isCode ? 1 : 0)
                    .disabled(!line.isCode)
                    .help("Comment on this line")
            }
            Text(s.isEmpty ? " " : s)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(color(s))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background(s))
        .onHover { hover = $0 }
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
