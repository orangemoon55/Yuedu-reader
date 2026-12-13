import SwiftUI

private struct ExploreCategoryChip: Identifiable, Equatable {
    let id: String
    let title: String
    var qqCategoryID: Int? = nil
}

@MainActor
final class ExploreViewModel: ObservableObject {
    static let categories: [String] = [
        "全部", "推荐歌单", "精品歌单", "排行榜", "官方",
        "华语", "流行", "摇滚", "民谣", "电子", "轻音乐", "说唱", "爵士", "古典",
        "影视原声", "ACG", "古风", "怀旧", "治愈", "放松", "伤感", "快乐",
        "学习", "工作", "运动", "驾车", "夜晚",
    ]

    @Published var selectedCategory = "全部"
    @Published var playlists: [PlaylistSummary] = []
    @Published var toplists: [ToplistItem] = []
    @Published var isLoading = false
    @Published var hasMore = true
    @Published private var qqCategories: [ExploreCategoryChip] = []
    @Published private(set) var qqCategoriesFailed = false
    private let qqCategoryRefresh = PanelRefreshGate()
    private var offset = 0
    private var highQualityBefore = 0
    private var exposureIDs: [UInt64] = []
    private var loadTask: Task<Void, Never>?

    @Published var errorMessage: String?
    private struct Snapshot {
        var playlists: [PlaylistSummary]
        var toplists: [ToplistItem]
        var offset: Int
        var before: Int
        var exposureIDs: [UInt64]
        var hasMore: Bool
        var fetchedAt: Date
    }
    private var snapshots: [String: Snapshot] = [:]
    private var requestID = UUID()
    private var authentication: String?

    fileprivate func categoryChips(for provider: MusicProvider) -> [ExploreCategoryChip] {
        let builtIn = provider.exploreCategories.map { ExploreCategoryChip(id: $0, title: $0) }
        return provider == .qq ? builtIn + qqCategories : builtIn
    }

    func refreshQQCategories(force: Bool = false) async {
        guard MusicProviderContext.shared.current == .qq,
              let request = qqCategoryRefresh.begin(key: "qq", lifetime: 900, force: force) else { return }
        var success = false
        defer { qqCategoryRefresh.finish(request, success: success) }
        do {
            let categories = try await QQMusicAPI.shared.playlistCategories()
            guard qqCategoryRefresh.accepts(request), MusicProviderContext.shared.current == .qq else { return }
            qqCategories = categories.map {
                ExploreCategoryChip(id: "qq-category-\($0.id)", title: $0.name, qqCategoryID: $0.id)
            }
            if selectedCategory.hasPrefix("qq-category-"), !qqCategories.contains(where: { $0.id == selectedCategory }) {
                select("全部")
            }
            success = true
            qqCategoriesFailed = false
        } catch {
            guard qqCategoryRefresh.accepts(request), MusicProviderContext.shared.current == .qq else { return }
            qqCategoriesFailed = qqCategories.isEmpty
        }
    }

    func select(_ category: String) {
        guard category != selectedCategory else { return }
        loadTask?.cancel()
        requestID = UUID()
        isLoading = false
        selectedCategory = category
        restore(category)
        loadTask = Task { await refresh() }
    }

    private func restore(_ category: String) {
        let saved = snapshots[category]
        playlists = saved?.playlists ?? []
        toplists = saved?.toplists ?? []
        offset = saved?.offset ?? 0
        highQualityBefore = saved?.before ?? 0
        exposureIDs = saved?.exposureIDs ?? []
        hasMore = saved?.hasMore ?? true
        errorMessage = nil
    }

    func refresh(force: Bool = false) async {
        let binding = MusicProviderContext.shared.authenticationKey
        if binding != authentication {
            authentication = binding
            snapshots = [:]
            requestID = UUID(); isLoading = false
            restore(selectedCategory)
        }
        // 各平台分类不同（酷狗没有“全部”），当前分类不存在时回到该平台的第一个分类。
        let chips = categoryChips(for: MusicProviderContext.shared.current)
        if !chips.contains(where: { $0.id == selectedCategory }) {
            selectedCategory = chips.first?.id ?? "全部"
            restore(selectedCategory)
        }
        if !force, let saved = snapshots[selectedCategory], Date().timeIntervalSince(saved.fetchedAt) < 900 { return }
        await loadMore(reset: true)
    }

    func loadMore(reset: Bool = false) async {
        guard reset || (!isLoading && hasMore) else { return }
        let request = UUID()
        requestID = request
        let category = selectedCategory
        let binding = MusicProviderContext.shared.authenticationKey
        let provider = MusicProviderContext.shared.current
        let qqCategoryID = provider == .qq ? qqCategories.first { $0.id == category }?.qqCategoryID : nil
        let kugouSort = provider == .kugou ? KugouMusicAPI.PlaylistSort.allCases.first { $0.title == category } : nil
        let requestedOffset = reset ? 0 : offset
        let requestedBefore = reset ? 0 : highQualityBefore
        let requestedExposure = reset ? [] : exposureIDs
        isLoading = true
        defer { if requestID == request { isLoading = false } }
        do {
            var fresh: [PlaylistSummary] = []
            var charts: [ToplistItem] = []
            var more = false
            var before = 0
            var nextExposure = requestedExposure
            switch (provider, category, qqCategoryID) {
            case (.qq, _, let id?):
                let page = try await PlatformMusicAPI.shared.qqCategoryPlaylists(id: id, page: requestedOffset)
                fresh = page.items
                more = page.more
            case (.qishui, "全部", _), (.qishui, "推荐歌单", _):
                let page = try await PlatformMusicAPI.shared.qishuiFeaturedPlaylists(excluding: requestedExposure)
                fresh = page.playlists
                var seen = Set(requestedExposure)
                nextExposure += page.exposureIDs.filter { seen.insert($0).inserted }
                more = page.hasMore && nextExposure.count > requestedExposure.count
            case (.kugou, _, _) where kugouSort != nil:
                // 酷狗分类每次固定返回 40 个，没有下一页。
                fresh = try await PlatformMusicAPI.shared.kugouSortedPlaylists(kugouSort!)
            case (_, "排行榜", _): charts = try await NeteaseAPI.toplists()
            case (_, "推荐歌单", _): fresh = try await NeteaseAPI.personalizedPlaylists(limit: 100)
            case (_, "精品歌单", _):
                let result = try await NeteaseAPI.highQualityPlaylists(before: requestedBefore)
                fresh = result.playlists; before = result.lasttime ?? 0; more = result.more ?? false
            default:
                let result = try await NeteaseAPI.topPlaylists(category: category, offset: requestedOffset)
                fresh = result.playlists; more = (result.more ?? false) && requestedOffset + 50 < 500
            }
            guard !Task.isCancelled, requestID == request, selectedCategory == category,
                  binding == MusicProviderContext.shared.authenticationKey else { return }
            let existing = reset ? Set<Int>() : Set(playlists.map(\.id))
            let additions = fresh.filter { !existing.contains($0.id) }
            playlists = (reset ? [] : playlists) + additions
            toplists = charts
            offset = requestedOffset + (qqCategoryID == nil ? 50 : 1); highQualityBefore = before
            exposureIDs = nextExposure
            hasMore = more && ((provider != .qishui && qqCategoryID == nil) || !additions.isEmpty)
            errorMessage = nil
            snapshots[category] = Snapshot(playlists: playlists, toplists: toplists, offset: offset,
                                           before: before, exposureIDs: exposureIDs, hasMore: hasMore,
                                           fetchedAt: reset ? Date() : snapshots[category]?.fetchedAt ?? Date())
        } catch {
            guard !Task.isCancelled, requestID == request else { return }
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Toplist grid

struct ToplistGrid: View {
    let toplists: [ToplistItem]

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: Theme.Spacing.group)],
            alignment: .leading, spacing: Theme.Spacing.section
        ) {
            ForEach(toplists) { toplist in
                NavigationLink(value: Destination.playlist(toplist.id)) {
                    HStack(spacing: Theme.Spacing.component) {
                        CachedAsyncImage(url: toplist.coverImgUrl?.resizedImageURL(256))
                            .frame(width: 110, height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.standard, style: .continuous))
                        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                            Text(toplist.name)
                                .font(Theme.Typography.secondary.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(toplist.updateFrequency ?? "")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.tertiary)
                            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                                ForEach(Array(toplist.tracks.prefix(3).enumerated()), id: \.offset) { i, preview in
                                    Text("\(i + 1). \(preview.first) - \(preview.second)")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Theme.Spacing.control)
                    .background(.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Catalog (source + ID is the identity, never the selected account)
private struct RankedChart: Identifiable {
    let provider: MusicProvider
    let chart: ToplistItem
    var id: String { "\(provider.rawValue):\(chart.id)" }

    @MainActor func songs(preview: Bool) async throws -> [Track] {
        let tracks: [Track]
        if provider == .netease {
            tracks = try await NeteaseAPI.chartSongs(id: chart.id, limit: preview ? 10 : 500)
        } else if preview {
            tracks = try await PlatformMusicAPI.shared.toplistPreviewTracks(id: chart.id, provider: provider).tracks
        } else {
            tracks = try await PlatformMusicAPI.shared.playlistDetail(id: chart.id, provider: provider).playlist.tracks
        }
        try Task.checkCancellation()
        var seen = Set<MusicTrackIdentity>()
        return tracks.filter { !$0.isDeviceMedia && $0.musicProvider == provider && seen.insert($0.musicIdentity).inserted }
    }
}

@MainActor private final class ToplistsDiscoveryModel: ObservableObject {
    @Published var charts: [RankedChart] = []
    @Published var failures: [MusicProvider] = []
    @Published var loading = false
    private var request = UUID()
    private var cache: [MusicProvider: [RankedChart]] = [:]
    private var binding: UUID?

    func load(_ scope: CodaSongSearchScope, refresh: Bool = false) async {
        let token = UUID(), ticket = MusicProviderContext.shared.ticket
        request = token
        if binding != ticket { cache = [:]; binding = ticket }
        loading = true
        failures = []
        defer { if request == token { loading = false } }
        let order: [MusicProvider] = scope == .all ? [.qq, .qishui, .netease, .kugou] : scope.providers
        func publish() {
            let count = order.map { cache[$0]?.count ?? 0 }.max() ?? 0
            var rows: [RankedChart] = []
            for index in 0..<count {
                for source in order {
                    if let items = cache[source], items.indices.contains(index) { rows.append(items[index]) }
                }
            }
            charts = rows
        }
        publish()
        await withTaskGroup(of: (MusicProvider, [ToplistItem]?).self) { group in
            for provider in order where refresh || cache[provider] == nil {
                group.addTask { @MainActor in
                    do {
                        if provider == .netease { return (provider, try await NeteaseAPI.aggregatedToplists()) }
                        return (provider, try await PlatformMusicAPI.shared.topLists(provider: provider))
                    } catch { return (provider, nil) }
                }
            }
            for await (provider, result) in group {
                guard !Task.isCancelled, request == token, ticket == MusicProviderContext.shared.ticket else {
                    group.cancelAll(); return
                }
                if let result, !result.isEmpty {
                    var seen = Set<Int>()
                    cache[provider] = result.filter { seen.insert($0.id).inserted }.map { RankedChart(provider: provider, chart: $0) }
                    publish()
                } else { failures.append(provider) }
            }
        }
    }
}

struct ToplistsView: View {
    var active = true
    @StateObject private var model = ToplistsDiscoveryModel()
    @State private var scope: CodaSongSearchScope = .all
    @EnvironmentObject private var account: AccountStore
    var body: some View {
        VStack(spacing: 0) {
            MusicSourceChips(scope: $scope)
            ScrollView {
                LazyVStack(spacing: 14) {
                    if model.loading && model.charts.isEmpty { ProgressView().padding(40) }
                    if !model.failures.isEmpty {
                        Button("重试 · " + model.failures.map(\.name).joined(separator: "、")) {
                            Task { await model.load(scope) }
                        }.font(.footnote).disabled(model.loading)
                    }
                    ForEach(model.charts) { item in
                        NavigationLink { MusicRankDetail(item: item) } label: { MusicRankCard(item: item) }
                            .buttonStyle(.plain)
                    }
                    PlayerClearanceSpacer()
                }.padding(.horizontal, 16).padding(.top, 9)
            }.id(scope).refreshable { await model.load(scope, refresh: true) }
        }
        .background(MusicPaper())
        .navigationTitle("排行")
        .task(id: "\(active):\(scope.rawValue):\(account.sessionRevision)") {
            if active { await model.load(scope) }
        }
    }
}

private struct MusicRankCard: View {
    let item: RankedChart
    @State private var songs: [Track] = []
    @State private var failed = false
    private var covers: [URL] {
        var seen = Set<URL>()
        let raw: [String?] = [item.chart.coverImgUrl] + songs.map { $0.album.picUrl }
        return raw.compactMap { $0?.resizedImageURL(240) }.filter { seen.insert($0).inserted }
    }
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if covers.isEmpty { Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.secondary) }
                ForEach(Array(covers.prefix(3).enumerated().reversed()), id: \.offset) { n, url in
                    CachedAsyncImage(url: url).frame(width: 65, height: 65)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 1.4))
                        .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
                        .rotationEffect(.degrees([0.0, 8.0, -8.0][n]))
                        .offset(x: CGFloat([-9.0, 9, 0][n]), y: CGFloat([-8.0, 1, 11][n]))
                }
            }.frame(width: 96, height: 102).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(item.chart.name).font(.system(size: 17, weight: .bold)).lineLimit(1).truncationMode(.middle)
                    Text(item.provider.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).fixedSize()
                }
                if songs.isEmpty && item.chart.tracks.isEmpty {
                    if failed { Text("轻触查看榜单").font(.caption).foregroundStyle(.secondary) }
                    else { ProgressView().frame(height: 60) }
                } else {
                    ForEach(0..<min(3, songs.isEmpty ? item.chart.tracks.count : songs.count), id: \.self) { n in
                        HStack(spacing: 7) {
                            MusicMedal(index: n)
                            Text(title(n)).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                Text(item.chart.updateFrequency ?? item.provider.name + " · 排行榜")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 145)
        .background(scheme == .dark ? Color(white: 0.14) : .white, in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Color.secondary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .task(id: item.id) {
            guard songs.isEmpty else { return }
            do { songs = try await item.songs(preview: true); failed = songs.isEmpty }
            catch { if !Task.isCancelled { failed = true } }
        }
    }
    private func title(_ i: Int) -> String {
        if songs.indices.contains(i) { return songs[i].name + " — " + songs[i].artistNames }
        guard item.chart.tracks.indices.contains(i) else { return "" }
        let x = item.chart.tracks[i]; return x.first + " — " + x.second
    }
}

private struct MusicMedal: View {
    let index: Int
    var tint: Color {
        switch index { case 0: return Color(red: 0.91, green: 0.69, blue: 0.03)
        case 1: return Color(red: 0.56, green: 0.6, blue: 0.66)
        default: return Color(red: 0.73, green: 0.42, blue: 0.17) }
    }
    var body: some View {
        Text("\(index + 1)").font(.system(size: 11, weight: .black, design: .rounded))
            .foregroundStyle(tint).frame(width: 19, height: 19).background(tint.opacity(0.12), in: Circle())
            .overlay(Circle().stroke(tint, lineWidth: 1.2))
            .overlay(alignment: .top) {
                if index == 0 { Image(systemName: "crown").font(.system(size: 9, weight: .bold)).foregroundStyle(tint).offset(y: -8) }
            }
    }
}

private struct MusicRankDetail: View {
    let item: RankedChart
    @State private var tracks: [Track] = []
    @State private var retry = 0
    @State private var failed = false
    @EnvironmentObject private var account: AccountStore
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if tracks.isEmpty {
                    if failed { Button("加载失败，重试") { retry += 1 }.padding() }
                    else { ProgressView().padding() }
                } else {
                    Button { PlayerService.shared.play(tracks: tracks, source: .none) } label: {
                        Label("播放全部 · \(item.provider.name)", systemImage: "play.fill")
                    }.buttonStyle(.borderedProminent).padding()
                    ForEach(Array(tracks.enumerated()), id: \.element.musicIdentity) { index, track in
                        TrackRow(track: track, index: index, showsDuration: false,
                                 allowsProviderActions: account.provider == item.provider,
                                 sourceBadgeText: item.provider.name) {
                            PlayerService.shared.play(tracks: tracks, source: .none, startAt: track)
                        }
                    }
                }
                PlayerClearanceSpacer()
            }.padding(.horizontal, 8)
        }.navigationTitle(item.chart.name).toolbar(.visible, for: .navigationBar)
        .task(id: retry) {
            guard tracks.isEmpty else { return }; failed = false
            tracks = (try? await item.songs(preview: false)) ?? []
            failed = tracks.isEmpty
        }
    }
}

extension MusicProvider {
    var exploreCategories: [String] {
        switch self {
        case .netease: return ExploreViewModel.categories
        case .qishui: return ["全部", "推荐歌单"]
        case .kugou: return KugouMusicAPI.PlaylistSort.allCases.map(\.title) + ["排行榜"]
        default: return ["全部", "推荐歌单", "排行榜"]
        }
    }
}
