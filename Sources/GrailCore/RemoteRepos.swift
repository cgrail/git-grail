import Foundation

/// The repos that the clone sheet lists: your own repos and the repos you contributed to, newest change first.
extension Git {
    /// Your repos and the repos you contributed to in the last year, on the GitHub server `host`.
    public static func listRepos(host: String = "github.com") async throws -> [RemoteRepo] {
        let env = ["GH_HOST": host]
        async let own = Shell.run(ghTool, ["repo", "list", "--limit", "1000", "--json", Parse.ownRepoFields], in: "/", env: env)
        async let contributed = Shell.run(ghTool, ["api", "graphql", "-f", "query=\(contributionsQuery)",
                                                   "--jq", ".data.viewer.contributionsCollection"], in: "/", env: env)
        return Parse.newestFirst(try Parse.repos(try await own) + Parse.contributedRepos(try await contributed))
    }

    /// Your commits, issues, pull requests, reviews and new repos of the last year, per repo, with the newest first.
    static let contributionsQuery: String = {
        let repo = "repository { nameWithOwner description isPrivate }"
        let perRepo = ["commit", "issue", "pullRequest", "pullRequestReview"].map {
            "\($0)ContributionsByRepository(maxRepositories: 100) { \(repo) contributions(first: 1) { nodes { occurredAt } } }"
        }
        let created = "repositoryContributions(first: 100) { nodes { occurredAt \(repo) } }"
        return "{ viewer { contributionsCollection { \((perRepo + [created]).joined(separator: " ")) } } }"
    }()
}

extension Parse {
    static let ownRepoFields = "nameWithOwner,description,isPrivate,pushedAt,createdAt"

    private struct Repo: Decodable {
        let nameWithOwner: String
        let description: String?
        let isPrivate: Bool
        func changed(_ date: Date) -> RemoteRepo {
            RemoteRepo(nameWithOwner: nameWithOwner, description: description, isPrivate: isPrivate, changed: date)
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(text.utf8))
    }

    /// Parses `gh repo list --json` with `ownRepoFields`. A repo changed at its last push, or at its creation if that is newer.
    public static func repos(_ text: String) throws -> [RemoteRepo] {
        struct Own: Decodable { let nameWithOwner: String, description: String?, isPrivate: Bool, pushedAt: Date?, createdAt: Date? }
        return try decode([Own].self, text).map {
            let changed = max($0.pushedAt ?? .distantPast, $0.createdAt ?? .distantPast)
            return Repo(nameWithOwner: $0.nameWithOwner, description: $0.description, isPrivate: $0.isPrivate).changed(changed)
        }
    }

    /// Parses the `contributionsCollection` of `Git.contributionsQuery`. A repo changed at your newest contribution to it.
    public static func contributedRepos(_ text: String) throws -> [RemoteRepo] {
        struct Time: Decodable { let occurredAt: Date }
        struct PerRepo: Decodable { let repository: Repo, contributions: Nodes<Time> }
        struct Created: Decodable { let repository: Repo, occurredAt: Date }
        struct Nodes<Node: Decodable>: Decodable { let nodes: [Node] }
        struct Collection: Decodable {
            let commitContributionsByRepository, issueContributionsByRepository: [PerRepo]
            let pullRequestContributionsByRepository, pullRequestReviewContributionsByRepository: [PerRepo]
            let repositoryContributions: Nodes<Created>
        }
        let c = try decode(Collection.self, text)
        let perRepo = c.commitContributionsByRepository + c.issueContributionsByRepository
            + c.pullRequestContributionsByRepository + c.pullRequestReviewContributionsByRepository
        return perRepo.compactMap { r in r.contributions.nodes.map(\.occurredAt).max().map(r.repository.changed) }
            + c.repositoryContributions.nodes.map { $0.repository.changed($0.occurredAt) }
    }

    /// One entry per repo with its newest change. The newest change comes first, repos that changed at the same time sort by name.
    public static func newestFirst(_ repos: [RemoteRepo]) -> [RemoteRepo] {
        var newest: [String: RemoteRepo] = [:]
        for r in repos where newest[r.id].map({ $0.changed < r.changed }) ?? true { newest[r.id] = r }
        return newest.values.sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.nameWithOwner < $1.nameWithOwner }
    }
}
