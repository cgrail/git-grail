import Foundation
import Testing
@testable import GrailCore

let sampleDiff = """
    diff --git a/a.txt b/a.txt
    index 1..2 100644
    --- a/a.txt
    +++ b/a.txt
    @@ -10,4 +10,3 @@ func x()
     same
    -old 1
    -old 2
    +new 1
    \\ No newline at end of file
    @@ -20 +19,2 @@
    +added

    """

@Test func parsesDiffLinesWithLineNumbers() {
    let lines = Parse.diffLines(sampleDiff)
    #expect(lines.map(\.kind) == [.header, .header, .header, .header, .hunk, .context, .removed, .removed, .added, .note, .hunk, .added])
    #expect(lines.map(\.old) == [nil, nil, nil, nil, nil, 10, 11, 12, nil, nil, nil, nil])
    #expect(lines.map(\.new) == [nil, nil, nil, nil, nil, 10, nil, nil, 11, nil, nil, 19])
    #expect(lines[6].text == "old 1" && lines[6].raw == "-old 1" && lines[5].raw == " same" && lines[4].raw.hasPrefix("@@"))
    #expect(Parse.diffLines("diff --git a/x b/x\nnew file mode 100644\nBinary files differ").map(\.kind) == [.header, .note, .note])
}

@Test func pairsRemovedAndAddedLinesSideBySide() {
    let rows = Parse.sideBySide(Parse.diffLines(sampleDiff + "-gone\n+back\n-last"))
    let pairs = rows.map { [$0.left?.raw ?? "", $0.right?.raw ?? ""] }.dropFirst(5)
    #expect(Array(pairs) == [
        [" same", " same"], ["-old 1", "+new 1"], ["-old 2", ""], ["\\ No newline at end of file", "\\ No newline at end of file"],
        ["@@ -20 +19,2 @@", "@@ -20 +19,2 @@"], ["", "+added"], ["-gone", "+back"], ["-last", ""],
    ])
    #expect(Set(rows.map(\.id)).count == rows.count)
}

@Test func scrollBarKeepsTheOffsetInItsRange() {
    let bar = ScrollBar(page: 100, content: 400)
    #expect(bar.range == 300 && bar.knob == 0.25)
    #expect(bar.value(of: 150) == 0.5 && bar.value(of: 900) == 1 && bar.offset(at: 0.5) == 150)
    #expect(bar.offset(250, pages: 1) == 300 && bar.offset(50, pages: -1) == 0 && bar.clamp(-20) == 0)
    let short = ScrollBar(page: 100, content: 80)  // the content fits, so nothing scrolls
    #expect(short.range == 0 && short.knob == 1 && short.value(of: 20) == 0 && short.offset(at: 1) == 0)
}

@Test func parsesTheDiffsOfManyFilesWithTheirCountsUpToALineLimit() {
    let files = Parse.diffFiles([FileDiff(path: "a.txt", diff: sampleDiff), FileDiff(path: "b.txt", diff: "@@ -1 +1 @@\n-\t\t\tx\n+y")],
                                maxLines: 14)
    #expect(files.map(\.path) == ["a.txt", "b.txt"])
    #expect(files.map(\.added) == [2, 1] && files.map(\.removed) == [2, 1])
    #expect(files.map(\.lines.count) == [12, 2] && files.map(\.cut) == [false, true])
    #expect(files.map(\.width) == [27, 14])  // "\ No newline at end of file", and "-x" with three tabs of 4
}
