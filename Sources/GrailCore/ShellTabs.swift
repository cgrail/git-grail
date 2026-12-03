import Foundation

/// The shells of the terminal. Each folder has its own shells, and one of them shows.
public struct ShellTabs: Sendable {
    public struct Tab: Hashable, Identifiable, Sendable {
        public let id = UUID()
        public let folder: String
        public let shell: String?  // the path of the shell, or nil for the login shell

        /// The name of the shell, for example "fish".
        public var name: String {
            URL(fileURLWithPath: shell ?? ProcessInfo.processInfo.environment["SHELL"] ?? "shell").lastPathComponent
        }
    }

    public private(set) var all: [Tab] = []
    private var selected: [String: Tab.ID] = [:]

    public init() {}

    public func tabs(in folder: String) -> [Tab] { all.filter { $0.folder == folder } }

    /// The shell that shows in `folder`.
    public func selected(in folder: String) -> Tab? {
        tabs(in: folder).first { $0.id == selected[folder] }
    }

    /// Adds a shell to `folder` and shows it.
    @discardableResult public mutating func add(_ shell: String?, in folder: String) -> Tab {
        let tab = Tab(folder: folder, shell: shell)
        all.append(tab)
        selected[folder] = tab.id
        return tab
    }

    public mutating func select(_ tab: Tab) { selected[tab.folder] = tab.id }

    /// Removes a shell. If it showed, the shell before it shows, or the next one if it was the first.
    public mutating func close(_ tab: Tab) {
        let siblings = tabs(in: tab.folder)
        guard let i = siblings.firstIndex(of: tab) else { return }
        all.removeAll { $0 == tab }
        if selected[tab.folder] == tab.id {
            let rest = siblings.filter { $0 != tab }
            selected[tab.folder] = rest.isEmpty ? nil : rest[max(i - 1, 0)].id
        }
    }

    /// Where Homebrew puts fish. Homebrew does not add it to `/etc/shells`.
    public static let homebrewFish = ["/opt/homebrew/bin/fish", "/usr/local/bin/fish"]

    /// The shells in the text of `/etc/shells` (one path on each line, `#` starts a comment), and fish from Homebrew.
    /// Fish comes first, and each path shows once. The caller removes the paths that do not exist.
    public static func installed(_ text: String) -> [String] {
        let listed = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("/") }
        var seen = Set<String>()
        let shells = (listed + homebrewFish).filter { seen.insert($0).inserted }
        return shells.filter(isFish) + shells.filter { !isFish($0) }
    }

    public static func isFish(_ path: String) -> Bool { URL(fileURLWithPath: path).lastPathComponent == "fish" }
}
