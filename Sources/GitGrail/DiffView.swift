import GrailCore
import SwiftUI

/// A fast diff view: it draws only the visible lines.
/// `reviewComments` of a pull request show below their lines.
/// With `comment`, each code line of a pull request diff gets a button to add a review comment.
struct DiffView: View {
    let text: String
    var reviewComments: [ReviewComment] = []
    var comment: (@MainActor (DiffAnchor, String) async -> Bool)?
    @State private var commentLine: Int?
    @State private var draft = ""
    static let maxLines = 20_000

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(Self.maxLines)
        let anchors = comment == nil ? [] : Parse.anchors(text)
        let placed = Parse.place(reviewComments, in: text)
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !placed.other.isEmpty { ReviewThread(comments: placed.other, title: "Not on a line of this diff") }
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    HStack(spacing: 4) {
                        if comment != nil { commentButton(i, i < anchors.count ? anchors[i] : nil) }
                        Text(line.isEmpty ? " " : String(line))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(color(line))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(background(line))
                    if let thread = placed.lines[i] { ReviewThread(comments: thread) }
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

/// The review comments on one line of a pull request diff, oldest first.
struct ReviewThread: View {
    let comments: [ReviewComment]
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.caption).foregroundStyle(.secondary) }
            ForEach(comments) { c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(c.user.login).fontWeight(.semibold)
                        Text(c.createdAt, format: .relative(presentation: .named)).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    Text(markdown(c.body)).font(.callout)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: 600, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
        .padding(.leading, 24)
        .padding(.vertical, 4)
    }

    /// GitHub comments are Markdown. Show bold, code and links, and keep the line breaks.
    private func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
