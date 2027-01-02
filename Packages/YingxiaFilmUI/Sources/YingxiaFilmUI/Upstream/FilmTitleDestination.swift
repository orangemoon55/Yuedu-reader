import SwiftUI
import Perception
import YingxiaFilmCore

/// One destination for library, chart, and Douban entries. A site video id is
/// never a TMDB id. A ranking provider never becomes a playback provider.
struct FilmTitleDestination: View {
    let video: Video
    let douban: DoubanCatalog.Item?
    let known: [TMDBCatalog.Item]
    let seed: LocalFilmSourceOption?
    @State private var match: TMDBCatalog.Item?
    @State private var resolving = true
    @State private var attempt = UUID()
    let direct: FilmSourceContext?
    let alternate: String?
    let season: Int?
    let lookup: FilmLookupName
    @Environment(\.isLocalPageActive) private var active
    @State private var visible = false
    @State private var selecting = false
    @State private var selectedSeason: Int?
    @State private var matchIssue: String?
    @State private var candidates: [TMDBCatalog.Item] = []
    @State private var rejected = false
    @State private var refresh = false
    @State private var automatic = false
    @State private var pendingSave: (identity: FilmDetailIdentity, ticket: MediaCache.Ticket)?
    private let knownScope: String?

    init(douban item: DoubanCatalog.Item, known: [TMDBCatalog.Item], knownScope: String) {
        douban = item; self.known = known; self.knownScope = knownScope; seed = nil
        direct = nil; alternate = nil; season = nil
        let listing = Video(id: item.id, name: item.title, poster: item.cover, year: item.year.map(String.init),
                      remarks: item.episodesInfo, synopsis: item.overview)
        video = listing; lookup = FilmLookupName(listing)
    }
    init(video: Video, client: CatalogClient? = nil, direct: FilmSourceContext? = nil,
         alternate: String? = nil, season: Int? = nil) {
        self.direct = direct; self.alternate = alternate; self.season = season
        lookup = FilmLookupName(direct?.preloaded ?? video)
        self.video = video; known = []; knownScope = nil; douban = nil
        seed = client.map { LocalFilmSourceOption(id: SearchVideoResult(site: $0.site, video: video).id,
            video: video, site: $0.site, origin: $0.origin, jarURL: $0.jarURL) }
    }
    private var media: TMDBMatch.MediaType? {
        if let douban { return douban.mediaType }
        if let type = lookup.kind { return type }
        let category = String((video.category ?? "").prefix(256)).lowercased()
        let tv = ["剧集", "连续剧", "电视剧", "国产剧", "美剧", "韩剧", "日剧", "港剧", "综艺", "番剧", "series", "tv"].contains { category.contains($0) }
        let movie = ["电影", "電影", "movie", "film"].contains { category.contains($0) }
        return tv == movie ? nil : tv ? .tv : .movie
    }
    private var year: Int? {
        if let douban { return douban.year }
        return lookup.year
    }
    private var matchKey: String? {
        if let douban, !douban.id.isEmpty {
            return TMDBMatchStore.key(source: "douban:" + douban.mediaType.rawValue, video: douban.id)
        }
        guard let seed else { return nil }
        let source = PosterPresentation.matchSourceIdentity(origin: seed.origin, sourceKey: seed.site.sourceKey)
        return TMDBMatchStore.key(source: source, video: video.id)
    }
    private var identity: FilmDetailIdentity? {
        guard let key = matchKey, !term.isEmpty else { return nil }
        return FilmDetailIdentity(service: TMDBServiceSettings.identity, language: TMDBMatch.language,
                                  source: key, title: FilmTitlePolicy.normalized(term), year: year,
                                  kind: media, season: season ?? lookup.season)
    }
    private var term: String {
        if let douban { return FilmLookupName.clean(douban.title).isEmpty ? "" : String(douban.title.prefix(200)) }
        return lookup.query
    }
    private var opening: Int? { selectedSeason ?? season ?? lookup.season }
    var body: some View {
        WithPerceptionTracking {
            // Keep the same scroll view and actual file owner during metadata lookup,
            // including offline, ambiguity and retry. Nil is NOT a fabricated TMDB ID.
            DiscoverDetailView(item: match, openingSeason: opening, initialSource: seed,
                               direct: direct, rematch: { showPicker() },
                               listing: FilmDetailListing(video: video, chart: douban, query: term,
                                   year: year, kind: media, resolving: resolving,
                                   issue: matchIssue, rejected: rejected, choices: candidates.count,
                                   retry: { restart(force: true) }, automatic: automatic, refresh: refresh,
                                   validated: { [attempt] item in await saveValidated(item, generation: attempt) }))
            .onAppear { visible = true }
            .onDisappear { visible = false }
            .preference(key: FilmDetailChromeKey.self, value: visible && active)
            .task(id: active && visible && resolving ? attempt : nil) {
                guard active, visible, resolving, !Task.isCancelled else { return }
                await resolve()
            }
            .sheet(isPresented: $selecting) {
                FilmTitlePicker(initial: term, candidates: candidates) { title in
                    guard active, title.id > 0 else { return }
                    attempt = UUID(); resolving = false; rejected = false; matchIssue = nil
                    automatic = false; pendingSave = nil; refresh = false
                    let chosenSeason = title.mediaType == .tv ? season ?? lookup.season : nil
                    selectedSeason = chosenSeason; match = title; selecting = false
                    if let key = matchKey {
                        Task { await TMDBMatchStore.shared.choose(.work(title.mediaType, title.id, season: chosenSeason), for: key) }
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in restart() }
            .accessibilityIdentifier("film.title.destination")
        }
    }
    private func showPicker() {
        attempt = UUID(); resolving = false; selecting = true
    }
    private func restart(force: Bool = false) {
        match = nil; selectedSeason = nil; selecting = false; candidates = []
        refresh = force; automatic = false; pendingSave = nil
        rejected = false; resolving = true; matchIssue = nil; attempt = UUID()
    }

    // Search proves a unique candidate, not that its details exist. Persist a
    // new automatic mapping only after this generation's verified detail GET.
    private func saveValidated(_ item: TMDBCatalog.Item, generation: UUID) async {
        guard !Task.isCancelled, generation == attempt, automatic, match?.key == item.key,
              let pendingSave, pendingSave.identity.key == identity?.key else { return }
        self.pendingSave = nil
        await pendingSave.identity.save(item, ticket: pendingSave.ticket)
    }

    private func resolve() async {
        let generation = attempt, service = TMDBServiceSettings.identity
        let lookupKey = identity, ticket = MediaCache.shared.ticket()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 20
        let customSession = service == "builtin" ? nil : URLSession(configuration: config)
        let session = customSession ?? FilmCatalogRace.session
        defer { customSession?.invalidateAndCancel() }
        var found: TMDBCatalog.Item?
        var rows: [TMDBCatalog.Item] = []
        var preferred = direct?.hint.flatMap { $0.id > 0 ? $0 : nil }
        var denied = false, issue: String?
        if let key = matchKey, let choice = await TMDBMatchStore.shared.choice(for: key) {
            switch choice {
            case .none: denied = true
            case let .work(kind, id, number): preferred = MediaMetadataHint(id: id, mediaType: kind, season: number)
            }
        }
        guard !Task.isCancelled, generation == attempt, service == TMDBServiceSettings.identity else { return }
        // A retry may bypass an automatic link, never a correction, exclusion or source hint.
        let mayMatch = !denied && preferred == nil
        if mayMatch, !refresh, douban == nil || year != nil, let lookupKey {
            preferred = await lookupKey.read()
        }
        guard active, visible, !Task.isCancelled, generation == attempt, service == TMDBServiceSettings.identity else { return }
        do {
            if !denied, let hint = preferred, hint.id > 0 {
                // Load details by an actual TMDB identity, not a guessed search result.
                found = TMDBCatalog.Item(id: hint.id, mediaType: hint.mediaType, name: term.isEmpty ? video.name : term,
                    originalName: "", year: nil, overview: "", poster: hint.posterHeaders?.isEmpty == false ? nil : hint.poster,
                    backdrop: nil, rating: nil, genreIDs: [])
            } else if !denied {
                var tried = Set<String>()
                // Only shorten the query, never the evidence used to confirm a chart hit.
                let other = douban.map { DoubanCatalog.searchTitle($0) } ?? alternate ?? ""
                for title in [term, FilmLookupName.clean(other)] where !title.isEmpty && tried.insert(title).inserted {
                    try Task.checkCancellation()
                    guard service == TMDBServiceSettings.identity else { return }
                    do {
                        let result = try await resolveTitle(title, session: session, service: service)
                        found = result.0; rows += result.1; issue = nil
                        if found != nil || (douban != nil && !rows.isEmpty) { break }
                    } catch {
                        guard service == "builtin", TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                        issue = FilmQueryStatus.message(error)
                    }
                }
            }
        } catch { issue = FilmQueryStatus.message(error) }
        if let note = issue { issue = "匹配失败 · " + note }
        guard active, visible, !Task.isCancelled, generation == attempt, service == TMDBServiceSettings.identity else { return }
        automatic = mayMatch && found != nil
        if automatic, preferred == nil, let lookupKey {
            pendingSave = (lookupKey, ticket)
        } else { pendingSave = nil }
        var seen = Set<String>()
        candidates = rows.filter { seen.insert($0.key).inserted }; rejected = denied; matchIssue = issue
        selectedSeason = preferred?.season; match = found; resolving = false
    }
    private func resolveTitle(_ title: String, session: URLSession, service: String) async throws
        -> (TMDBCatalog.Item?, [TMDBCatalog.Item]) {
        func check() throws {
            try Task.checkCancellation()
            guard service == TMDBServiceSettings.identity else { throw CancellationError() }
        }
        try check()
        let scope = FilmPeoplePool.scope
        var rows = [TMDBCatalog.Item]()
        // The chart may outlive a service change; never use its old model's
        // shelf as evidence for a new service. Include concurrent shelf loads.
        func snapshot() -> [TMDBCatalog.Item] {
            (knownScope == scope ? known : []) + FilmCatalogRecall.shared.titleSnapshot(scope: scope)
        }
        var shelf = snapshot()
        let local = douban.map { DoubanCatalog.catalogMatches($0, in: shelf) } ?? []
        // A failed connection cannot negate a unique exact match already on the shelf.
        // Preserve ambiguity if two different IDs fit the same year, kind and name.
        if local.count > 1 { return (nil, local) }
        // Give the inexpensive endpoint a head start. Only an identified kind
        // on the built-in catalog may issue a delayed, same-service second GET.
        // Do not let a custom endpoint's query escape to the built-in service.
        if service == "builtin", let kind = media {
            let wantedYear = year, entry = douban
            do {
                rows = try await FilmCatalogRace.first(primary: {
                    guard service == TMDBServiceSettings.identity else { throw CancellationError() }
                    let hits = try await TMDBMatch.search(title, language: "zh-CN", session: session, expectedService: service)
                    return hits.map(\.catalogItem)
                }, alternate: {
                    guard service == TMDBServiceSettings.identity else { throw CancellationError() }
                    let page = try await TMDBCatalog.search(query: title, kind: kind == .movie ? .movie : .tv,
                                                            language: "zh-CN", session: session, expectedService: service)
                    guard page.page == 1, page.items.allSatisfy({ $0.mediaType == kind }) else {
                        throw URLError(.cannotParseResponse)
                    }
                    return page.items
                }, hasRows: { !$0.isEmpty }, preferFailure: { error in
                    entry != nil && FilmSearchRecovery.missingRoute(error)
                }, useful: { values in
                    if let entry { return !DoubanCatalog.catalogMatches(entry, in: values).isEmpty }
                    return values.contains { row in
                        FilmTitlePolicy.accepts(title, year: wantedYear, kind: kind.rawValue, id: row.id,
                            name: row.name, original: row.originalName, candidateYear: row.year,
                            candidateKind: row.mediaType.rawValue)
                    }
                }, combine: { $0 + $1 })
            } catch {
                try check()
                guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                shelf += snapshot()
                let current = douban.map { DoubanCatalog.catalogMatches($0, in: shelf) } ?? []
                if !current.isEmpty {
                    rows = current
                } else {
                    guard let chart = douban, FilmSearchRecovery.missingRoute(error),
                          service == "builtin", title == term else { throw error }
                    let chartFeed = FilmSearchRecovery.feed(title, kind: kind)
                    return try await FilmSearchRecovery.chart(chart, error: error, shelf: shelf, check: check, firstPage: {
                        try await TMDBCatalog.page(chartFeed, page: 1, language: "zh-CN", session: session,
                                                   refresh: true, expectedService: service)
                    }, localized: {
                        let hits = try await TMDBMatch.alternateChartTitles(title, service: service, session: session)
                        return hits.map(\.catalogItem)
                    })
                }
            }
        } else {
            do {
                let more = try await TMDBMatch.search(title, language: "zh-CN", session: session, expectedService: service)
                rows = more.map(\.catalogItem)
            } catch {
                try check()
                guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                if media == nil {
                    if local.count == 1 { return (local.first, local) }
                    guard service == "builtin" else { throw error }
                    let fallback = try await FilmSearchRecovery.groups(title, service: service, session: session)
                    try check()
                    // A missing movie or TV half cannot establish uniqueness.
                    if !fallback.complete { return (nil, fallback.rows) }
                    rows = fallback.rows
                }
            }
            try check()
            if let kind = media, !rows.contains(where: { accepts($0, title: title) }) {
                do {
                    let page = try await TMDBCatalog.search(query: title, kind: kind == .movie ? .movie : .tv,
                                                            language: "zh-CN", session: session, expectedService: service)
                    rows += page.items
                } catch {
                    try check()
                    guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                    if rows.isEmpty { rows = local }
                    if rows.isEmpty { throw error }
                }
            }
        }
        try check()
        // A compact row may lack a year which the grouped row supplies.
        // Prefer fully matching evidence before collapsing duplicate work IDs.
        let exact = douban.map { DoubanCatalog.catalogMatches($0, in: rows) } ?? rows.filter { accepts($0, title: title) }
        rows = exact + rows
        var seen = Set<String>()
        let remote = rows.filter { $0.id > 0 && seen.insert($0.key).inserted }
        if let item = douban {
            // A missing Douban year is manual-only, including shortened queries.
            shelf += snapshot()
            let hits = DoubanCatalog.catalogMatches(item, in: remote + shelf)
            guard hits.count == 1, let hit = hits.first else { return (nil, hits.isEmpty ? remote : hits) }
            return (hit, hits)
        }
        let hits = remote.filter { accepts($0, title: title) }
        guard hits.count == 1, let hit = hits.first else { return (nil, hits.isEmpty ? remote : hits) }
        if let season = opening, season > 0 {
            guard hit.mediaType == .tv else { return (nil, hits) }
            let details = try await TMDBMatch.details(.tv, id: hit.id, season: season, session: session,
                                                       refresh: refresh, expectedService: service)
            try check()
            guard details.id == hit.id, details.mediaType == .tv,
                  details.seasons.contains(where: { $0.number == season }) || details.season?.number == season
            else { return (nil, hits) }
        }
        return (hit, remote)
    }
    private func accepts(_ row: TMDBCatalog.Item, title: String) -> Bool {
        FilmTitlePolicy.accepts(title, year: year, kind: media?.rawValue, id: row.id,
                                name: row.name, original: row.originalName, candidateYear: row.year,
                                candidateKind: row.mediaType.rawValue)
    }

}

/// A typed id must be entered explicitly. Never interpret a bare number, site id or URL as a TMDB id.
enum FilmSearchRecovery {
    static func missingRoute(_ error: Error) -> Bool {
        guard let failure = error as? TMDBMatch.Failure, failure.code == "http" else { return false }
        return ["HTTP 404", "HTTP 405"].contains(failure.message)
    }

    /// Recovery is bounded: one fresh public chart, then at most one differently
    /// localized search for the original title. A page miss is not a negative
    /// answer. Never resolve a tie by rank or accept just a shortened title.
    /// Stay on the caller's actor while invoking its non-Sendable closures.
    /// Do not force MainActor: recovery also supports other actors or no actor.
    static func chart(_ chart: DoubanCatalog.Item, error: Error, shelf: [TMDBCatalog.Item],
                      isolation: isolated (any Actor)? = #isolation,
                      check: () throws -> Void, firstPage: () async throws -> TMDBCatalog.Page,
                      localized: () async throws -> [TMDBCatalog.Item]) async throws
        -> (TMDBCatalog.Item?, [TMDBCatalog.Item]) {
        try check()
        guard missingRoute(error) else { throw error }
        var fault = error
        var options = [TMDBCatalog.Item]()
        func named(_ row: TMDBCatalog.Item) -> Bool {
            FilmTitlePolicy.accepts(chart.title, year: nil, kind: chart.mediaType.rawValue, id: row.id,
                name: row.name, original: row.originalName, candidateYear: row.year, candidateKind: row.mediaType.rawValue)
        }
        do {
            let page = try await firstPage()
            try check()
            guard page.page == 1 else { throw URLError(.cannotParseResponse) }
            let hits = DoubanCatalog.catalogMatches(chart, in: page.items + shelf)
            if !hits.isEmpty { return (hits.count == 1 ? hits.first : nil, hits) }
            options = page.items.filter(named)
        } catch {
            try check()
            guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
            fault = error
        }
        try check()
        let others: [TMDBCatalog.Item]
        do {
            others = try await localized()
            try check()
        } catch {
            try check()
            // The first page may still contain useful manual choices. A second
            // missing route must not erase them or promote them automatically.
            guard TMDBCatalog.canRecoverTitleSearch(error), !options.isEmpty else { throw error }
            return (nil, options)
        }
        let hits = DoubanCatalog.catalogMatches(chart, in: others + shelf)
        if !hits.isEmpty { return (hits.count == 1 ? hits.first : nil, hits) }
        options += others.filter(named)
        guard !options.isEmpty else { throw fault }
        return (nil, options)
    }

    static func feed(_ title: String, kind: TMDBMatch.MediaType) -> TMDBCatalog.Feed {
        if kind == .movie { return .movies }
        return title.range(of: #"\p{Han}"#, options: .regularExpression) == nil ? .television : .chinese
    }

    static func reference(_ input: String) -> (TMDBMatch.MediaType, Int)? {
        let parts = input.lowercased().split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let kind = TMDBMatch.MediaType(rawValue: String(parts[0])),
              parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              let id = Int(parts[1]), (1...2_147_483_647).contains(id) else { return nil }
        return (kind, id)
    }

    static func groups(_ title: String, service: String, session: URLSession) async throws
        -> (rows: [TMDBCatalog.Item], complete: Bool) {
        var rows: [TMDBCatalog.Item] = []
        var fault: Error?
        for kind in [TMDBCatalog.SearchKind.tv, .movie] {
            try Task.checkCancellation()
            guard service == "builtin", service == TMDBServiceSettings.identity else { throw CancellationError() }
            do {
                let page = try await TMDBCatalog.search(query: title, kind: kind, language: "zh-CN", session: session, expectedService: service)
                guard service == TMDBServiceSettings.identity else { throw CancellationError() }
                guard page.page == 1, page.items.allSatisfy({ $0.mediaType.rawValue == kind.rawValue }) else {
                    throw URLError(.cannotParseResponse)
                }
                rows += page.items
            } catch {
                guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                fault = error
            }
        }
        try Task.checkCancellation()
        if let fault, rows.isEmpty { throw fault }
        return (rows, fault == nil)
    }
}
