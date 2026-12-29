import Foundation
import YingxiaFilmCore

/// On-device fallback only. Nothing here is a playback source or permission to
/// search one. Keep titles, not the user's incremental queries. Never use this
/// list as proof that an ambiguous title matches a particular work.
@MainActor final class FilmCatalogRecall {
    static let shared = FilmCatalogRecall()
    private var owner = ""
    private var titles: [TMDBCatalog.Item] = []
    private var details: [(date: Date, item: TMDBCatalog.Item, value: TMDBMatch.Details)] = []
    private var profiles: [TMDBCatalog.SearchPerson] = []

    private func prepare(_ scope: String) -> Bool {
        guard scope == FilmPeoplePool.scope else { return false }
        if scope != owner {
            owner = scope; titles = []; details = []; profiles = []
            titles = TMDBCatalog.cachedFeatured()?.items ?? []
        }
        return true
    }

    static let profilesChanged = Notification.Name("readcc.film.suggestions.available")
    func titleSnapshot(scope: String) -> [TMDBCatalog.Item] { prepare(scope) ? titles : [] }

    func remember(_ items: [TMDBCatalog.Item], scope: String) {
        guard !items.isEmpty, prepare(scope) else { return }
        var seen = Set<String>()
        var next: [TMDBCatalog.Item] = []
        for item in [Array(items.prefix(50)), titles].joined() where item.id > 0 && seen.insert(item.key).inserted {
            next.append(item)
            if next.count >= 320 { break }
        }
        titles = next
    }

    func remember(_ value: TMDBMatch.Details, for item: TMDBCatalog.Item, scope: String) {
        guard value.id == item.id, value.mediaType == item.mediaType, prepare(scope) else { return }
        remember([item], scope: scope)
        details.removeAll { $0.item.key == item.key }
        details.insert((Date(), item, value), at: 0)
        if details.count > 12 { details.removeLast() }
        rememberPeople(TMDBCatalog.castSuggestions(value, work: item), scope: scope)
    }

    func recentDetails(_ item: TMDBCatalog.Item, scope: String) -> TMDBMatch.Details? {
        guard prepare(scope) else { return nil }
        return details.first { $0.item.key == item.key && (0.0..<1800.0).contains(Date().timeIntervalSince($0.date)) }?.value
    }

    func rememberPeople(_ people: [TMDBCatalog.SearchPerson], scope: String) {
        guard !people.isEmpty, prepare(scope) else { return }
        var seen = Set<Int>()
        profiles = Array((Array(people.prefix(40)) + profiles).filter {
            $0.id > 0 && !$0.name.isEmpty && seen.insert($0.id).inserted
        }.prefix(80))
        if !profiles.isEmpty { NotificationCenter.default.post(name: Self.profilesChanged, object: self) }
    }
    func people(scope: String) -> [TMDBCatalog.SearchPerson] { prepare(scope) ? profiles : [] }

    func local(_ request: DiscoverSearchRequest, opened: [FilmSearchRecent], scope: String)
        -> [TMDBCatalog.SearchKind: DiscoverSearchGroup] {
        guard request.recentLanding, !request.keyword.isEmpty, prepare(scope) else { return [:] }
        return Self.match(request, opened: opened, titles: titles, people: profiles)
    }

    nonisolated static func match(_ request: DiscoverSearchRequest, opened: [FilmSearchRecent],
                                  titles: [TMDBCatalog.Item], people: [TMDBCatalog.SearchPerson])
        -> [TMDBCatalog.SearchKind: DiscoverSearchGroup] {
        let needle = FilmTitlePolicy.normalized(request.keyword)
        guard !needle.isEmpty else { return [:] }
        var groups: [TMDBCatalog.SearchKind: DiscoverSearchGroup] = [:]
        var seen = Set<String>()
        for entry in [opened, titles.map(FilmSearchRecent.title), people.map(FilmSearchRecent.person)].joined() {
            switch entry {
            case .title(let item):
                let kind: TMDBCatalog.SearchKind = item.mediaType == .tv ? .tv : .movie
                guard request.accepts(item, in: kind), !seen.contains(entry.key) else { continue }
                let name = FilmTitlePolicy.normalized(item.name), original = FilmTitlePolicy.normalized(item.originalName)
                guard name.contains(needle) || original.contains(needle) else { continue }
                seen.insert(entry.key)
                if name == needle || original == needle { groups[kind, default: .init()].items.insert(item, at: 0) }
                else if (groups[kind]?.count ?? 0) < 12 { groups[kind, default: .init()].items.append(item) }
            case .person(let person):
                guard request.filter == nil, person.id > 0, FilmTitlePolicy.normalized(person.name).contains(needle),
                      seen.insert(entry.key).inserted, (groups[.person]?.count ?? 0) < 12 else { continue }
                groups[.person, default: .init()].people.append(person)
            }
        }
        return groups
    }
}
