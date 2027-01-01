import Foundation

/// Presentation-only, same-service gap fill. Two localizations can have different
/// still coverage even when they describe the very same episode. Never invent rows.
extension TMDBMatch {
    static func mergeEpisodeGaps(_ original: Details, _ alternative: Details) -> [Int: EpisodeInfo] {
        guard original.id > 0, original.id == alternative.id, original.mediaType == .tv,
              alternative.mediaType == .tv, let left = original.season, let right = alternative.season,
              left.number > 0, left.number == right.number else { return [:] }
        let primary = Dictionary(grouping: left.episodes, by: \.number)
        let backup = Dictionary(grouping: right.episodes, by: \.number)
        var patches: [Int: EpisodeInfo] = [:]
        for (number, rows) in primary where number > 0 && rows.count == 1 {
            guard let other = backup[number], other.count == 1 else { continue }
            let a = rows[0], b = other[0]
            if let first = a.airDate, !first.isEmpty, let second = b.airDate, !second.isEmpty, first != second { continue }
            var still = a.still
            if still == nil, let url = b.still, url.scheme == "https", url.port == nil,
               url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
               ["image.tmdb.org", "images.tmdb.org"].contains(url.host?.lowercased() ?? ""), url.path.hasPrefix("/t/p/") {
                still = url
            }
            var overview = a.overview
            let text = b.overview.trimmingCharacters(in: .whitespacesAndNewlines)
            if overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !text.isEmpty,
               text.count <= 4000, text.range(of: #"\p{Han}"#, options: .regularExpression) != nil {
                overview = text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
            }
            guard still != a.still || overview != a.overview else { continue }
            patches[number] = EpisodeInfo(number: number, name: a.name, overview: overview, still: still,
                                          airDate: a.airDate, runtime: a.runtime, rating: a.rating)
        }
        return patches
    }

    public static func episodeGaps(_ original: Details, session: URLSession) async -> [Int: EpisodeInfo] {
        guard !Task.isCancelled, language == "zh-CN", TMDBServiceSettings.load().custom == nil,
              original.mediaType == .tv, original.id > 0, let season = original.season, season.number > 0,
              !season.episodes.isEmpty, season.episodes.count <= 500,
              season.episodes.allSatisfy({ $0.still == nil }) || season.episodes.allSatisfy({ $0.overview.isEmpty }),
              var parts = URLComponents(url: endpoint.appending(path: "details"), resolvingAgainstBaseURL: false) else { return [:] }
        parts.queryItems = [URLQueryItem(name: "type", value: "tv"), URLQueryItem(name: "id", value: String(original.id)),
                            URLQueryItem(name: "language", value: "zh-TW"), URLQueryItem(name: "v", value: "4"),
                            URLQueryItem(name: "season", value: String(season.number))]
        guard let url = parts.url, let supplement = try? await get(Details.self, url, session: session, timeoutInterval: 7, retry: false),
              !Task.isCancelled, language == "zh-CN", TMDBServiceSettings.load().custom == nil else { return [:] }
        return mergeEpisodeGaps(original, supplement)
    }
}
