/// A line of the commit graph in one row, from column `from` to column `to`.
public struct GraphLine: Hashable, Sendable {
    public let from: Int
    public let to: Int
}

/// How to draw the commit graph in the row of one commit.
/// `up` goes from the top of the row to its middle, `down` from the middle to the bottom.
public struct GraphRow: Hashable, Sendable {
    public let column: Int  // the column of the commit's dot
    public let up: [GraphLine]
    public let down: [GraphLine]
    public var width: Int { ([column] + (up + down).flatMap { [$0.from, $0.to] }).max()! + 1 }
}

extension Parse {
    /// Puts each commit in a column, so the lines of the branches do not cross the dots.
    /// `commits` must be in `git log --topo-order`, so a child comes before its parents.
    public static func graph(_ commits: [Commit]) -> [GraphRow] {
        var lanes: [String?] = []  // the commit that each column waits for
        return commits.map { c in
            let column = lanes.firstIndex(of: c.hash) ?? lanes.firstIndex(of: nil) ?? lanes.count
            if column == lanes.count { lanes.append(nil) }
            // Each column that waits for this commit ends in its dot.
            let up = lanes.indices.filter { lanes[$0] != nil }.map { GraphLine(from: $0, to: lanes[$0] == c.hash ? column : $0) }
            for i in lanes.indices where lanes[i] == c.hash { lanes[i] = nil }
            var down = lanes.indices.filter { lanes[$0] != nil }.map { GraphLine(from: $0, to: $0) }
            for (n, parent) in c.parents.enumerated() {
                // A parent that a column waits for already joins that column. A new parent gets a free column.
                let i = lanes.firstIndex(of: parent) ?? (n == 0 ? column : lanes.firstIndex(of: nil) ?? lanes.count)
                if i == lanes.count { lanes.append(nil) }
                if lanes[i] == nil { lanes[i] = parent }
                down.append(GraphLine(from: column, to: i))
            }
            while lanes.last == .some(nil) { lanes.removeLast() }
            return GraphRow(column: column, up: up, down: down)
        }
    }
}

/// One branch or tag at a commit, as the history shows it.
public struct RefLabel: Hashable, Sendable {
    public let name: String
    public let isHead: Bool  // the branch of HEAD, or HEAD itself when it is detached

    /// Makes the labels for the refs of `git log --format=%D`. The branch of HEAD has no "HEAD -> ".
    /// The default branch of a remote, for example "origin/HEAD", gets no label, because it repeats another branch.
    public static func labels(_ refs: [String]) -> [RefLabel] {
        refs.compactMap { ref in
            if ref.hasPrefix("HEAD -> ") { return RefLabel(name: String(ref.dropFirst(8)), isHead: true) }
            if ref == "HEAD" { return RefLabel(name: ref, isHead: true) }
            return ref.hasSuffix("/HEAD") ? nil : RefLabel(name: ref, isHead: false)
        }
    }
}
