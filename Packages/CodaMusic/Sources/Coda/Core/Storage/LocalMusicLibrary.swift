import Combine
import Foundation

/// A device-only library. This file is intentionally separate from every provider's
/// account collections; it contains catalog metadata and provider identifiers only.
@MainActor
final class LocalMusicLibrary: ObservableObject {
    static let shared = LocalMusicLibrary()

    struct Playlist: Codable, Hashable, Identifiable {
        let id: UUID
        var name: String
        let createdAt: Date
        var songs: [LocalLibrarySong]

        init(id: UUID = UUID(), name: String, createdAt: Date = Date(), songs: [LocalLibrarySong] = []) {
            self.id = id
            self.name = name
            self.createdAt = createdAt
            self.songs = songs
        }
    }

    struct Snapshot: Codable, Equatable {
        static let currentVersion = 1
        var version: Int = currentVersion
        var favorites: [LocalLibrarySong] = []
        var playlists: [Playlist] = []
    }

    enum FavoriteIntent: Equatable {
        /// A local favorite owns this toggle, regardless of the active account
        /// or the provider currently being browsed.
        case removeLocal
        /// No local record exists; the caller may preserve its normal account
        /// favorite behavior (including the logged-out local fallback).
        case delegateToAccount
    }

    enum StoreError: LocalizedError {
        case unreadable(String)
        case unsupportedVersion(Int)
        case invalidName
        case invalidTrack
        case playlistNotFound
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let detail): return "本机音乐库无法读取，原文件已保留：\(detail)"
            case .unsupportedVersion(let version): return "本机音乐库版本 \(version) 暂不支持，原文件已保留"
            case .invalidName: return "请输入歌单名称"
            case .invalidTrack: return "歌曲缺少有效的平台来源或稳定编号"
            case .playlistNotFound: return "本机歌单不存在"
            case .writeFailed(let detail): return "本机音乐库保存失败：\(detail)"
            }
        }
    }

    @Published private(set) var snapshot: Snapshot
    @Published private(set) var loadError: String?
    private let fileURL: URL
    private var writesAllowed = true

    init(fileURL: URL = CodaPaths.applicationSupport.appendingPathComponent("local-music-library-v1.json")) {
        self.fileURL = fileURL
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            snapshot = Snapshot()
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode(Snapshot.self, from: data)
            guard decoded.version == Snapshot.currentVersion else {
                writesAllowed = false
                snapshot = Snapshot()
                loadError = StoreError.unsupportedVersion(decoded.version).localizedDescription
                return
            }
            snapshot = Self.validated(decoded)
        } catch {
            // Never replace an unreadable/unknown-version file with an empty library.
            writesAllowed = false
            snapshot = Snapshot()
            loadError = StoreError.unreadable(error.localizedDescription).localizedDescription
        }
    }

    var favorites: [LocalLibrarySong] { snapshot.favorites }
    var playlists: [Playlist] { snapshot.playlists }

    func containsFavorite(_ identity: MusicTrackIdentity) -> Bool {
        snapshot.favorites.contains { $0.identity == identity }
    }

    func containsFavorite(trackID: Int) -> Bool {
        snapshot.favorites.contains { $0.appTrackID == trackID }
    }

    /// Local ownership is decided by the complete provider identity, never by
    /// the currently selected account or by a bare numeric app track ID.
    func favoriteIntent(for track: Track) -> FavoriteIntent {
        containsFavorite(track.musicIdentity) ? .removeLocal : .delegateToAccount
    }

    /// Removes exactly this provider-scoped local favorite, if present.
    /// Returning `false` is an idempotent no-op and does not touch the store.
    @discardableResult
    func removeFavorite(_ track: Track) throws -> Bool {
        let item: LocalLibrarySong
        do { item = try LocalLibrarySong(track: track) }
        catch { throw StoreError.invalidTrack }
        guard let index = snapshot.favorites.firstIndex(where: { $0.identity == item.identity }) else {
            return false
        }
        var next = snapshot
        next.favorites.remove(at: index)
        try commit(next)
        return true
    }

    @discardableResult
    func toggleFavorite(_ track: Track) throws -> Bool {
        let item: LocalLibrarySong
        do { item = try LocalLibrarySong(track: track) }
        catch { throw StoreError.invalidTrack }
        var next = snapshot
        if let index = next.favorites.firstIndex(where: { $0.identity == item.identity }) {
            next.favorites.remove(at: index)
            try commit(next)
            return false
        }
        next.favorites.insert(item, at: 0)
        try commit(next)
        return true
    }

    func createPlaylist(named rawName: String) throws -> Playlist {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StoreError.invalidName }
        let playlist = Playlist(name: name)
        var next = snapshot
        next.playlists.insert(playlist, at: 0)
        try commit(next)
        return playlist
    }

    @discardableResult
    func add(_ track: Track, to playlistID: UUID) throws -> Bool {
        let item: LocalLibrarySong
        do { item = try LocalLibrarySong(track: track) }
        catch { throw StoreError.invalidTrack }
        var next = snapshot
        guard let index = next.playlists.firstIndex(where: { $0.id == playlistID }) else {
            throw StoreError.playlistNotFound
        }
        guard !next.playlists[index].songs.contains(where: { $0.identity == item.identity }) else { return false }
        next.playlists[index].songs.append(item)
        try commit(next)
        return true
    }

    func remove(_ track: LocalLibrarySong, from playlistID: UUID) throws {
        var next = snapshot
        guard let index = next.playlists.firstIndex(where: { $0.id == playlistID }) else {
            throw StoreError.playlistNotFound
        }
        next.playlists[index].songs.removeAll { $0.identity == track.identity }
        try commit(next)
    }

    func deletePlaylist(_ playlistID: UUID) throws {
        var next = snapshot
        next.playlists.removeAll { $0.id == playlistID }
        try commit(next)
    }

    func playlist(_ id: UUID) -> Playlist? { snapshot.playlists.first { $0.id == id } }

    private func commit(_ next: Snapshot) throws {
        guard writesAllowed else {
            throw StoreError.unreadable(loadError ?? "文件不可安全覆盖")
        }
        var normalized = Self.validated(next)
        normalized.version = Snapshot.currentVersion
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(normalized)
            try data.write(to: fileURL, options: .atomic)
            snapshot = normalized
            loadError = nil
        } catch {
            throw StoreError.writeFailed(error.localizedDescription)
        }
    }

    private static func validated(_ value: Snapshot) -> Snapshot {
        var result = value
        var seenFavorites = Set<MusicTrackIdentity>()
        result.favorites = result.favorites.filter { seenFavorites.insert($0.identity).inserted }
        result.playlists = result.playlists.map { playlist in
            var copy = playlist
            var seen = Set<MusicTrackIdentity>()
            copy.songs = copy.songs.filter { seen.insert($0.identity).inserted }
            return copy
        }
        return result
    }
}

/// Explicit, stable provider identity plus only durable track metadata. ProviderSong
/// has no audio URL, cookie, or credential fields; artwork is catalog metadata.
struct LocalLibrarySong: Codable, Hashable, Identifiable {
    let identity: MusicTrackIdentity
    let appTrackID: Int
    let providerSong: ProviderSong
    var id: MusicTrackIdentity { identity }

    init(track: Track) throws {
        guard !track.isDeviceMedia else { throw LocalMusicLibrary.StoreError.invalidTrack }
        guard let source = track.platformSong ?? Self.netEaseSong(from: track),
              MusicProvider(rawValue: source.source.rawValue) != nil else {
            throw LocalMusicLibrary.StoreError.invalidTrack
        }
        let provider = MusicProvider(rawValue: source.source.rawValue) ?? .netease
        let stableID: String
        switch provider {
        case .netease:
            guard source.id > 0 else { throw LocalMusicLibrary.StoreError.invalidTrack }
            stableID = String(source.id)
        case .qq:
            guard let mid = source.qqMid?.trimmingCharacters(in: .whitespacesAndNewlines), !mid.isEmpty else {
                throw LocalMusicLibrary.StoreError.invalidTrack
            }
            stableID = mid
        case .qishui:
            guard let id = source.qishui?.trackID, !id.isEmpty else { throw LocalMusicLibrary.StoreError.invalidTrack }
            stableID = id
        case .kugou:
            if let cloud = source.kugouCloud {
                guard !cloud.ownerID.isEmpty, !cloud.fileID.isEmpty else { throw LocalMusicLibrary.StoreError.invalidTrack }
                stableID = "cloud:\(cloud.ownerID):\(cloud.fileID)"
            } else if let hash = source.kugouHash?.trimmingCharacters(in: .whitespacesAndNewlines), !hash.isEmpty {
                stableID = "hash:\(hash.lowercased())"
            } else if let audioID = source.kugouAlbumAudioId, !audioID.isEmpty {
                stableID = "audio:\(audioID)"
            } else {
                throw LocalMusicLibrary.StoreError.invalidTrack
            }
        }
        identity = MusicTrackIdentity(provider: provider, songID: stableID)
        appTrackID = track.id
        providerSong = source
    }

    @MainActor
    func makeTrack() throws -> Track {
        guard MusicProvider(rawValue: providerSong.source.rawValue) == identity.provider else {
            throw LocalMusicLibrary.StoreError.invalidTrack
        }
        if identity.provider == .netease {
            let artists = providerSong.artists.split(separator: "/").map { ArtistRef(id: 0, name: String($0).trimmingCharacters(in: .whitespaces)) }
            let album = AlbumRef(id: 0, name: providerSong.album, picUrl: providerSong.coverURL?.absoluteString)
            return Track(id: providerSong.id, song: providerSong, artists: artists, album: album)
        }
        return try PlatformMusicAPI.shared.register(providerSong)
    }

    private static func netEaseSong(from track: Track) -> ProviderSong? {
        guard track.id > 0 else { return nil }
        return ProviderSong(id: track.id, name: track.name, artists: track.artistNames,
            album: track.album.name, coverURL: track.album.picUrl.flatMap(URL.init(string:)),
            duration: track.duration, source: .netease, fee: track.fee)
    }
}

extension MusicTrackIdentity {
    var displayProvider: String { provider.name }
}
