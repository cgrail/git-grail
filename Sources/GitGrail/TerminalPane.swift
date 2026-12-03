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

/// The shells of the terminal. Each worktree keeps its shells when you select another one.
@MainActor @Observable final class Terminals {
    private(set) var tabs = ShellTabs()
    var tabSelected = false  // in the tab placement: true when the terminal tab shows
    private var folder = ""  // the folder whose shells show
    private var states: [ShellTabs.Tab.ID: TerminalViewState] = [:]
    let installed = Terminals.installed
    // `/etc/shells` can still list a shell that was uninstalled.
    static let installed = ShellTabs.installed((try? String(contentsOfFile: "/etc/shells", encoding: .utf8)) ?? "")
        .filter { FileManager.default.isExecutableFile(atPath: $0) }
    /// The default shell until you pick one: fish if it is installed, else the login shell (empty).
    static let fallbackShell = installed.first(where: ShellTabs.isFish) ?? ""

    func state(_ tab: ShellTabs.Tab) -> TerminalViewState? { states[tab.id] }

    /// Shows the shells of `folder`. If it has none, starts the default shell.
    func show(_ folder: String) {
        self.folder = folder
        if tabs.selected(in: folder) == nil {
            let shell = UserDefaults.standard.string(forKey: "defaultShell") ?? Self.fallbackShell
            add(shell.isEmpty ? nil : shell, in: folder)
        }
        refresh()
    }

    /// Starts `shell` in `folder` and shows it. Nil starts the login shell.
    func add(_ shell: String?, in folder: String) {
        let tab = tabs.add(shell, in: folder)
        let state = TerminalViewState()
        // Only the login shell gets a login session from libghostty, so `-l` reads the same profile files.
        state.configuration = TerminalSurfaceOptions(backend: .exec, workingDirectory: folder, command: shell.map { "\($0) -l" })
        state.onClose = { [weak self] _ in self?.close(tab) }  // the shell exited
        states[tab.id] = state
        refresh()
    }

    func select(_ tab: ShellTabs.Tab) {
        tabs.select(tab)
        refresh()
    }

    func close(_ tab: ShellTabs.Tab) {
        tabs.close(tab)
        states[tab.id] = nil
        refresh()
    }

    /// Only the shell that shows draws. The others keep running.
    private func refresh() {
        let shown = tabs.selected(in: folder)?.id
        for (id, state) in states { state.isSurfaceVisible = id == shown }
    }

    /// Shows the shell of `folder` and runs `command` in it.
    func run(_ command: String, in folder: String) {
        show(folder)
        tabSelected = true
        guard let tab = tabs.selected(in: folder), let state = states[tab.id] else { return }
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

/// The page above the terminal. The terminal keeps its height when the page changes; only a drag of the divider changes it.
/// A VSplitView instead gave the terminal a new height each time you selected a page of another kind.
struct TerminalBelow<Page: View>: View {
    @ViewBuilder var page: Page
    @AppStorage("terminalHeight") private var height = 220.0
    @State private var dragStart: Double?

    var body: some View {
        GeometryReader { geo in
            let maxHeight = max(100, geo.size.height - 200)  // the page keeps at least 200 points
            VStack(spacing: 0) {
                page.frame(maxHeight: .infinity)
                Divider()
                    .padding(.vertical, 3).contentShape(Rectangle()).padding(.vertical, -3)
                    .onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
                    .gesture(DragGesture(coordinateSpace: .global)
                        .onChanged { drag in
                            let start = dragStart ?? min(height, maxHeight)
                            dragStart = start
                            height = min(max(start - drag.translation.height, 100), maxHeight)
                        }
                        .onEnded { _ in dragStart = nil })
                TerminalPane().frame(height: min(max(height, 100), maxHeight))
            }
        }
    }
}

/// The bar at the bottom of the window. Its button at the right shows or hides the terminal.
struct TerminalToggleBar: View {
    @AppStorage("showTerminal") private var showTerminal = true

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Spacer()
                Toggle(isOn: $showTerminal) { Label("Terminal", systemImage: "terminal") }
                    .toggleStyle(.button)
                    .buttonStyle(.accessoryBar)
                    .help("Show or hide the terminal (⌃`)")
            }
            .font(.caption)
            .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .background(.bar)
    }
}

/// The shells of the selected worktree. For a project they are the shells of the main worktree.
struct TerminalPane: View {
    @Environment(AppModel.self) private var model
    @Environment(Terminals.self) private var terminals

    var body: some View {
        let folder = model.terminalFolder
        let shown = terminals.tabs.selected(in: folder)
        VStack(spacing: 0) {
            ShellBar(folder: folder)
            Divider()
            ZStack {
                // All shells stay mounted. A hidden shell keeps running and stops only its drawing.
                ForEach(terminals.tabs.all) { tab in
                    if let state = terminals.state(tab) {
                        TerminalSurfaceView(context: state).opacity(tab == shown ? 1 : 0).allowsHitTesting(tab == shown)
                    }
                }
                if shown == nil { Text("No shell. Select + to start one.").foregroundStyle(.secondary) }
            }
        }
        .task(id: folder) { terminals.show(folder) }
    }
}

/// A button for each shell of the folder, and + to start another shell.
private struct ShellBar: View {
    @Environment(Terminals.self) private var terminals
    @AppStorage("defaultShell") private var defaultShell = Terminals.fallbackShell  // empty for the login shell
    let folder: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(terminals.tabs.tabs(in: folder)) { tab in
                HStack(spacing: 4) {
                    Button(tab.name) { terminals.select(tab) }
                    Button("Close \(tab.name)", systemImage: "xmark") { terminals.close(tab) }.labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(tab == terminals.tabs.selected(in: folder) ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 4))
            }
            Menu {
                ForEach(terminals.installed, id: \.self) { shell in Button(shell) { terminals.add(shell, in: folder) } }
                Divider()
                Picker("Default Shell", selection: $defaultShell) {
                    Text("Login Shell").tag("")
                    ForEach(terminals.installed, id: \.self) { Text($0).tag($0) }
                }
            } label: {
                Label("New Shell", systemImage: "plus").labelStyle(.iconOnly)
            } primaryAction: {
                terminals.add(defaultShell.isEmpty ? nil : defaultShell, in: folder)
            }
            .menuStyle(.borderlessButton).fixedSize().help("New Shell")
            Spacer()
        }
        .font(.caption)
        .padding(.horizontal, 6).padding(.vertical, 3)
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
