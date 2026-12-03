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
