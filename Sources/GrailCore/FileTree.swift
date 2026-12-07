import Foundation

/// A folder or a file in the tree of changed files. The history shows the files of a commit in such a tree.
public struct FileNode: Hashable, Sendable, Identifiable {
    public let name: String  // the name to show. A folder with only one folder in it shows both, for example "Sources/App".
    public let path: String  // the full path of the file or the folder
    public let children: [FileNode]?  // nil for a file
    public var id: String { path }

    public init(name: String, path: String, children: [FileNode]? = nil) {
        (self.name, self.path, self.children) = (name, path, children)
    }

    /// Puts the paths in a tree of folders. Folders come before files, each sorted by name.
    /// A folder that has only one folder in it shares one row with it, as in VS Code.
    public static func tree(_ paths: [String]) -> [FileNode] {
        nodes(paths.map { (parts: $0.split(separator: "/", omittingEmptySubsequences: false).map(String.init), path: $0) }, in: "")
    }

    private static func nodes(_ items: [(parts: [String], path: String)], in folder: String) -> [FileNode] {
        let files = items.filter { $0.parts.count == 1 }.map { FileNode(name: $0.parts[0], path: $0.path) }
        let folders = Dictionary(grouping: items.filter { $0.parts.count > 1 }, by: { $0.parts[0] }).map { name, items in
            var (name, items) = (name, items.map { (parts: Array($0.parts.dropFirst()), path: $0.path) })
            while let next = items.first?.parts.first, items.allSatisfy({ $0.parts.count > 1 && $0.parts[0] == next }) {
                name += "/" + next
                items = items.map { (parts: Array($0.parts.dropFirst()), path: $0.path) }
            }
            return FileNode(name: name, path: folder + name, children: nodes(items, in: folder + name + "/"))
        }
        let byName = { (a: FileNode, b: FileNode) in a.name.localizedStandardCompare(b.name) == .orderedAscending }
        return folders.sorted(by: byName) + files.sorted(by: byName)
    }
}
