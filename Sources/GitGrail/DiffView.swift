import GrailCore
import SwiftUI

/// How the diff view shows a diff. The settings keep the raw value.
enum DiffStyle: String, CaseIterable {
    case classic, integrated, dualPane

    var title: String {
        switch self {
        case .classic: "Classic"
        case .integrated: "Integrated"
        case .dualPane: "Dual Pane"
        }
    }
}

/// A fast diff view: it draws only the visible lines, in the style that the user selects.
/// `reviewComments` of a pull request show below their lines.
/// With `comment`, each code line of a pull request diff gets a button to add a review comment.
struct DiffView: View {
    let text: String
    var reviewComments: [ReviewComment] = []
    var comment: (@MainActor (DiffAnchor, String) async -> Bool)?
    @AppStorage("diffStyle") private var style = DiffStyle.integrated
    @State private var colored = (text: "", lines: [DiffLine]())  // the lines of `text` with their syntax colors
    static let maxLines = 20_000

    var body: some View {
        let lines = colored.text == text ? colored.lines : Array(Parse.diffLines(text).prefix(Self.maxLines))
        let code = lines.filter { $0.kind != .header }  // the file names are in the file list already
        let placed = Parse.place(reviewComments, in: text)
        let axes: Axis.Set = style == .dualPane ? .vertical : [.vertical, .horizontal]  // the dual pane wraps long lines
        VStack(spacing: 0) {
            Picker("Diff style", selection: $style) {
                ForEach(DiffStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize().padding(6)
            .help("Classic shows the diff as git prints it. Integrated adds line numbers. Dual Pane shows the old and the new file side by side.")
            Divider()
            ScrollView(axes) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !placed.other.isEmpty { ReviewThread(comments: placed.other, title: "Not on a line of this diff") }
                    switch style {
                    case .classic:
                        ForEach(lines) { line in
                            ClassicRow(line: line, comment: comment)
                            thread(placed.lines, [line.id])
                        }
                    case .integrated:
                        ForEach(code) { line in
                            IntegratedRow(line: line, comment: comment)
                            thread(placed.lines, [line.id])
                        }
                    case .dualPane:
                        ForEach(Parse.sideBySide(code)) { row in
                            DualPaneRow(row: row, comment: comment)
                            thread(placed.lines, Set([row.left?.id, row.right?.id].compactMap { $0 }).sorted())
                        }
                    }
                }
                .textSelection(.enabled)
                .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay { if text.isEmpty { Text("Select a file to see its diff").foregroundStyle(.secondary) } }
        }
        .task(id: text) {
            // The diff shows at once without colors. The colors come when tree-sitter is done.
            let (text, max) = (text, Self.maxLines)
            colored = (text, await Task.detached { Syntax.highlight(Array(Parse.diffLines(text).prefix(max))) }.value)
        }
    }

    /// The review comments on the diff lines `ids`.
    @ViewBuilder private func thread(_ lines: [Int: [ReviewComment]], _ ids: [Int]) -> some View {
        let comments = ids.flatMap { lines[$0] ?? [] }
        if !comments.isEmpty { ReviewThread(comments: comments) }
    }
}

/// A button that adds a review comment on one line of a pull request diff. It is not visible on a line that is not code.
struct CommentButton: View {
    let anchor: DiffAnchor?
    let comment: @MainActor (DiffAnchor, String) async -> Bool
    @State private var open = false
    @State private var draft = ""

    var body: some View {
        Button { open = true } label: { Image(systemName: "plus.bubble").font(.system(size: 10)) }
            .buttonStyle(.borderless)
            .frame(width: 16)
            .help("Comment on this line")
            .opacity(anchor == nil ? 0 : 1)
            .disabled(anchor == nil)
            .popover(isPresented: $open) {
                VStack(alignment: .trailing, spacing: 6) {
                    TextField("Comment", text: $draft, axis: .vertical).lineLimit(3...8)
                    Button("Comment") {
                        guard let anchor else { return }
                        Task { if await comment(anchor, draft) { draft = ""; open = false } }
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
                .frame(width: 320)
            }
    }
}
