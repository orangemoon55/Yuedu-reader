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
        /// Device-owned collection references. They retain provider-native IDs and
        /// are deliberately separate from the active account's remote library.
        var favoriteArtists: [LocalLibraryArtist] = []
        var favoritePlaylists: [LocalLibraryPlaylist] = []
        struct PreservedMigrationRow: Codable, Hashable {
            let scope: String
            let row: LocalLibrarySong
        }
        // Optional v1 extensions; decodeIfPresent below keeps old snapshots readable.
        var preservedMigrationRows: [PreservedMigrationRow] = []
        private enum CodingKeys: String, CodingKey {
            case version, favorites, playlists, favoriteArtists, favoritePlaylists, preservedMigrationRows
        }
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decode(Int.self, forKey: .version)
            favorites = try c.decode([LocalLibrarySong].self, forKey: .favorites)
            playlists = try c.decode([Playlist].self, forKey: .playlists)
            favoriteArtists = try c.decodeIfPresent([LocalLibraryArtist].self, forKey: .favoriteArtists) ?? []
            favoritePlaylists = try c.decodeIfPresent([LocalLibraryPlaylist].self, forKey: .favoritePlaylists) ?? []
            preservedMigrationRows = try c.decodeIfPresent([PreservedMigrationRow].self, forKey: .preservedMigrationRows) ?? []
        }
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
        case sourceUnavailable
        case missingAudio
        case invalidPayload
        case playlistNotFound
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let detail): return "本机音乐库无法读取，原文件已保留：\(detail)"
            case .unsupportedVersion(let version): return "本机音乐库版本 \(version) 暂不支持，原文件已保留"
            case .invalidName: return "请输入歌单名称"
            case .invalidTrack: return "歌曲缺少有效的平台来源或稳定编号"
            case .sourceUnavailable: return "自定义音源已删除、停用或提供方不可用"
            case .missingAudio: return "导入的音频已删除或文件不可用"
            case .invalidPayload: return "歌曲引用或音源数据无效，原有收藏仍保留"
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
    var favoriteArtists: [LocalLibraryArtist] { snapshot.favoriteArtists }
    var favoritePlaylists: [LocalLibraryPlaylist] { snapshot.favoritePlaylists }

    /// A display/content key intentionally ignores provider IDs. It is used only
    /// for local favorite ownership; playback and queue identity remain provider-scoped.
    nonisolated static func normalizedSongKey(name: String, artists: String) -> String {
        func normalize(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .lowercased(with: Locale(identifier: "en_US_POSIX"))
                .unicodeScalars
                .filter { CharacterSet.alphanumerics.contains($0) }
                .map(String.init)
                .joined()
        }
        let title = normalize(name)
        let artist = normalize(artists)
        return title.isEmpty || artist.isEmpty ? "" : title + "|" + artist
    }

    func containsFavorite(_ identity: MusicTrackIdentity) -> Bool {
        snapshot.favorites.contains { $0.identity == identity }
    }

    func containsFavorite(_ track: Track) -> Bool {
        guard let item = try? LocalLibrarySong(track: track) else { return false }
        return containsFavorite(item)
    }

    func containsFavorite(_ item: LocalLibrarySong) -> Bool {
        snapshot.favorites.contains { $0.contentKey == item.contentKey }
    }

    func containsFavorite(trackID: Int) -> Bool {
        snapshot.favorites.contains { $0.appTrackID == trackID }
    }

    func containsFavoriteArtist(_ artist: ProviderArtist) -> Bool {
        snapshot.favoriteArtists.contains { $0.providerArtist.localCollectionKey == artist.localCollectionKey }
    }

    func containsFavoritePlaylist(_ playlist: ProviderPlaylist) -> Bool {
        snapshot.favoritePlaylists.contains { $0.providerPlaylist.localCollectionKey == playlist.localCollectionKey }
    }

    func favoriteIntent(for track: Track) -> FavoriteIntent {
        containsFavorite(track) ? .removeLocal : .delegateToAccount
    }

    /// Removes every provider row representing the same normalized song content.
    /// The retained queue identity is not rewritten; only local favorite ownership
    /// is content-keyed across providers.
    @discardableResult
    func removeFavorite(_ track: Track) throws -> Bool {
        let item: LocalLibrarySong
        do { item = try LocalLibrarySong(track: track) }
        catch { throw StoreError.invalidTrack }
        let key = item.contentKey
        guard snapshot.favorites.contains(where: { $0.contentKey == key }) else { return false }
        var next = snapshot
        next.favorites.removeAll { $0.contentKey == key }
        try commit(next)
        return true
    }

    /// Removal never resolves a missing file or executes a removed source.
    @discardableResult
    func removeFavorite(_ item: LocalLibrarySong) throws -> Bool {
        guard snapshot.favorites.contains(where: { $0.contentKey == item.contentKey }) else { return false }
        var next = snapshot
        next.favorites.removeAll { $0.contentKey == item.contentKey }
        try commit(next)
        return true
    }

    @discardableResult
    func toggleFavorite(_ track: Track) throws -> Bool {
        let item: LocalLibrarySong
        do { item = try LocalLibrarySong(track: track) }
        catch { throw StoreError.invalidTrack }
        return try toggleFavorite(item)
    }

    /// Durable local references can be moved between local collections even when
    /// their file/source has since disappeared. Playback performs the live check.
    @discardableResult
    func toggleFavorite(_ item: LocalLibrarySong) throws -> Bool {
        var next = snapshot
        if next.favorites.contains(where: { $0.contentKey == item.contentKey }) {
            next.favorites.removeAll { $0.contentKey == item.contentKey }
            try commit(next)
            return false
        }
        next.favorites.insert(item, at: 0)
        try commit(next)
        return true
    }

    @discardableResult
    func toggleFavoriteArtist(_ artist: ProviderArtist) throws -> Bool {
        var next = snapshot
        if next.favoriteArtists.contains(where: { $0.providerArtist.localCollectionKey == artist.localCollectionKey }) {
            next.favoriteArtists.removeAll { $0.providerArtist.localCollectionKey == artist.localCollectionKey }
            try commit(next)
            return false
        }
        next.favoriteArtists.insert(LocalLibraryArtist(providerArtist: artist), at: 0)
        try commit(next)
        return true
    }

    @discardableResult
    func toggleFavoritePlaylist(_ playlist: ProviderPlaylist) throws -> Bool {
        var next = snapshot
        if next.favoritePlaylists.contains(where: { $0.providerPlaylist.localCollectionKey == playlist.localCollectionKey }) {
            next.favoritePlaylists.removeAll { $0.providerPlaylist.localCollectionKey == playlist.localCollectionKey }
            try commit(next)
            return false
        }
        next.favoritePlaylists.insert(LocalLibraryPlaylist(providerPlaylist: playlist), at: 0)
        try commit(next)
        return true
    }

    /// Rehydrates provider-native entity metadata before any local card is opened.
    func restoreFavoriteEntityCatalog() {
        for item in snapshot.favoriteArtists { _ = PlatformMusicAPI.shared.restore(item.providerArtist) }
        for item in snapshot.favoritePlaylists { _ = PlatformMusicAPI.shared.restore(item.providerPlaylist) }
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
        return try add(item, to: playlistID)
    }

    /// Preserve a library row in another local collection without resolving it.
    @discardableResult
    func add(_ item: LocalLibrarySong, to playlistID: UUID) throws -> Bool {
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
        var archived = Set<Snapshot.PreservedMigrationRow>()
        result.preservedMigrationRows = result.preservedMigrationRows.filter { archived.insert($0).inserted }
        func visible(_ rows: [LocalLibrarySong], scope: String) -> [LocalLibrarySong] {
            var firstByID: [MusicTrackIdentity: LocalLibrarySong] = [:]
            var kept: [LocalLibrarySong] = []
            for row in rows {
                if let first = firstByID[row.identity] {
                    // Keep first-wins visible semantics, but preserve conflicting custom
                    // resolver AND title/artist/album/duration/appTrackID metadata.
                    if case .custom? = row.deviceReference, first != row {
                        let conflict = Snapshot.PreservedMigrationRow(scope: scope, row: row)
                        if archived.insert(conflict).inserted { result.preservedMigrationRows.append(conflict) }
                    }
                } else { firstByID[row.identity] = row; kept.append(row) }
            }
            return kept
        }
        func visibleByContent(_ rows: [LocalLibrarySong], scope: String) -> [LocalLibrarySong] {
            var firstByKey: [String: LocalLibrarySong] = [:]
            var kept: [LocalLibrarySong] = []
            for row in rows {
                if let first = firstByKey[row.contentKey] {
                    if first != row {
                        let conflict = Snapshot.PreservedMigrationRow(scope: scope, row: row)
                        if archived.insert(conflict).inserted { result.preservedMigrationRows.append(conflict) }
                    }
                } else {
                    firstByKey[row.contentKey] = row
                    kept.append(row)
                }
            }
            return kept
        }
        result.favorites = visibleByContent(visible(result.favorites, scope: "favorites"), scope: "favorites")
        result.playlists = result.playlists.map { playlist in
            var copy = playlist
            copy.songs = visible(copy.songs, scope: "playlist:" + playlist.id.uuidString.lowercased())
            return copy
        }
        var artistKeys = Set<String>()
        result.favoriteArtists = result.favoriteArtists.filter { artistKeys.insert($0.id).inserted }
        var playlistKeys = Set<String>()
        result.favoritePlaylists = result.favoritePlaylists.filter { playlistKeys.insert($0.id).inserted }
        return result
    }
}

/// Explicit, stable provider identity plus only durable track metadata. ProviderSong
/// has no audio URL, cookie, or credential fields; artwork is catalog metadata.
struct LocalLibrarySong: Codable, Hashable, Identifiable {
    let identity: MusicTrackIdentity
    let appTrackID: Int
    let providerSong: ProviderSong
    /// Optional for pre-existing favorites; IDs are native NetEase catalog IDs.
    let neteaseArtists: [ArtistRef]?
    enum DeviceReference: Codable, Hashable {
        case importedAudio(String)
        case custom(CodaCustomTrackReference)
    }
    let deviceReference: DeviceReference?
    var id: MusicTrackIdentity { identity }
    /// Cross-provider content identity for local favorites. Provider identity
    /// remains available for playback and queue validation.
    var contentKey: String {
        let key = LocalMusicLibrary.normalizedSongKey(name: providerSong.name, artists: providerSong.artists)
        if !key.isEmpty { return "content:" + key }
        // Missing catalog labels must not merge unrelated provider references.
        return ["identity", identity.provider.rawValue, identity.songID,
                identity.deviceSourceID ?? "", identity.customProvider ?? ""]
            .map { "\($0.utf8.count):\($0)" }.joined()
    }
    var sourceName: String {
        switch deviceReference {
        case .importedAudio: return "本机音频"
        case .custom(let ref): return "自定义音源 · " + ref.provider
        case nil: return identity.provider.name
        }
    }
    var queueScope: String {
        switch deviceReference {
        case .importedAudio: return "local"
        case .custom(let ref): return "custom:\(ref.sourceID):\(ref.provider)"
        case nil: return "provider:" + identity.provider.rawValue
        }
    }
    private enum CodingKeys: String, CodingKey {
        case identity, appTrackID, providerSong, deviceReference, title, artist, album, duration, neteaseArtists
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let storedIdentity = try c.decode(MusicTrackIdentity.self, forKey: .identity)
        appTrackID = try c.decode(Int.self, forKey: .appTrackID)
        deviceReference = try c.decodeIfPresent(DeviceReference.self, forKey: .deviceReference)
        if let deviceReference {
            guard !c.contains(.providerSong) else { throw LocalMusicLibrary.StoreError.invalidPayload }
            providerSong = ProviderSong(id: 0, name: try c.decode(String.self, forKey: .title),
                artists: try c.decode(String.self, forKey: .artist), album: try c.decode(String.self, forKey: .album),
                coverURL: nil, duration: try c.decode(Double.self, forKey: .duration), source: .netease)
            identity = try Self.migratedIdentity(storedIdentity, for: deviceReference)
            try Self.validate(deviceReference, identity: identity)
            neteaseArtists = nil
        } else {
            identity = storedIdentity
            guard identity.deviceSourceID == nil, identity.customProvider == nil else { throw LocalMusicLibrary.StoreError.invalidPayload }
            providerSong = try c.decode(ProviderSong.self, forKey: .providerSong)
            neteaseArtists = storedIdentity.provider == .netease
                ? try c.decodeIfPresent([ArtistRef].self, forKey: .neteaseArtists)?.filter { $0.id > 0 && !$0.name.isEmpty }
                : nil
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(identity, forKey: .identity)
        try c.encode(appTrackID, forKey: .appTrackID)
        if let deviceReference {
            try Self.validate(deviceReference, identity: identity)
            try c.encode(deviceReference, forKey: .deviceReference)
            // No provider payload, file path, URL, headers, credentials or script.
            try c.encode(providerSong.name, forKey: .title)
            try c.encode(providerSong.artists, forKey: .artist)
            try c.encode(providerSong.album, forKey: .album)
            try c.encode(providerSong.duration, forKey: .duration)
        } else {
            try c.encode(providerSong, forKey: .providerSong)
            try c.encodeIfPresent(neteaseArtists, forKey: .neteaseArtists)
        }
    }
    private static func migratedIdentity(_ stored: MusicTrackIdentity, for value: DeviceReference) throws -> MusicTrackIdentity {
        switch value {
        case .importedAudio(let id):
            let expected = MusicTrackIdentity(provider: .netease, songID: id, deviceSourceID: "local")
            guard stored == expected else { throw LocalMusicLibrary.StoreError.invalidPayload }
            return expected
        case .custom(let reference):
            try reference.validate()
            let legacy = MusicTrackIdentity(provider: .netease, songID: reference.musicInfoJSON,
                deviceSourceID: reference.sourceID, customProvider: reference.provider)
            // Exact safe canonical v1 no-key rows remain readable, not playable.
            guard let stableSongID = reference.stableSongID else {
                guard stored == legacy else { throw LocalMusicLibrary.StoreError.invalidPayload }
                return legacy
            }
            let expected = MusicTrackIdentity(provider: .netease, songID: stableSongID,
                deviceSourceID: reference.sourceID, customProvider: reference.provider)
            guard stored == expected || stored == legacy else { throw LocalMusicLibrary.StoreError.invalidPayload }
            return expected
        }
    }

    private static func validate(_ value: DeviceReference, identity: MusicTrackIdentity) throws {
        switch value {
        case .importedAudio(let id):
            guard CodaMediaPolicy.uuid(id), identity == MusicTrackIdentity(provider: .netease, songID: id, deviceSourceID: "local") else {
                throw LocalMusicLibrary.StoreError.invalidPayload
            }
        case .custom(let reference):
            try reference.validate()
            let expected = reference.stableSongID.map {
                MusicTrackIdentity(provider: .netease, songID: $0, deviceSourceID: reference.sourceID, customProvider: reference.provider)
            }
            let legacy = MusicTrackIdentity(provider: .netease, songID: reference.musicInfoJSON,
                deviceSourceID: reference.sourceID, customProvider: reference.provider)
            guard let object = try JSONSerialization.jsonObject(with: Data(reference.musicInfoJSON.utf8)) as? [String: Any],
                  object["source"] == nil || object["source"] as? String == reference.provider,
                  expected == identity || (expected == nil && identity == legacy),
                  try CodaMediaPolicy.canonicalMetadata(object) == reference.musicInfoJSON else {
                throw LocalMusicLibrary.StoreError.invalidPayload
            }
        }
    }

    init(track: Track) throws {
        neteaseArtists = !track.isDeviceMedia && track.musicProvider == .netease
            ? track.artists.filter { $0.id > 0 && !$0.name.isEmpty } : nil
        if track.isDeviceMedia {
            guard track.platformSong == nil, (track.localAudioID == nil) != (track.customSource == nil) else {
                throw LocalMusicLibrary.StoreError.invalidPayload
            }
            let reference: DeviceReference
            if let id = track.localAudioID { reference = .importedAudio(id) }
            else if let ref = track.customSource {
                guard ref.stableSongID != nil else { throw LocalMusicLibrary.StoreError.invalidTrack }
                reference = .custom(ref)
            }
            else { throw LocalMusicLibrary.StoreError.invalidPayload }
            try Self.validate(reference, identity: track.musicIdentity)
            identity = track.musicIdentity
            appTrackID = track.id
            deviceReference = reference
            // Display-only metadata is normalized and never used for resolution.
            func display(_ text: String) -> String {
                let clean = CodaMediaPolicy.normalizedDisplayText(text)
                let decoded = clean.removingPercentEncoding ?? clean
                return decoded.contains("://") || decoded.hasPrefix("//") ? "" : clean
            }
            providerSong = ProviderSong(id: 0, name: display(track.name), artists: display(track.artistNames),
                album: display(track.album.name), coverURL: nil, duration: track.duration, source: .netease)
            return
        }
        deviceReference = nil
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
        if let deviceReference {
            try Self.validate(deviceReference, identity: identity)
            switch deviceReference {
            case .importedAudio(let id):
                guard let audio = CodaDeviceMediaLibrary.shared.audio.first(where: { $0.id == id }) else {
                    throw LocalMusicLibrary.StoreError.missingAudio
                }
                do { _ = try CodaDeviceMediaLibrary.shared.audioURL(id) }
                catch { throw LocalMusicLibrary.StoreError.missingAudio }
                return audio.makeTrack()
            case .custom(let ref):
                guard ref.stableSongID != nil else { throw LocalMusicLibrary.StoreError.invalidTrack }
                guard let source = CodaDeviceMediaLibrary.shared.sources.first(where: { $0.id == ref.sourceID }),
                      source.isEnabled, source.isApproved,
                      source.providers.contains(where: { $0.id == ref.provider && $0.actions.contains("musicUrl") }) else {
                    throw LocalMusicLibrary.StoreError.sourceUnavailable
                }
                // This creates a reference only. PlayerService's existing resolver,
                // generation and per-source guards still own URL acquisition.
                return Track(deviceName: providerSong.name, artist: providerSong.artists,
                    album: providerSong.album, duration: providerSong.duration, localID: nil, custom: ref)
            }
        }
        guard MusicProvider(rawValue: providerSong.source.rawValue) == identity.provider else {
            throw LocalMusicLibrary.StoreError.invalidTrack
        }
        if identity.provider == .netease {
            let artists = neteaseArtists.flatMap { $0.isEmpty ? nil : $0 }
                ?? providerSong.artists.split(separator: "/").map { ArtistRef(id: 0, name: String($0).trimmingCharacters(in: .whitespaces)) }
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
