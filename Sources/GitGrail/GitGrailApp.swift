import AppKit
import GrailCore
import SwiftUI

@main
struct GitGrailApp: App {
    @State private var model = AppModel()
    @AppStorage("showChangedFiles") private var showChangedFiles = true
    @AppStorage("showToolbarLabels") private var showToolbarLabels = true
    @AppStorage("showTerminal") private var showTerminal = true
    @AppStorage("terminalPlacement") private var terminalPlacement = TerminalPlacement.bottom
    @AppStorage("showActionLog") private var showActionLog = false
    @AppStorage("showPullRequest") private var showPullRequest = true

    init() {
        // Needed when the binary runs outside an app bundle, for example from `swift run`.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    var body: some Scene {
        WindowGroup("Git Grail") {
            ContentView().environment(model)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Git Grail") { showAboutPanel() }
            }
            CommandGroup(after: .sidebar) {
                Toggle("Show Changed Files", isOn: $showChangedFiles)
                Toggle("Show Toolbar Labels", isOn: $showToolbarLabels)
                Toggle("Show Pull Request", isOn: $showPullRequest)
                Toggle("Show Action Log", isOn: $showActionLog).keyboardShortcut("l", modifiers: [.command, .option])
                Divider()
                Toggle("Show Terminal", isOn: $showTerminal).keyboardShortcut("`", modifiers: .control)
                Picker("Terminal Placement", selection: $terminalPlacement) {
                    ForEach(TerminalPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            CommandGroup(after: .newItem) {
                Button("Add Project…") { addProjectPanel(model) }.keyboardShortcut("o")
            }
            CommandGroup(after: .undoRedo) {
                Divider()
                Button("Undo All Changes") { if let wt = model.selectedWorktree { Task { await model.undoAll(wt) } } }
                    .keyboardShortcut("z", modifiers: [.command, .option])
                    .disabled((model.selectedStatus?.changedFiles ?? 0) == 0 || model.busy)
                Button("Redo Changes") { if let wt = model.selectedWorktree { Task { await model.redo(wt) } } }
                    .keyboardShortcut("z", modifiers: [.command, .option, .shift])
                    .disabled((model.selectedStatus?.redoCount ?? 0) == 0 || model.busy)
            }
            CommandMenu("Git") {
                Button("Refresh") { Task { await model.refreshSelected() } }.keyboardShortcut("r")
                Button("Sync All Now") { Task { await model.syncAll() } }.keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button("Push") { if let wt = model.selectedFeatureWorktree { Task { await model.push(wt) } } }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(model.selectedFeatureWorktree == nil || model.busy)
            }
        }
    }
}

extension View {
    /// Shows the title next to the icon of a toolbar button, if View → Show Toolbar Labels is on.
    func toolbarLabels() -> some View { modifier(ToolbarLabels()) }
}

extension View {
    /// Turns the symbol while `active`. macOS 14 has no turn effect, so there the symbol pulses.
    @ViewBuilder func turning(_ active: Bool) -> some View {
        if #available(macOS 15, *) {
            symbolEffect(.rotate, isActive: active)
        } else {
            symbolEffect(.pulse, isActive: active)
        }
    }
}

struct ToolbarLabels: ViewModifier {
    @AppStorage("showToolbarLabels") private var show = true

    func body(content: Content) -> some View {
        if show { content.labelStyle(.titleAndIcon) } else { content.labelStyle(.iconOnly) }
    }
}

/// The standard About panel. A build from `scripts/bundle.sh` also shows its commit.
@MainActor func showAboutPanel() {
    var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
    if let build = About.build(Bundle.main.infoDictionary ?? [:]) { options[.version] = build }
    NSApplication.shared.orderFrontStandardAboutPanel(options: options)
}

@MainActor func addProjectPanel(_ model: AppModel) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.message = "Select a git repo"
    if panel.runModal() == .OK, let url = panel.url { Task { await model.addProject(at: url.path) } }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showClone = false
    @State private var newWorktreeFor: String?
    @State private var terminals = Terminals()
    @AppStorage("showTerminal") private var showTerminal = true
    @AppStorage("terminalPlacement") private var terminalPlacement = TerminalPlacement.bottom
    @AppStorage("showActionLog") private var showLog = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView(newWorktreeFor: $newWorktreeFor)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280)
                // In the sidebar column, so the buttons show above the sidebar, next to its toggle.
                .toolbar {
                    ToolbarItemGroup {
                        // The arrow turns while the app works. A spinner next to it shared the button's glass and looked broken.
                        Button { Task { await model.syncAll() } } label: {
                            Label("Sync", systemImage: "arrow.clockwise").turning(model.busy || model.syncing)
                        }
                        .disabled(model.busy || model.syncing)
                        .help(model.lastSync.map { "Last sync: \($0.formatted(date: .omitted, time: .standard))" } ?? "Sync")
                        Menu {
                            Button("Add Existing Repo…") { addProjectPanel(model) }
                            Button("Clone from GitHub…") { showClone = true }
                        } label: { Label("Add Project", systemImage: "plus") }
                            .help("Add Project")
                    }
                }
        } detail: {
            VStack(spacing: 0) {
                if !showTerminal {
                    page
                } else if terminalPlacement == .tab {
                    TabView(selection: $terminals.tabSelected) {
                        page.tabItem { Text("Worktree") }.tag(false)
                        TerminalPane().tabItem { Text("Terminal") }.tag(true)
                    }
                } else {
                    TerminalBelow { page }
                }
                TerminalToggleBar()
            }
        }
        .inspector(isPresented: $showLog) { LogView().inspectorColumnWidth(min: 260, ideal: 340) }
        .sheet(isPresented: $showClone) { CloneSheet() }
        .sheet(item: $newWorktreeFor) { NewWorktreeSheet(project: $0) }
        .alert("Git Grail", isPresented: Binding { model.alert != nil } set: { if !$0 { model.alert = nil } }) {
            if let fix = Fix.of(model.alert ?? "") {
                Button("Run \(fix.command) in Terminal") {
                    showTerminal = true
                    terminals.run(fix.command, in: model.terminalFolder)
                }
            }
            Button("OK") {}
        } message: {
            let fix = Fix.of(model.alert ?? "")
            Text([fix.map { "\($0.problem)\nTo fix it, run: \($0.command)" }, model.alert].compactMap { $0 }.joined(separator: "\n\n"))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refreshSelected() }
        }
        .environment(terminals)
    }
}

extension ContentView {
    @ViewBuilder private var page: some View {
        switch model.selection {
        case .project(let path): ProjectView(path: path, newWorktreeFor: $newWorktreeFor)
        case .worktree(let wt): WorktreeView(wt: wt).id(wt)
        case nil: ContentUnavailableView("Select a project or worktree", systemImage: "arrow.triangle.branch")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
}
