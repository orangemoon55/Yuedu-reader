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
    @State private var manualResources = false
    @State private var selectedSeason: Int?
    @State private var requestFailed = false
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
        guard let seed else { return nil }
        let source = PosterPresentation.matchSourceIdentity(origin: seed.origin, sourceKey: seed.site.sourceKey)
        return TMDBMatchStore.key(source: source, video: video.id)
    }
    private var term: String {
        if let douban { return FilmLookupName.clean(douban.title).isEmpty ? "" : String(douban.title.prefix(200)) }
        return lookup.query
    }
    private var opening: Int? { selectedSeason ?? season ?? lookup.season }
    var body: some View {
        WithPerceptionTracking {
            Group {
                if let match {
                    DiscoverDetailView(item: match, openingSeason: opening, initialSource: seed,
                                       direct: direct, rematch: { selecting = true })
                        .id(match.key)
                } else {
                    provisional
                }
            }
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
                    attempt = UUID(); resolving = false; rejected = false; requestFailed = false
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
    private func restart() {
        manualResources = false; match = nil; selectedSeason = nil; selecting = false; candidates = []
        rejected = false; resolving = true; requestFailed = false; attempt = UUID()
    }

    private func resolve() async {
        let generation = attempt, service = TMDBServiceSettings.identity
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var found: TMDBCatalog.Item?
        var rows: [TMDBCatalog.Item] = []
        var preferred = direct?.hint
        var denied = false, failed = false
        if let key = matchKey, let choice = await TMDBMatchStore.shared.choice(for: key) {
            switch choice {
            case .none: denied = true
            case let .work(kind, id, number): preferred = MediaMetadataHint(id: id, mediaType: kind, season: number)
            }
        }
        guard !Task.isCancelled, generation == attempt, service == TMDBServiceSettings.identity else { return }
        do {
            if !denied, let hint = preferred, hint.id > 0 {
                // Load details by an actual TMDB identity, not a guessed search result.
                found = TMDBCatalog.Item(id: hint.id, mediaType: hint.mediaType, name: term.isEmpty ? video.name : term,
                    originalName: "", year: nil, overview: "", poster: hint.posterHeaders?.isEmpty == false ? nil : hint.poster,
                    backdrop: nil, rating: nil, genreIDs: [])
            } else if !denied {
                var tried = Set<String>()
                for title in [term, FilmLookupName.clean(alternate ?? "")] where !title.isEmpty && tried.insert(title).inserted {
                    try Task.checkCancellation()
                    guard service == TMDBServiceSettings.identity else { return }
                    let result = try await resolveTitle(title, session: session, service: service)
                    found = result.0; rows += result.1
                    if found != nil { break }
                }
            }
        } catch { failed = true }
        guard active, visible, !Task.isCancelled, generation == attempt, service == TMDBServiceSettings.identity else { return }
        var seen = Set<String>()
        candidates = rows.filter { seen.insert($0.key).inserted }; rejected = denied; requestFailed = failed
        selectedSeason = preferred?.season; match = found; resolving = false
    }
    private func resolveTitle(_ title: String, session: URLSession, service: String) async throws
        -> (TMDBCatalog.Item?, [TMDBCatalog.Item]) {
        func check() throws {
            try Task.checkCancellation()
            guard service == TMDBServiceSettings.identity else { throw CancellationError() }
        }
        var rows = [TMDBCatalog.Item]()
        if let kind = media {
            do {
                let page = try await TMDBCatalog.search(query: title, kind: kind == .movie ? .movie : .tv,
                                                        language: "zh-CN", session: session)
                rows = page.items
            } catch { guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error } }
        }
        try check()
        if !rows.contains(where: { accepts($0, title: title) }) {
            do {
                let more = try await TMDBMatch.search(title, language: "zh-CN", session: session)
                rows += more.map(\.catalogItem)
            } catch { if rows.isEmpty { throw error } }
        }
        try check()
        var seen = Set<String>()
        let remote = rows.filter { $0.id > 0 && seen.insert($0.key).inserted }
        if let item = douban, item.year != nil {
            let hits = DoubanCatalog.catalogMatches(item, in: remote + known)
            let verified = try await DoubanCatalog.verifiedMatch(item, candidates: hits, session: session)
            return (verified, hits.isEmpty ? remote : hits)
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

    /// The same poster and inline resource surface also works without a verified
    /// external id. No synthetic metadata, fake season ids or second navigation.
    private var provisional: some View {
        GeometryReader { proxy in
            let cover = min(560, max(300, proxy.size.height * 0.57))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ZStack(alignment: .bottom) {
                        PosterImage(url: video.poster, headers: video.posterHeaders)
                            .frame(width: proxy.size.width, height: cover).clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.28), .black.opacity(0.94)], startPoint: .top, endPoint: .bottom)
                        VStack(spacing: 9) {
                            Text(video.name).font(.largeTitle.bold()).lineLimit(2).multilineTextAlignment(.center)
                            Text([video.year, video.remarks, douban?.rating.map { String(format: "豆瓣 %.1f", $0) }]
                                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  "))
                                .font(.subheadline.weight(.medium)).lineLimit(2)
                        }.padding(.horizontal, 18).padding(.bottom, 6)
                    }.frame(width: proxy.size.width, height: cover)
                    VStack(alignment: .leading, spacing: 16) {
                        if let item = douban, !item.subtitle.isEmpty {
                            Text(item.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                        }
                        if !video.synopsis.isEmpty {
                            Text(video.synopsis).font(.subheadline).lineLimit(5).lineSpacing(3)
                                .accessibilityIdentifier("discover.douban.overview")
                        }
                        if resolving {
                            ProgressView("正在匹配 TMDB…").controlSize(.small)
                        } else {
                            Text(rejected ? "此片已设置为不匹配，可重新选择。" : requestFailed ? "TMDB 连接失败，暂时显示原始资料。" : "尚未确定对应的 TMDB 作品，请手动选择。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 16) {
                            Button { attempt = UUID(); resolving = false; selecting = true } label: {
                                Label("匹配 TMDB", systemImage: "magnifyingglass")
                            }.frame(minHeight: 44).accessibilityIdentifier("detail.match")
                            if !resolving && !rejected {
                                Button("重新匹配", action: restart).frame(minHeight: 44)
                            }
                        }
                        if !resolving {
                            if let direct {
                                direct.resources(width: max(0, proxy.size.width - 36), choice: nil, bridge: nil, matched: nil)
                            } else if seed != nil || manualResources {
                                LocalFilmPosterResources(title: term, year: year.map(String.init), movie: media.map { $0 == .movie },
                                                         width: max(0, proxy.size.width - 36), initialSource: seed)
                            } else if !term.isEmpty {
                                Button("在已启用站点查找片源") { manualResources = true }.frame(minHeight: 44)
                            }
                        }
                        if let item = douban, !item.photos.isEmpty {
                            Text("剧照").font(.headline)
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 10) {
                                    ForEach(item.photos, id: \.self) { photo in
                                        PosterImage(url: photo).frame(width: 196, height: 114).clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                }
                            }.scrollIndicators(.hidden)
                        }
                    }.padding(.horizontal, 18).padding(.bottom, 110)
                }.frame(width: proxy.size.width)
            }.background(Color.black.ignoresSafeArea()).foregroundStyle(.white).tint(.white)
                .toolbarBackground(.hidden, for: .navigationBar).preferredColorScheme(.dark)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
