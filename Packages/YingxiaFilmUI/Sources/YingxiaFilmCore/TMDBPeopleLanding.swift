import Foundation

extension TMDBCatalog {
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

// Preserve actual profile/work identities. Fallback rails are not numbered
// pages of a different feed; their Load More button would be misleading.
extension TMDBCatalog {
    public static func suggestedPage(_ people: [SearchPerson]) -> SearchPage {
        SearchPage(items: [], people: people, keywords: [], page: 1, totalPages: 1)
    }
    public static func collectionSuggestions(_ people: [Person]) -> [SearchPerson] {
        people.prefix(24).map { SearchPerson(id: $0.id, name: $0.name, profile: $0.profile,
                                            department: nil, works: $0.works) }
    }
    public static func castSuggestions(_ details: TMDBMatch.Details, work: Item) -> [SearchPerson] {
        guard details.id == work.id, details.mediaType == work.mediaType else { return [] }
        return details.cast.prefix(16).compactMap { person in
            guard let id = person.id, id > 0, !person.name.isEmpty else { return nil }
            return SearchPerson(id: id, name: person.name, profile: person.profile, department: "Acting", works: [work])
        }
    }
}
