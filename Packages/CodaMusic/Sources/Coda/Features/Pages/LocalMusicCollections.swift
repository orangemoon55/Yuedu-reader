import SwiftUI

/// Durable references for local collections. The source is part of the key;
/// numeric IDs are never routed through the currently selected platform.
@MainActor
enum LocalMusicEntityReference {
    static func artist(from summary: ArtistSummary) -> ProviderArtist {
        if let cached = PlatformMusicAPI.shared.providerArtist(id: summary.id) { return cached }
        return ProviderArtist(id: String(summary.id), name: summary.name,
                              coverURL: summary.picUrl.flatMap(URL.init(string:)), source: .netease)
    }

    static func playlist(from summary: PlaylistSummary) -> ProviderPlaylist {
        if let cached = PlatformMusicAPI.shared.providerPlaylist(id: summary.id) { return cached }
        return ProviderPlaylist(id: summary.id, name: summary.name,
                                coverURL: summary.coverURL.flatMap(URL.init(string:)),
                                trackCount: summary.trackCount, source: .netease)
    }
}

extension ProviderArtist {
    var localCollectionKey: String { "\(source.rawValue):\(id)" }
}

extension ProviderPlaylist {
    var localCollectionKey: String {
        let kind = qishui?.radio != nil || isQQRadio == true
            ? "radio" : (isChart == true ? "chart" : "playlist")
        return "\(source.rawValue):\(kind):\(qishui?.playlistID ?? String(id))"
    }
}

struct LocalLibraryArtist: Codable, Hashable, Identifiable {
    let providerArtist: ProviderArtist
    var id: String { providerArtist.localCollectionKey }
}

struct LocalLibraryPlaylist: Codable, Hashable, Identifiable {
    let providerPlaylist: ProviderPlaylist
    var id: String { providerPlaylist.localCollectionKey }
}

enum LocalMusicEntityFavorite: Hashable {
    case artist(ProviderArtist)
    case playlist(ProviderPlaylist)

    var isArtist: Bool {
        if case .artist = self { return true }
        return false
    }
    var key: String {
        switch self {
        case .artist(let value): return value.localCollectionKey
        case .playlist(let value): return value.localCollectionKey
        }
    }
    var title: String {
        switch self {
        case .artist(let value): return value.name
        case .playlist(let value): return value.name
        }
    }
    var source: ProviderSongSource {
        switch self {
        case .artist(let value): return value.source
        case .playlist(let value): return value.source
        }
    }
}

struct LocalEntityFavoriteButton: View {
    let entity: LocalMusicEntityFavorite
    @ObservedObject private var library = LocalMusicLibrary.shared

    private var isSaved: Bool {
        switch entity {
        case .artist(let value): return library.containsFavoriteArtist(value)
        case .playlist(let value): return library.containsFavoritePlaylist(value)
        }
    }

    var body: some View {
        Button {
            do {
                let saved: Bool
                switch entity {
                case .artist(let value): saved = try library.toggleFavoriteArtist(value)
                case .playlist(let value): saved = try library.toggleFavoritePlaylist(value)
                }
                ToastCenter.shared.show(saved ? "已加入本机收藏" : "已从本机收藏移除")
            } catch {
                ToastCenter.shared.show(error.localizedDescription)
            }
        } label: {
            Image(systemName: isSaved ? "star.fill" : "star")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isSaved ? Theme.accent : .secondary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSaved
            ? (entity.isArtist ? "取消本机收藏歌手" : "取消本机收藏歌单")
            : (entity.isArtist ? "本机收藏歌手" : "本机收藏歌单"))
        .accessibilityValue(isSaved ? "已收藏" : "未收藏")
        .accessibilityIdentifier(entity.isArtist ? "localFavorite.artist.\(entity.key)" : "localFavorite.playlist.\(entity.key)")
    }
}

struct LocalSavedArtistCard: View {
    let artist: ProviderArtist

    var body: some View {
        NavigationLink(value: Destination.savedArtist(artist)) {
            VStack(spacing: Theme.Spacing.small) {
                CachedAsyncImage(url: artist.coverURL?.absoluteString.resizedImageURL(256))
                    .frame(width: 100, height: 100)
                    .clipShape(Circle())
                HStack(spacing: 2) {
                    Text(artist.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    LocalEntityFavoriteButton(entity: .artist(artist))
                }
                .frame(width: 140)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LocalSavedPlaylistCard: View {
    let playlist: ProviderPlaylist

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            NavigationLink(value: Destination.savedPlaylist(playlist)) {
                CoverCardBody(coverURL: playlist.coverURL?.absoluteString.resizedImageURL(384),
                              playlistID: PlatformMusicAPI.shared.routeID(for: playlist),
                              title: playlist.name, subtitle: "\(playlist.trackCount) 首")
            }
            .buttonStyle(.plain)
            HStack {
                Text(playlist.source.name)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                LocalEntityFavoriteButton(entity: .playlist(playlist))
            }
        }
    }
}

struct ProviderSavedArtistView: View {
    let reference: ProviderArtist
    @State private var routeID: Int?

    var body: some View {
        Group {
            if let routeID, MusicProviderContext.shared.current.rawValue == reference.source.rawValue {
                ArtistDetailView(artistID: routeID)
            } else {
                unavailableView(kind: "歌手")
            }
        }
        .onAppear { routeID = PlatformMusicAPI.shared.restore(reference) }
    }

    private func unavailableView(kind: String) -> some View {
        VStack(spacing: Theme.Spacing.component) {
            Image(systemName: "music.mic").font(.system(size: 42)).foregroundStyle(.secondary)
            Text(reference.name).font(.title2.bold())
            Text("这是\(reference.source.name)的\(kind)收藏。请先切换到对应平台，再打开详情。")
                .font(Theme.Typography.secondary).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            LocalEntityFavoriteButton(entity: .artist(reference))
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .padding(Theme.Layout.emptyStateInset)
        .navigationTitle(reference.name)
    }
}

struct ProviderSavedPlaylistView: View {
    let reference: ProviderPlaylist
    @State private var routeID: Int?

    var body: some View {
        Group {
            if let routeID, MusicProviderContext.shared.current.rawValue == reference.source.rawValue {
                PlaylistDetailView(playlistID: routeID)
            } else {
                unavailableView
            }
        }
        .onAppear { routeID = PlatformMusicAPI.shared.restore(reference) }
    }

    private var unavailableView: some View {
        VStack(spacing: Theme.Spacing.component) {
            Image(systemName: "music.note.list").font(.system(size: 42)).foregroundStyle(.secondary)
            Text(reference.name).font(.title2.bold())
            Text("这是\(reference.source.name)的歌单收藏。请先切换到对应平台，再打开详情。")
                .font(Theme.Typography.secondary).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            LocalEntityFavoriteButton(entity: .playlist(reference))
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .padding(Theme.Layout.emptyStateInset)
        .navigationTitle(reference.name)
    }
}

extension ProviderSongSource {
    var name: String {
        switch self {
        case .netease: return "网易云音乐"
        case .qq: return "QQ 音乐"
        case .kugou: return "酷狗音乐"
        case .qishui: return "汽水音乐"
        }
    }
}
