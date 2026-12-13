import Foundation

/// Playback identity is independent of the platform currently being browsed.
struct MusicTrackIdentity: Codable, Hashable {
    let provider: MusicProvider
    let songID: String
    var deviceSourceID: String? = nil
    var customProvider: String? = nil
}

extension Track {
    var musicProvider: MusicProvider {
        if let source = platformSong?.source, let provider = MusicProvider(rawValue: source.rawValue) { return provider }
        return .netease
    }
    var musicIdentity: MusicTrackIdentity {
        if let localAudioID { return MusicTrackIdentity(provider: .netease, songID: localAudioID, deviceSourceID: "local") }
        if let ref = customSource { return MusicTrackIdentity(provider: .netease, songID: ref.stableSongID ?? "", deviceSourceID: ref.sourceID, customProvider: ref.provider) }
        let song = platformSong
        let value: String
        switch musicProvider {
        case .netease: value = String(song?.id ?? id)
        case .qq: value = song?.qqMid ?? ""
        case .qishui: value = song?.qishui?.trackID ?? ""
        case .kugou:
            if let cloud = song?.kugouCloud { value = "cloud:\(cloud.ownerID):\(cloud.fileID)" }
            else if let hash = song?.kugouHash, !hash.isEmpty { value = "hash:\(hash.lowercased())" }
            else { value = song?.kugouAlbumAudioId.map { "audio:\($0)" } ?? "" }
        }
        return MusicTrackIdentity(provider: musicProvider, songID: value)
    }
}

/// A provider's request may outlive browsing, but not the account/session that
/// authorized playback. This identity uses nonsecret epochs and stable user IDs;
/// mutable device/profile fields in credential dictionaries are deliberately excluded.
struct PlaybackProviderSessionIdentity: Equatable {
    let provider: MusicProvider
    let authenticationEpoch: UUID
    let accountID: String
}

@MainActor
struct PlaybackProviderSession {
    let provider: MusicProvider
    private let identity: PlaybackProviderSessionIdentity

    init(_ provider: MusicProvider) {
        self.provider = provider
        identity = Self.currentIdentity(provider)
    }

    init(provider: MusicProvider, identity: PlaybackProviderSessionIdentity) {
        self.provider = provider
        self.identity = identity
    }

    private static func currentIdentity(_ provider: MusicProvider) -> PlaybackProviderSessionIdentity {
        let account = AccountStore.shared
        let accountID: String
        switch provider {
        case .netease: accountID = account.profile.map { String($0.userId) } ?? "guest"
        case .qq: accountID = QQMusicAuth.shared.uin
        case .kugou: accountID = KugouMusicAuth.shared.userId
        case .qishui: accountID = QishuiMusicAPI.shared.userID
        }
        return .init(provider: provider, authenticationEpoch: account.authenticationEpoch,
                     accountID: accountID)
    }

    func check() throws {
        try Task.checkCancellation()
        guard identity == Self.currentIdentity(provider) else { throw CancellationError() }
    }

    func check(current: PlaybackProviderSessionIdentity) throws {
        try Task.checkCancellation()
        guard identity == current else { throw CancellationError() }
    }
}

@MainActor
enum MusicPlaybackRouting {
    static func validate(_ track: Track) throws {
        if let local = track.localAudioID {
            guard CodaMediaPolicy.uuid(local), track.customSource == nil, track.platformSong == nil else { throw CodaDeviceMediaError.invalidManifest }
            _ = try CodaDeviceMediaLibrary.shared.audioURL(local)
            return
        }
        if let ref = track.customSource {
            guard track.localAudioID == nil, track.platformSong == nil,
                  ref.stableSongID != nil else { throw CodaDeviceMediaError.invalidManifest }
            try ref.validate(); return
        }
        let identity = track.musicIdentity
        guard !identity.songID.isEmpty else { throw MusicProviderError.missingTrack }
        switch track.musicProvider {
        case .netease: guard (track.platformSong?.id ?? track.id) > 0 else { throw MusicProviderError.missingTrack }
        case .qq: guard track.platformSong?.source == .qq, track.platformSong?.qqMid?.isEmpty == false else { throw MusicProviderError.missingTrack }
        case .kugou:
            guard track.platformSong?.source == .kugou,
                  track.platformSong?.kugouHash?.isEmpty == false || track.platformSong?.kugouAlbumAudioId?.isEmpty == false || track.platformSong?.kugouCloud != nil else { throw MusicProviderError.missingTrack }
        case .qishui:
            guard track.platformSong?.source == .qishui, track.platformSong?.qishui?.trackID.isEmpty == false else { throw MusicProviderError.missingTrack }
        }
    }

    /// Device-owned media remains strictly scoped; public catalog tracks keep
    /// their own provider identities and may coexist in Favorites queues.
    static func validateQueue(_ tracks: [Track], startAt: Track? = nil) throws -> MusicProvider {
        guard let first = tracks.first else { throw MusicProviderError.missingTrack }
        for track in tracks { try validate(track) }
        let provider = (startAt ?? first).musicProvider
        // `deviceQueueScope` deliberately includes the provider for every public
        // track. Comparing that scope unconditionally rejects mixed-provider
        // Favorites before per-track playback routing can run. Only enforce the
        // scope boundary when a local/custom source is actually present.
        if tracks.contains(where: \.isDeviceMedia) {
            guard tracks.allSatisfy({ $0.deviceQueueScope == first.deviceQueueScope }) else { throw MusicProviderError.unsupported }
        }
        if let startAt,
           !tracks.contains(where: { $0.musicIdentity == startAt.musicIdentity && $0.id == startAt.id }) {
            throw MusicProviderError.missingTrack
        }
        return provider
    }

    static func qualityOptions(
        for track: Track,
        netease: @MainActor (Int, MusicProvider?) async throws -> [AudioQualityOption] = { id, provider in
            try await NeteaseAPI.songAudioQualityOptions(id: id, playbackProvider: provider)
        },
        platform: @MainActor (Int, MusicProvider?) async throws -> [AudioQualityOption] = { id, provider in
            try await PlatformMusicAPI.shared.songAudioQualityOptions(id: id, provider: provider)
        }
    ) async throws -> [AudioQualityOption] {
        try validate(track)
        if let ref = track.customSource {
            return try await CodaDeviceMediaLibrary.shared.qualityOptions(ref, durationMS: track.durationMS)
        }
        if track.localAudioID != nil { return [] }
        let session = PlaybackProviderSession(track.musicProvider)
        let result: [AudioQualityOption]
        if track.musicProvider == .netease {
            result = try await netease(track.id, .netease)
        } else {
            result = try await platform(track.id, track.musicProvider)
        }
        try session.check()
        return result
    }

    static func preferredURL(for track: Track, quality: AudioQuality, alwaysHighest: Bool) async throws -> SongURLData? {
        try validate(track)
        guard !track.isDeviceMedia else { throw MusicProviderError.unsupported }
        let session = PlaybackProviderSession(track.musicProvider)
        PlatformMusicAPI.shared.restore(track)
        let result = try await NeteaseAPI.preferredSongURL(id: track.id, quality: quality,
            alwaysHighest: alwaysHighest, playbackProvider: track.musicProvider)
        try session.check()
        return result
    }
    static func url(for track: Track, level: String) async throws -> SongURLData? {
        try validate(track)
        guard !track.isDeviceMedia else { throw MusicProviderError.unsupported }
        let session = PlaybackProviderSession(track.musicProvider)
        PlatformMusicAPI.shared.restore(track)
        let result = try await NeteaseAPI.songURL(ids: [track.id], level: level, playbackProvider: track.musicProvider).first
        try session.check()
        return result
    }
}
