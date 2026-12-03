import Foundation
import SwiftTreeSitter
import TreeSitterJSON
import TreeSitterJava
import TreeSitterJavaScript
import TreeSitterMarkdown
import TreeSitterMarkdownInline
import TreeSitterSwift
import TreeSitterTSX
import TreeSitterTypeScript
import TreeSitterXML

/// A part of a code line that gets a color, for example a keyword.
public struct SyntaxToken: Hashable, Sendable {
    public let name: String  // the tree-sitter capture name, for example "keyword" or "function.method"
    public let range: NSRange  // in UTF-16 units of the line text
}

/// Syntax colors for the diff, with the tree-sitter grammars.
public enum Syntax {
    /// Gives each code line of the diff of one file its tokens. The file name in the diff header selects the language.
    /// The app has only the lines of the diff, not the full files. Tree-sitter accepts such incomplete code.
    public static func highlight(_ lines: [DiffLine]) -> [DiffLine] {
        let names = lines.filter { $0.kind == .header && ($0.text.hasPrefix("+++ ") || $0.text.hasPrefix("--- ")) }
        guard let grammar = names.lazy.compactMap({ grammar(for: String($0.text.dropFirst(4))) }).first else { return lines }
        var result = lines
        // The old file has the context and the removed lines, the new file has the context and the added lines.
        // The new file comes second, so a context line gets the tokens of the new file.
        for side in [DiffLine.Kind.removed, .added] {
            let indices = lines.indices.filter { lines[$0].kind == side || lines[$0].kind == .context }
            for (i, tokens) in zip(indices, self.tokens(grammar, indices.map { lines[$0].text })) {
                result[i].tokens = tokens
            }
        }
        return result
    }

    /// The tokens of each line of a piece of code.
    static func tokens(_ grammar: Grammar, _ lines: [String]) -> [[SyntaxToken]] {
        var result = lines.map { _ in [SyntaxToken]() }
        let text = lines.joined(separator: "\n")
        let parser = Parser()
        guard (try? parser.setLanguage(grammar.language)) != nil, let tree = parser.parse(text), let root = tree.rootNode else {
            return result
        }
        var starts: [Int] = [], at = 0  // the UTF-16 offset of each line in the text
        for line in lines { starts.append(at); at += line.utf16.count + 1 }
        var highlights = grammar.query.execute(node: root, in: tree).resolve(with: .init(string: text)).highlights()
        // Markdown parses the text of each block again, for example for bold and links. These tokens come later, so they win.
        // No ranges would mean the full text, so a diff of only a code block gets no inline pass.
        if let inline = grammar.inline, (try? parser.setLanguage(inline.grammar.language)) != nil {
            parser.includedRanges = inline.nodes.execute(node: root, in: tree).flatMap { $0.captures.map(\.node.tsRange) }
            if !parser.includedRanges.isEmpty, let inlineTree = parser.parse(text), let inlineRoot = inlineTree.rootNode {
                highlights += inline.grammar.query.execute(node: inlineRoot, in: inlineTree).resolve(with: .init(string: text)).highlights()
            }
        }
        for found in highlights {
            let range = found.range
            var lo = 0, hi = starts.count  // the first line that starts after the token
            while lo < hi { let mid = (lo + hi) / 2; if starts[mid] <= range.location { lo = mid + 1 } else { hi = mid } }
            var i = max(lo - 1, 0)
            // A token can go over more than one line, for example a block comment.
            while i < lines.count, starts[i] < range.upperBound {
                let start = max(range.location, starts[i]), end = min(range.upperBound, starts[i] + lines[i].utf16.count)
                if end > start { result[i].append(SyntaxToken(name: found.name, range: NSRange(location: start - starts[i], length: end - start))) }
                i += 1
            }
        }
        return result
    }

    /// The grammar for a file name, or nil if the app has no grammar for it.
    static func grammar(for path: String) -> Grammar? {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "swift": swift
        case "java": java
        case "js", "jsx", "mjs", "cjs": javaScript
        case "ts", "mts", "cts": typeScript
        case "tsx": tsx
        case "json": json
        case "xml", "plist", "svg", "xib", "storyboard": xml
        case "md", "markdown": markdown
        default: nil
        }
    }

    // Each grammar loads on first use. The queries are in the resource bundle of the grammar package.
    private static let swift = Grammar(tree_sitter_swift(), ("TreeSitterSwift_TreeSitterSwift", "queries"))
    private static let java = Grammar(tree_sitter_java(), ("TreeSitterJava_TreeSitterJava", "queries"))
    private static let javaScript = Grammar(tree_sitter_javascript(), js)
    // The TypeScript queries add only to the JavaScript queries.
    private static let typeScript = Grammar(tree_sitter_typescript(), js, ("TreeSitterTypeScript_TreeSitterTypeScript", "queries"))
    private static let tsx = Grammar(tree_sitter_tsx(), js, ("TreeSitterTypeScript_TreeSitterTSX", "queries"))
    private static let json = Grammar(tree_sitter_json(), ("TreeSitterJSON_TreeSitterJSON", "queries"))
    private static let xml = Grammar(tree_sitter_xml(), ("TreeSitterXML_TreeSitterXML", "xml"))
    private static let js = ("TreeSitterJavaScript_TreeSitterJavaScript", "queries")
    private static let markdown = Grammar(tree_sitter_markdown(), ("TreeSitterMarkdown_TreeSitterMarkdown", "queries"),
        inline: Grammar(tree_sitter_markdown_inline(), ("TreeSitterMarkdown_TreeSitterMarkdownInline", "queries")))

    /// A tree-sitter language and its highlight query.
    final class Grammar: Sendable {
        let language: Language
        let query: Query
        /// A second grammar for the text of the `inline` nodes, and the query that finds these nodes.
        let inline: (grammar: Grammar, nodes: Query)?

        /// Loads `highlights.scm` from the folder of each bundle and joins them.
        init?(_ pointer: OpaquePointer, _ sources: (bundle: String, folder: String)..., inline: Grammar? = nil) {
            let language = Language(pointer)
            self.language = language
            self.inline = inline.flatMap { grammar in
                (try? Query(language: language, data: Data("(inline) @inline".utf8))).map { (grammar, $0) }
            }
            let files = sources.map { Self.bundle($0.bundle)?.url(forResource: "highlights", withExtension: "scm", subdirectory: $0.folder) }
            let data = files.compactMap { $0.flatMap { try? Data(contentsOf: $0) } }
            guard data.count == sources.count, let query = try? Query(language: language, data: Data(data.joined(separator: Data("\n".utf8)))) else {
                return nil
            }
            self.query = query
        }

        /// A resource bundle of a package. The app has them in its resources, a test run has them next to the test bundle.
        static func bundle(_ name: String) -> Bundle? {
            let folders = [Bundle.main.resourceURL, Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()]
            return folders.lazy.compactMap { $0.flatMap { Bundle(url: $0.appendingPathComponent(name + ".bundle")) } }.first
        }

        private final class Marker {}  // in a test run, its bundle is the test bundle
    }
}
