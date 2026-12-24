import Foundation

extension TMDBCatalog {
    private struct PeopleSnapshot: Codable {
        let scope: String
        let fetchedAt: Date
        let people: [SearchPerson]
    }
    private static let snapshotKey = "discover.mobile.people.v1"
    public static func cachedPeopleLanding() -> SearchPage? {
        let scope = TMDBServiceSettings.identity + "|" + TMDBMatch.language
        guard let data = YingxiaFilmStorage.defaults.data(forKey: snapshotKey),
              let saved = try? JSONDecoder().decode(PeopleSnapshot.self, from: data),
              saved.scope == scope, (0.0...604800.0).contains(-saved.fetchedAt.timeIntervalSinceNow),
              !saved.people.isEmpty else { return nil }
        return SearchPage(items: [], people: saved.people, keywords: [], page: 1, totalPages: 1)
    }

    public static func peopleLanding(session: URLSession = .shared) async throws -> SearchPage {
        let identity = TMDBServiceSettings.identity
        let language = TMDBMatch.language
        let scope = identity + "|" + language
        func check() throws {
            try Task.checkCancellation()
            guard identity == TMDBServiceSettings.identity, language == TMDBMatch.language else { throw CancellationError() }
        }
        // The built-in collections feed has a separate route. Custom collections
        // would repeat person/popular. Never silently change a user's service.
        for attempt in 0..<(identity == "builtin" ? 3 : 2) {
            try check()
            do {
                let candidates: [SearchPerson]
                if attempt == 2 {
                    let fallback = try await collections(language: language, session: session)
                    candidates = fallback.people.map {
                        SearchPerson(id: $0.id, name: $0.name, profile: $0.profile, department: nil, works: $0.works)
                    }
                } else {
                    let page = try await search(kind: .person, feed: attempt == 0 ? .popular : .week,
                                                language: language, session: session)
                    candidates = page.people
                }
                try check()
                var seen = Set<Int>()
                let people = Array(candidates.filter {
                    $0.id > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0.id).inserted
                }.prefix(24))
                guard !people.isEmpty else { continue }
                let snapshot = PeopleSnapshot(scope: scope, fetchedAt: Date(), people: people)
                if let data = try? JSONEncoder().encode(snapshot), data.count <= 512 * 1024 {
                    YingxiaFilmStorage.defaults.set(data, forKey: snapshotKey)
                }
                return SearchPage(items: [], people: people, keywords: [], page: 1, totalPages: 1)
            } catch {
                try check()
                guard TMDBMatch.canUseAlternateRequest(error) else { throw error }
            }
        }
        throw URLError(.cannotParseResponse)
    }

    /// A secondary path for unfiltered titles only. Uses /search or the same
    /// configured server's search/multi; never sends a custom query elsewhere.
    public static func alternateTitles(_ keyword: String, session: URLSession = .shared) async throws -> [Item] {
        guard !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        try Task.checkCancellation()
        let hits = try await TMDBMatch.search(keyword, session: session)
        try Task.checkCancellation()
        var seen = Set<String>()
        return hits.compactMap { hit in
            guard hit.id > 0, !hit.name.isEmpty, seen.insert(hit.key).inserted else { return nil }
            return Item(id: hit.id, mediaType: hit.mediaType, name: hit.name,
                        originalName: hit.originalName ?? hit.name, year: hit.year, overview: hit.overview ?? "",
                        poster: hit.poster, backdrop: hit.backdrop, rating: nil, genreIDs: [])
        }
    }

    public static func canRecoverTitleSearch(_ error: Error) -> Bool {
        TMDBMatch.canUseAlternateRequest(error) || TMDBMatch.transient(error)
    }
}
