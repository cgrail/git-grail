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
    let c = Parse.log("abc\u{1f}Fix it\u{1f}Ann\u{1f}2 days ago\u{1f}p1 p2\u{1f}HEAD -> main, tag: v1\u{1e}\nbad\u{1e}")
    #expect(c == [Commit(hash: "abc", subject: "Fix it", author: "Ann", date: "2 days ago",
                         parents: ["p1", "p2"], refs: ["HEAD -> main", "tag: v1"])])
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

@Test func localWorkIsChangesOrCommitsThatAreNotOnOrigin() {
    var s = WorktreeStatus()
    #expect(!s.hasLocalWork)
    s.unpushed = 0
    #expect(!s.hasLocalWork)
    s.unpushed = 1
    #expect(s.hasLocalWork)
    s.unpushed = nil
    s.changedFiles = 1
    #expect(s.hasLocalWork)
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

@Test func parsesRepoListWithoutPush() throws {
    let repos = try Parse.repos(#"[{"nameWithOwner":"a/b","description":null,"isPrivate":true,"pushedAt":null,"createdAt":"2026-12-02T10:00:00Z"}]"#)
    #expect(repos == [RemoteRepo(nameWithOwner: "a/b", description: nil, isPrivate: true, changed: Date(timeIntervalSince1970: 1_796_205_600))])
    #expect(repos[0].id == "a/b")
}

@Test func ignoreLineEscapesPatternCharacters() {
    #expect(Parse.ignoreLine("dir/a.txt") == "/dir/a.txt")
    #expect(Parse.ignoreLine("#a*[b]?!\\ ") == "/\\#a\\*\\[b]\\?\\!\\\\\\ ")
}

@Test func makesBranchNameFromDescription() {
    #expect(Parse.branchName("  Fix the Login-Timeout! (v2) ") == "feature/fix-the-login-timeout-v2")
    #expect(Parse.branchName("Größe ändern") == "feature/grosse-andern")
    #expect(Parse.branchName("!?") == "")
}

@Test func parsesPullRequest() throws {
    let pr = try Parse.pullRequest(#"{"number":7,"state":"OPEN","title":"Add x","updatedAt":"2026-12-02T10:00:00Z","url":"https://github.com/a/b/pull/7","headRefOid":"abc",\#(PullRequestJSON.rest)}"#)
    #expect(pr.number == 7 && pr.title == "Add x" && pr.isOpen && !pr.isMerged && pr.headRefOid == "abc")
    #expect(pr.url.absoluteString == "https://github.com/a/b/pull/7" && pr.checkResult == nil)
}

/// The fields of a pull request that most tests do not need.
enum PullRequestJSON {
    static let rest = #""isDraft":false,"reviewDecision":"","mergeable":"MERGEABLE","statusCheckRollup":[]"#
}

@Test func parsesChecksOfPullRequest() throws {
    let checks = #"""
        [{"__typename":"CheckRun","name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://x/1"},
         {"__typename":"CheckRun","name":"lint","workflowName":"","status":"IN_PROGRESS","conclusion":"","detailsUrl":"https://x/2"},
         {"__typename":"CheckRun","name":"docs","status":"COMPLETED","conclusion":"SKIPPED","detailsUrl":""},
         {"__typename":"StatusContext","context":"ci/other","state":"SUCCESS","targetUrl":"https://x/3"},
         {"__typename":"StatusContext","context":"ci/deploy","state":"ERROR","targetUrl":"https://x/4"}]
        """#
    let pr = try Parse.pullRequest(#"{"number":7,"state":"OPEN","title":"x","updatedAt":"u","url":"https://x","headRefOid":"abc","isDraft":true,"reviewDecision":"APPROVED","mergeable":"CONFLICTING","statusCheckRollup":\#(checks)}"#)
    let c = pr.statusCheckRollup
    #expect(c.map(\.title) == ["CI / build", "lint", "docs", "ci/other", "ci/deploy"])
    #expect(c.map(\.result) == [.failed, .pending, .skipped, .passed, .failed])
    #expect(c.map(\.url?.absoluteString) == ["https://x/1", "https://x/2", nil, "https://x/3", "https://x/4"])
    #expect(pr.checkResult == .failed && pr.isDraft && pr.reviewDecision == "APPROVED" && pr.mergeable == "CONFLICTING")
}

@Test func splitsPullRequestDiffIntoFiles() {
    let files = Parse.fileDiffs("""
        diff --git a/a.txt b/a.txt
        index 1..2 100644
        --- a/a.txt
        +++ b/a.txt
        @@ -1 +1 @@
        -one
        +++ b/not a header
        diff --git a/gone.txt b/gone.txt
        deleted file mode 100644
        --- a/gone.txt
        +++ /dev/null
        @@ -1 +0,0 @@
        -bye
        diff --git a/img.png b/img.png
        Binary files a/img.png and b/img.png differ

        """)
    #expect(files.map(\.path) == ["a.txt", "gone.txt", "img.png"])
    #expect(files[0].diff.hasPrefix("diff --git a/a.txt") && files[0].diff.hasSuffix("+++ b/not a header"))
    #expect(files[2].diff == "diff --git a/img.png b/img.png\nBinary files a/img.png and b/img.png differ")
}

@Test func findsCommentPlaceOfEachDiffLine() {
    let anchors = Parse.diffLines("""
        diff --git a/a.txt b/a.txt
        --- a/a.txt
        +++ b/a.txt
        @@ -10,3 +10,3 @@ func x()
         same
        -old
        +new
        \\ No newline at end of file
        @@ -20 +20,2 @@
        +added
         end
        """).map(\.anchor)
    let r = { DiffAnchor(line: $0, side: "RIGHT") }, l = { DiffAnchor(line: $0, side: "LEFT") }
    #expect(anchors == [nil, nil, nil, nil, r(10), l(11), r(11), nil, nil, r(20), r(21)])
}

@Test func placesReviewCommentsOnDiffLines() throws {
    func comment(_ id: Int, _ line: String, _ side: String = "RIGHT", reply: Int? = nil, at minute: Int) -> String {
        #"{"id":\#(id),"path":"a.txt","line":\#(line),"side":"\#(side)","body":"c\#(id)","user":{"login":"ann"},"# +
            #""created_at":"2026-12-02T10:0\#(minute):00Z","in_reply_to_id":\#(reply.map(String.init) ?? "null")}"#
    }
    let comments = try Parse.reviewComments("[" + [
        comment(1, "11", at: 1), comment(2, "11", "LEFT", at: 2), comment(3, "null", reply: 1, at: 3),
        comment(4, "99", at: 4), comment(5, "null", at: 5), comment(6, "11", at: 0),
    ].joined(separator: ",") + "]")
    let placed = Parse.place(comments, on: Parse.diffLines("""
        diff --git a/a.txt b/a.txt
        @@ -10,2 +10,2 @@
         same
        -old
        +new
        """))
    #expect(placed.lines.mapValues { $0.map(\.id) } == [3: [2], 4: [6, 1, 3]])
    #expect(placed.other.map(\.id) == [4, 5])
    #expect(Parse.place([], on: Parse.diffLines("+x")).lines.isEmpty)
    #expect(comments[0].user.login == "ann" && comments[0].body == "c1")
}

@Test func aboutShowsBuildNumberAndCommit() {
    #expect(About.build(["CFBundleVersion": "58", About.commitKey: "a8d571c"]) == "58, commit a8d571c")
    #expect(About.build([About.commitKey: "a8d571c"]) == "commit a8d571c")
    #expect(About.build(["CFBundleVersion": "1", About.commitKey: ""]) == nil)
}
