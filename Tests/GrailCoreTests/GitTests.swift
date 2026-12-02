import Foundation
import Testing
@testable import GrailCore

/// A bare origin, a clone `repo` with the app's worktrees, and a clone `other` that plays a teammate.
struct Fixture {
    let root: String
    var repo: String { root + "/repo" }
    var other: String { root + "/other" }

    init() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("grail-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        root = String(cString: realpath(tmp.path, nil))  // git reports real paths, not /var symlinks
        try await sh(["init", "-q", "--bare", "-b", "main", "origin.git"], root)
        for dir in ["repo", "other"] {
            try await sh(["clone", "-q", "origin.git", dir], root)
            try await sh(["config", "user.name", "T"], root + "/" + dir)
            try await sh(["config", "user.email", "t@example.com"], root + "/" + dir)
            try await sh(["config", "commit.gpgsign", "false"], root + "/" + dir)
        }
        try await commit(repo, "a.txt", "one\n")
        try await sh(["push", "-q", "-u", "origin", "main"], repo)
        try await sh(["remote", "set-head", "origin", "main"], repo)
        try await sh(["pull", "-q", "origin", "main"], other)
    }

    func sh(_ args: [String], _ dir: String) async throws { try await Shell.run("git", args, in: dir) }

    func write(_ dir: String, _ file: String, _ text: String) throws {
        try text.write(toFile: dir + "/" + file, atomically: true, encoding: .utf8)
    }

    func read(_ dir: String, _ file: String) -> String? { try? String(contentsOfFile: dir + "/" + file, encoding: .utf8) }

    func commit(_ dir: String, _ file: String, _ text: String) async throws {
        try write(dir, file, text)
        try await sh(["add", file], dir)
        try await sh(["commit", "-q", "-m", "edit \(file)"], dir)
    }

    /// The teammate pushes a change to main, and `repo` fetches it.
    func teammatePushes(_ file: String, _ text: String) async throws {
        try await commit(other, file, text)
        try await sh(["push", "-q", "origin", "main"], other)
        try await Git.fetch(repo: repo)
    }

    /// Writes a fake CLI that runs `script` and returns its path. A test runs it with `Git.$ghTool.withValue` or `Git.$claudeTool.withValue`.
    func fakeTool(_ script: String) throws -> String {
        try write(root, "tool", "#!/bin/sh\n" + script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root + "/tool")
        return root + "/tool"
    }

    func head(_ dir: String) async throws -> String {
        try await Shell.run("git", ["rev-parse", "HEAD"], in: dir).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func feature(_ name: String = "feat/x") async throws -> String {
        try await Git.addWorktree(repo: repo, branch: name, main: "main")
    }
}

@Test func findsMainBranchAndMainWorktree() async throws {
    let f = try await Fixture()
    #expect(await Git.mainBranch(repo: f.repo) == "main")
    #expect(try await Git.ensureMainWorktree(repo: f.repo, main: "main").path == f.repo)
    #expect(try await Git.repoRoot(of: try await f.feature()) == f.repo)
}

@Test func findsMainBranchWithoutOriginHead() async throws {
    let f = try await Fixture()
    try await f.sh(["remote", "set-head", "origin", "-d"], f.repo)
    #expect(await Git.mainBranch(repo: f.repo) == "main")
    try await f.sh(["remote", "remove", "origin"], f.repo)
    #expect(await Git.mainBranch(repo: f.repo) == "main")
}

@Test func createsMainWorktreeWhenNoneHasMain() async throws {
    let f = try await Fixture()
    try await f.sh(["switch", "-q", "-c", "other-work"], f.repo)
    let wt = try await Git.ensureMainWorktree(repo: f.repo, main: "main")
    #expect(wt.path == f.root + "/repo.worktrees/main")
}

@Test func addsFeatureWorktreeForNewAndExistingBranch() async throws {
    let f = try await Fixture()
    let path = try await f.feature("feat/x")
    #expect(path == f.root + "/repo.worktrees/feat-x")
    try await f.sh(["branch", "old"], f.repo)
    _ = try await f.feature("old")
    #expect(try await Git.worktrees(repo: f.repo).compactMap(\.branch) == ["main", "feat/x", "old"])
    try await Git.removeWorktree(repo: f.repo, path: path)
    #expect(try await Git.worktrees(repo: f.repo).count == 2)
}

@Test func cloneLayoutKeepsRepoInEmptyHub() async throws {
    let f = try await Fixture()
    let hub = f.root + "/proj/sparse-checkout"
    try await f.sh(["clone", "-q", "--no-checkout", "origin.git", hub], f.root)
    try await Git.makeHub(hub)
    let main = try await Git.ensureMainWorktree(repo: hub, main: "main")
    let feature = try await Git.addWorktree(repo: hub, branch: "feat/x", main: "main")
    #expect(main.path == f.root + "/proj/main")
    #expect(feature == f.root + "/proj/worktrees/feat-x")
    #expect(f.read(hub, "a.txt") == nil)
    #expect(f.read(main.path, "a.txt") == "one\n" && f.read(feature, "a.txt") == "one\n")
    #expect(try await Git.worktrees(repo: hub).map(\.path) == [main.path, feature])
    #expect(try await Git.changes(hub).isEmpty)
    #expect(Git.projectName(repo: hub) == "proj" && Git.projectName(repo: f.repo) == "repo")
}

@Test func statusShowsAheadAndBehind() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try await f.commit(wt, "b.txt", "mine\n")
    try await f.teammatePushes("c.txt", "theirs\n")
    let s = await Git.status(wt, base: "origin/main")
    #expect((s.ahead, s.behind, s.conflict, s.state) == (1, 1, false, .behind))
    #expect(s.aheadCommits.map(\.subject) == ["edit b.txt"])
}

@Test func statusFindsConflictAndRebaseAborts() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try await f.commit(wt, "a.txt", "mine\n")
    try await f.teammatePushes("a.txt", "theirs\n")
    #expect(await Git.status(wt, base: "origin/main").state == .conflict)
    await #expect(throws: ShellError.self) { try await Git.rebase(wt, on: "origin/main") }
    #expect(f.read(wt, "a.txt") == "mine\n")
    #expect(try await Git.changes(wt).isEmpty)
}

@Test func rebaseKeepsLocalChanges() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try await f.commit(wt, "b.txt", "mine\n")
    try f.write(wt, "b.txt", "not committed\n")
    try await f.teammatePushes("c.txt", "theirs\n")
    try await Git.rebase(wt, on: "origin/main")
    #expect(await Git.status(wt, base: "origin/main").state == .upToDate)
    #expect(f.read(wt, "b.txt") == "not committed\n")
}

@Test func statusReportsMissingBase() async throws {
    let f = try await Fixture()
    #expect(await Git.status(f.repo, base: "origin/nope").state == .unknown)
}

@Test func syncResetsCleanMainAndSkipsDirtyMain() async throws {
    let f = try await Fixture()
    try await f.teammatePushes("c.txt", "theirs\n")
    #expect(try await Git.syncMain(f.repo, main: "main"))
    #expect(f.read(f.repo, "c.txt") == "theirs\n")
    try f.write(f.repo, "a.txt", "local\n")
    #expect(try await Git.syncMain(f.repo, main: "main") == false)
    #expect(f.read(f.repo, "a.txt") == "local\n")
}

@Test func commitLeavesExcludedFilesOut() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try f.write(wt, "a.txt", "changed\n")
    try f.write(wt, "keep.txt", "new\n")
    try f.write(wt, "skip.txt", "new\n")
    try await f.sh(["add", "a.txt"], wt)  // a staged file the user excludes must stay out too
    try await Git.commit(wt, message: "add keep", excluded: ["a.txt", "skip.txt"])
    #expect(try await Git.changes(wt).map(\.path).sorted() == ["a.txt", "skip.txt"])
    await #expect(throws: ShellError.self) {
        try await Git.commit(wt, message: "none", excluded: ["a.txt", "skip.txt"])
    }
}

@Test func pushSendsBranchToOrigin() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try await f.commit(wt, "b.txt", "mine\n")
    try await Git.push(wt)
    #expect(try await Shell.run("git", ["ls-remote", "--heads", "origin", "feat/x"], in: wt).contains("feat/x"))
}

@Test func diffShowsTrackedAndUntrackedFiles() async throws {
    let f = try await Fixture()
    try f.write(f.repo, "a.txt", "two\n")
    try f.write(f.repo, "n.txt", "new\n")
    let files = try await Git.changes(f.repo)
    #expect(try await Git.diff(f.repo, file: files[0]).contains("+two"))
    #expect(try await Git.diff(f.repo, file: files[1]).contains("+new"))
}

@Test func resetFileAndUndoAllCanBeRedone() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try f.write(wt, "a.txt", "two\n")
    try f.write(wt, "n.txt", "new\n")
    try f.write(f.repo, "m.txt", "main work\n")  // the main worktree has its own redo stack

    try await Git.resetFile(wt, file: try await Git.changes(wt).first { $0.path == "n.txt" }!)
    #expect(try await Git.changes(wt).map(\.path) == ["a.txt"])
    try await Git.undoAll(wt)
    try await Git.undoAll(wt)  // no changes left: does nothing
    try await Git.undoAll(f.repo)
    #expect(try await Git.changes(wt).isEmpty)
    #expect(await Git.status(wt, base: "origin/main").redoCount == 2)

    try await Git.redo(wt)
    #expect(f.read(wt, "a.txt") == "two\n")
    try await Git.redo(wt)
    #expect(f.read(wt, "n.txt") == "new\n")
    try await Git.redo(wt)  // empty stack: does nothing
    #expect(f.read(f.repo, "m.txt") == nil)
}

@Test func shellReportsFailure() async throws {
    let error = await #expect(throws: ShellError.self) { try await Shell.run("git", ["nope"], in: "/") }
    #expect(error?.description.contains("git nope failed") == true)
}

@Test func ignoreAddsUntrackedFilesToGitignore() async throws {
    let f = try await Fixture()
    try f.write(f.repo, ".gitignore", "build")  // no newline at the end
    try f.write(f.repo, "a.txt", "changed\n")
    try f.write(f.repo, "odd #*[1].txt", "x\n")
    for file in try await Git.changes(f.repo) where file.path != ".gitignore" {
        if file.isUntracked { try Git.ignore(f.repo, file: file) }
        else { #expect(throws: ShellError.self) { try Git.ignore(f.repo, file: file) } }
    }
    #expect(f.read(f.repo, ".gitignore") == "build\n/odd \\#\\*\\[1].txt\n")
    #expect(try await Git.changes(f.repo).map(\.path).sorted() == [".gitignore", "a.txt"])
}

@Test func cloneReportsGhError() async throws {
    let f = try await Fixture()
    let error = await #expect(throws: ShellError.self) { try await Git.clone("a/b/c/d", into: f.root) }  // gh rejects it offline
    #expect(error?.output.contains("OWNER/REPO") == true)
}

@Test func ghUsesTheGivenServer() async throws {
    let f = try await Fixture()
    let host = "github.example.invalid"  // .invalid never resolves, so gh fails at once with the host in its error
    let clone = await #expect(throws: ShellError.self) { try await Git.clone("a/b", host: host, into: f.root) }
    let list = await #expect(throws: ShellError.self) { try await Git.listRepos(host: host) }
    #expect(clone?.output.contains(host) == true)
    #expect(list?.output.contains(host) == true)
}

@Test func pullRequestCommandsReportGhError() async throws {
    let wt = try await Fixture().feature()  // origin is a local folder, so gh fails at once without the network
    await #expect(throws: ShellError.self) { try await Git.pullRequest(wt) }
}

@Test func pullRequestCommandsSendArgumentsToGh() async throws {
    let f = try await Fixture()
    let gh = try f.fakeTool("""
        echo "$@" >> \(f.root)/gh.log
        case "$2" in
          view) echo 'no pull requests found for branch "x"' >&2; exit 1 ;;
          create) echo https://github.com/a/b/pull/1 ;;
          diff) echo "+x" ;;
        esac
        """)
    let pr = try Parse.pullRequest(#"{"number":7,"state":"OPEN","title":"t","updatedAt":"u","headRefOid":"abc","url":"https://git.example.com/a/b/pull/7","isDraft":false,"mergeable":"MERGEABLE","reviewDecision":"","statusCheckRollup":[]}"#)
    let lines = Parse.diffLines("--- a/a.txt\n+++ b/a.txt\n@@ -2 +2 @@\n-old\n+new")
    try await Git.$ghTool.withValue(gh) {
        #expect(try await Git.pullRequest(f.repo) == nil)
        #expect(try await Git.createPullRequest(f.repo) == "https://github.com/a/b/pull/1")
        try await Git.comment(f.repo, "looks good")
        #expect(try await Git.pullRequestDiff(f.repo) == "+x\n")
        try await Git.comment(f.repo, on: lines[3], of: pr, "why")
        try await Git.comment(f.repo, on: lines[4], of: pr, "nice")
        await #expect(throws: ShellError.self) { try await Git.comment(f.repo, on: lines[0], of: pr, "header") }
        try await Git.merge(f.repo, method: .squash)
    }
    #expect(f.read(f.root, "gh.log") == """
        pr view --json number,title,state,url,updatedAt,headRefOid,isDraft,mergeable,reviewDecision,statusCheckRollup
        pr create --fill
        pr comment --body looks good
        pr diff --color never
        api --hostname git.example.com repos/{owner}/{repo}/pulls/7/comments -f body=why -f commit_id=abc -f path=a.txt -F line=2 -f side=LEFT
        api --hostname git.example.com repos/{owner}/{repo}/pulls/7/comments -f body=nice -f commit_id=abc -f path=a.txt -F line=2 -f side=RIGHT
        pr merge --squash

        """)
}

@Test func removeMergedKeepsUnfinishedWork() async throws {
    let f = try await Fixture()
    var heads: [String] = []
    for name in ["done", "more", "dirty"] {
        let wt = try await f.feature(name)
        try await f.commit(wt, name + ".txt", "x\n")
        try await Git.push(wt)
        heads.append(#"{"headRefName":"\#(name)","headRefOid":"\#(try await f.head(wt))"}"#)
    }
    try await f.commit(f.root + "/repo.worktrees/more", "late.txt", "not in the pull request\n")
    try f.write(f.root + "/repo.worktrees/dirty", "new.txt", "not committed\n")
    try f.write(f.root, "merged.json", "[" + heads.joined(separator: ",") + "]")
    let gh = try f.fakeTool("cat \(f.root)/merged.json")
    let removed = try await Git.$ghTool.withValue(gh) { try await Git.removeMerged(repo: f.repo, main: "main") }
    #expect(removed.map(\.name) == ["done"])
    #expect(try await Git.worktrees(repo: f.repo).compactMap(\.branch).sorted() == ["dirty", "main", "more"])
    let branches = try await Shell.run("git", ["branch", "-a", "--format=%(refname:short)"], in: f.repo)
    #expect(!branches.contains("done") && branches.contains("origin/more"))
    #expect(try await Shell.run("git", ["ls-remote", "--heads", "origin", "done"], in: f.repo).isEmpty)
}

@Test func pullRequestTitleComesFromBranchDescription() async throws {
    let f = try await Fixture()
    let wt = try await Git.addWorktree(repo: f.repo, branch: "feature/login", main: "main", description: "Add login button")
    let gh = try f.fakeTool("echo \"$@\" >> \(f.root)/gh.log")
    _ = try await Git.$ghTool.withValue(gh) { try await Git.createPullRequest(wt) }
    #expect(f.read(f.root, "gh.log") == "pr create --fill --title Add login button\n")
}

@Test func suggestsCommitMessageForIncludedChanges() async throws {
    let f = try await Fixture()
    try f.write(f.repo, "a.txt", "changed\n")
    try f.write(f.repo, "new.txt", "brand new\n")
    try f.write(f.repo, "skip.txt", "left out\n")
    let claude = try f.fakeTool("printf '%s' \"$2\" > \(f.root)/prompt.txt; echo \"$1 $3 [$4] $5\" > \(f.root)/args.txt; echo ' Change a '")
    let message = try await Git.$claudeTool.withValue(claude) {
        try await Git.suggestCommitMessage(f.repo, excluded: ["skip.txt"])
    }
    #expect(message == "Change a")
    let prompt = f.read(f.root, "prompt.txt") ?? ""
    #expect(prompt.contains("+changed") && prompt.contains("+brand new") && !prompt.contains("left out"))
    #expect(f.read(f.root, "args.txt") == "-p --tools [] --no-session-persistence\n")
    await #expect(throws: ShellError.self) {
        try await Git.suggestCommitMessage(f.repo, excluded: ["a.txt", "new.txt", "skip.txt"])
    }
}
