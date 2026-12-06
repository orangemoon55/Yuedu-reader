import SwiftUI

/// Empty-query content uses the same provider services as Home, never a search
/// for a made-up keyword and never an activation of the shared account.
@MainActor
enum CodaSearchRecommendationLoader {
    struct Chart: Identifiable {
        let provider: MusicProvider
        let id: String
        let title: String
        let tracks: [Track]
    }

    static func artists(provider: MusicProvider, current _: Track?) async throws -> [ProviderArtist] {
        guard provider.supports(.topArtists) else { throw MusicProviderError.unsupported }
        // HomeViewModel and HomeBrowseView both use topArtists(), whose dispatch
        // is active-session bound. Never activate an account for a local picker.
        guard provider == MusicProviderContext.shared.current else { throw MusicProviderError.unsupported }
        try Task.checkCancellation()
        let ticket = MusicProviderContext.shared.ticket
        let session = AccountStore.shared.sessionRevision
        let epoch = AccountStore.shared.authenticationEpoch
        // Use Home's exact loader, not its raw shared array: Home's private
        // authentication binding cannot be validated here after an account swap.
        let items = try await NeteaseAPI.topArtists()
        try Task.checkCancellation()
        try MusicProviderContext.shared.check(ticket)
        guard AccountStore.shared.sessionRevision == session,
              AccountStore.shared.authenticationEpoch == epoch else { throw CancellationError() }
        // Preserve the registered QQ/Kugou artist IDs and artwork; never
        // reinterpret a provider's synthetic identifier as a NetEase artist ID.
        return items.map { LocalMusicEntityReference.artist(from: $0) }
            .filter { $0.source.rawValue == provider.rawValue }
    }

    static func playlists(provider: MusicProvider) async throws -> [ProviderPlaylist] {
        let ticket = MusicProviderContext.shared.ticket
        let items: [ProviderPlaylist]
        switch provider {
        case .netease:
            // The Home NetEase recommendation API is active-session bound.
            // Do not switch accounts behind the user's source picker.
            guard MusicProviderContext.shared.current == .netease else { throw MusicProviderError.unsupported }
            let rows = try await NeteaseAPI.personalizedPlaylists(limit: 24)
            items = rows.map { ProviderPlaylist(id: $0.id, name: $0.name,
                coverURL: $0.coverURL.flatMap(URL.init(string:)), source: .netease) }
        case .qq:
            do {
                let feed = try await QQMusicAPI.shared.discoveryPlaylists(limit: 24)
                try Task.checkCancellation()
                items = feed.isEmpty ? try await QQMusicAPI.shared.hotPlaylists(limit: 24) : feed
            } catch is CancellationError { throw CancellationError() }
            catch {
                try Task.checkCancellation()
                try MusicProviderContext.shared.check(ticket)
                items = try await QQMusicAPI.shared.hotPlaylists(limit: 24)
            }
        case .kugou: items = try await KugouMusicAPI.shared.recommendPlaylists(limit: 24)
        case .qishui: items = try await QishuiMusicAPI.shared.recommendedPlaylists(limit: 24)
        }
        try Task.checkCancellation()
        try MusicProviderContext.shared.check(ticket)
        return items.filter { $0.source.rawValue == provider.rawValue }
    }

    static func charts(provider: MusicProvider) async throws -> [Chart] {
        guard provider.supports(.toplists) else { throw MusicProviderError.unsupported }
        let ticket = MusicProviderContext.shared.ticket
        func check() throws {
            try Task.checkCancellation()
            try MusicProviderContext.shared.check(ticket)
        }
        var result: [Chart] = []
        switch provider {
        case .netease:
            guard MusicProviderContext.shared.current == .netease else { throw MusicProviderError.unsupported }
            let rows = try await NeteaseAPI.toplists()
            try check()
            let leading = HomeViewModel.homeToplistIDs.compactMap { id in rows.first { $0.id == id } }
            var seen = Set<Int>()
            for row in (leading + rows).filter({ seen.insert($0.id).inserted }).prefix(2) {
                let preview = try await NeteaseAPI.toplistPreviewTracks(id: row.id)
                try check()
                result.append(.init(provider: provider, id: "netease:\(row.id)", title: row.name, tracks: preview.tracks))
            }
        case .qq:
            let rows = try await QQMusicAPI.shared.topLists()
            try check()
            for row in rows.prefix(2) {
                let songs = try await QQMusicAPI.shared.topListSongs(topid: row.id, limit: 10)
                try check()
                result.append(.init(provider: provider, id: "qq:\(row.id)", title: row.name,
                    tracks: try PlatformMusicAPI.shared.tracks(songs)))
            }
        case .kugou:
            let rows = try await KugouMusicAPI.shared.topLists()
            try check()
            for row in rows.prefix(2) {
                let songs = try await KugouMusicAPI.shared.rankSongs(rankID: row.id, limit: 10)
                try check()
                result.append(.init(provider: provider, id: "kugou:\(row.id)", title: row.name,
                    tracks: try PlatformMusicAPI.shared.tracks(songs)))
            }
        case .qishui:
            let rows = try await QishuiMusicAPI.shared.charts()
            try check()
            for row in rows.prefix(2) {
                let entries = try await QishuiMusicAPI.shared.chartEntries(id: row.id)
                try check()
                result.append(.init(provider: provider, id: "qishui:\(row.id)", title: row.name,
                    tracks: try PlatformMusicAPI.shared.tracks(Array(entries.prefix(10)).map(\.song))))
            }
        }
        return result
    }
}

@MainActor
final class CodaSearchRecommendationsModel: ObservableObject {
    typealias ArtistLoader = (MusicProvider, Track?) async throws -> [ProviderArtist]
    typealias PlaylistLoader = (MusicProvider) async throws -> [ProviderPlaylist]
    typealias ChartLoader = (MusicProvider) async throws -> [CodaSearchRecommendationLoader.Chart]
    @Published private(set) var key: String?
    @Published private(set) var artists: [ProviderArtist] = []
    @Published private(set) var playlists: [ProviderPlaylist] = []
    @Published private(set) var charts: [CodaSearchRecommendationLoader.Chart] = []
    @Published private(set) var messages: [String] = []
    @Published private(set) var isLoading = false
    private var generation = UUID()
    private let artistLoader: ArtistLoader
    private let playlistLoader: PlaylistLoader
    private let chartLoader: ChartLoader

    init(artists: @escaping ArtistLoader = { try await CodaSearchRecommendationLoader.artists(provider: $0, current: $1) },
         playlists: @escaping PlaylistLoader = { try await CodaSearchRecommendationLoader.playlists(provider: $0) },
         charts: @escaping ChartLoader = { try await CodaSearchRecommendationLoader.charts(provider: $0) }) {
        artistLoader = artists; playlistLoader = playlists; chartLoader = charts
    }

    func cancel() {
        generation = UUID(); key = nil; isLoading = false
        artists = []; playlists = []; charts = []; messages = []
    }

    func load(key: String, tab: SearchViewModel.Tab, providers: [MusicProvider],
              current: Track?, fixture: Bool) async {
        cancel()
        self.key = key
        guard !fixture else { messages = ["本地 UI 测试不请求网络推荐"]; return }
        let request = generation
        let ticket = MusicProviderContext.shared.ticket
        let session = AccountStore.shared.sessionRevision
        let epoch = AccountStore.shared.authenticationEpoch
        isLoading = true
        defer { if generation == request { isLoading = false } }
        func accepts() -> Bool {
            !Task.isCancelled && generation == request && self.key == key
                && MusicProviderContext.shared.ticket == ticket
                && AccountStore.shared.sessionRevision == session
                && AccountStore.shared.authenticationEpoch == epoch
        }
        // Provider batches are independent: an unsupported source never hides
        // successful charts from other sources. No debounce for empty queries.
        for provider in providers {
            guard accepts() else { return }
            do {
                switch tab {
                case .artists:
                    let rows = try await artistLoader(provider, current)
                    guard accepts() else { return }
                    artists = rows
                    if rows.isEmpty { messages.append("\(provider.name) 暂无推荐歌手") }
                case .playlists:
                    let rows = try await playlistLoader(provider)
                    guard accepts() else { return }
                    playlists = rows
                    if rows.isEmpty { messages.append("\(provider.name) 暂无精选歌单") }
                default:
                    let rows = try await chartLoader(provider)
                    guard accepts() else { return }
                    charts += rows.filter { !$0.tracks.isEmpty }
                    if rows.allSatisfy({ $0.tracks.isEmpty }) { messages.append("\(provider.name) 暂无可用榜单歌曲") }
                }
            } catch is CancellationError { return }
            catch {
                guard accepts() else { return }
                if case .unsupported? = error as? MusicProviderError {
                    messages.append(tab == .artists
                        ? "\(provider.name) 的首页推荐歌手暂不可用（需要支持此功能的当前平台会话）；仍可输入关键词搜索。"
                        : "\(provider.name) 的此项推荐暂不可用（网易云首页接口需要当前平台会话）；仍可输入关键词搜索。")
                } else {
                    messages.append("\(provider.name) 推荐加载失败，请重试。")
                }
            }
        }
    }
}
