import Testing
@testable import GrailCore

@Test func historyListsCommitsAndTheirFiles() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try await f.commit(wt, "b.txt", "two\n")
    let commits = try await Git.history(wt)
    #expect(commits.map(\.subject) == ["edit b.txt", "edit a.txt"])
    let files = try await Git.commitFiles(wt, commit: commits[0].hash)
    #expect(files.map(\.path) == ["b.txt"])
    #expect(files[0].diff.contains("+two"))
}

@Test func hideWhitespaceDropsWhitespaceOnlyChanges() async throws {
    let f = try await Fixture()
    try await f.commit(f.repo, "a.txt", "one \n")  // the fixture has "one\n", so the commit changes only whitespace
    try f.write(f.repo, "a.txt", "one\n")
    let file = try await Git.changes(f.repo)[0]
    #expect(try await Git.diff(f.repo, file: file).contains("+one"))
    #expect(try await Git.diff(f.repo, file: file, ignoreWhitespace: true).isEmpty)
    let commit = try await Git.history(f.repo)[0].hash
    #expect(try await Git.commitFiles(f.repo, commit: commit).map(\.path) == ["a.txt"])
    #expect(try await Git.commitFiles(f.repo, commit: commit, ignoreWhitespace: true).isEmpty)
}

@Test func mergeCommitShowsWhatItBroughtIn() async throws {
    let f = try await Fixture()
    try await f.sh(["switch", "-q", "-c", "side"], f.repo)
    try await f.commit(f.repo, "b.txt", "side\n")
    try await f.sh(["switch", "-q", "main"], f.repo)
    try await f.commit(f.repo, "c.txt", "main\n")
    try await f.sh(["merge", "-q", "--no-edit", "side"], f.repo)
    let merge = try await Git.history(f.repo)[0]
    #expect(try await Git.commitFiles(f.repo, commit: merge.hash).map(\.path) == ["b.txt"])
}

@Test func graphShowsOnlyTheSelectedBranches() async throws {
    let f = try await Fixture()
    let wt = try await f.feature()
    try await f.commit(wt, "b.txt", "two\n")
    #expect(try await Git.localBranches(f.repo) == ["feat/x", "main"])
    #expect(try await Git.history(f.repo, branches: ["main"]).map(\.subject) == ["edit a.txt"])
    #expect(try await Git.history(f.repo, branches: ["main", "feat/x"]).map(\.subject) == ["edit b.txt", "edit a.txt"])
    #expect(try await Git.history(f.repo, branches: []).isEmpty)
}

@Test func graphPutsABranchInItsOwnColumnUntilItMerges() {
    let c = { (hash: String, parents: [String]) in Commit(hash: hash, subject: "", author: "", date: "", parents: parents) }
    let rows = Parse.graph([c("m", ["a", "b"]), c("b", ["a"]), c("a", [])])
    #expect(rows == [
        GraphRow(column: 0, up: [], down: [GraphLine(from: 0, to: 0), GraphLine(from: 0, to: 1)]),
        GraphRow(column: 1, up: [GraphLine(from: 0, to: 0), GraphLine(from: 1, to: 1)],
                 down: [GraphLine(from: 0, to: 0), GraphLine(from: 1, to: 0)]),
        GraphRow(column: 0, up: [GraphLine(from: 0, to: 0)], down: []),
    ])
    #expect(rows.map(\.width) == [2, 2, 1])
}

@Test func refLabelsMarkHeadAndDropTheDefaultBranchOfARemote() {
    #expect(RefLabel.labels(["HEAD -> feature/x", "origin/main", "origin/HEAD", "tag: v1", "HEAD"]) == [
        RefLabel(name: "feature/x", isHead: true), RefLabel(name: "origin/main", isHead: false),
        RefLabel(name: "tag: v1", isHead: false), RefLabel(name: "HEAD", isHead: true),
    ])
}

@Test func fileTreePutsFoldersFirstAndJoinsAFolderWithItsOnlyFolder() {
    let tree = FileNode.tree(["README.md", "Sources/App/b.swift", "Sources/App/a.swift", "Tests/x.swift", "Tests/Unit/y.swift"])
    #expect(tree == [
        FileNode(name: "Sources/App", path: "Sources/App", children: [
            FileNode(name: "a.swift", path: "Sources/App/a.swift"), FileNode(name: "b.swift", path: "Sources/App/b.swift"),
        ]),
        FileNode(name: "Tests", path: "Tests", children: [
            FileNode(name: "Unit", path: "Tests/Unit", children: [FileNode(name: "y.swift", path: "Tests/Unit/y.swift")]),
            FileNode(name: "x.swift", path: "Tests/x.swift"),
        ]),
        FileNode(name: "README.md", path: "README.md"),
    ])
}
