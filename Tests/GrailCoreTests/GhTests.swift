import Foundation
import Testing
@testable import GrailCore

// Tests of the gh and claude CLI calls. Most tests use a fake tool, so they run without the network.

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

@Test func cloneCreatesTheFolder() async throws {
    let f = try await Fixture()
    let host = "github.example.invalid"
    let clone = await #expect(throws: ShellError.self) { try await Git.clone("a/b", host: host, into: f.root + "/Documents/git-grail") }
    #expect(clone?.output.contains(host) == true)  // gh ran in the new folder
}

@Test func normalCloneHasTheFilesWithoutHub() async throws {
    let f = try await Fixture()
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", "#!/bin/sh\n[ $# = 4 ] || exit 1\ngit clone -q \(f.root)/origin.git \"$4\"\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    let path = try await Git.$ghTool.withValue(gh) { try await Git.clone("a/b", into: f.root + "/out", sparse: false) }
    #expect(path == f.root + "/out/b")
    #expect(f.read(path, "a.txt") == "one\n")
    #expect(try await Git.worktrees(repo: path).map(\.branch) == ["main"])
}

@Test func listsServersThatGhHasLoginFor() async throws {
    let f = try await Fixture()
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", """
        #!/bin/sh
        [ "$*" = "auth status --json hosts" ] || exit 1
        echo '{"hosts":{"github.com":[{"state":"success"}],"ghe.example.com":[{"state":"error"}]}}'
        """)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    #expect(try await Git.$ghTool.withValue(gh) { try await Git.servers() } == ["ghe.example.com", "github.com"])
}

@Test func listsOwnAndContributedReposNewestFirst() async throws {
    let f = try await Fixture()
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", """
        #!/bin/sh
        [ "$GH_HOST" = ghe.example.com ] || exit 1
        case "$1 $2" in
          "repo list") cat \(f.root)/own.json ;;
          "api graphql") cat \(f.root)/contributed.json ;;
        esac
        """)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    func repo(_ name: String) -> String { #"{"nameWithOwner":"\#(name)","description":null,"isPrivate":false}"# }
    func perRepo(_ name: String, _ time: String) -> String {
        #"[{"repository":\#(repo(name)),"contributions":{"nodes":[{"occurredAt":"\#(time)"}]}}]"#
    }
    try f.write(f.root, "own.json", #"""
        [{"nameWithOwner":"me/old","description":null,"isPrivate":false,"pushedAt":"2025-01-01T00:00:00Z","createdAt":"2024-01-01T00:00:00Z"},
         {"nameWithOwner":"me/new","description":"d","isPrivate":true,"pushedAt":"2026-01-01T00:00:00Z","createdAt":"2026-11-01T00:00:00Z"}]
        """#)
    try f.write(f.root, "contributed.json", #"""
        {"commitContributionsByRepository":\#(perRepo("org/app", "2026-10-01T00:00:00Z")),
         "issueContributionsByRepository":\#(perRepo("me/old", "2026-06-01T00:00:00Z")),
         "pullRequestContributionsByRepository":\#(perRepo("oss/lib", "2026-12-01T00:00:00Z")),
         "pullRequestReviewContributionsByRepository":\#(perRepo("oss/lib", "2026-02-01T00:00:00Z")),
         "repositoryContributions":{"nodes":[{"occurredAt":"2026-09-01T00:00:00Z","repository":\#(repo("org/tool"))}]}}
        """#)
    let repos = try await Git.$ghTool.withValue(gh) { try await Git.listRepos(host: "ghe.example.com") }
    #expect(repos.map(\.nameWithOwner) == ["oss/lib", "me/new", "org/app", "org/tool", "me/old"])
}

@Test func pullRequestCommandsReportGhError() async throws {
    let wt = try await Fixture().feature()  // origin is a local folder, so gh fails at once without the network
    await #expect(throws: ShellError.self) { try await Git.pullRequest(wt) }
}

@Test func pullRequestCommandsSendArgumentsToGh() async throws {
    let f = try await Fixture()
    let gh = f.root + "/gh", log = f.root + "/gh.log"
    try f.write(f.root, "gh", """
        #!/bin/sh
        echo "$@" >> \(log)
        case "$2" in
          view) echo 'no pull requests found for branch "x"' >&2; exit 1 ;;
          create) echo https://github.com/a/b/pull/1 ;;
          diff) echo "diff --git a/a.txt b/a.txt" ;;
          *per_page=100) echo '[]' ;;
        esac
        """)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    try await Git.$ghTool.withValue(gh) {
        #expect(try await Git.pullRequest(f.repo) == nil)
        #expect(try await Git.createPullRequest(f.repo) == "https://github.com/a/b/pull/1")
        try await Git.comment(f.repo, "looks good")
        try await Git.merge(f.repo, method: .squash)
        #expect(try await Git.pullRequestDiff(f.repo).map(\.path) == ["a.txt"])
        let pr = try Parse.pullRequest(#"{"number":1,"title":"t","url":"https://x/1","updatedAt":"u","state":"OPEN","headRefOid":"abc",\#(PullRequestJSON.rest)}"#)
        try await Git.commentLine(f.repo, pr: pr, path: "a.txt", at: DiffAnchor(line: 3, side: "LEFT"), "why?")
        #expect(try await Git.reviewComments(f.repo, pr: pr).isEmpty)
    }
    #expect(f.read(f.root, "gh.log") == """
        pr view --json number,title,state,url,updatedAt,headRefOid,isDraft,reviewDecision,mergeable,statusCheckRollup
        pr create --fill
        pr comment --body looks good
        pr merge --squash
        pr diff --color never
        api repos/{owner}/{repo}/pulls/1/comments -f body=why? -f commit_id=abc -f path=a.txt -F line=3 -f side=LEFT
        api repos/{owner}/{repo}/pulls/1/comments?per_page=100

        """)
}

@Test func listsOpenPullRequestsByBranch() async throws {
    let f = try await Fixture()
    let gh = f.root + "/gh"
    func pr(_ n: Int, _ branch: String) -> String {
        #"{"number":\#(n),"title":"t","url":"https://x/\#(n)","updatedAt":"u","state":"OPEN","headRefOid":"abc","headRefName":"\#(branch)",\#(PullRequestJSON.rest)}"#
    }
    try f.write(f.root, "gh", """
        #!/bin/sh
        [ "$*" = "pr list --state open --limit 100 --json \(Git.pullRequestFields),headRefName" ] || exit 1
        echo '[\(pr(4711, "todo")),\(pr(12, "feat/x"))]'
        """)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    let prs = try await Git.$ghTool.withValue(gh) { try await Git.openPullRequests(repo: f.repo) }
    #expect(prs.mapValues(\.number) == ["todo": 4711, "feat/x": 12])
}

@Test func removeMergedDeletesWorktreeAndBranchOnlyWhenNoWorkGetsLost() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", "#!/bin/sh\ncat \(f.root)/pr.json\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    func pr(_ state: String) async throws {  // the pull request has the commits up to the current HEAD
        let head = try await Shell.run("git", ["rev-parse", "HEAD"], in: wt).trimmingCharacters(in: .whitespacesAndNewlines)
        try f.write(f.root, "pr.json", #"{"number":1,"title":"t","url":"https://x/1","updatedAt":"u","state":"\#(state)","headRefOid":"\#(head)",\#(PullRequestJSON.rest)}"#)
    }
    func refuses() async throws {
        await #expect(throws: ShellError.self) { try await Git.removeMerged(repo: f.repo, wt: wt) }
        #expect(try await Git.worktrees(repo: f.repo).compactMap(\.branch) == ["main", "feat/x"])
    }
    try await Git.$ghTool.withValue(gh) {
        try await f.commit(wt, "b.txt", "mine\n")
        try await pr("OPEN")
        try await refuses()
        try await pr("MERGED")
        try await f.commit(wt, "b.txt", "after the merge\n")
        try await refuses()
        try await pr("MERGED")
        try f.write(wt, "c.txt", "not committed\n")
        try await refuses()
        try FileManager.default.removeItem(atPath: wt + "/c.txt")
        try await Git.removeMerged(repo: f.repo, wt: wt)
    }
    #expect(try await Git.worktrees(repo: f.repo).compactMap(\.branch) == ["main"])
    #expect(try await Shell.exec("git", ["rev-parse", "--verify", "-q", "refs/heads/feat/x"], in: f.repo).code != 0)
}

@Test func branchDescriptionIsThePullRequestTitle() async throws {
    let f = try await Fixture()
    let wt = try await Git.addWorktree(repo: f.repo, branch: "feature/fix-login", main: "main", description: "Fix the login")
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", "#!/bin/sh\nprintf '%s|' \"$@\" > \(f.root)/gh.log\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    _ = try await Git.$ghTool.withValue(gh) { try await Git.createPullRequest(wt) }
    #expect(f.read(f.root, "gh.log") == "pr|create|--fill|--title|Fix the login|")
}

@Test func claudeSuggestsCommitMessageForIncludedFiles() async throws {
    let f = try await Fixture()
    let claude = f.root + "/claude"
    try f.write(f.root, "claude", "#!/bin/sh\necho \"$@\" > \(f.root)/claude.args\ncat > \(f.root)/claude.in\necho '  Add the new file  '\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude)
    try f.write(f.repo, "a.txt", "two\n")
    try f.write(f.repo, "n.txt", "new\n")
    try await Git.$claudeTool.withValue(claude) { () async throws in
        #expect(try await Git.suggestCommitMessage(f.repo, excluded: ["a.txt"]) == "Add the new file")
        await #expect(throws: ShellError.self) { try await Git.suggestCommitMessage(f.repo, excluded: ["a.txt", "n.txt"]) }
    }
    let input = f.read(f.root, "claude.in") ?? ""
    #expect(input.contains("+new") && !input.contains("+two"))
    #expect(f.read(f.root, "claude.args")?.contains("--tools  --no-session-persistence") == true)
}

@Test func syncRemovesMergedWorktreesButKeepsUnfinishedWork() async throws {
    let f = try await Fixture()
    var heads: [String] = [], paths: [String: String] = [:]
    for name in ["done", "more", "dirty"] {
        let wt = try await f.feature(name)
        try await f.commit(wt, name + ".txt", "x\n")
        try await Git.push(wt)
        paths[name] = wt
        let head = try await Shell.run("git", ["rev-parse", "HEAD"], in: wt).trimmingCharacters(in: .whitespacesAndNewlines)
        heads.append(#"{"headRefName":"\#(name)","headRefOid":"\#(head)"}"#)
    }
    try await f.commit(paths["more"]!, "late.txt", "not in the pull request\n")
    try f.write(paths["dirty"]!, "new.txt", "not committed\n")
    try f.write(f.root, "merged.json", "[" + heads.joined(separator: ",") + "]")
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", "#!/bin/sh\ncat \(f.root)/merged.json\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    let removed = try await Git.$ghTool.withValue(gh) { try await Git.removeMerged(repo: f.repo, main: "main") }
    #expect(removed.map(\.name) == ["done"])
    #expect(try await Git.worktrees(repo: f.repo).compactMap(\.branch).sorted() == ["dirty", "main", "more"])
    let branches = try await Shell.run("git", ["branch", "-a", "--format=%(refname:short)"], in: f.repo)
    #expect(!branches.contains("done") && branches.contains("origin/more"))
    #expect(try await Shell.run("git", ["ls-remote", "--heads", "origin", "done"], in: f.repo).isEmpty)
}

@Test func browseOpensTheRepositoryPage() async throws {
    let f = try await Fixture()
    let gh = f.root + "/gh"
    try f.write(f.root, "gh", "#!/bin/sh\nprintf '%s|' \"$@\" > \(f.root)/gh.log\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh)
    try await Git.$ghTool.withValue(gh) { try await Git.browse(f.repo) }
    #expect(f.read(f.root, "gh.log") == "browse|")
}
