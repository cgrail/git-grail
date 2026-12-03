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
                Divider()
                Toggle("Show Terminal", isOn: $showTerminal).keyboardShortcut("`", modifiers: .control)
                Picker("Terminal Placement", selection: $terminalPlacement) {
                    ForEach(TerminalPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            CommandGroup(after: .newItem) {
                Button("Add Project…") { addProjectPanel(model) }.keyboardShortcut("o")
            }
            CommandMenu("Git") {
                Button("Refresh") { Task { await model.refreshSelected() } }.keyboardShortcut("r")
                Button("Sync All Now") { Task { await model.syncAll() } }.keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
    }
}

extension View {
    /// Shows the title next to the icon of a toolbar button, if View → Show Toolbar Labels is on.
    func toolbarLabels() -> some View { modifier(ToolbarLabels()) }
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
    @State private var showLog = false
    @State private var showClone = false
    @State private var newWorktreeFor: String?
    @State private var terminals = Terminals()
    @AppStorage("showTerminal") private var showTerminal = true
    @AppStorage("terminalPlacement") private var terminalPlacement = TerminalPlacement.bottom

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView(newWorktreeFor: $newWorktreeFor)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280)
        } detail: {
            if !showTerminal {
                page
            } else if terminalPlacement == .tab {
                TabView(selection: $terminals.tabSelected) {
                    page.tabItem { Text("Worktree") }.tag(false)
                    TerminalPane().tabItem { Text("Terminal") }.tag(true)
                }
            } else {
                VSplitView {
                    // The split hands spare height to the terminal unless the page asks for it.
                    page.frame(minHeight: 200, idealHeight: 2000, maxHeight: .infinity)
                    TerminalPane().frame(minHeight: 100, idealHeight: 220)
                }
            }
        }
        .inspector(isPresented: $showLog) { LogView().inspectorColumnWidth(min: 260, ideal: 340) }
        .toolbar {
            ToolbarItemGroup { Group {
                if model.busy || model.syncing { ProgressView().controlSize(.small) }
                Button { Task { await model.syncAll() } } label: { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
                    .help(model.lastSync.map { "Last sync: \($0.formatted(date: .omitted, time: .standard))" } ?? "Sync")
                Menu {
                    Button("Add Existing Repo…") { addProjectPanel(model) }
                    Button("Clone from GitHub…") { showClone = true }
                } label: { Label("Add Project", systemImage: "plus") }
                Button { showLog.toggle() } label: { Label("Action Log", systemImage: "list.bullet.rectangle") }
                Toggle(isOn: $showTerminal) { Label("Terminal", systemImage: "terminal") }.help("Show or hide the terminal (⌃`)")
            }.toolbarLabels() }
        }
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
