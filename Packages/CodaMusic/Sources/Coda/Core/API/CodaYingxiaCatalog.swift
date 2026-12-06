import Foundation
import YingxiaMusic

/// Only the persisted/UI model remains Coda-shaped. Online song discovery is
/// performed by the pinned Yingxia catalogs, never a legacy Coda resolver.
@MainActor
enum CodaYingxiaCatalog {
    enum Failure: LocalizedError {
        case unsupportedCatalog, unsupportedSearch, missingIdentity
        var errorDescription: String? {
            switch self {
            case .unsupportedCatalog: return "映匣目录不支持此旧平台；已保存的收藏和本地文件仍会保留"
            case .unsupportedSearch: return "映匣当前目录未提供这种检索接口"
            case .missingIdentity: return "歌曲缺少真实的映匣平台标识"
            }
        }
    }

    static func platform(_ provider: MusicProvider) throws -> MusicPlatform {
        switch provider {
        case .netease: return .netease
        case .qq: return .qq
        case .kugou, .qishui: throw Failure.unsupportedCatalog
        }
    }

    static func search(_ query: String, type: NeteaseAPI.SearchType,
                       limit: Int, offset: Int, provider: MusicProvider) async throws -> NeteaseAPI.SearchResult {
        let ticket = MusicProviderContext.shared.ticket
        let catalogPlatform = try platform(provider)
        guard limit > 0, offset >= 0, offset <= 1_000_000 else { throw Failure.missingIdentity }
        let count = min(limit, 100)
        var songs: [MusicTrack] = [], collections: [MusicCollection] = []
        let firstPage = offset / 20 + 1, lastPage = (offset + count - 1) / 20 + 1
        for page in firstPage...lastPage {
            try Task.checkCancellation()
            if type == .songs || type == .artists {
                let result: [MusicTrack]
                switch catalogPlatform {
                case .netease: result = try await NeteaseMusicCatalog().search(query, page: page)
                case .qq: result = try await QQMusicCatalog().search(query, page: page)
                default: throw Failure.unsupportedCatalog
                }
                songs += result
                try MusicProviderContext.shared.check(ticket)
                if result.count < 20 { break }
            } else {
                let kind: MusicCollection.Kind = type == .albums ? .album : .playlist
                let result: [MusicCollection]
                switch catalogPlatform {
                case .netease: result = try await NeteaseMusicCatalog().searchCollections(query, kind: kind, page: page)
                case .qq: result = try await QQMusicCatalog().searchCollections(query, kind: kind, page: page)
                default: throw Failure.unsupportedCatalog
                }
                collections += result
                try MusicProviderContext.shared.check(ticket)
                if result.count < 20 { break }
            }
        }
        let tracks = Array(songs.dropFirst(offset % 20).prefix(count))
        let page = Array(collections.dropFirst(offset % 20).prefix(count))
        // Upstream's artist filter searches songs credited to the name, not a
        // fabricated platform singer ID. Names become explicit local-only routes.
        var seen = Set<String>()
        let artists: [ArtistSummary] = type == .artists ? try tracks.flatMap(\.artists)
            .filter { seen.insert($0).inserted }
            .map { try PlatformMusicAPI.shared.yingxiaArtist(name: $0, provider: provider) } : []
        return .init(songs: type == .songs ? try await nativeTracks(tracks) : nil,
            albums: type == .albums ? try page.map(PlatformMusicAPI.shared.yingxiaAlbum) : nil,
            artists: type == .artists ? artists : nil,
            playlists: type == .playlists ? try page.map(PlatformMusicAPI.shared.yingxiaPlaylist) : nil,
            songCount: type == .songs ? offset + tracks.count : nil,
            albumCount: type == .albums ? offset + page.count : nil,
            artistCount: nil, playlistCount: type == .playlists ? offset + page.count : nil)
    }

    static func browse(provider: MusicProvider) async throws -> [MusicBrowseSection] {
        let ticket = MusicProviderContext.shared.ticket
        let sections: [MusicBrowseSection]
        switch try platform(provider) {
        case .netease: sections = try await NeteaseMusicCatalog().browseSections()
        case .qq: sections = try await QQMusicCatalog().browseSections()
        default: throw Failure.unsupportedCatalog
        }
        try MusicProviderContext.shared.check(ticket)
        return sections
    }

    static func playlists(provider: MusicProvider, charts: Bool = false, limit: Int = 30) async throws -> [PlaylistSummary] {
        let sections = try await browse(provider: provider)
        let ids = charts ? [MusicBrowse.charts, MusicBrowse.moreCharts] : [MusicBrowse.playlists]
        return try sections.filter { ids.contains($0.id) }.flatMap(\.collections)
            .prefix(max(0, limit)).map(PlatformMusicAPI.shared.yingxiaPlaylist)
    }

    static func albums(provider: MusicProvider, limit: Int, offset: Int) async throws -> [AlbumSummary] {
        let sections = try await browse(provider: provider)
        return try sections.filter { $0.id == MusicBrowse.albums }.flatMap(\.collections)
            .dropFirst(max(0, offset)).prefix(max(0, limit)).map(PlatformMusicAPI.shared.yingxiaAlbum)
    }

    static func contents(_ collection: MusicCollection) async throws -> [Track] {
        let ticket = MusicProviderContext.shared.ticket
        let tracks: [MusicTrack]
        switch collection.platform {
        case .netease: tracks = try await NeteaseMusicCatalog().tracks(of: collection)
        case .qq: tracks = try await QQMusicCatalog().tracks(of: collection)
        default: throw Failure.unsupportedCatalog
        }
        try MusicProviderContext.shared.check(ticket)
        return try await nativeTracks(tracks)
    }

    static func playlist(id: Int, provider: MusicProvider) async throws -> NeteaseAPI.PlaylistDetailResponse {
        let collection = try PlatformMusicAPI.shared.yingxiaCollection(id: id, kind: .playlist, provider: provider)
        let tracks = try await contents(collection)
        let summary = try PlatformMusicAPI.shared.yingxiaPlaylist(collection)
        var detail = PlaylistDetail(summary: summary)
        detail.tracks = tracks; detail.trackIds = tracks.map { TrackIDRef(id: $0.id) }
        detail.trackCount = tracks.count
        return .init(playlist: detail, privileges: nil)
    }

    static func album(id: Int, provider: MusicProvider) async throws -> AlbumDetailResponse {
        let collection = try PlatformMusicAPI.shared.yingxiaCollection(id: id, kind: .album, provider: provider)
        let tracks = try await contents(collection)
        let detail = try PlatformMusicAPI.decode(AlbumDetail.self, ["id": id,
            "name": collection.title.isEmpty ? (tracks.first?.album.name ?? "") : collection.title,
            "picUrl": collection.artwork?.absoluteString ?? tracks.first?.album.picUrl ?? "",
            "size": tracks.count, "artist": ["name": collection.subtitle ?? ""]])
        return .init(album: detail, songs: tracks)
    }

    /// Parallel native privileges are authoritative and must be embedded before
    /// the immutable Track leaves the catalog boundary (including persistence).
    static func nativeDetails(_ data: Data) throws -> NeteaseAPI.SongDetailResponse {
        let response = try JSONDecoder().decode(NeteaseAPI.SongDetailResponse.self, from: data)
        let privileges = Dictionary((response.privileges ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        let songs = try response.songs.map { track -> Track in
            guard let privilege = privileges[track.id] else { return track }
            var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(track)) as! [String: Any]
            object["privilege"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(privilege))
            return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: object))
        }
        return .init(songs: songs, privileges: response.privileges)
    }

    static func track(id: Int, provider: MusicProvider) async throws -> Track {
        if provider == .qq {
            let stored = try PlatformMusicAPI.shared.track(id: id, provider: provider)
            let value = try await QQMusicCatalog().nativeSongDetails(mid: stored.musicIdentity.songID)
            return try nativeTrack(value)
        }
        guard provider == .netease else { throw Failure.unsupportedCatalog }
        let data = try await NeteaseMusicCatalog().nativeSongDetails(ids: [String(id)])
        let response = try nativeDetails(data)
        guard let track = response.songs.first(where: { $0.id == id }) else { throw Failure.missingIdentity }
        for artist in track.artists where artist.id > 0 {
            _ = PlatformMusicAPI.shared.restore(ProviderArtist(id: String(artist.id), name: artist.name,
                coverURL: nil, source: .netease))
        }
        return track
    }

    /// Hydrate native rights/fee/privilege/artist identities; a lightweight
    /// upstream search result must not silently become an unrestricted Track.
    static func nativeTracks(_ tracks: [MusicTrack]) async throws -> [Track] {
        guard tracks.first?.ids[.netease] != nil else { return try tracks.map(nativeTrack) }
        let ids = tracks.compactMap { $0.ids[.netease] }
        guard ids.count == tracks.count else { throw Failure.missingIdentity }
        let ticket = MusicProviderContext.shared.ticket
        let raw = try await NeteaseMusicCatalog().nativeSongDetails(ids: ids)
        let response = try nativeDetails(raw)
        try MusicProviderContext.shared.check(ticket)
        let byID = Dictionary(response.songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return try ids.map { id in
            guard let numeric = Int(id), let track = byID[numeric] else { throw Failure.missingIdentity }
            for artist in track.artists where artist.id > 0 {
                _ = PlatformMusicAPI.shared.restore(ProviderArtist(id: String(artist.id), name: artist.name,
                    coverURL: nil, source: .netease))
            }
            return track
        }
    }

    static func topLists(provider: MusicProvider) async throws -> [ToplistItem] {
        let lists = try await playlists(provider: provider, charts: true, limit: 100)
        return try lists.map { try PlatformMusicAPI.decode(ToplistItem.self,
            ["id": $0.id, "name": $0.name, "coverImgUrl": $0.coverURL ?? ""]) }
    }

    static func chartPreview(id: Int, provider: MusicProvider) async throws -> (tracks: [Track], previousRanks: [Int: Int], growthRatios: [Int: Double]) {
        let detail = try await playlist(id: id, provider: provider)
        return (Array(detail.playlist.tracks.prefix(10)), [:], [:])
    }

    static func artist(id: Int, provider: MusicProvider) async throws -> NeteaseAPI.ArtistResponse {
        _ = try platform(provider)
        guard let value = PlatformMusicAPI.shared.providerArtist(id: id),
              value.source.rawValue == provider.rawValue else { throw Failure.missingIdentity }
        let result = try await search(value.name, type: .songs, limit: 100, offset: 0, provider: provider)
        let tracks = (result.songs ?? []).filter { track in
            track.artists.contains { $0.name.compare(value.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        }
        let summary = try PlatformMusicAPI.decode(ArtistSummary.self, ["id": id, "name": value.name])
        return .init(artist: summary, hotSongs: tracks)
    }

    static func artistAlbums(id: Int, limit: Int, offset: Int, provider: MusicProvider) async throws -> NeteaseAPI.ArtistAlbumsResponse {
        // Yingxia offers collection search, not an authoritative artist-discography
        // endpoint. Do not re-label title search results as that artist's albums.
        throw Failure.unsupportedSearch
    }

    static func home(provider: MusicProvider) async throws -> [HomeDiscoverySlot: HomeDiscoveryContent] {
        let sections = try await browse(provider: provider)
        let collections = sections.filter { $0.id == MusicBrowse.playlists }.flatMap(\.collections)
        return [.playlists: .playlists(try collections.map(PlatformMusicAPI.shared.yingxiaPlaylist))]
    }

    static func nativeTrack(_ track: MusicTrack) throws -> Track {
        if let id = track.ids[.netease], let numeric = Int(id), numeric > 0 {
            let object: [String: Any] = [
                "id": numeric, "name": track.title,
                "ar": track.artists.map { ["id": 0, "name": $0] as [String: Any] },
                "al": ["id": track.albumIDs?[.netease].flatMap(Int.init) ?? 0,
                       "name": track.album ?? "", "picUrl": track.artwork?.absoluteString ?? ""],
                "dt": Int((track.duration ?? 0) * 1000)
            ]
            return try JSONDecoder().decode(Track.self, from: JSONSerialization.data(withJSONObject: object))
        }
        if let mid = track.ids[.qq], !mid.isEmpty {
            let song = ProviderSong(id: track.qqSongID.flatMap(Int.init) ?? 0,
                name: track.title, artists: track.artistLine, album: track.album ?? "",
                coverURL: track.artwork, duration: track.duration ?? 0, source: .qq,
                qqMid: mid, qqAlbumMID: track.albumIDs?[.qq], fee: track.catalogPlaybackFee ?? 0)
            return try PlatformMusicAPI.shared.register(song)
        }
        throw Failure.missingIdentity
    }

    /// Never infer another platform's ID from a title, a hash, or an integer
    /// generated for Readcc storage. Companion matching belongs to Yingxia's
    /// strict same-recording resolver, not to the persistence adapter.
    static func upstreamTrack(_ track: Track) throws -> MusicTrack {
        guard !track.isDeviceMedia, !track.isCloud else { throw Failure.unsupportedCatalog }
        guard !track.noCopyright, track.fee == 0, (track.platformSong?.fee ?? 0) == 0,
              (track.embeddedPrivilege?.fee ?? 0) == 0,
              track.embeddedPrivilege?.st.map({ $0 >= 0 }) ?? true else {
            throw CodaDeviceMediaError.unavailable
        }
        let p = try platform(track.musicProvider)
        let id = track.musicIdentity.songID
        guard !id.isEmpty else { throw Failure.missingIdentity }
        var result = MusicTrack(platform: p, songID: id, title: track.name,
            artists: track.artists.map(\.name), album: track.album.name,
            duration: track.duration > 0 ? track.duration : nil,
            artwork: track.album.picUrl.flatMap(URL.init(string:)))
        if p == .qq, let song = track.platformSong, song.id > 0 { result.qqSongID = String(song.id) }
        if p == .netease, track.album.id > 0 { result.albumIDs = [.netease: String(track.album.id)] }
        if p == .qq, let mid = track.platformSong?.qqAlbumMID, !mid.isEmpty { result.albumIDs = [.qq: mid] }
        return result
    }
}
