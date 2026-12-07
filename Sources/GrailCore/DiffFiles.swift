import Foundation

/// The diff of one file, parsed into lines, for a view that shows the diffs of many files one after the other.
public struct DiffFile: Hashable, Sendable, Identifiable {
    public let path: String
    public var lines: [DiffLine]
    public let added: Int  // the added lines of the full diff, also of the lines that the view does not show
    public let removed: Int
    public let cut: Bool  // true if the diff has more lines than `lines`
    public let width: Int  // the length of the longest line in characters; a tab counts as 4
    public var id: String { path }
}

extension Parse {
    /// Parses the diffs of many files. All files together get at most `maxLines` lines, so a very long diff does not stop the app.
    public static func diffFiles(_ files: [FileDiff], maxLines: Int) -> [DiffFile] {
        var left = maxLines
        return files.map { f in
            let all = diffLines(f.diff)
            let lines = Array(all.prefix(left))
            left -= lines.count
            return DiffFile(path: f.path, lines: lines,
                            added: all.count { $0.kind == .added }, removed: all.count { $0.kind == .removed },
                            cut: lines.count < all.count,
                            width: lines.map { $0.raw.utf8.reduce(0) { $0 + ($1 == 9 ? 4 : 1) } }.max() ?? 0)
        }
    }
}

extension Git {
    /// The diff of each changed file, in the order of `files`. A file that git cannot compare gets an empty diff.
    /// At most 8 git processes run at the same time, so a long list does not use up the open files of the app.
    public static func diffs(_ wt: String, files: [FileChange], ignoreWhitespace: Bool = false) async -> [FileDiff] {
        var texts = files.map { _ in "" }
        await withTaskGroup(of: (Int, String).self) { g in
            for (i, file) in files.enumerated() {
                if i >= 8, let (j, text) = await g.next() { texts[j] = text }
                g.addTask { (i, (try? await diff(wt, file: file, ignoreWhitespace: ignoreWhitespace)) ?? "") }
            }
            for await (j, text) in g { texts[j] = text }
        }
        return zip(files, texts).map { FileDiff(path: $0.path, diff: $1) }
    }
}
