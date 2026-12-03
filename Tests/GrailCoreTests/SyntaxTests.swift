import Foundation
import Testing
@testable import GrailCore

/// The text and the name of each token of a line, for example "keyword=let".
private func colors(_ line: DiffLine) -> [String] {
    line.tokens.map { "\($0.name)=" + (line.text as NSString).substring(with: $0.range) }
}

@Test func colorsEachSideOfTheDiffWithTheLanguageOfTheFile() {
    let lines = Syntax.highlight(Parse.diffLines("""
        diff --git a/a.swift b/a.swift
        --- a/a.swift
        +++ b/a.swift
        @@ -1,2 +1,2 @@
         let x = 1
        -var y = "old"
        +func y() {}
        """))
    #expect(lines[0].tokens.isEmpty && lines[3].tokens.isEmpty)  // the header and the hunk are not code
    #expect(colors(lines[4]).contains("keyword=let"))
    #expect(colors(lines[5]).contains("string=old"))
    #expect(colors(lines[6]).contains("keyword.function=func"))
    #expect(Syntax.highlight(Parse.diffLines("--- a/a.txt\n+++ b/a.txt\n@@ -1 +1 @@\n+let x")).allSatisfy { $0.tokens.isEmpty })
}

@Test func splitsATokenOverLinesIntoOneTokenPerLine() throws {
    let grammar = try #require(Syntax.grammar(for: "A.java"))
    let tokens = Syntax.tokens(grammar, ["int a; /* one", "two */ int b;"])
    #expect(tokens[0].contains(SyntaxToken(name: "comment", range: NSRange(location: 7, length: 6))))
    #expect(tokens[1].contains(SyntaxToken(name: "comment", range: NSRange(location: 0, length: 6))))
}

@Test func colorsMarkdownBlocksAndTheTextInThem() {
    let lines = Syntax.highlight(Parse.diffLines("""
        --- a/README.md
        +++ b/README.md
        @@ -1,4 +1,4 @@
        +# Title
        +Some **bold** and `code`.
        +```
        +a *b* c
        """))
    #expect(colors(lines[3]).contains("text.title=Title"))
    #expect(colors(lines[4]).contains("text.strong=**bold**"))
    #expect(colors(lines[4]).contains("text.literal=`code`"))
    #expect(!colors(lines[6]).contains { $0.hasPrefix("text.emphasis") })  // a code block has no bold or italic text
}
