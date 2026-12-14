import SwiftUI

@MainActor
final class SearchViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case all = "综合"
        case songs = "单曲"
        case artists = "歌手"
        case albums = "专辑"
        case playlists = "歌单"

        var id: String { rawValue }
    }

    static func supports(_ tab: Tab, provider: MusicProvider) -> Bool {
        switch tab {
        case .all: return true
        case .songs: return provider.supports(.searchSongs)
        case .artists: return provider.supports(.searchArtists)
        case .albums: return provider.supports(.searchAlbums)
        case .playlists: return provider.supports(.searchPlaylists)
        }
    }

    private func searchSupported(_ keyword: String, _ type: NeteaseAPI.SearchType, _ limit: Int, _ offset: Int) async throws -> NeteaseAPI.SearchResult {
        let feature: MusicServiceFeature
        switch type { case .songs: feature = .searchSongs; case .artists: feature = .searchArtists; case .albums: feature = .searchAlbums; case .playlists: feature = .searchPlaylists }
        guard provider.supports(feature) else {
            return .init(songs: nil, albums: nil, artists: nil, playlists: nil, songCount: nil, albumCount: nil, artistCount: nil, playlistCount: nil)
        }
        return try await searchCurrentProvider(keyword, type, limit, offset)
    }

    // Card destinations still use the active platform's IDs. Never obtain
    // cards by temporarily changing the shared provider for a scope chip.
    private(set) var provider = MusicProviderContext.shared.current

    private func searchCurrentProvider(_ keyword: String, _ type: NeteaseAPI.SearchType,
                                       _ limit: Int, _ offset: Int) async throws -> NeteaseAPI.SearchResult {
        let expectedProvider = provider
        let ticket = MusicProviderContext.shared.ticket
        guard MusicProviderContext.shared.current == expectedProvider else { throw CancellationError() }
        let result = try await search(keyword, type, limit, offset)
        try MusicProviderContext.shared.check(ticket)
        guard provider == expectedProvider else { throw CancellationError() }
        return result
    }

    func setProvider(_ provider: MusicProvider) {
        guard self.provider != provider else { return }
        self.provider = provider
        setQuery(query, force: true)
    }

    private struct CardPage {
        var offset: Int
        var hasMore: Bool
    }

    private struct Snapshot {
        let songs: [Track]
        let artists: [ArtistSummary]
        let albums: [AlbumSummary]
        let playlists: [PlaylistSummary]
        let songOffset: Int
        let hasMoreSongs: Bool
        let cardPages: [Tab: CardPage]
    }
    private var snapshots: [Tab: Snapshot] = [:]
    private var generation = UUID()
    @Published var errorMessage: String?
    var query: String
    @Published var tab: Tab = .all
    @Published var songs: [Track] = []
    @Published var artists: [ArtistSummary] = []
    @Published var albums: [AlbumSummary] = []
    @Published var playlists: [PlaylistSummary] = []
    @Published var isLoading = false
    @Published var loadedTabs: Set<Tab> = []

    typealias Loader = (String, NeteaseAPI.SearchType, Int, Int) async throws -> NeteaseAPI.SearchResult
    @Published private(set) var isLoadingMoreSongs = false
    @Published private(set) var hasMoreSongs = false
    @Published private(set) var songPageError: String?
    private var songOffset = 0
    private var cardPages: [Tab: CardPage] = [:]
    @Published private var loadingCards: Set<Tab> = []
    @Published private var cardErrors: [Tab: String] = [:]
    private let search: Loader

    init(query: String, search: @escaping Loader = { try await NeteaseAPI.search($0, type: $1, limit: $2, offset: $3) }) {
        self.query = query
        self.search = search
    }

    func setQuery(_ newQuery: String, force: Bool = false) {
        guard force || newQuery != query else { return }
        generation = UUID()
        isLoading = false
        errorMessage = nil
        query = newQuery
        isLoadingMoreSongs = false
        hasMoreSongs = false
        songPageError = nil
        songOffset = 0
        cardPages = [:]
        loadingCards = []
        cardErrors = [:]
        loadedTabs.removeAll()
        snapshots = [:]
        songs = []
        artists = []
        albums = []
        playlists = []
    }

    func load(tab: Tab) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isLoadingMoreSongs = false
        songPageError = nil
        loadingCards = []
        cardErrors = [:]
        if let saved = snapshots[tab] {
            generation = UUID(); isLoading = false; errorMessage = nil
            songs = saved.songs; artists = saved.artists
            albums = saved.albums; playlists = saved.playlists
            songOffset = saved.songOffset; hasMoreSongs = saved.hasMoreSongs
            cardPages = saved.cardPages
            return
        }
        let request = UUID()
        generation = request
        isLoading = true
        errorMessage = nil
        defer { if generation == request { isLoading = false } }
        do {
            switch tab {
            case .all:
                async let songsTask = searchSupported(trimmed, .songs, 28, 0)
                async let artistsTask = searchSupported(trimmed, .artists, 10, 0)
                async let albumsTask = searchSupported(trimmed, .albums, 10, 0)
                async let playlistsTask = searchSupported(trimmed, .playlists, 10, 0)
                let result = try await (songsTask, artistsTask, albumsTask, playlistsTask)
                guard !Task.isCancelled, generation == request, query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
                updateSongPage(result.0, limit: 28)
                updateCardPage(.artists, count: result.1.artists?.count ?? 0, total: result.1.artistCount, limit: 10)
                updateCardPage(.albums, count: result.2.albums?.count ?? 0, total: result.2.albumCount, limit: 10)
                updateCardPage(.playlists, count: result.3.playlists?.count ?? 0, total: result.3.playlistCount, limit: 10)
                songs = result.0.songs ?? []; artists = result.1.artists ?? []
                albums = result.2.albums ?? []; playlists = result.3.playlists ?? []
            default:
                let type: NeteaseAPI.SearchType
                switch tab {
                case .songs: type = .songs
                case .artists: type = .artists
                case .albums: type = .albums
                default: type = .playlists
                }
                let result = try await searchCurrentProvider(trimmed, type, tab == .songs ? 100 : 50, 0)
                guard !Task.isCancelled, generation == request else { return }
                switch tab {
                case .songs:
                    songs = result.songs ?? []
                    updateSongPage(result, limit: 100)
                case .artists:
                    artists = result.artists ?? []
                    updateCardPage(tab, count: artists.count, total: result.artistCount, limit: 50)
                case .albums:
                    albums = result.albums ?? []
                    updateCardPage(tab, count: albums.count, total: result.albumCount, limit: 50)
                default:
                    playlists = result.playlists ?? []
                    updateCardPage(tab, count: playlists.count, total: result.playlistCount, limit: 50)
                }
            }
            snapshots[tab] = Snapshot(songs: songs, artists: artists, albums: albums, playlists: playlists, songOffset: songOffset, hasMoreSongs: hasMoreSongs, cardPages: cardPages)
            loadedTabs.insert(tab)
        } catch {
            guard !Task.isCancelled, generation == request else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func updateSongPage(_ result: NeteaseAPI.SearchResult, limit: Int) {
        let count = result.songs?.count ?? 0
        songOffset = count
        hasMoreSongs = count == limit && (result.songCount.map { count < $0 } ?? true)
    }

    func loadMoreSongs() async {
        let activeTab = tab
        guard activeTab == .all || activeTab == .songs,
              loadedTabs.contains(activeTab), hasMoreSongs, !isLoading, !isLoadingMoreSongs else { return }
        let request = generation
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let offset = songOffset
        let limit = activeTab == .all ? 28 : 100
        isLoadingMoreSongs = true
        songPageError = nil
        defer { if generation == request { isLoadingMoreSongs = false } }
        do {
            let result = try await searchCurrentProvider(keyword, .songs, limit, offset)
            guard !Task.isCancelled, generation == request, tab == activeTab else { return }
            let page = result.songs ?? []
            var seen = Set(songs.map(\.id))
            let additions = page.filter { seen.insert($0.id).inserted }
            songs.append(contentsOf: additions)
            songOffset += page.count
            hasMoreSongs = !additions.isEmpty && page.count == limit
                && (result.songCount.map { songOffset < $0 } ?? true)
            snapshots[activeTab] = Snapshot(songs: songs, artists: artists, albums: albums,
                playlists: playlists, songOffset: songOffset, hasMoreSongs: hasMoreSongs, cardPages: cardPages)
        } catch {
            guard !Task.isCancelled, generation == request, tab == activeTab else { return }
            songPageError = error.localizedDescription
        }
    }

    private func updateCardPage(_ kind: Tab, count: Int, total: Int?, limit: Int) {
        cardPages[kind] = CardPage(offset: count,
            hasMore: count == limit && (total.map { count < $0 } ?? true))
    }

    func horizontalLoading(for kind: Tab) -> HorizontalPageLoading {
        .init(hasMore: cardPages[kind]?.hasMore ?? false,
              isLoading: loadingCards.contains(kind), error: cardErrors[kind],
              loadMore: { [weak self] in await self?.loadMoreCards(kind) }, revision: cardPages[kind]?.offset ?? 0)
    }

    func loadMoreCards(_ kind: Tab) async {
        let activeTab = tab
        guard [.artists, .albums, .playlists].contains(kind),
              activeTab == .all || activeTab == kind,
              loadedTabs.contains(activeTab), !isLoading, !loadingCards.contains(kind),
              let page = cardPages[kind], page.hasMore else { return }
        let request = generation
        let limit = activeTab == .all ? 10 : 50
        let type: NeteaseAPI.SearchType = kind == .artists ? .artists : kind == .albums ? .albums : .playlists
        loadingCards.insert(kind)
        cardErrors[kind] = nil
        defer { if generation == request { loadingCards.remove(kind) } }
        do {
            let result = try await searchCurrentProvider(query.trimmingCharacters(in: .whitespacesAndNewlines), type, limit, page.offset)
            guard !Task.isCancelled, generation == request, tab == activeTab else { return }
            let count: Int
            let total: Int?
            let added: Int
            switch kind {
            case .artists:
                count = result.artists?.count ?? 0; total = result.artistCount
                added = Self.appendUnique(result.artists ?? [], to: &artists)
            case .albums:
                count = result.albums?.count ?? 0; total = result.albumCount
                added = Self.appendUnique(result.albums ?? [], to: &albums)
            default:
                count = result.playlists?.count ?? 0; total = result.playlistCount
                added = Self.appendUnique(result.playlists ?? [], to: &playlists)
            }
            let offset = page.offset + count
            cardPages[kind] = CardPage(offset: offset,
                hasMore: added > 0 && count == limit && (total.map { offset < $0 } ?? true))
            snapshots[activeTab] = Snapshot(songs: songs, artists: artists, albums: albums,
                playlists: playlists, songOffset: songOffset, hasMoreSongs: hasMoreSongs, cardPages: cardPages)
        } catch {
            guard !Task.isCancelled, generation == request, tab == activeTab else { return }
            cardErrors[kind] = error.localizedDescription
        }
    }

    private static func appendUnique<Item: Identifiable>(_ page: [Item], to items: inout [Item]) -> Int {
        var seen = Set(items.map(\.id))
        let additions = page.filter { seen.insert($0.id).inserted }
        items += additions
        return additions.count
    }

}

struct SearchView: View {
    private var phoneLayout = PhonePageLayout()
    @StateObject private var model: SearchViewModel
    @StateObject private var songModel = CodaProviderSongSearchModel()
    @State private var scope: CodaSongSearchScope = .all
    @State private var searchText: String = ""
    @State private var searchKeywords: [String] = []
    @State private var loadedSongRequest: String?
    @State private var loadedCardRequest: String?
    @State private var cardSession: UUID?
    @State private var showSettings = false
    @ObservedObject private var musicAccounts = MusicAccountManager.shared
    private let isPhoneRoot: Bool
    @State private var submission = 0
    @FocusState private var searchFocused: Bool
    @Binding private var focusRequested: Bool
    @EnvironmentObject private var account: AccountStore
    @Environment(\.openDestination) private var openDestination

    private let isActive: Bool

    init(query: String, focusRequested: Binding<Bool> = .constant(false), isActive: Bool = true, isPhoneRoot: Bool = false) {
        self.isPhoneRoot = isPhoneRoot
        self.isActive = isActive
        _focusRequested = focusRequested
        let cards = SearchViewModel(query: query)
        cards.tab = .songs
        _model = StateObject(wrappedValue: cards)
        _searchText = State(initialValue: query)
    }

    private var keyword: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isCurrentProviderScope: Bool {
        scope.providers == [account.provider] && account.provider == MusicProviderContext.shared.current
    }
    private var resultKey: String {
        "\(account.sessionRevision):\(account.authenticationEpoch):\(account.provider.rawValue):\(scope.rawValue):\(model.tab.rawValue):\(searchText)"
    }
    private var categoryTabs: [SearchViewModel.Tab] {
        [.songs, .artists, .albums, .playlists].filter { supportsCategory($0) }
    }

    private func supportsCategory(_ tab: SearchViewModel.Tab) -> Bool {
        tab == .songs || (isCurrentProviderScope && SearchViewModel.supports(tab, provider: account.provider))
    }

    @ViewBuilder
    private var searchPage: some View {
        let page = VStack(spacing: 0) {
            searchHeader
            mixedResults
        }
        if isPhoneRoot {
            page
        } else {
            page.appRootNavigationTitle(String(localized: "搜索"))
        }
    }

    var body: some View {
        searchPage
        .background(MusicPaper())
        .onChange(of: searchText) {
            model.setQuery($0)
        }
        .onChange(of: scope) { _ in
            if !supportsCategory(model.tab) { model.tab = .songs }
        }
        .onDisappear {
            songModel.cancelInFlight()
        }
        .onChange(of: isActive) { active in
            if !active {
                songModel.cancelInFlight()
            }
        }
        .onChange(of: account.authenticationEpoch) { _ in
            songModel.cancelInFlight()
        }
        .onChange(of: account.provider) { provider in
            model.setProvider(provider)
            if !supportsCategory(model.tab) { model.tab = .songs }
        }
        .task(id: "\(resultKey):active=\(isActive):submit=\(submission)") { await loadResults() }
        .task(id: "\(resultKey):keywords") {
            searchKeywords = []
            // Suggestions also belong to a single platform, not an aggregate.
            let provider = account.provider
            let query = keyword
            guard !isUIFixture, isCurrentProviderScope, provider.supports(.searchSuggestions) else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
                let items = try await SearchKeywords.load(provider: provider, keyword: query)
                guard !Task.isCancelled, query == keyword, isCurrentProviderScope,
                      provider == account.provider else { return }
                searchKeywords = Array(items.filter { $0 != query }.prefix(8))
            } catch { }
        }
        .sheet(isPresented: $showSettings) {
            // Same native destination and routing as LibraryView. Embedded
            // SettingsView retains the host's simplified settings policy.
            NavigationStack {
                SettingsView()
                    .navigationTitle("设置")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showSettings = false }
                        }
                    }
            }
            .environment(\.openDestination, { destination in
                showSettings = false
                openDestination(destination)
            })
        }
    }

    private func loadResults() async {
        guard isActive else { return }
        let request = resultKey
        let query = keyword
        let selectedScope = scope
        let tab = model.tab
        loadedSongRequest = nil
        loadedCardRequest = nil
        model.setProvider(account.provider)
        model.setQuery(searchText, force: cardSession != account.sessionRevision)
        cardSession = account.sessionRevision
        guard !query.isEmpty else { return }
        do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        guard !Task.isCancelled, request == resultKey else { return }
        if tab == .songs {
            if !isUIFixture { await songModel.load(query: query, scope: selectedScope) }
            guard !Task.isCancelled, request == resultKey else { return }
            loadedSongRequest = request
        } else {
            guard isCurrentProviderScope, supportsCategory(tab) else { return }
            await model.load(tab: tab)
            guard !Task.isCancelled, request == resultKey else { return }
            loadedCardRequest = request
        }
    }

    // This header is a sibling of the result scroll view on every layout.
    // No nested scroll/header overlay can move or cover the keyword field.
    private var searchHeader: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.small) {
            HStack(spacing: Theme.Spacing.small) {
                inlineSearchField
                if !isPhoneRoot, CodaEmbeddedUIPolicy.showsSearchSettingsShortcut(embedded: ReadccHostBridge.isEmbedded) {
                    Button {
                        searchFocused = false
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("设置")
                    .accessibilityIdentifier("codaSearch.settings")
                }
            }
            .padding(.horizontal, phoneLayout.contentInset)
            if !keyword.isEmpty || searchFocused || scope != .all {
                MusicSourceChips(scope: $scope)
                if categoryTabs.count > 1 && !keyword.isEmpty {
                    Picker("搜索类型", selection: $model.tab) {
                        ForEach(categoryTabs) { tab in Text(tab.rawValue).tag(tab) }
                    }.pickerStyle(.segmented).padding(.horizontal, 16)
                }
            }
        }.padding(.top, 3).padding(.bottom, 6)
        .accessibilityIdentifier("codaSearch.header")
    }

    private func submitSearch() {
        searchFocused = keyword.isEmpty
        if !keyword.isEmpty && loadedSongRequest != resultKey { submission += 1 }
    }

    private var inlineSearchField: some View {
        HStack(spacing: Theme.Spacing.small) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(scope == .all ? "聚合搜歌（QQ 音乐 / 网易云音乐 / 酷狗音乐 / 汽水音乐）" : "搜索 · \(scope.title)", text: $searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                #if os(iOS)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .onSubmit { submitSearch() }
                .accessibilityLabel("搜索歌曲、歌手、专辑、歌单")
                .accessibilityIdentifier("codaSearch.keyword")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
                .accessibilityIdentifier("codaSearch.clear")
            }
            Button(action: submitSearch) {
                Text("搜索").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 29).background(Color.black, in: Capsule())
            }.buttonStyle(.plain)
        }
        .font(.system(size: 15, weight: .semibold))
        .padding(.horizontal, 14).frame(minHeight: 44)
        .background(.primary.opacity(0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.26), style: StrokeStyle(lineWidth: 1, dash: [5,4])).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("iPadSearchBar")
        .task(id: focusRequested) {
            guard focusRequested else { return }
            // Only a sidebar click requests focus. Consume it once the field is
            // visible so returning from a pushed destination cannot replay it.
            await Task.yield()
            guard !Task.isCancelled, focusRequested else { return }
            focusRequested = false
            searchFocused = true
        }
        .onDisappear { searchFocused = false }
    }

    private var mixedResults: some View {
        ScenePreservingScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.section) {
                if !searchKeywords.isEmpty, isCurrentProviderScope, !isUIFixture {
                    keywordChips
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("searchKeywordChips")
                        .accessibilityLabel(keyword.isEmpty ? "热搜" : "搜索建议")
                }
                if keyword.isEmpty {
                    if scope == .all, !searchFocused {
                        MusicHighlights(active: isActive).id(account.sessionRevision)
                    } else if isCurrentProviderScope {
                        ExploreShelves()
                    } else {
                        EmptyStateView(icon: "magnifyingglass", title: "输入关键词搜索此平台的单曲")
                            .frame(minHeight: 220)
                    }
                } else if model.tab == .songs {
                    providerSongResults
                } else if isCurrentProviderScope && supportsCategory(model.tab) {
                    singleProviderResults
                } else {
                    EmptyStateView(icon: "magnifyingglass", title: "此来源仅支持单曲搜索")
                        .frame(minHeight: 220)
                }
                PlayerClearanceSpacer()
            }
            .padding(.top, Theme.Spacing.control)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("codaSearch.resultsScroll")
    }

    /// Shared scrolling gives the row room for a finger's contact radius on
    /// iPadOS 16; the minimum width and spacing keep one finger contact from
    /// also covering the neighbouring chip, which iOS 16 resolves as no tap.
    private var keywordChips: some View {
        ScenePreservingScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(searchKeywords, id: \.self) { keyword in
                    Button { applyKeyword(keyword) } label: {
                        Text(keyword).frame(minWidth: 52)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, Theme.Layout.contentInset)
        }
    }

    /// End text input before replacing the query: an active iPad input
    /// session can otherwise keep its own text and swallow the chip tap.
    private func applyKeyword(_ keyword: String) {
        searchFocused = false
        searchText = keyword
        model.setQuery(keyword)
    }

    private var visibleSongTracks: [Track] {
        guard loadedSongRequest == resultKey else { return [] }
        #if DEBUG
        if isUIFixture {
            return scope.providers.flatMap { provider in
                (0..<8).map { index in
                    let source = ProviderSongSource(rawValue: provider.rawValue) ?? .netease
                    let id = -910_000 - (MusicProvider.allCases.firstIndex(of: provider) ?? 0) * 100 - index
                    let song = ProviderSong(id: id, name: "本地界面样例 \(index + 1)", artists: "UI 测试",
                                            album: "非网络结果", coverURL: nil, duration: 60, source: source)
                    return Track(id: id, song: song, artists: [ArtistRef(id: 0, name: "UI 测试")],
                                 album: AlbumRef(id: 0, name: "非网络结果", picUrl: nil))
                }
            }
        }
        #endif
        return songModel.tracks
    }

    // Explicit DEBUG-only local layout fixture. No fake network success and
    // no registration/playback of these view-only rows; production ignores it.
    private var isUIFixture: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-coda-provider-search-ui-fixture")
        #else
        false
        #endif
    }

    @ViewBuilder
    private var providerSongResults: some View {
        if loadedSongRequest != resultKey || (songModel.isLoading && visibleSongTracks.isEmpty) {
            MusicLibraryLoadingView(rowsPerColumn: 7)
                .accessibilityIdentifier("codaSearch.loading")
        } else {
            if isUIFixture {
                Text("本地 UI 测试数据（非网络结果，禁止播放）")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, phoneLayout.contentInset)
                    .accessibilityIdentifier("codaSearch.localFixture")
            }
            if !isUIFixture, let failure = songModel.failureMessage {
                VStack(alignment: .leading, spacing: Theme.Spacing.small) {
                    Text(visibleSongTracks.isEmpty ? "搜索未完成" : "部分平台搜索失败，已保留其他平台结果")
                        .font(Theme.Typography.body.weight(.medium))
                    Text(failure).font(Theme.Typography.secondary).foregroundStyle(.secondary)
                    Button("重试失败平台") { Task { await songModel.retryFailures() } }
                        .buttonStyle(.bordered)
                        .disabled(songModel.isLoading || songModel.isLoadingMore)
                        .accessibilityIdentifier("codaSearch.retryFailures")
                }
                .padding(.horizontal, phoneLayout.contentInset)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("codaSearch.failure")
            }
            let queue = visibleSongTracks
            LazyVStack(spacing: 0) {
                ForEach(Array(queue.enumerated()), id: \.element.musicIdentity) { i, track in
                    TrackRow(track: track, index: i, showsDuration: false,
                             allowsProviderActions: track.musicProvider == account.provider && !musicAccounts.isSwitching,
                             sourceBadgeText: track.musicProvider.name) {
                        guard isActive, !isUIFixture, loadedSongRequest == resultKey,
                              !musicAccounts.isSwitching else { return }
                        PlayerService.shared.play(tracks: queue, source: .none, startAt: track)
                    }
                    .disabled(isUIFixture).allowsHitTesting(!isUIFixture)
                    .accessibilityIdentifier("codaSearch.song.\(track.musicProvider.rawValue).\(track.id)")
                }
            }.padding(.horizontal, 8)
            if visibleSongTracks.isEmpty, songModel.failureMessage == nil {
                EmptyStateView(icon: "magnifyingglass", title: "没有找到相关单曲")
                    .frame(minHeight: 260)
                    .accessibilityIdentifier("codaSearch.empty")
            }
            if !isUIFixture {
                if songModel.isLoading || songModel.isLoadingMore {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("codaSearch.loadingMore")
                } else if songModel.hasMore {
                    Button("加载更多单曲") { Task { await songModel.loadMore() } }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("codaSearch.loadMore")
                }
            }
        }
    }

    private var currentEmpty: Bool {
        switch model.tab {
        case .all: return model.songs.isEmpty && model.artists.isEmpty
        case .songs: return model.songs.isEmpty
        case .artists: return model.artists.isEmpty
        case .albums: return model.albums.isEmpty
        case .playlists: return model.playlists.isEmpty
        }
    }

    @ViewBuilder
    private var singleProviderResults: some View {
        if loadedCardRequest != resultKey || model.isLoading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                .accessibilityIdentifier("codaSearch.loading")
        } else if let error = model.errorMessage {
            ErrorStateView(message: error) {
                Task {
                    let request = resultKey
                    guard isCurrentProviderScope else { return }
                    await model.load(tab: model.tab)
                    guard !Task.isCancelled, request == resultKey else { return }
                    loadedCardRequest = request
                }
            }
            .accessibilityIdentifier("codaSearch.failure")
        } else if currentEmpty {
            EmptyStateView(icon: "magnifyingglass", title: "没有找到相关结果")
                .frame(minHeight: 260)
                .accessibilityIdentifier("codaSearch.empty")
        } else {
            Text("\(account.provider.name) · \(model.tab.rawValue)")
                .font(Theme.Typography.sectionTitle)
                .padding(.horizontal, phoneLayout.contentInset)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("codaSearch.cardProviderLabel")
            cardResults
            cardPageFooter
        }
    }

    @ViewBuilder
    private var cardResults: some View {
        switch model.tab {
        case .artists:
            CardGrid(minWidth: 140, fixedColumnWidth: false) { artistCards(model.artists) }
                .padding(.horizontal, phoneLayout.contentInset)
        case .albums:
            CardGrid { albumCards(model.albums) }
                .padding(.horizontal, phoneLayout.contentInset)
        case .playlists:
            CardGrid { playlistCards(model.playlists) }
                .padding(.horizontal, phoneLayout.contentInset)
        case .all, .songs:
            EmptyView() // Entity aggregation is deliberately not offered.
        }
    }

    @ViewBuilder
    private var cardPageFooter: some View {
        let page = model.horizontalLoading(for: model.tab)
        if page.isLoading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 44)
        } else if page.hasMore || page.error != nil {
            VStack(spacing: Theme.Spacing.small) {
                if let error = page.error {
                    Text(error).font(Theme.Typography.secondary).foregroundStyle(.secondary)
                }
                Button(page.error == nil ? "加载更多" : "加载更多失败，点击重试") {
                    Task {
                        guard isCurrentProviderScope else { return }
                        await model.loadMoreCards(model.tab)
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("codaSearch.loadMoreCards")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, phoneLayout.contentInset)
        }
    }

    private func artistCards(_ items: some Collection<ArtistSummary>) -> some View {
        ForEach(Array(items)) { artist in
            // Use the shared route so pushed pages receive iPad clearance,
            // the back row, and navigation-path lifecycle handling.
            NavigationLink(value: Destination.artist(artist.id)) {
                VStack(spacing: Theme.Spacing.small) {
                    CachedAsyncImage(url: artist.picUrl?.resizedImageURL(256))
                        .frame(width: 128, height: 128)
                        .clipShape(Circle())
                    Text(artist.name)
                        .font(Theme.Typography.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .frame(width: 140)
            }
            .buttonStyle(.plain)
        }
    }

    private func albumCards(_ items: some Collection<AlbumSummary>) -> some View {
        ForEach(Array(items)) { album in
            NavigationLink(value: Destination.album(album.id)) {
                CoverCardBody(
                    coverURL: album.picUrl?.resizedImageURL(384),
                    title: album.name,
                    subtitle: album.artistName
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func playlistCards(_ items: some Collection<PlaylistSummary>) -> some View {
        ForEach(Array(items)) { playlist in
            NavigationLink(value: Destination.playlist(playlist.id)) {
                PlaylistCoverCard(playlist: playlist)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct MusicHighlights: View {
    let active: Bool
    @EnvironmentObject private var account: AccountStore
    @Environment(\.openDestination) private var open
    @Environment(\.colorScheme) private var scheme
    @State private var tracks: [Track] = []
    @State private var picks: [PlaylistSummary] = []
    @State private var selected = 0
    @State private var retry = 0
    @State private var failed = false
    private var green: Color { Color(red: 0.36, green: 0.45, blue: 0.05) }
    private var tile: Color { scheme == .dark ? Color(white: 0.15) : .white }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if tracks.isEmpty {
                if failed { Button("重新加载发现音乐") { retry += 1 }.padding() }
                else { ProgressView().frame(maxWidth: .infinity, minHeight: 165) }
            } else {
                TabView(selection: $selected) {
                    ForEach(Array(tracks.prefix(5).enumerated()), id: \.offset) { n, song in
                        hero(song, at: n).tag(n)
                    }
                }.tabViewStyle(.page(indexDisplayMode: .never)).frame(height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 23)).shadow(color: .black.opacity(0.14), radius: 12, y: 8)
                if let pick = tracks.last { ticket(pick) }
            }
            HStack(spacing: 12) {
                action(title: account.provider.supports(.dailySongs) ? "每日推荐" : "热门榜单", icon: "arrow.up.right", subtitle: account.provider.name) {
                    if account.provider.supports(.dailySongs) { open(.daily) } else { open(.toplists) }
                }
                action(title: account.provider.supports(.personalFM) ? "私人 FM" : "随机听", icon: "play.fill", subtitle: tracks.first?.name ?? account.provider.name) {
                    if account.provider.supports(.personalFM) { PlayerService.shared.startFM() }
                    else if !tracks.isEmpty { PlayerService.shared.play(tracks: tracks.shuffled(), source: .none) }
                }
            }
            if !picks.isEmpty {
                HStack {
                    Text("✦").foregroundStyle(green)
                    Text("推荐歌单").font(.system(size: 19, weight: .bold))
                        .overlay(alignment: .bottomLeading) { Capsule().fill(green).frame(width: 29, height: 2).rotationEffect(.degrees(-6)).offset(y: 6) }
                    Spacer()
                    Button { picks.shuffle() } label: { Label("换一批", systemImage: "arrow.clockwise") }.font(.subheadline).foregroundStyle(.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(picks.prefix(12)) { pick in
                            Button { open(.playlist(pick.id)) } label: {
                                VStack(alignment: .leading) {
                                    CachedAsyncImage(url: pick.coverURL?.resizedImageURL(320)).frame(width: 135, height: 135).clipShape(RoundedRectangle(cornerRadius: 16))
                                    Text(pick.name).font(.subheadline.bold()).lineLimit(2).multilineTextAlignment(.leading)
                                }.frame(width: 135)
                            }
                        }
                    }
                }
            }
            if !tracks.isEmpty {
                Text("✦  为你推荐").font(.headline)
                TrackListView(tracks: tracks, sourceBadgeText: account.provider.name)
            }
        }.buttonStyle(.plain).padding(.horizontal, 16)
        .task(id: "\(account.sessionRevision):\(active):\(retry)") {
            guard active else { return }
            failed = false
            let ticket = MusicProviderContext.shared.ticket
            async let playlists = try? NeteaseAPI.personalizedPlaylists(limit: 30)
            let charts = try? await NeteaseAPI.toplists()
            if let first = charts?.first, let preview = try? await NeteaseAPI.toplistPreviewTracks(id: first.id),
               !Task.isCancelled, ticket == MusicProviderContext.shared.ticket {
                tracks = preview.tracks.filter { $0.musicProvider == account.provider }
                selected = 0
            }
            let list = await playlists
            guard !Task.isCancelled, ticket == MusicProviderContext.shared.ticket else { return }
            failed = tracks.isEmpty
            picks = list ?? []
        }
    }
    private func hero(_ song: Track, at position: Int) -> some View {
        HStack(spacing: 24) {
            CachedAsyncImage(url: song.album.picUrl?.resizedImageURL(340))
                .frame(width: 106, height: 106).clipped()
                .overlay(Rectangle().stroke(.white.opacity(0.46)).rotationEffect(.degrees(3)))
                .overlay(Rectangle().stroke(.white.opacity(0.46)).rotationEffect(.degrees(-3)))
            VStack(alignment: .leading, spacing: 6) {
                Text("✦  为你推荐 · \(song.musicProvider.name)").font(.caption.bold()).foregroundStyle(Color(red: 0.82, green: 0.97, blue: 0.24))
                Text(song.name).font(.title3.bold())
                Text(song.artistNames).font(.subheadline).foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Button { PlayerService.shared.play(tracks: tracks, source: .none, startAt: song) } label: {
                        Label("播放", systemImage: "play.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
                            .padding(.horizontal, 11).frame(height: 30).background(.white, in: Capsule())
                    }
                    Spacer(minLength: 2)
                    ForEach(0..<min(5, tracks.count), id: \.self) { i in
                        Capsule().fill(i == position ? Color.yellow : Color.white.opacity(0.42)).frame(width: i == position ? 14 : 5, height: 5)
                    }
                }
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.white)
            .background(LinearGradient(colors: [.black, Color(red: 0.16, green: 0.21, blue: 0.2), Color(white: 0.19)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
    private func ticket(_ song: Track) -> some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(Date.now.formatted(.dateTime.month(.twoDigits)) + "月").font(.caption.bold()).foregroundStyle(Color.purple)
                Text(Date.now.formatted(.dateTime.day())).font(.system(size: 28, weight: .black, design: .rounded))
                Text(Date.now.formatted(.dateTime.weekday(.abbreviated))).font(.caption).foregroundStyle(.secondary)
            }.frame(width: 58)
            Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 1, height: 58)
            VStack(alignment: .leading, spacing: 5) {
                Text("今日乐签").font(.caption.bold()).foregroundStyle(Color.purple)
                Text("「\(song.name)」").font(.headline).lineLimit(1)
                Text(song.artistNames).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            CachedAsyncImage(url: song.album.picUrl?.resizedImageURL(160)).frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 7)).rotationEffect(.degrees(5))
        }.foregroundStyle(Color.black).padding(14).frame(height: 96).background(Color(red: 0.97, green: 0.94, blue: 0.87), in: RoundedRectangle(cornerRadius: 20))
    }
    private func action(title: String, icon: String, subtitle: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 9) {
                HStack { Text(title).font(.headline.bold()).lineLimit(1); Spacer(minLength: 0)
                    Image(systemName: icon).font(.system(size: 13, weight: .black)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(.black, in: Circle())
                }
                Spacer(minLength: 4)
                Text(subtitle).font(.subheadline).lineLimit(1).foregroundStyle(.secondary)
            }.padding(14).frame(maxWidth: .infinity, minHeight: 103, alignment: .leading)
                .background(tile, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.secondary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [5,4])))
        }.buttonStyle(.plain)
    }
}
