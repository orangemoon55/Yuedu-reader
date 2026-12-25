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
    @State private var bypass = false

    init(douban item: DoubanCatalog.Item, known: [TMDBCatalog.Item]) {
        douban = item; self.known = known; seed = nil
        video = Video(id: item.id, name: item.title, poster: item.cover, year: item.year.map(String.init),
                      remarks: item.episodesInfo, synopsis: item.overview)
    }
    init(video: Video, client: CatalogClient? = nil) {
        self.video = video; known = []; douban = nil
        seed = client.map { LocalFilmSourceOption(id: SearchVideoResult(site: $0.site, video: video).id,
            video: video, site: $0.site, origin: $0.origin, jarURL: $0.jarURL) }
    }
    private var media: TMDBMatch.MediaType? {
        if let douban { return douban.mediaType }
        let category = String((video.category ?? "").prefix(256)).lowercased()
        let tv = ["剧集", "连续剧", "电视剧", "国产剧", "美剧", "韩剧", "日剧", "港剧", "综艺", "番剧", "series", "tv"].contains { category.contains($0) }
        let movie = ["电影", "電影", "movie", "film"].contains { category.contains($0) }
        return tv == movie ? nil : tv ? .tv : .movie
    }
    private var year: Int? {
        if let douban { return douban.year }
        let raw = (video.year ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let y = Int(raw), (1800...2200).contains(y) else { return nil }; return y
    }
    var body: some View {
        WithPerceptionTracking {
            Group {
                if let match {
                    DiscoverDetailView(item: match, initialSource: seed)
                } else {
                    provisional
                }
            }
            .task(id: attempt) {
                guard resolving, !bypass else { return }
                await resolve()
            }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in restart() }
            .accessibilityIdentifier("film.title.destination")
        }
    }
    private func restart() {
        match = nil; resolving = true; bypass = false; attempt = UUID()
    }
    // Do not replace a file the viewer has already chosen with a late catalog match.
    private func keepSource() { bypass = true; resolving = false; attempt = UUID() }
    private func resolve() async {
        let generation = attempt
        let service = TMDBServiceSettings.identity
        let key = video.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 7
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var found: TMDBCatalog.Item?
        do {
            if !key.isEmpty, douban == nil || year != nil {
                found = try await resolveTitle(key, session: session)
            }
        } catch { /* The original record, retry and playable files remain usable. */ }
        guard !Task.isCancelled, generation == attempt, !bypass, service == TMDBServiceSettings.identity else { return }
        match = found; resolving = false
    }
    private func resolveTitle(_ title: String, session: URLSession) async throws -> TMDBCatalog.Item? {
        let candidates: [TMDBCatalog.Item]
        if let item = douban, !DoubanCatalog.catalogMatches(item, in: known).isEmpty {
            candidates = known
        } else if let media {
            let kind: TMDBCatalog.SearchKind = media == .tv ? .tv : .movie
            var rows: [TMDBCatalog.Item] = []
            do {
                rows = try await TMDBCatalog.search(query: title, kind: kind, language: "zh-CN", session: session).items
            } catch { guard TMDBCatalog.canRecoverTitleSearch(error) else { throw error } }
            try Task.checkCancellation()
            let exact = rows.contains { accepts($0, title: title) }
            if exact { candidates = rows }
            else { candidates = try await TMDBMatch.search(title, language: "zh-CN", session: session).map(\.catalogItem) }
        } else {
            candidates = try await TMDBMatch.search(title, language: "zh-CN", session: session).map(\.catalogItem)
        }
        try Task.checkCancellation()
        if let item = douban {
            let hits = DoubanCatalog.catalogMatches(item, in: candidates)
            return try await DoubanCatalog.verifiedMatch(item, candidates: hits, session: session)
        }
        var seen = Set<String>()
        let hits = candidates.filter { accepts($0, title: title) && seen.insert($0.key).inserted }
        // Do not use popularity to choose between a series, remake and movie.
        return hits.count == 1 ? hits.first : nil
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
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("正在匹配详情…").font(.footnote)
                                Spacer()
                                Button("直接查看片源", action: keepSource).frame(minHeight: 44)
                            }
                        } else {
                            LocalFilmPosterResources(title: video.name, year: year.map(String.init), movie: media.map { $0 == .movie },
                                                     width: max(0, proxy.size.width - 36), initialSource: seed)
                            Button(action: restart) { Label("重新匹配详情", systemImage: "arrow.clockwise").font(.footnote) }
                                .frame(minHeight: 44)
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
