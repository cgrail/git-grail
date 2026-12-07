import AppKit
import GrailCore
import SwiftUI

struct LogView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(model.log) { e in
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: e.ok ? "checkmark.circle" : "xmark.circle").foregroundStyle(e.ok ? .green : .red)
                    Text(e.action).fontWeight(.medium)
                    Spacer()
                    Text(e.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                }
                Text(e.target).font(.caption).foregroundStyle(.secondary)
                if !e.detail.isEmpty { Text(e.detail).font(.caption.monospaced()).lineLimit(4).textSelection(.enabled) }
            }
        }
        .overlay { if model.log.isEmpty { Text("No actions yet").foregroundStyle(.secondary) } }
    }
}

struct NewWorktreeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State private var description = ""
    @State private var branch = ""
    @State private var fromMain = true

    var body: some View {
        let p = model.project(project)
        let takeMain = fromMain && p?.mainHasChanges == true
        Form {
            Text("New worktree for \(p?.name ?? project)").font(.headline)
            TextField("Description", text: $description, prompt: Text("Fix the login timeout"))
                .onChange(of: description) { branch = Parse.branchName(description) }
            TextField("Branch", text: $branch, prompt: Text("feature/fix-the-login-timeout"))
            if p?.mainHasChanges == true { Toggle("Take the changes of the main worktree", isOn: $fromMain) }
            Text(takeMain
                 ? "The new branch starts at the main worktree and gets its changes and commits. Then the main worktree goes back to origin/\(p?.main ?? "main"). The description becomes the title of the pull request."
                 : "A new branch starts at origin/\(p?.main ?? "main"). An existing branch is checked out. The description becomes the title of the pull request.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    let name = branch.trimmingCharacters(in: .whitespaces)
                    let text = description.trimmingCharacters(in: .whitespaces)
                    dismiss()
                    Task { await model.addWorktree(project: project, branch: name, description: text, fromMain: takeMain) }
                }
                .disabled(branch.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

/// Lists your repos and the repos you contributed to on a GitHub server, newest change first. You can also type any `owner/name`.
struct CloneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("githubHost") private var host = "github.com"
    @AppStorage("cloneSparse") private var sparse = false
    @State private var repo = ""
    @State private var parent = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/git-grail").path
    @State private var servers: [String] = []
    @State private var repos: [RemoteRepo] = []
    @State private var loadError: String?
    @State private var loading = true
    @State private var loadingServer = ""
    @State private var search = ""

    private var filtered: [RemoteRepo] {
        search.isEmpty ? repos : repos.filter {
            $0.nameWithOwner.localizedCaseInsensitiveContains(search) || ($0.description ?? "").localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clone from GitHub").font(.headline)
            ComboBox(items: servers, text: $host, prompt: "github.com") { Task { await loadRepos() } }
            TextField("Search", text: $search, prompt: Text("Search your repos"))
            List(filtered, selection: Binding { repo } set: { repo = $0 ?? "" }) { r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(r.nameWithOwner)
                        if r.isPrivate { Image(systemName: "lock").foregroundStyle(.secondary).help("Private") }
                        Spacer()
                        Text(r.changed, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                            .help("Your last change")
                    }
                    if let d = r.description, !d.isEmpty {
                        Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .tag(r.nameWithOwner)
            }
            .overlay {
                if loading { ProgressView() }
                else if let loadError { ErrorView(error: loadError) { dismiss() }.padding() }
            }
            TextField("Repo", text: $repo, prompt: Text("owner/name"))
            HStack {
                TextField("Folder", text: $parent)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url { parent = url.path }
                }
            }
            Picker("Layout", selection: $sparse) {
                Text("Normal").tag(false)
                Text("Worktrees (Advanced)").tag(true)
            }
            .pickerStyle(.segmented)
            Text("The server list shows the servers that gh has a login for. To add a server, log in with `gh auth login --hostname <server>`. The clone goes to <folder>/<name>. " + (sparse
                ? "It has the folders sparse-checkout for the repo, <name>-main and worktrees."
                : "It is a normal clone with the files of the main branch. It has no New Worktree: switch the branch in the clone."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 520, height: 580)
        .task { await loadRepos() }
        .task { await loadServers() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Clone") {
                    let (r, h, p, s) = (repo.trimmingCharacters(in: .whitespaces), serverHost, parent, sparse)
                    dismiss()
                    Task { await model.clone(r, host: h, into: p, sparse: s) }
                }
                .disabled(repo.isEmpty || parent.isEmpty || serverHost.isEmpty)
            }
        }
    }

    private var serverHost: String { host.trimmingCharacters(in: .whitespaces) }

    /// Loads the servers that gh has a login for. If gh has no login for the last server, the sheet uses the first one.
    private func loadServers() async {
        servers = (try? await Git.servers()) ?? []
        if let first = servers.first, !servers.contains(serverHost) {
            host = first
            await loadRepos()
        }
    }

    private func loadRepos() async {
        let server = serverHost
        guard !(loading && loadingServer == server) else { return }  // one click on the list can send the action and close the list
        (loading, loadingServer, loadError, repos) = (true, server, nil, [])
        var list: [RemoteRepo] = [], failure: String?
        do { list = try await Git.listRepos(host: server) } catch { failure = "Cannot list your repos on \(server) with gh.\n\(error)" }
        guard loadingServer == server else { return }  // the user selected another server in the meantime
        (repos, loadError, loading) = (list, failure, false)
    }
}
