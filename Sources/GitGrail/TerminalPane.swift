import GhosttyTerminal
import SwiftUI

/// Where the terminal shows: below the page, or as a tab next to it.
enum TerminalPlacement: String, CaseIterable {
    case bottom, tab

    var title: String {
        switch self {
        case .bottom: "Bottom"
        case .tab: "Tab"
        }
    }
}

/// One shell per folder, so each worktree keeps its own session when you select another one.
@MainActor @Observable final class Terminals {
    private(set) var folders: [String] = []
    private var states: [String: TerminalViewState] = [:]

    func state(_ folder: String) -> TerminalViewState? { states[folder] }

    /// Starts a shell in `folder` if it has none, and shows only that shell.
    func show(_ folder: String) {
        if states[folder] == nil {
            let state = TerminalViewState()
            state.configuration = TerminalSurfaceOptions(backend: .exec, workingDirectory: folder)
            states[folder] = state
            folders.append(folder)
        }
        for (f, s) in states { s.isSurfaceVisible = f == folder }
    }
}

/// The terminal of the selected worktree. For a project it is the main worktree.
struct TerminalPane: View {
    @Environment(AppModel.self) private var model
    @Environment(Terminals.self) private var terminals

    var body: some View {
        let folder = model.terminalFolder
        ZStack {
            // All shells stay mounted. A hidden shell keeps running and stops only its drawing.
            ForEach(terminals.folders, id: \.self) { f in
                if let state = terminals.state(f) {
                    TerminalSurfaceView(context: state).opacity(f == folder ? 1 : 0).allowsHitTesting(f == folder)
                }
            }
        }
        .task(id: folder) { terminals.show(folder) }
    }
}

extension AppModel {
    /// The folder of the terminal: the selected worktree, the main worktree of the selected project, or the home folder.
    var terminalFolder: String {
        switch selection {
        case .worktree(let wt): wt
        case .project(let path): project(path)?.mainWorktree?.path ?? path
        case nil: FileManager.default.homeDirectoryForCurrentUser.path
        }
    }
}
