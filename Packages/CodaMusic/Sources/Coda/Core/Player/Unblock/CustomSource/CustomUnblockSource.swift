import Foundation

/// Pinned official ordered-source/platform matching port, using the restricted
/// LX host. Explicit custom tracks never enter fallback or cross-provider lookup.
struct CustomUnblockSource: UnblockSource {
    let id = AudioSourceID.custom
    static let tokenOrder = ["128k", "192k", "320k", "ape", "wav", "flac", "flac24bit", "hires"]
    static func token(for quality: AudioQuality, declared: [String]) -> String {
        let wanted: String
        switch quality {
        case .standard: wanted = "128k"
        case .higher: wanted = "192k"
        case .exhigh: wanted = "320k"
        case .lossless: wanted = "flac"
        case .hires, .jyeffect, .sky, .jymaster: wanted = "hires"
        }
        let known = tokenOrder.filter(declared.contains)
        guard !known.isEmpty, let limit = tokenOrder.firstIndex(of: wanted) else { return declared.first ?? wanted }
        return known.last { tokenOrder.firstIndex(of: $0)! <= limit } ?? known[0]
    }
    func isAvailable() async -> Bool {
        await MainActor.run { CodaDeviceMediaLibrary.shared.sources.contains { $0.isEnabled && $0.isApproved } }
    }
    func isSignedIn() async -> Bool { false }
    func resolve(_ query: UnblockQuery, quality: AudioQuality) async throws -> UnblockStream? {
        #if os(macOS)
        return nil // Desktop fallback acquisition ownership remains unresolved.
        #else
        try await Self.resolveBound(query, quality: quality)
        #endif
    }
    @MainActor private static func resolveBound(_ query: UnblockQuery, quality: AudioQuality) async throws -> UnblockStream? {
        guard let track = query.nativeTrack, !track.isDeviceMedia else { return nil }
        let own = platform(query.origin)
        // Never turn this path into a payment/copyright/cloud/account bypass.
        guard let own, (try? CodaDeviceMediaLibrary.nativeLXMetadata(for: track, targetProvider: own)) != nil else { return nil }
        let session = PlaybackProviderSession(track.musicProvider)
        let library = CodaDeviceMediaLibrary.shared
        let sources = library.sources.filter { $0.isEnabled && $0.isApproved }
        var lastError: Error?
        for source in sources {
            for provider in platforms(for: query.origin, declared: source.providers.map(\.id)) {
                try Task.checkCancellation(); try session.check()
                do {
                    let lease = try library.lease(for: CodaCustomTrackReference(sourceID: source.id, provider: provider, musicInfoJSON: "{}"))
                    let matched: Track?
                    if provider == own { matched = track }
                    else { matched = try await match(provider, query: query) }
                    try session.check(); try library.checkLease(lease)
                    guard let matched else { continue }
                    let json = try CodaDeviceMediaLibrary.nativeLXMetadata(for: matched, targetProvider: provider)
                    let ref = CodaCustomTrackReference(sourceID: source.id, provider: provider, musicInfoJSON: json)
                    let acquisition = try await library.acquire(ref, preferredQuality: quality, alwaysHighest: false, durationMS: query.durationMS)
                    try session.check(); try acquisition.check(); try library.checkLease(lease)
                    return UnblockStream(url: acquisition.media.url, quality: acquisition.quality,
                        bitrate: acquisition.bitrate, title: acquisition.title, customAcquisition: acquisition)
                } catch is CancellationError { throw CancellationError() }
                catch { lastError = error }
            }
        }
        if let lastError { throw lastError }
        return nil
    }
    /// Bind only this playable catalog item to the chosen approved source.
    /// The native metadata gate enforces copyright eligibility and provider-scoped IDs.
    @MainActor
    static func referencesForPlayback(_ track: Track, sourceID: String) throws -> [CodaCustomTrackReference] {
        guard track.localAudioID == nil, !track.isCloud, !track.noCopyright,
              track.fee == 0, (track.embeddedPrivilege?.fee ?? 0) == 0,
              track.embeddedPrivilege?.st.map({ $0 >= 0 }) ?? true else { throw CodaDeviceMediaError.unavailable }
        let library = CodaDeviceMediaLibrary.shared
        guard let source = library.sources.first(where: { $0.id == sourceID && $0.isEnabled && $0.isApproved }) else {
            throw CodaDeviceMediaError.unavailable
        }
        let refs = source.providers.filter { $0.actions.contains("musicUrl") }.compactMap { provider -> CodaCustomTrackReference? in
            let json: String
            if let bound = track.customSource {
                // A validated binding can move between scripts for the SAME provider only.
                // Never relabel an opaque identifier as another provider's catalog ID.
                guard (try? bound.validate()) != nil, bound.stableSongID != nil,
                      provider.id == bound.provider, (try? library.lease(for: bound)) != nil else { return nil }
                json = bound.musicInfoJSON
            } else {
                guard let native = try? CodaDeviceMediaLibrary.nativeLXMetadata(for: track, targetProvider: provider.id) else { return nil }
                json = native
            }
            let ref = CodaCustomTrackReference(sourceID: source.id, provider: provider.id, musicInfoJSON: json)
            guard (try? ref.validate()) != nil else { return nil }
            return ref
        }
        guard !refs.isEmpty else { throw CodaDeviceMediaError.unavailable }
        return refs
    }

    @MainActor
    static func acquireForPlayback(_ track: Track, quality: AudioQuality,
                                   alwaysHighest: Bool, sourceID: String) async throws -> CodaSourceAcquisition? {
        let library = CodaDeviceMediaLibrary.shared
        let refs = try referencesForPlayback(track, sourceID: sourceID)
        let baseLease = try track.customSource.map { try library.lease(for: $0) }
        let session = track.customSource == nil ? PlaybackProviderSession(track.musicProvider) : nil
        let validate: @MainActor () throws -> Void = {
            try Task.checkCancellation()
            try session?.check()
            if let baseLease { try library.checkLease(baseLease) }
            guard library.sources.contains(where: { $0.id == sourceID && $0.isEnabled && $0.isApproved }) else {
                throw CodaDeviceMediaError.unavailable
            }
        }
        if alwaysHighest {
            return try await library.acquireHighest(refs, durationMS: track.durationMS, validate: validate)
        }
        var lastError: Error?
        for ref in refs {
            try validate()
            do {
                let acquisition = try await library.acquire(ref, preferredQuality: quality,
                    alwaysHighest: false, durationMS: track.durationMS, routingValidation: validate)
                try validate(); try acquisition.check()
                return acquisition
            } catch is CancellationError { throw CancellationError() }
            catch { lastError = error }
        }
        if let lastError { throw lastError }
        throw CodaDeviceMediaError.unavailable
    }
    static func platform(_ origin: MusicProvider) -> String? {
        switch origin { case .netease: return "wy"; case .qq: return "tx"; case .kugou: return "kg"; case .qishui: return nil }
    }
    static func platforms(for origin: MusicProvider, declared: [String]) -> [String] {
        let own = platform(origin)
        return ((own.map { [$0] } ?? []) + ["wy", "tx", "kg"].filter { $0 != own }).filter(declared.contains)
    }
    @MainActor private static func match(_ provider: String, query: UnblockQuery) async throws -> Track? {
        let tracks: [Track]
        switch provider {
        case "wy":
            let client = await UnblockSessionPool.shared.neteaseClient()
            let data = try await client.eapi("/cloudsearch/pc", ["s": query.keyword, "type": NeteaseAPI.SearchType.songs.rawValue, "limit": 10, "offset": 0, "total": true])
            tracks = try client.decoded(NeteaseAPI.SearchResponse.self, from: data).result?.songs ?? []
        case "tx", "kg":
            let songs: [ProviderSong]
            if provider == "tx" { let api = await UnblockSessionPool.shared.qqAPI(); songs = try await api.searchSongs(keyword: query.keyword, limit: 10) }
            else { let api = await UnblockSessionPool.shared.kugouAPI(); songs = try await api.searchSongs(keyword: query.keyword, limit: 10) }
            tracks = songs.filter { $0.source.rawValue == (provider == "tx" ? "qq" : "kugou") }.map {
                Track(id: $0.id, song: $0, artists: [ArtistRef(id: 0, name: $0.artists)], album: AlbumRef(id: 0, name: $0.album, picUrl: nil))
            }
        default: return nil
        }
        let eligible = tracks.filter { (try? CodaDeviceMediaLibrary.nativeLXMetadata(for: $0, targetProvider: provider)) != nil }
        return AudioSourceTrackMatcher.best(query, in: eligible.map {
            UnblockCandidate(title: $0.name, artist: $0.artistNames, album: $0.album.name, durationMS: $0.durationMS, payload: $0)
        })
    }
    @MainActor
    func qualityOptions(_ query: UnblockQuery) async throws -> [AudioQualityOption] {
        let library = CodaDeviceMediaLibrary.shared
        guard let track = query.nativeTrack,
              let sourceID = library.selectedSourceID, let provider = library.selectedProviderID,
              let bound = try? library.makeLXBoundTrack(from: track, sourceID: sourceID, providerID: provider),
              let ref = bound.customSource else { return [] }
        return try await library.qualityOptions(ref, durationMS: query.durationMS)
    }
}
