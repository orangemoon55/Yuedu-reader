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

    init(douban item: DoubanCatalog.Item, known: [TMDBCatalog.Item]) {
        douban = item; self.known = known; seed = nil
        direct = nil; alternate = nil; season = nil
        let listing = Video(id: item.id, name: item.title, poster: item.cover, year: item.year.map(String.init),
                      remarks: item.episodesInfo, synopsis: item.overview)
        video = listing; lookup = FilmLookupName(listing)
    }
    init(video: Video, client: CatalogClient? = nil, direct: FilmSourceContext? = nil,
         alternate: String? = nil, season: Int? = nil) {
        self.direct = direct; self.alternate = alternate; self.season = season
        lookup = FilmLookupName(direct?.preloaded ?? video)
        self.video = video; known = []; douban = nil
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
                                   retry: { restart() }))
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
    private func restart() {
        match = nil; selectedSeason = nil; selecting = false; candidates = []
        rejected = false; resolving = true; matchIssue = nil; attempt = UUID()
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
        // An explicit exclusion or correction always outranks hints and automatic answers.
        if !denied, preferred == nil, let lookupKey {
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
        if let found, preferred == nil, let lookupKey {
            // Cache unique automatic hits only, not user overrides, stale tasks or failures.
            await lookupKey.save(found, ticket: ticket)
            guard active, visible, !Task.isCancelled, generation == attempt, service == TMDBServiceSettings.identity else { return }
        }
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
        var rows = [TMDBCatalog.Item]()
        let shelf = known + FilmCatalogRecall.shared.titleSnapshot(scope: FilmPeoplePool.scope)
        let local = douban.map { DoubanCatalog.catalogMatches($0, in: shelf) } ?? []
        // A failed connection cannot negate a unique exact match already on the shelf.
        // Preserve ambiguity if two different IDs fit the same year, kind and name.
        if local.count > 1 { return (nil, local) }
        // Give the inexpensive endpoint a head start. Only an identified kind
        // on the built-in catalog may issue a delayed, same-service second GET.
        // Do not let a custom endpoint's query escape to the built-in service.
        if service == "builtin", let kind = media {
            let wantedYear = year
            do {
                rows = try await FilmCatalogRace.first(primary: {
                    guard service == TMDBServiceSettings.identity else { throw CancellationError() }
                    let hits = try await TMDBMatch.search(title, language: "zh-CN", session: session)
                    return hits.map(\.catalogItem)
                }, alternate: {
                    guard service == TMDBServiceSettings.identity else { throw CancellationError() }
                    let page = try await TMDBCatalog.search(query: title, kind: kind == .movie ? .movie : .tv,
                                                            language: "zh-CN", session: session)
                    guard page.page == 1 else { throw URLError(.cannotParseResponse) }
                    return page.items
                }, hasRows: { !$0.isEmpty }, useful: { values in
                    values.contains { row in
                        FilmTitlePolicy.accepts(title, year: wantedYear, kind: kind.rawValue, id: row.id,
                            name: row.name, original: row.originalName, candidateYear: row.year,
                            candidateKind: row.mediaType.rawValue)
                    }
                }, combine: { $0 + $1 })
            } catch {
                try check()
                guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                if !local.isEmpty {
                    rows = local
                } else {
                    // A chart entry can still be on /catalog while both search routes are unavailable.
                    // Only one public first page, no query forwarded, no cross-service requests.
                    guard let chart = douban, let failure = error as? TMDBMatch.Failure,
                          failure.code == "http", ["HTTP 404", "HTTP 405"].contains(failure.message),
                          service == "builtin", title == term else { throw error }
                    let chartFeed = FilmSearchRecovery.feed(title, kind: kind)
                    let page = try await TMDBCatalog.page(chartFeed, page: 1, language: "zh-CN", session: session)
                    try check()
                    guard page.page == 1 else { throw URLError(.cannotParseResponse) }
                    let hits = DoubanCatalog.catalogMatches(chart, in: page.items + shelf)
                    if !hits.isEmpty { rows = hits }
                    else {
                        let options = page.items.filter {
                            FilmTitlePolicy.accepts(title, year: nil, kind: kind.rawValue, id: $0.id,
                                name: $0.name, original: $0.originalName, candidateYear: $0.year,
                                candidateKind: $0.mediaType.rawValue)
                        }
                        guard !options.isEmpty else { throw error }
                        return (nil, options)
                    }
                }
            }
        } else {
            do {
                let more = try await TMDBMatch.search(title, language: "zh-CN", session: session)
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
                                                            language: "zh-CN", session: session)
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
        let exact = rows.filter { accepts($0, title: title) }
        rows = exact + rows
        var seen = Set<String>()
        let remote = rows.filter { $0.id > 0 && seen.insert($0.key).inserted }
        if let item = douban, item.year != nil {
            let hits = DoubanCatalog.catalogMatches(item, in: remote + shelf)
            guard hits.count == 1, let hit = hits.first else { return (nil, hits.isEmpty ? remote : hits) }
            return (hit, hits)
        }
        let hits = remote.filter { accepts($0, title: title) }
        guard hits.count == 1, let hit = hits.first else { return (nil, hits.isEmpty ? remote : hits) }
        if let season = opening, season > 0 {
            guard hit.mediaType == .tv else { return (nil, hits) }
            let details = try await TMDBMatch.details(.tv, id: hit.id, season: season, session: session)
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
                let page = try await TMDBCatalog.search(query: title, kind: kind, language: "zh-CN", session: session)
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
