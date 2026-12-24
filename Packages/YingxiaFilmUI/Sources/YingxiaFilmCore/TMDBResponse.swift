import Foundation

/// Keep identity mandatory, but don't lose a title, page or person to a missing
/// enrichment field or one malformed element (including older Worker replies).
private struct Field: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init(stringLiteral value: String) { stringValue = value }
    init?(intValue: Int) { return nil }
}

struct TMDBRow<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

private extension KeyedDecodingContainer where Key == Field {
    func field<T: Decodable>(_ key: Field) -> T? { try? decode(T.self, forKey: key) }
    func text(_ key: Field) -> String {
        (field(key) as String? ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func number(_ key: Field) -> Int? { field(key) ?? Int(text(key)) }
    func positiveID() throws -> Int {
        guard let id = number("id"), id > 0 else { throw URLError(.cannotParseResponse) }
        return id
    }
    func title() throws -> String {
        let name = text("name").isEmpty ? text("originalName") : text("name")
        guard !name.isEmpty else { throw URLError(.cannotParseResponse) }
        return name
    }
    func rows<T: Decodable>(_ key: Field) -> [T]? {
        (try? decode([TMDBRow<T>].self, forKey: key))?.compactMap(\.value)
    }
}

extension TMDBMatch.SearchResult {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        id = try c.positiveID(); name = try c.title()
        mediaType = try c.decode(TMDBMatch.MediaType.self, forKey: "mediaType")
        originalName = c.field("originalName"); year = c.number("year")
        poster = c.field("poster"); backdrop = c.field("backdrop"); overview = c.field("overview")
        sources = c.number("sources") ?? 0
    }
}

extension TMDBCatalog.Item {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        let title = try c.title()
        let date: String? = c.field("date")
        self.init(id: try c.positiveID(), mediaType: try c.decode(TMDBMatch.MediaType.self, forKey: "mediaType"),
                  name: title, originalName: c.field("originalName") ?? title,
                  year: c.number("year") ?? date.flatMap { Int($0.prefix(4)) }, overview: c.text("overview"),
                  poster: c.field("poster"), backdrop: c.field("backdrop"), rating: c.field("rating"),
                  genreIDs: c.rows("genreIDs") ?? [], date: date)
    }
}

extension TMDBCatalog.SearchPerson {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        id = try c.positiveID(); name = try c.title(); profile = c.field("profile")
        department = c.field("department"); works = c.rows("works") ?? []
    }
}

extension TMDBCatalog.SearchPage {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        let titles: [TMDBCatalog.Item]? = c.rows("items")
        let persons: [TMDBCatalog.SearchPerson]? = c.rows("people")
        let terms: [TMDBCatalog.Keyword]? = c.rows("keywords")
        guard titles != nil || persons != nil || terms != nil else { throw URLError(.cannotParseResponse) }
        items = titles ?? []; people = persons ?? []; keywords = terms ?? []
        let decodedPage = max(1, c.number("page") ?? 1)
        page = decodedPage; totalPages = min(500, c.number("totalPages") ?? decodedPage)
    }
}

extension TMDBCatalog.PersonProfile {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        id = try c.positiveID(); name = try c.title(); profile = c.field("profile")
        birthday = c.field("birthday"); biography = c.text("biography"); birthplace = c.text("birthplace")
        department = c.text("department"); instagram = c.field("instagram"); works = c.rows("works") ?? []
    }
}

extension TMDBMatch.Details {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        let decodedName = try c.title()
        id = try c.positiveID(); name = decodedName
        mediaType = try c.decode(TMDBMatch.MediaType.self, forKey: "mediaType")
        originalName = c.field("originalName") ?? decodedName
        year = c.number("year"); date = c.field("date")
        tagline = c.text("tagline"); overview = c.text("overview")
        genres = c.rows("genres") ?? []; genreItems = c.rows("genreItems")
        runtime = c.field("runtime"); rating = c.field("rating"); voteCount = c.number("voteCount") ?? 0
        countries = c.rows("countries") ?? []; status = c.field("status")
        poster = c.field("poster"); backdrop = c.field("backdrop"); logo = c.field("logo")
        heroPoster = c.field("heroPoster"); trailer = c.field("trailer")
        stills = c.rows("stills"); studios = c.rows("studios")
        cast = c.rows("cast") ?? []; crew = c.rows("crew") ?? []; networks = c.rows("networks") ?? []
        seasons = c.rows("seasons") ?? []; season = c.field("season")
        recommendations = c.rows("recommendations")
        let address: URL? = c.field("link")
        if let address, address.scheme == "https", address.host != nil { link = address }
        else { link = URL(string: "https://www.themoviedb.org/\(mediaType.rawValue)/\(id)")! }
        originalLanguage = c.field("originalLanguage"); episodeCount = c.number("episodeCount")
        posters = c.rows("posters"); broadcastNetworks = c.rows("broadcastNetworks")
        nextEpisode = c.field("nextEpisode")
    }
}

extension TMDBMatch.Season {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        guard let index = c.number("number"), index >= 0 else { throw URLError(.cannotParseResponse) }
        number = index; name = c.text("name"); overview = c.text("overview")
        poster = c.field("poster"); year = c.number("year"); episodes = c.rows("episodes") ?? []
    }
}

extension TMDBMatch.EpisodeInfo {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Field.self)
        guard let index = c.number("number"), index > 0 else { throw URLError(.cannotParseResponse) }
        number = index; name = c.text("name"); overview = c.text("overview")
        still = c.field("still"); airDate = c.field("airDate"); runtime = c.field("runtime"); rating = c.field("rating")
    }
}
