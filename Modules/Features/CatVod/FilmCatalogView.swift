import SwiftUI

struct FilmSiteList: View {
    let source: Md5Source
    @State private var sites: [CatVodSite] = []
    @State private var failure: String?
    var body: some View {
        List {
            if let failure { Text(failure).foregroundStyle(.red) }
            ForEach(sites) { site in
                NavigationLink(site.name) { FilmCatalogView(sourceID: source.id, site: site) }
            }
        }.navigationTitle(source.title)
            .task {
                do { sites = try await CatVodCatalog.shared.sites(sourceID: source.id) }
                catch { if !Task.isCancelled { failure = CatVodCatalog.message(error) } }
            }
    }
}

struct FilmCatalogView: View {
    let sourceID: String
    let site: CatVodSite
    @State private var home: CatVodHome?
    @State private var videos: [CatVodVideo] = []
    @State private var category = ""
    @State private var filters: [String: String] = [:]
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var page = 1
    @State private var hasMore = false
    @State private var loading = false
    @State private var failure: String?
    @State private var requestID = UUID()
    var body: some View {
        List {
            if let home {
                Section {
                    Picker("分类", selection: $category) {
                        Text("首页").tag("")
                        ForEach(home.categories) { Text($0.name).tag($0.id) }
                    }
                    ForEach(home.filters[category] ?? []) { filter in
                        Picker(filter.key, selection: Binding(get: { filters[filter.key] ?? filter.initial }, set: { filters[filter.key] = $0; reload() })) {
                            ForEach(filter.options, id: \.self) { Text($0.name).tag($0.value) }
                        }
                    }
                }
            }
            if let failure {
                Text(failure).foregroundStyle(.red)
                Button("重试") { reload() }
            }
            ForEach(videos) { video in
                NavigationLink {
                    CatVodMoviePage(sourceID: sourceID, siteKey: site.key, videoID: video.id, title: video.title)
                } label: {
                    HStack {
                        FilmPoster(sourceID: sourceID, raw: video.poster).frame(width: 54, height: 76).clipped()
                        VStack(alignment: .leading) { Text(video.title); Text(video.remarks).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            if loading { ProgressView() }
            if hasMore && !loading { Button("下一页") { page += 1; requestID = UUID() } }
        }
        .navigationTitle(site.name)
        .searchable(text: $query, prompt: "搜索影视")
        .onSubmit(of: .search) { submittedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines); reload() }
        .onChange(of: category) { _, _ in filters = [:]; submittedQuery = ""; reload() }
        .task(id: requestID) { await load() }
    }
    private func reload() { page = 1; requestID = UUID() }
    @MainActor private func load() async {
        loading = true; failure = nil
        let token = requestID
        defer { if requestID == token { loading = false } }
        do {
            if home == nil { home = try await CatVodCatalog.shared.home(sourceID: sourceID, siteKey: site.key) }
            let result: CatVodPage
            if !submittedQuery.isEmpty {
                result = try await CatVodCatalog.shared.search(sourceID: sourceID, siteKey: site.key, query: submittedQuery, page: page)
            } else if !category.isEmpty {
                result = try await CatVodCatalog.shared.category(sourceID: sourceID, siteKey: site.key, id: category, page: page, filters: filters)
            } else {
                result = CatVodPage(videos: home?.videos ?? [], page: 1, pageCount: 1, hasMore: false)
            }
            try Task.checkCancellation(); guard requestID == token else { return }
            if page == 1 { videos = result.videos } else { let seen = Set(videos.map(\.id)); videos += result.videos.filter { !seen.contains($0.id) } }
            hasMore = result.hasMore
        } catch { if !Task.isCancelled, requestID == token { failure = CatVodCatalog.message(error) } }
    }
}

struct FilmPoster: View {
    let sourceID: String
    let raw: String
    var body: some View {
        AsyncImage(url: CatVodCatalog.shared.poster(raw, sourceID: sourceID)) { image in
            image.resizable().scaledToFill()
        } placeholder: { Image(systemName: "film").resizable().scaledToFit().padding(12).foregroundStyle(.secondary) }
    }
}
