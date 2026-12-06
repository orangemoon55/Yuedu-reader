import Foundation

/// Restricted LX host with validated same-recording routing across approved
/// scripts. Explicit bindings retain queue identity, never cross-provider IDs.
struct CustomUnblockSource: UnblockSource {
    let id = AudioSourceID.custom
    /// Explicit selection reports why it could not serve the recording. The
    /// automatic fallback API may still return nil and try another source.
    enum SelectionError: LocalizedError {
        case ineligibleTrack, missingIdentity, sourceUnavailable, noMatch, noPlayableResource
        var errorDescription: String? {
            switch self {
            case .ineligibleTrack: return "当前歌曲受版权、账号或文件类型限制，不能转交所选导入音源"
            case .missingIdentity: return "当前歌曲缺少所选音源所需的真实平台标识"
            case .sourceUnavailable: return "所选音源未启用、未批准或不支持播放请求"
            case .noMatch: return "所选音源未找到同一录音的匹配歌曲，继续原音源播放"
            case .noPlayableResource: return "所选音源解析、下载或音频校验未成功，继续原音源播放"
            }
        }
    }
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
        guard let track = query.nativeTrack, !track.isDeviceMedia,
              let acquisition = try await acquireForPlayback(track, quality: quality,
                  alwaysHighest: SettingsManager.shared.alwaysHighestAudioQuality) else { return nil }
        return UnblockStream(url: acquisition.media.url, quality: acquisition.quality,
            bitrate: acquisition.bitrate, title: acquisition.title, customAcquisition: acquisition)
    }

    /// Queue identity never changes. Only the serving acquisition is rebound;
    /// IDs are reusable across scripts for the SAME provider only. Other
    /// providers must supply a fresh catalog match, including explicit bindings.
    @MainActor
    static func acquireForPlayback(_ track: Track, quality: AudioQuality,
                                   alwaysHighest: Bool, sourceID: String? = nil) async throws -> CodaSourceAcquisition? {
        let library = CodaDeviceMediaLibrary.shared
        let deadline = CodaHighestQualityPolicy.now + CodaHighestQualityPolicy.totalBudget
        let matchingDeadline = deadline - 4 // Reserve time for a real resolve/download attempt.
        // Availability on the original catalog does not decide whether a different
        // provider has a legitimately available recording. Keep direct-provider
        // rights/identity checks in nativeLXMetadata and validate every new match.
        guard track.localAudioID == nil, !track.isCloud,
              track.platformSong?.kugouCloud == nil,
              CodaMediaPolicy.displayText(track.name) else {
            if sourceID != nil { throw SelectionError.ineligibleTrack }
            return nil
        }
        let bound = track.customSource
        let own: String
        let origin: MusicProvider?
        let baseLease: CodaSourceLease?
        if let bound {
            try bound.validate()
            guard bound.stableSongID != nil else {
                if sourceID != nil { throw SelectionError.missingIdentity }
                return nil
            }
            own = bound.provider; origin = musicProvider(own)
            baseLease = try library.lease(for: bound)
        } else {
            guard let provider = platform(track.musicProvider) else {
                if sourceID != nil { throw SelectionError.missingIdentity }
                return nil
            }
            own = provider; origin = track.musicProvider; baseLease = nil
        }
        // Unknown custom providers remain same-provider only, never NetEase.
        // A query is needed only for providers with a native matching adapter.
        let query = origin.map { UnblockQuery(origin: $0, title: track.name,
            artists: track.artists.map(\.name), album: track.album.name, durationMS: track.durationMS) }
        let sessions = MusicProvider.allCases.map { PlaybackProviderSession($0) }
        let validate: @MainActor () throws -> Void = {
            try Task.checkCancellation()
            for session in sessions { try session.check() }
            if let baseLease { try library.checkLease(baseLease) }
        }
        let enabledSources = library.sources.filter { $0.isEnabled && $0.isApproved }
        var sources: [CodaSourceManifest]
        if let sourceID {
            // A user-selected source is exact: never silently fall through to
            // another script after the requested one fails to match.
            sources = enabledSources.filter { $0.id == sourceID }
        } else if let bound {
            sources = enabledSources.filter { $0.id == bound.sourceID }
                + (library.automaticSourceFallback ? enabledSources.filter { $0.id != bound.sourceID } : [])
        } else {
            sources = library.fallbackSources
        }
        guard !sources.isEmpty else {
            if sourceID != nil { throw SelectionError.sourceUnavailable }
            return nil
        }
        var hadMatchingReference = false
        var references: [CodaCustomTrackReference] = []
        var matches: [String: Track] = [:]
        var scriptMatches: [String: Track] = [:]
        var searched = Set<String>()
        for source in sources {
            let declared = source.providers.filter { $0.actions.contains("musicUrl") }.map(\.id)
            let searchableProviders = source.providers.filter { $0.canSearch && $0.actions.contains("musicUrl") }.map(\.id)
            let knownScriptProviders = ["wy", "tx", "kg", "kw", "mg", "joox", "qs", "sd"]
                .filter { searchableProviders.contains($0) }
            let providers = ([own] + (origin.map { platforms(for: $0, declared: declared) } ?? []) + knownScriptProviders)
                .reduce(into: [String]()) { if declared.contains($1) && !$0.contains($1) { $0.append($1) } }
            for provider in providers {
                try validate()
                do {
                    let json: String
                    if let bound, provider == own {
                        // Do not transplant a NetEase ID into QQ/Kugou metadata.
                        json = bound.musicInfoJSON
                    } else if bound == nil,
                              provider == own || (origin == .qishui && provider == "sd"),
                              let nativeJSON = try? CodaDeviceMediaLibrary.nativeLXMetadata(for: track, targetProvider: provider) {
                        json = nativeJSON
                    } else {
                        guard let query else { continue }
                        var matchedJSON: String?
                        // Native search validates the new platform's availability,
                        // not a transplanted ID or the original platform's fee flag.
                        if provider != own, searched.insert(provider).inserted {
                            let remaining = min(3, matchingDeadline - CodaHighestQualityPolicy.now)
                            if remaining > 0 {
                                do {
                                    matches[provider] = try await CodaHighestQualityPolicy.withTimeout(remaining) {
                                        try await match(provider, query: query)
                                    }
                                } catch is CancellationError { throw CancellationError() }
                                catch { try validate() }
                            }
                        }
                        if let matched = matches[provider] {
                            matchedJSON = try CodaDeviceMediaLibrary.nativeLXMetadata(for: matched, targetProvider: provider)
                        }
                        // A script's catalog is scoped to that exact approved source.
                        // It is never shared with another script or provider.
                        let scriptKey = source.id + ":" + provider
                        if matchedJSON == nil, provider != own, searchableProviders.contains(provider),
                           searched.insert(scriptKey).inserted {
                            let remaining = min(3, matchingDeadline - CodaHighestQualityPolicy.now)
                            if remaining > 0 {
                                let candidates = try await CodaHighestQualityPolicy.withTimeout(remaining) {
                                    try await library.search(sourceID: source.id, provider: provider, query: query.keyword)
                                }
                                try validate()
                                scriptMatches[scriptKey] = AudioSourceTrackMatcher.best(query, in: candidates.compactMap { candidate in
                                    guard let ref = candidate.customSource, ref.sourceID == source.id,
                                          ref.provider == provider, ref.stableSongID != nil else { return nil }
                                    return UnblockCandidate(title: candidate.name, artist: candidate.artistNames,
                                        album: candidate.album.name, durationMS: candidate.durationMS, payload: candidate)
                                })
                            }
                        }
                        if matchedJSON == nil, let matched = scriptMatches[scriptKey] {
                            matchedJSON = matched.customSource?.musicInfoJSON
                        }
                        try validate()
                        guard let matchedJSON else { continue }
                        json = matchedJSON
                    }
                    let ref = CodaCustomTrackReference(sourceID: source.id, provider: provider, musicInfoJSON: json)
                    try ref.validate()
                    hadMatchingReference = true
                    if alwaysHighest { references.append(ref) }
                    else {
                        let remaining = min(CodaHighestQualityPolicy.attemptBudget, deadline - CodaHighestQualityPolicy.now)
                        guard remaining > 0 else { break }
                        return try await CodaHighestQualityPolicy.withTimeout(remaining) {
                            try await library.acquire(ref, preferredQuality: quality, alwaysHighest: false,
                                durationMS: track.durationMS, routingValidation: validate)
                        }
                    }
                } catch is CancellationError { throw CancellationError() }
                catch { try validate() }
            }
        }
        guard alwaysHighest, !references.isEmpty else {
            if sourceID != nil {
                throw hadMatchingReference ? SelectionError.noPlayableResource : SelectionError.noMatch
            }
            return nil
        }
        do {
            return try await library.acquireHighest(references, durationMS: track.durationMS,
                budget: max(0, deadline - CodaHighestQualityPolicy.now), validate: validate)
        } catch is CancellationError { throw CancellationError() }
        catch {
            try validate()
            if sourceID != nil { throw SelectionError.noPlayableResource }
            throw error
        }
    }

    static func musicProvider(_ provider: String) -> MusicProvider? {
        switch provider {
        case "wy": return .netease
        case "tx": return .qq
        case "kg": return .kugou
        case "qs", "sd": return .qishui
        default: return nil
        }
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
