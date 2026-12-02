import Foundation
import Testing
@testable import GrailCore

@Test func parsesWorktreesAndSkipsBare() {
    let text = """
    worktree /r/bare
    bare

    worktree /r/main
    HEAD abc123
    branch refs/heads/main

    worktree /r/x
    HEAD def456
    detached

    """
    let wts = Parse.worktrees(text)
    #expect(wts.map(\.path) == ["/r/main", "/r/x"])
    #expect(wts[0].branch == "main")
    #expect(wts[1].name == "detached def456")
    #expect(wts[0].id == "/r/main")
}

@Test func parsesStatusWithRename() {
    let files = Parse.status(" M a.txt\0R  new.txt\0old.txt\0?? n.txt\0")
    #expect(files.map(\.path) == ["a.txt", "new.txt", "n.txt"])
    #expect(files[1].paths == ["new.txt", "old.txt"])
    #expect(files[2].isUntracked)
    #expect(files[0].id == "a.txt")
}

@Test func parsesCounts() {
    #expect(Parse.counts("3\t5\n") == (3, 5))
    #expect(Parse.counts("") == (0, 0))
}

@Test func parsesLog() {
    let c = Parse.log("abc\u{1f}Fix it\u{1f}Ann\u{1f}2 days ago\u{1e}\nbad\u{1e}")
    #expect(c == [Commit(hash: "abc", subject: "Fix it", author: "Ann", date: "2 days ago")])
    #expect(c[0].id == "abc")
}

@Test func findsOnlyStashesWithTag() {
    let text = "stash@{0}\u{1f}On f: git-grail:/a\nstash@{1}\u{1f}On f: git-grail:/x/a\nstash@{2}\u{1f}On f: git-grail:/a"
    #expect(Parse.stashes(text, tag: "git-grail:/a") == ["stash@{0}", "stash@{2}"])
}

@Test func stateShowsWorstCase() {
    var s = WorktreeStatus()
    #expect(s.state == .upToDate)
    s.behind = 1
    #expect(s.state == .behind)
    s.conflict = true
    #expect(s.state == .conflict)
    s.error = "x"
    #expect(s.state == .unknown)
}

@Test func actionLogKeepsEntriesNewestFirst() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
    defer { try? FileManager.default.removeItem(at: file) }
    let log = ActionLog(file: file)
    log.append(LogEntry(target: "p", action: "one", ok: true))
    log.append(LogEntry(target: "p", action: "two", ok: false, detail: "err"))
    #expect(log.load().map(\.action) == ["two", "one"])
}

@Test func standardActionLogLivesInApplicationSupport() {
    #expect(ActionLog.standard.file.path.hasSuffix("Application Support/GitGrail/actions.jsonl"))
}

@Test func parsesRepoList() throws {
    let repos = try Parse.repos(#"[{"nameWithOwner":"a/b","description":null,"isPrivate":true}]"#)
    #expect(repos == [RemoteRepo(nameWithOwner: "a/b", description: nil, isPrivate: true)])
    #expect(repos[0].id == "a/b")
}

@Test func ignoreLineEscapesPatternCharacters() {
    #expect(Parse.ignoreLine("dir/a.txt") == "/dir/a.txt")
    #expect(Parse.ignoreLine("#a*[b]?!\\ ") == "/\\#a\\*\\[b]\\?\\!\\\\\\ ")
}

@Test func parsesPullRequestWithChecks() throws {
    let pr = try Parse.pullRequest(#"""
        {"number":7,"state":"OPEN","title":"Add x","updatedAt":"u","headRefOid":"abc","url":"https://github.com/a/b/pull/7",
         "isDraft":true,"mergeable":"CONFLICTING","reviewDecision":null,"statusCheckRollup":[
          {"__typename":"CheckRun","name":"build","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://ci/1"},
          {"__typename":"CheckRun","name":"lint","status":"IN_PROGRESS","conclusion":"","detailsUrl":""},
          {"__typename":"CheckRun","name":"docs","status":"COMPLETED","conclusion":"SKIPPED"},
          {"__typename":"StatusContext","context":"jenkins","state":"SUCCESS","targetUrl":"https://jenkins/2"}]}
        """#)
    #expect(pr.number == 7 && pr.title == "Add x" && pr.isOpen && pr.isDraft && pr.mergeable == "CONFLICTING")
    #expect(pr.url.absoluteString == "https://github.com/a/b/pull/7" && pr.reviewDecision == nil)
    #expect(pr.statusCheckRollup.map(\.name) == ["build", "lint", "docs", "jenkins"])
    #expect(pr.statusCheckRollup.map(\.state) == [.failed, .pending, .skipped, .passed])
    #expect(pr.statusCheckRollup.map(\.url?.absoluteString) == ["https://ci/1", nil, nil, "https://jenkins/2"])
    #expect(pr.checks == .failed)
}

@Test func parsesDiffLinesWithFilesAndNumbers() {
    let lines = Parse.diffLines(#"""
        diff --git a/a.txt b/a.txt
        index 1..2 100644
        --- a/a.txt
        +++ b/a.txt
        @@ -1,3 +1,3 @@ title
         one
        --- two
        +two
         three
        diff --git a/gone.txt b/gone.txt
        deleted file mode 100644
        --- a/gone.txt
        +++ /dev/null
        @@ -1 +0,0 @@
        -bye
        \ No newline at end of file
        """#)
    let code = lines.filter(\.isCode).map { "\($0.path ?? "-"):\($0.old ?? 0):\($0.new ?? 0)" }
    #expect(code == ["a.txt:1:1", "a.txt:2:0", "a.txt:0:2", "a.txt:3:3", "gone.txt:1:0"])
    #expect(lines[6].text == "--- two" && lines[6].id == 6)
}

@Test func makesBranchNameFromDescription() {
    #expect(Parse.branchName("Add login button!") == "feature/add-login-button")
    #expect(Parse.branchName("  Größe ändern: v2  ") == "feature/größe-ändern-v2")
    #expect(Parse.branchName(String(repeating: "word ", count: 20)) == "feature/" + Array(repeating: "word", count: 10).joined(separator: "-"))
    #expect(Parse.branchName(" !? ") == "")
}
