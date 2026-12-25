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
