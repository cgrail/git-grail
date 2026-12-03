import Foundation

/// One line of the diff of one file, with its line numbers.
public struct DiffLine: Hashable, Sendable, Identifiable {
    public enum Kind: Sendable {
        case header  // "diff --git", "index", "---" and "+++": the views without the raw diff hide them
        case note  // other text, for example "new file mode" or "\ No newline at end of file"
        case hunk, context, added, removed
    }

    public let id: Int  // the index of the line in the diff text
    public let kind: Kind
    public let old: Int?  // the line number in the old file
    public let new: Int?  // the line number in the new file
    public let text: String  // for code, the line without the "+", "-" or " " in front
    public var tokens: [SyntaxToken] = []  // the syntax colors of `text`, from `Syntax.highlight`

    /// The line as the diff text has it.
    public var raw: String {
        switch kind {
        case .added: "+" + text
        case .removed: "-" + text
        case .context: " " + text
        default: text
        }
    }

    /// The place of a review comment on this line, or nil if the line is not code.
    public var anchor: DiffAnchor? {
        switch kind {
        case .added, .context: new.map { DiffAnchor(line: $0, side: "RIGHT") }
        case .removed: old.map { DiffAnchor(line: $0, side: "LEFT") }
        default: nil
        }
    }
}

/// One row of a side-by-side diff: the old line on the left, the new line on the right.
/// A context, hunk or note row has the same line on both sides.
public struct DiffRow: Hashable, Sendable, Identifiable {
    public let left: DiffLine?
    public let right: DiffLine?
    public var id: Int { left?.id ?? right?.id ?? -1 }
}

extension Parse {
    /// Parses the diff of one file into lines with their line numbers.
    public static func diffLines(_ diff: String) -> [DiffLine] {
        var old = 0, new = 0, inHunk = false  // the next line number in the old and the new file
        let text = diff.hasSuffix("\n") ? diff.dropLast() : Substring(diff)
        return text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { i, line in
            func make(_ kind: DiffLine.Kind, _ o: Int? = nil, _ n: Int? = nil, _ t: Substring? = nil) -> DiffLine {
                DiffLine(id: i, kind: kind, old: o, new: n, text: String(t ?? line))
            }
            if line.hasPrefix("diff --git ") { inHunk = false }
            if line.hasPrefix("@@") {
                // "@@ -12,3 +14,5 @@" starts at line 12 of the old file and line 14 of the new file.
                let start = line.split(separator: " ").dropFirst().prefix(2).map { Int($0.dropFirst().prefix { $0 != "," }) ?? 0 }
                (old, new, inHunk) = (start.first ?? 0, start.last ?? 0, true)
                return make(.hunk)
            }
            guard inHunk else {
                return make(["diff --git ", "index ", "--- ", "+++ "].contains { line.hasPrefix($0) } ? .header : .note)
            }
            switch line.first {
            case "+": new += 1; return make(.added, nil, new - 1, line.dropFirst())
            case "-": old += 1; return make(.removed, old - 1, nil, line.dropFirst())
            case " ": old += 1; new += 1; return make(.context, old - 1, new - 1, line.dropFirst())
            default: return make(.note)
            }
        }
    }

    /// Pairs the lines for a side-by-side diff. In a block of changes, the first removed line faces the first added line,
    /// the second faces the second, and so on.
    public static func sideBySide(_ lines: [DiffLine]) -> [DiffRow] {
        var rows: [DiffRow] = [], removed: [DiffLine] = [], added: [DiffLine] = []
        func endBlock() {
            for k in 0..<max(removed.count, added.count) {
                rows.append(DiffRow(left: k < removed.count ? removed[k] : nil, right: k < added.count ? added[k] : nil))
            }
            (removed, added) = ([], [])
        }
        for line in lines {
            switch line.kind {
            case .removed:
                if !added.isEmpty { endBlock() }
                removed.append(line)
            case .added: added.append(line)
            default:
                endBlock()
                rows.append(DiffRow(left: line, right: line))
            }
        }
        endBlock()
        return rows
    }
}
