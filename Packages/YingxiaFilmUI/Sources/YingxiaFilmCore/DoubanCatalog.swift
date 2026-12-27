import Foundation

/// Douban's hot lists, read from the API its mobile site uses (`m.douban.com/rexxar`). It answers only with a
/// Douban Referer, and so do its covers (img*.doubanio.com sends HTTP 418 without one; `PosterResource` adds it).
public enum DoubanCatalog {
    public static let referer = "https://m.douban.com/movie/"

    public enum Feed: String, CaseIterable, Codable, Sendable {
        case movies = "movie_hot_gaia", television = "tv_hot", variety = "show_hot"
    }

    public struct Item: Hashable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let year: Int?
        /// Douban's score out of 10; nil while a title has too few ratings.
        public let rating: Double?
        public let cover: URL?
        public let mediaType: TMDBMatch.MediaType
        /// "2026 / 中国大陆 / 剧情 / <director> / <cast>"
        public let subtitle: String
        /// The hot-list row itself supplies the synopsis, episode status and stills.
        public let overview: String
        public let episodesInfo: String
        public let photos: [URL]
        public init(id: String, title: String, year: Int?, rating: Double?, cover: URL?, mediaType: TMDBMatch.MediaType,
                    subtitle: String = "", overview: String = "", episodesInfo: String = "", photos: [URL] = []) {
            self.id = id; self.title = title; self.year = year; self.rating = rating; self.cover = cover
            self.mediaType = mediaType; self.subtitle = subtitle
            self.overview = overview; self.episodesInfo = episodesInfo; self.photos = photos
        }
    }

    /// `start` pages through the list: the first title to return, counting from 0.
    public static func items(_ feed: Feed, start: Int = 0, count: Int = 30, session: URLSession = .shared) async throws -> [Item] {
        var parts = URLComponents(string: "https://m.douban.com/rexxar/api/v2/subject_collection/\(feed.rawValue)/items")!
        parts.queryItems = [URLQueryItem(name: "start", value: String(start)), URLQueryItem(name: "count", value: String(count))]
        var request = URLRequest(url: parts.url!, timeoutInterval: 20)
        request.setValue(referer, forHTTPHeaderField: "Referer")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw TVError.http(status) }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> [Item] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["subject_collection_items"] as? [[String: Any]] else { throw TVError.invalidConfiguration }
        var seen = Set<String>()
        return rows.compactMap { row -> Item? in
            // Lists can carry other kinds of rows (ads, books); only films and series open a title.
            guard let id = (row["id"] as? String) ?? (row["id"] as? NSNumber)?.stringValue, seen.insert(id).inserted,
                  let title = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
                  let kind = row["type"] as? String, kind == "movie" || kind == "tv" else { return nil }
            // Series and variety lists give `pic`, the film list `cover`.
            let pic = row["pic"] as? [String: Any], cover = row["cover"] as? [String: Any]
            let address = (pic?["large"] as? String) ?? (pic?["normal"] as? String) ?? (cover?["url"] as? String)
            let score = ((row["rating"] as? [String: Any])?["value"] as? NSNumber)?.doubleValue
            let subtitle = (row["card_subtitle"] as? String) ?? ""
            let statedYear = (row["year"] as? String).flatMap { Int($0) } ?? (row["year"] as? NSNumber)?.intValue
            let year = statedYear.flatMap { (1800...2200).contains($0) ? $0 : nil } ?? subtitleYear(subtitle)
            func text(_ key: String) -> String {
                (row[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            let photos = (row["photos"] as? [String] ?? []).prefix(8).compactMap { value -> URL? in
                guard let url = URL(string: value), url.scheme == "https", url.user == nil, url.password == nil,
                      url.host?.lowercased().hasSuffix(".doubanio.com") == true else { return nil }
                return url
            }
            return Item(id: id, title: title, year: year.flatMap { (1800...2200).contains($0) ? $0 : nil },
                        rating: score.flatMap { $0.isFinite && $0 > 0 && $0 <= 10 ? $0 : nil },
                        cover: address.flatMap { URL(string: $0) }, mediaType: kind == "movie" ? .movie : .tv,
                        subtitle: text("card_subtitle"), overview: text("comment"),
                        episodesInfo: text("episodes_info"), photos: photos)
        }
    }

    /// Douban names each season as its own title ("现在就出发 第四季", and for some shows the year: "我家那闺女2026");
    /// TMDB has one series with seasons. A film keeps its name ("银翼杀手2049").
    public static func searchTitle(_ item: Item) -> String {
        let title = item.title
        var pattern = #"\s*第[一二三四五六七八九十百零〇\d]+季$"#
        if item.mediaType == .tv { pattern = #"(\s*第[一二三四五六七八九十百零〇\d]+季|(?<=\D)\s*(19|20)\d\d)$"# }
        guard let range = title.range(of: pattern, options: .regularExpression), range.lowerBound > title.startIndex else { return title }
        return String(title[..<range.lowerBound])
    }

    /// The featured chart also uses this overflow-safe proximity test. An automatic
    /// detail route below needs *equal* years and does not use this looser test.
    static func nearbyYears(_ lhs: Int, _ rhs: Int) -> Bool {
        let (delta, overflow) = lhs.subtractingReportingOverflow(rhs)
        return !overflow && (-1...1).contains(delta)
    }

    public static func match(_ item: Item, in results: [TMDBMatch.SearchResult]) -> TMDBMatch.SearchResult? {
        let matches = matching(item, in: results) { ($0.id, $0.mediaType, $0.year, $0.name, $0.originalName) }
        return matches.count == 1 ? matches.first : nil
    }

    /// Multiple shelves may contain the same work. Two distinct IDs with equally
    /// good evidence are ambiguous; never break a tie using catalog rank.
    public static func catalogMatches(_ item: Item, in results: [TMDBCatalog.Item]) -> [TMDBCatalog.Item] {
        matching(item, in: results) { ($0.id, $0.mediaType, $0.year, $0.name, $0.originalName) }
    }

    private static func subtitleYear(_ subtitle: String) -> Int? {
        guard let field = subtitle.components(separatedBy: "/").first,
              let year = Int(field.trimmingCharacters(in: .whitespaces)), (1800...2200).contains(year) else { return nil }
        return year
    }

    private static func normalized(_ text: String) -> String {
        let key = text.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard key.range(of: #"\p{Han}"#, options: .regularExpression) != nil else { return key }
        return key.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? key
    }

    // Match only on the exact title (including the original title), year and
    // media kind. Neither the region nor the credits are identity requirements.
    // In particular, moving into detail must not perform a second lookup here.
    private static func matching<Value>(_ item: Item, in results: [Value],
                                        fields: (Value) -> (Int, TMDBMatch.MediaType, Int?, String, String?)) -> [Value] {
        guard let year = item.year, (1800...2200).contains(year) else { return [] }
        // Preserve season markers, digits, words and punctuation. searchTitle's
        // shortened query is not sufficient evidence for a detail route.
        let key = normalized(item.title)
        guard !key.isEmpty else { return [] }
        var seen = Set<Int>()
        return results.filter { value in
            let (id, type, candidateYear, name, original) = fields(value)
            guard id > 0, type == item.mediaType, candidateYear == year else { return false }
            guard normalized(name) == key || original.map(normalized) == key else { return false }
            return seen.insert(id).inserted
        }
    }
}
