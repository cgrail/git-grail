import GrailCore
import SwiftUI

/// The colors of a diff line. They are the same in each diff style.
extension DiffLine {
    var color: Color {
        switch kind {
        case .header, .note: .secondary
        case .hunk: .purple
        case .added: .green
        case .removed: .red
        case .context: .primary
        }
    }

    var background: Color {
        switch kind {
        case .added: .green.opacity(0.08)
        case .removed: .red.opacity(0.08)
        case .hunk: .purple.opacity(0.06)
        default: .clear
        }
    }

    /// The code with its syntax colors.
    var code: AttributedString {
        var code = AttributedString(text.isEmpty ? " " : text)
        for token in tokens {  // a later token is more exact, so its color wins
            if let color = Self.color(of: token.name), let range = Range<AttributedString.Index>(token.range, in: code) {
                code[range].foregroundColor = color
            }
        }
        return code
    }

    /// The color of a tree-sitter capture name, for example "keyword" or "function.method".
    static func color(of name: String) -> Color? {
        if name.hasSuffix(".key") { return .indigo }  // a key in a JSON object
        if name == "punctuation.special" { return .pink }  // a Markdown heading or list mark, a string interpolation
        return switch name.prefix(while: { $0 != "." }) {
        case "text": markdown[name]
        case "keyword", "conditional", "repeat", "include", "exception": .pink
        case "string", "character", "escape": .orange
        case "number", "float", "boolean", "constant": .purple
        case "comment": .secondary
        case "type", "constructor", "tag": .teal
        case "function", "method": .blue
        case "attribute", "property": .indigo
        default: nil
        }
    }

    private static let markdown: [String: Color] = [
        "text.title": .blue, "text.literal": .orange, "text.uri": .teal, "text.reference": .teal,
        "text.strong": .purple, "text.emphasis": .purple,
    ]
}

extension View {
    func codeFont() -> some View { font(.system(size: 12, design: .monospaced)) }
}

/// The header of one file in the diff: an arrow that hides or shows the lines, the path, and the counts of added and removed lines.
/// It stays at the top while the lines of its file scroll below it.
struct FileHeader: View {
    let file: DiffFile
    @Binding var open: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button { open.toggle() } label: {
                Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 12)
            }
            .buttonStyle(.borderless)
            .help(open ? "Hide the lines of this file" : "Show the lines of this file")
            Text(file.path).fontWeight(.semibold)
            Text("+\(file.added)").foregroundStyle(.green)
            Text("-\(file.removed)").foregroundStyle(.red)
        }
        .codeFont()
        .padding(.horizontal, 6).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// A line as the diff text has it.
struct ClassicRow: View {
    let line: DiffLine
    let comment: (@MainActor (DiffAnchor, String) async -> Bool)?

    var body: some View {
        HStack(spacing: 4) {
            if let comment { CommentButton(anchor: line.anchor, comment: comment) }
            Text(line.raw.isEmpty ? " " : line.raw).codeFont().foregroundStyle(line.color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(line.background)
    }
}

/// A line with its line number in the old and in the new file.
struct IntegratedRow: View {
    let line: DiffLine
    let comment: (@MainActor (DiffAnchor, String) async -> Bool)?

    var body: some View {
        HStack(alignment: .top, spacing: 4) {  // the line numbers stay on the first line of a wrapped line
            if let comment { CommentButton(anchor: line.anchor, comment: comment) }
            LineNumber(line.old)
            LineNumber(line.new)
            CodeText(line: line)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(line.background)
    }
}

/// One row of the side-by-side diff: the old line on the left, the new line on the right.
struct DualPaneRow: View {
    let row: DiffRow
    let comment: (@MainActor (DiffAnchor, String) async -> Bool)?
    let shift: CGFloat?  // how far the code of each side scrolls sideways; nil if the lines wrap

    var body: some View {
        if let line = row.left, line == row.right, line.kind != .context {
            // A hunk or a note goes across both sides.
            HStack(spacing: 4) {
                if comment != nil { Color.clear.frame(width: 16) }
                CodeText(line: line)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(line.background)
        } else {
            HStack(alignment: .top, spacing: 0) {
                // GitHub takes a comment on an unchanged line only on the new side.
                side(row.left, number: row.left?.old, canComment: row.left?.kind == .removed)
                Divider()
                side(row.right, number: row.right?.new, canComment: true)
            }
            .fixedSize(horizontal: false, vertical: true)  // the row gets the height of its taller side
        }
    }

    private func side(_ line: DiffLine?, number: Int?, canComment: Bool) -> some View {
        HStack(alignment: .top, spacing: 4) {
            if let comment { CommentButton(anchor: canComment ? line?.anchor : nil, comment: comment) }
            LineNumber(number)
            if let line, let shift {
                CodeText(line: line).fixedSize().offset(x: -shift)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
            } else if let line {
                CodeText(line: line).fixedSize(horizontal: false, vertical: true)
            }
        }
        // Both sides get the same width. A side fills the row, so a wrapped line on the other side leaves no white gap.
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(line?.background ?? Color.secondary.opacity(0.06))  // a side with no line is gray
    }
}

/// The code of a line with its "+" or "-" in front. A line that is not code shows its text in the color of its kind.
struct CodeText: View {
    let line: DiffLine

    var body: some View {
        switch line.kind {
        case .added, .removed, .context:
            HStack(alignment: .top, spacing: 4) {
                Text(String(line.raw.prefix(1))).foregroundStyle(line.color).textSelection(.disabled)
                Text(line.code)
            }
            .codeFont()
        default:
            Text(line.text.isEmpty ? " " : line.text).codeFont().foregroundStyle(line.color)
        }
    }
}

/// A line number in the gutter. It is not part of the text you select.
struct LineNumber: View {
    let number: Int?

    init(_ number: Int?) { self.number = number }

    var body: some View {
        Text(number.map(String.init) ?? "")
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(width: 40, alignment: .trailing)
            .textSelection(.disabled)
    }
}
