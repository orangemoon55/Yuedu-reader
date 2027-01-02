import Foundation

/// TMDB catalogs served by the same credential-holding Worker as title matching.
public enum TMDBCatalog {
    public enum Feed: String, Codable, CaseIterable, Sendable {
        case trending, movies, television, onTheAir, nowPlaying, upcoming, topMovies, topTelevision, animation, chinese, korean, variety
        case family, kids, netflix, disney, appleTV, hbo, warner, universal, paramount, sony
        /// Discover's featured carousel: IMDb's popular charts mixed with Douban's hot lists, as TMDB titles (#631).
        case featured
    }

    public struct Item: Codable, Hashable, Sendable, Identifiable {
        public let id: Int
        public let mediaType: TMDBMatch.MediaType
        public let name: String
        public let originalName: String
        public let year: Int?
        public let date: String?
        public let overview: String
        public let poster: URL?
        public let backdrop: URL?
        public let rating: Double?
        public let genreIDs: [Int]
        public var key: String { "\(mediaType.rawValue):\(id)" }

        public init(id: Int, mediaType: TMDBMatch.MediaType, name: String, originalName: String, year: Int?, overview: String,
                    poster: URL?, backdrop: URL?, rating: Double?, genreIDs: [Int], date: String? = nil) {
            self.id = id; self.mediaType = mediaType; self.name = name; self.originalName = originalName
            self.year = year; self.overview = overview; self.poster = poster; self.backdrop = backdrop
            self.rating = rating; self.genreIDs = genreIDs; self.date = date
        }
    }

    public struct Page: Codable, Sendable {
        public let items: [Item]
        public let page: Int
        public let totalPages: Int
        /// Local fetch time survives reuse by a new Home model. It is not part of the remote protocol.
        public var fetchedAt: Date? = nil
        private enum CodingKeys: String, CodingKey { case items, page, totalPages }
    }

    public struct Person: Codable, Sendable, Identifiable {
        public let id: Int
        public let name: String
        public let profile: URL?
        public let works: [Item]
    }

    public struct Brand: Codable, Sendable, Identifiable {
        public let feed: Feed
        public let name: String
        public let logo: URL?
        public var id: Feed { feed }
    }

    public struct Collections: Codable, Sendable {
        public let people: [Person]
        public let networks: [Brand]
        public let companies: [Brand]
    }

    public struct MainlandPeopleResolution: Sendable {
        public let people: [Person]
        public let lookupFailures: Int
    }

    private actor BirthplaceCache {
        private struct Entry { let birthplace: String; let expires: Date }
        private var entries: [String: Entry] = [:]
        func value(for key: String) -> (found: Bool, birthplace: String?) {
            guard let entry = entries[key], entry.expires > Date() else { entries[key] = nil; return (false, nil) }
            return (true, entry.birthplace)
        }
        func store(_ birthplace: String, for key: String) {
            entries = entries.filter { $0.value.expires > Date() }
            if entries.count >= 256 { entries.removeAll(keepingCapacity: true) }
            entries[key] = Entry(birthplace: birthplace, expires: Date().addingTimeInterval(86_400))
        }
    }
    private static let birthplaceCache = BirthplaceCache()

    public static func collections(language: String = TMDBMatch.language, session: URLSession = .shared) async throws -> Collections {
        let collections: Collections
        if let custom = TMDBServiceSettings.load().custom {
            collections = try await CustomTMDBService.collections(language: language, config: custom, session: session)
        } else {
            var parts = URLComponents(url: TMDBMatch.base.appending(path: "catalog/collections"), resolvingAgainstBaseURL: false)!
            parts.queryItems = [URLQueryItem(name: "language", value: language)]
            let (data, response) = try await session.data(from: parts.url!)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            collections = try JSONDecoder().decode(Collections.self, from: data)
        }
        return collections
    }

    /// Resolve a small popular-person candidate set. Results preserve the service's order;
    /// failed profile requests are distinguished from confirmed non-mainland results.
    public static func resolveMainlandPeople(_ people: [Person], language: String = TMDBMatch.language,
                                             session: URLSession = .shared) async -> MainlandPeopleResolution {
        let candidates = Array(people.prefix(12))
        guard !candidates.isEmpty else { return MainlandPeopleResolution(people: [], lookupFailures: 0) }
        let settings = TMDBServiceSettings.load()
        let service = settings.serviceIdentity + "|" + language
        let birthplaces = await withTaskGroup(of: (Int, String?, Bool).self) { group in
            var iterator = candidates.makeIterator()
            for _ in 0..<min(4, candidates.count) {
                guard !Task.isCancelled, let candidate = iterator.next() else { break }
                group.addTask { await fetchBirthplace(candidate.id, settings: settings, service: service, language: language, session: session) }
            }
            var results: [Int: String] = [:]
            var failures = 0
            while let (id, place, succeeded) = await group.next() {
                guard !Task.isCancelled else { group.cancelAll(); break }
                if succeeded, let place { results[id] = place } else { failures += 1 }
                guard !Task.isCancelled else { group.cancelAll(); break }
                if let candidate = iterator.next() {
                    group.addTask { await fetchBirthplace(candidate.id, settings: settings, service: service, language: language, session: session) }
                }
            }
            return (results, failures)
        }
        return MainlandPeopleResolution(people: TMDBDomesticPeoplePolicy.filter(candidates, birthplaces: birthplaces.0),
                                        lookupFailures: birthplaces.1)
    }

    private static func fetchBirthplace(_ id: Int, settings: TMDBServiceSettings, service: String, language: String,
                                        session: URLSession) async -> (Int, String?, Bool) {
        guard !Task.isCancelled else { return (id, nil, false) }
        let key = "\(service)|person|\(id)"
        let cached = await birthplaceCache.value(for: key)
        guard !Task.isCancelled else { return (id, nil, false) }
        if cached.found { return (id, cached.birthplace, true) }
        do {
            try Task.checkCancellation()
            let birthplace: String
            if let custom = settings.custom {
                birthplace = try await CustomTMDBService.birthplace(id, language: language, config: custom, session: session)
            } else {
                let profile = try await TMDBCatalog.builtInPerson(id, language: language, session: session, timeoutInterval: 8)
                birthplace = profile.birthplace
            }
            try Task.checkCancellation()
            await birthplaceCache.store(birthplace, for: key)
            return (id, birthplace, true)
        } catch {
            return (id, nil, false)
        }
    }


    public static func page(_ feed: Feed, page: Int = 1, language: String = TMDBMatch.language, session: URLSession = .shared,
                            refresh: Bool = false, expectedService: String? = nil) async throws -> Page {
        let settings = try TMDBServiceSettings.load(expectedService: expectedService)
        if feed == .featured { return try await FeaturedCatalog.page(language: language, session: session, refresh: refresh) }
        if let custom = settings.custom {
            return try await CustomTMDBService.page(feed, page: page, language: language, config: custom, session: session, refresh: refresh)
        }
        return try await builtinPage(feed, page: page, language: language, session: session, refresh: refresh)
    }

    static func builtinPage(_ feed: Feed, page: Int, language: String, session: URLSession, refresh: Bool = false) async throws -> Page {
        var parts = URLComponents(url: TMDBMatch.base.appending(path: "catalog"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "feed", value: feed.rawValue), URLQueryItem(name: "page", value: String(page)),
                            URLQueryItem(name: "language", value: language)]
        var request = URLRequest(url: parts.url!, timeoutInterval: feed == .featured ? 8 : 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = refresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
        if refresh { request.setValue("no-cache", forHTTPHeaderField: "Cache-Control") }
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            // A failed /catalog response must not outlive a manual retry.
            session.configuration.urlCache?.removeCachedResponse(for: request)
            throw TMDBMatch.Failure(code: "http", message: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        guard data.count <= 12 * 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
        return try JSONDecoder().decode(Page.self, from: data)
    }
}
