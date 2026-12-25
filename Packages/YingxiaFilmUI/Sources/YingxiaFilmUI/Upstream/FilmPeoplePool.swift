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

/// A bounded, in-memory cache for recommendation pages only. A short tab switch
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

    func pages(feed: Feed, scope: String) async throws -> [Page] {
        try Task.checkCancellation()
        try prepare(scope)
        if let entry = cache[feed], Date().timeIntervalSince(entry.date) < 900 { return entry.pages }
        if let request = requests[feed] { return try await request.task.value }
        let id = UUID()
        let task = Task { () throws -> [Page] in
            guard !Task.isCancelled, scope == Self.scope else { throw CancellationError() }
            let first = try await TMDBCatalog.search(kind: .person, feed: feed)
            var pages = [first]
            if first.totalPages > 1, first.page == 1, !Task.isCancelled, scope == Self.scope,
               let next = try? await TMDBCatalog.search(kind: .person, page: 2, feed: feed), next.page == 2 {
                pages.append(next)
            }
            guard !Task.isCancelled, scope == Self.scope else { throw CancellationError() }
            return pages
        }
        requests[feed] = (id, task)
        defer { if requests[feed]?.id == id { requests[feed] = nil } }
        let result = try await task.value
        guard requests[feed]?.id == id, scope == Self.scope else { throw CancellationError() }
        if result.contains(where: { $0.people.contains(where: { $0.id > 0 && !$0.name.isEmpty }) }) {
            cache[feed] = (Date(), result)
        }
        return result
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
