import Foundation

/// Pinned official ordered-source/platform matching port, using the restricted
/// LX host. Explicit custom tracks never enter fallback or cross-provider lookup.
struct CustomUnblockSource: UnblockSource {
    let id = AudioSourceID.custom
    static let tokenOrder = ["128k", "192k", "320k", "ape", "wav", "flac", "flac24bit", "hires"]
    static func token(for quality: AudioQuality, declared: [String]) -> String {
        let lossless = ["flac", "wav", "ape", "320k", "192k", "128k"]
        let hires = ["hires", "flac24bit"] + lossless
        let preferred: [String]
        switch quality {
        case .standard: preferred = ["128k"]
        case .higher: preferred = ["192k", "128k"]
        case .exhigh: preferred = ["320k", "192k", "128k"]
        case .lossless: preferred = lossless
        case .hires: preferred = hires
        case .jyeffect: preferred = ["jyeffect", "atmos_plus", "atmos"] + hires
        case .sky: preferred = ["sky", "spatial"] + hires
        case .jymaster: preferred = ["jymaster", "master"] + hires
        }
        return preferred.first(where: declared.contains) ?? tokenOrder.first(where: declared.contains) ?? declared.first ?? "128k"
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
        let sources = library.fallbackSources
        var lastError: Error?
        for source in sources {
            for provider in platforms(for: query.origin, declared: source.providers.map(\.id)) {
                try Task.checkCancellation(); try session.check()
                do {
                    let lease = try library.lease(for: CodaCustomTrackReference(sourceID: source.id, provider: provider, musicInfoJSON: "{}"))
                    let matched: Track?
                    if provider == own || (query.origin == .qishui && provider == "sd") { matched = track }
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
    static func platform(_ origin: MusicProvider) -> String? {
        switch origin { case .netease: return "wy"; case .qq: return "tx"; case .kugou: return "kg"; case .qishui: return "qs" }
    }
    static func platforms(for origin: MusicProvider, declared: [String]) -> [String] {
        let own = platform(origin)
        let aliases = origin == .qishui ? ["qs", "sd"] : (own.map { [$0] } ?? [])
        return (aliases + ["wy", "tx", "kg"].filter { !aliases.contains($0) }).filter(declared.contains)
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
