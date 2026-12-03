import GhosttyTerminal
import GrailCore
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
    var tabSelected = false  // in the tab placement: true when the terminal tab shows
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

    /// Shows the shell of `folder` and runs `command` in it.
    func run(_ command: String, in folder: String) {
        show(folder)
        tabSelected = true
        guard let state = states[folder] else { return }
        Task {
            // A new shell has no surface until its view appears, so try again for a few seconds.
            for _ in 0..<50 {
                if state.paste(text: command) { _ = state.sendKey(.enter); return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}

/// An error, and if the app knows a fix, its command and a button that runs it in the terminal.
struct ErrorView: View {
    @Environment(AppModel.self) private var model
    @Environment(Terminals.self) private var terminals
    @AppStorage("showTerminal") private var showTerminal = true
    let error: String
    var before: () -> Void = {}  // for example, close the sheet that shows the error

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let fix = Fix.of(error) {
                Text(fix.problem).bold()
                Text(fix.command).font(.body.monospaced()).textSelection(.enabled)
                Button("Run in Terminal") {
                    before()
                    showTerminal = true
                    terminals.run(fix.command, in: model.terminalFolder)
                }
            }
            Text(error).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .foregroundStyle(.red)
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
