import Foundation
import YingxiaFilmCore

/// Draw only at an entry boundary, never from body. Mix the pages instead of
/// always taking the first four most popular names. Neither language nor origin
/// is a proxy for birthplace. The previous front row goes to the back.
struct FilmPeopleRotation {
    private var previous: [Int] = []

    mutating func draw<Person: Identifiable>(_ pages: [[Person]], profile: KeyPath<Person, URL?>) -> [Person] where Person.ID == Int {
        var seen = Set<Int>()
        let buckets = pages.map { page in
            page.filter { $0.id > 0 && seen.insert($0.id).inserted }.shuffled()
        }
        var fresh: [Person] = [], other: [Person] = [], recent: [Person] = []
        for index in 0..<(buckets.map(\.count).max() ?? 0) {
            for bucket in buckets where index < bucket.count {
                let value = bucket[index]
                if previous.contains(value.id) { recent.append(value) }
                else if value[keyPath: profile] == nil { other.append(value) }
                else { fresh.append(value) }
            }
        }
        var result = fresh + other + recent
        if result.count > 1, result.first?.id == previous.first { result.swapAt(0, 1) }
        previous = result.prefix(min(5, max(1, result.count / 2))).map(\.id)
        return result
    }
}

/// Only public requests can be hedged. A missing or incomplete result is not
/// decisive. Both branches are cancellable children, never orphan retries.
enum FilmCatalogRace {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 18
        config.httpMaximumConnectionsPerHost = 4
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private enum Reply<Value: Sendable>: Sendable {
        case rows(Value, Bool)
        case failed(Error)
    }

    static func first<Value: Sendable>(delay: UInt64 = 950_000_000,
        primary: @escaping @Sendable () async throws -> Value,
        alternate: @escaping @Sendable () async throws -> Value,
        hasRows: @escaping @Sendable (Value) -> Bool = { _ in true },
        preferFailure: @escaping @Sendable (Error) -> Bool = { _ in false },
        useful: @escaping @Sendable (Value) -> Bool,
        combine: @escaping @Sendable (Value, Value) -> Value) async throws -> Value {
        try Task.checkCancellation()
        return try await withThrowingTaskGroup(of: Reply<Value>.self) { group in
            defer { group.cancelAll() }
            for backup in [false, true] {
                group.addTask {
                    if backup { try await Task.sleep(nanoseconds: delay) }
                    try Task.checkCancellation()
                    do {
                        let run = backup ? alternate : primary
                        return .rows(try await run(), backup)
                    } catch { return .failed(error) }
                }
            }
            var partial: Value?
            var fault: Error?
            while let event = try await group.next() {
                try Task.checkCancellation()
                switch event {
                case .rows(let value, let backup):
                    if useful(value) {
                        if let partial { return backup ? combine(partial, value) : combine(value, partial) }
                        return value
                    }
                    if let old = partial { partial = backup ? combine(old, value) : combine(value, old) }
                    else { partial = value }
                case .failed(let error):
                    guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                    // A timeout racing a missing route must not make chart
                    // recovery depend on which connection failed first.
                    if fault == nil || preferFailure(error) { fault = error }
                }
            }
            // Only unused rows remain here: a useful exact result already won.
            // Do not let unrelated rows mask the chart's missing-route recovery.
            if let fault, preferFailure(fault) { throw fault }
            if let partial, fault == nil || hasRows(partial) { return partial }
            throw fault ?? URLError(.cannotParseResponse)
        }
    }
}

/// Coalesce requests for the first page, not the entire rail. A short tab switch
/// shares the same finite request; it does not spawn another profile fan-out.
@MainActor final class FilmPeoplePool {
    static let shared = FilmPeoplePool()
    static var scope: String { TMDBServiceSettings.identity + "|" + TMDBMatch.language }
    typealias Page = TMDBCatalog.SearchPage
    typealias Feed = TMDBCatalog.SearchFeed
    enum Rail: Hashable { case home, search(Feed) }
    private var rotations: [Rail: FilmPeopleRotation] = [:]
    private var cache: [Feed: (date: Date, pages: [Page])] = [:]
    private var requests: [Feed: (id: UUID, task: Task<[Page], Error>)] = [:]
    private var owner = ""

    private func prepare(_ scope: String) throws {
        guard scope == Self.scope else { throw CancellationError() }
        if owner != scope {
            for request in requests.values { request.task.cancel() }
            owner = scope; cache.removeAll(); rotations.removeAll(); requests.removeAll()
        }
    }

    private struct Snapshot: Codable {
        let scope: String
        let date: Date
        let page: Page
    }
    private let snapshotKey = "local.film.people.lastSuccess.v1"

    // A bounded public recommendation rail only, never a query, custom service
    // URL, private image URL or credential. Older recommendations can survive
    // an outage but are never given a new timestamp when read.
    private func persist(_ page: Page, scope: String) {
        guard scope == Self.scope, scope.hasPrefix("builtin|") else { return }
        let people = page.people.prefix(32).filter { person in
            let urls = [person.profile] + person.works.flatMap { [$0.poster, $0.backdrop] }
            return person.id > 0 && !person.name.isEmpty && urls.compactMap { $0 }.allSatisfy { url in
                url.scheme == "https" && ["image.tmdb.org", "images.tmdb.org"].contains(url.host?.lowercased() ?? "")
                && url.user == nil && url.password == nil && url.port == nil && url.query == nil && url.fragment == nil
            }
        }
        guard !people.isEmpty else { return }
        let value = Snapshot(scope: scope, date: Date(), page: TMDBCatalog.suggestedPage(people))
        guard let data = try? JSONEncoder().encode(value), data.count <= 384 * 1024 else { return }
        YingxiaFilmStorage.defaults.set(data, forKey: snapshotKey)
    }

    func preview(feed: Feed, scope: String) -> [Page] {
        do { try prepare(scope) } catch { return [] }
        if let current = cache[feed], (0.0..<900.0).contains(Date().timeIntervalSince(current.date)) { return current.pages }
        var people = FilmCatalogRecall.shared.people(scope: scope)
        if scope.hasPrefix("builtin|"), let data = YingxiaFilmStorage.defaults.data(forKey: snapshotKey),
           data.count <= 384 * 1024, let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
           snapshot.scope == scope, (0.0..<604_800.0).contains(Date().timeIntervalSince(snapshot.date)) {
            people = snapshot.page.people + people
        }
        return people.isEmpty ? [] : [TMDBCatalog.suggestedPage(people)]
    }

    func pages(feed: Feed, scope: String) async throws -> [Page] {
        try Task.checkCancellation()
        try prepare(scope)
        if let entry = cache[feed], (0.0..<900.0).contains(Date().timeIntervalSince(entry.date)) { return entry.pages }
        if let request = requests[feed] { return try await request.task.value }
        let fallback: Feed = feed == .week ? .popular : .week
        let global = scope.hasPrefix("builtin|") && (feed == .week || feed == .popular)
        // Home and search may be opened while the same global recommendations
        // are in flight. Do not fork a second pair or attach another feed's cursor.
        if global, let shared = requests[fallback] {
            let pages = try await shared.task.value
            try Task.checkCancellation()
            guard scope == Self.scope else { throw CancellationError() }
            return [TMDBCatalog.suggestedPage(pages.flatMap(\.people))]
        }
        let id = UUID()
        let cold = preview(feed: feed, scope: scope).isEmpty
        let task = Task { () throws -> [Page] in
            guard !Task.isCancelled, scope == Self.scope else { throw CancellationError() }
            if global && cold {
                let page = try await FilmCatalogRace.first(primary: {
                    try await Self.globalPage(feed, scope: scope)
                }, alternate: {
                    let other = try await Self.globalPage(fallback, scope: scope)
                    return TMDBCatalog.suggestedPage(other.people)
                }, useful: { !$0.people.isEmpty }, combine: { a, b in a.people.isEmpty ? b : a })
                return [page]
            }
            do {
                let first = try await TMDBCatalog.search(kind: .person, feed: feed)
                guard first.page == 1, first.people.contains(where: { $0.id > 0 && !$0.name.isEmpty }) else {
                    throw URLError(.cannotParseResponse)
                }
                return [first]
            } catch {
                guard cold, !Task.isCancelled, scope == Self.scope, TMDBCatalog.canRecoverTitleSearch(error),
                      self.preview(feed: feed, scope: scope).isEmpty else { throw error }
                let page = try await TMDBCatalog.search(kind: .person, feed: fallback)
                guard page.page == 1, !page.people.isEmpty else { throw error }
                return [TMDBCatalog.suggestedPage(page.people)]
            }
        }
        requests[feed] = (id, task)
        defer { if requests[feed]?.id == id { requests[feed] = nil } }
        let result = try await task.value
        guard requests[feed]?.id == id, scope == Self.scope else { throw CancellationError() }
        if let first = result.first {
            cache[feed] = (Date(), result)
            FilmCatalogRecall.shared.rememberPeople(first.people, scope: scope)
            persist(first, scope: scope)
        }
        // Page 2 is requested by DiscoverSearchModel.more on demand, never on
        // the critical path of an empty search or while typing a title.
        return result
    }

    private static func globalPage(_ feed: Feed, scope: String) async throws -> Page {
        guard scope == Self.scope else { throw CancellationError() }
        let page = try await TMDBCatalog.search(kind: .person, feed: feed, session: FilmCatalogRace.session)
        try Task.checkCancellation()
        guard scope == Self.scope else { throw CancellationError() }
        guard page.page == 1, page.people.contains(where: { $0.id > 0 && !$0.name.isEmpty }) else {
            throw URLError(.cannotParseResponse)
        }
        return page
    }

    func home(_ pages: [Page], popular: [TMDBCatalog.Person]) -> [FilmPeopleProfile] {
        var buckets = pages.map { $0.people.map(FilmPeopleProfile.init) }
        buckets.append(popular.map(FilmPeopleProfile.init))
        let candidates = buckets.map { $0.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        return rotations[.home, default: FilmPeopleRotation()].draw(candidates, profile: \.profile)
    }

    func draw(_ pages: [Page], rail: Rail) -> [TMDBCatalog.SearchPerson] {
        let candidates = pages.map { page in page.people.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        return rotations[rail, default: FilmPeopleRotation()].draw(candidates, profile: \.profile)
    }
}

/// The home collections and catalog search endpoints use distinct Core types.
struct FilmPeopleProfile: Identifiable {
    let id: Int
    let name: String
    let profile: URL?
    let works: [TMDBCatalog.Item]

    init(_ person: TMDBCatalog.Person) {
        id = person.id; name = person.name; profile = person.profile; works = person.works
    }
    init(_ person: TMDBCatalog.SearchPerson) {
        id = person.id; name = person.name; profile = person.profile; works = person.works
    }
}
