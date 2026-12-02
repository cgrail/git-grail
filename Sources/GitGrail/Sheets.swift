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
        .navigationTitle("Action Log")
    }
}

struct NewWorktreeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @State private var summary = ""
    @State private var branch = ""

    /// The typed branch name, else the name made from the description.
    private var name: String {
        let typed = branch.trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? Parse.branchName(summary) : typed
    }

    var body: some View {
        Form {
            Text("New worktree for \(model.project(project)?.name ?? project)").font(.headline)
            TextField("Description", text: $summary, prompt: Text("Add a login button"))
            TextField("Branch", text: $branch, prompt: Text(Parse.branchName(summary).isEmpty ? "feature/my-change" : Parse.branchName(summary)))
            Text("A new branch starts at origin/\(model.project(project)?.main ?? "main"). An existing branch is checked out. The pull request gets the description as its title.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    let (name, text) = (name, summary.trimmingCharacters(in: .whitespaces))
                    dismiss()
                    Task { await model.addWorktree(project: project, branch: name, description: text) }
                }
                .disabled(name.isEmpty)
            }
        }
    }
}

/// Lists your repos on a GitHub server with gh. You can also type any `owner/name`.
struct CloneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("githubHost") private var host = "github.com"
    @State private var repo = ""
    @State private var parent = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer").path
    @State private var repos: [RemoteRepo] = []
    @State private var loadError: String?
    @State private var loading = true
    @State private var search = ""

    private var filtered: [RemoteRepo] {
        search.isEmpty ? repos : repos.filter {
            $0.nameWithOwner.localizedCaseInsensitiveContains(search) || ($0.description ?? "").localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clone from GitHub").font(.headline)
            TextField("Server", text: $host, prompt: Text("github.com"))
                .onSubmit { Task { await loadRepos() } }
            TextField("Search", text: $search, prompt: Text("Search your repos"))
            List(filtered, selection: Binding { repo } set: { repo = $0 ?? "" }) { r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(r.nameWithOwner)
                        if r.isPrivate { Image(systemName: "lock").foregroundStyle(.secondary).help("Private") }
                    }
                    if let d = r.description, !d.isEmpty {
                        Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .tag(r.nameWithOwner)
            }
            .overlay {
                if loading { ProgressView() }
                else if let loadError { Text(loadError).foregroundStyle(.red).padding() }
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
            Text("gh uses its own login. To use another server, log in with `gh auth login --hostname <server>`. The clone goes to <folder>/<name>. It has the folders sparse-checkout for the repo, main and worktrees.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 520, height: 540)
        .task { await loadRepos() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Clone") {
                    let (r, h, p) = (repo.trimmingCharacters(in: .whitespaces), serverHost, parent)
                    dismiss()
                    Task { await model.clone(r, host: h, into: p) }
                }
                .disabled(repo.isEmpty || parent.isEmpty || serverHost.isEmpty)
            }
        }
    }

    private var serverHost: String { host.trimmingCharacters(in: .whitespaces) }

    private func loadRepos() async {
        (loading, loadError, repos) = (true, nil, [])
        do { repos = try await Git.listRepos(host: serverHost) } catch { loadError = "Cannot list your repos on \(serverHost) with gh.\n\(error)" }
        loading = false
    }
}
