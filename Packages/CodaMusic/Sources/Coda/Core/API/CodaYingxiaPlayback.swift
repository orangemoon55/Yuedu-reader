import AVFoundation
import Foundation
import YingxiaMusic

/// Volatile hand-off from Yingxia's verified resolver to Readcc's unchanged player.
/// Neither addresses nor credentials are written into Track, preferences or source manifests.
@MainActor
enum CodaYingxiaPlayback {
    @MainActor
    struct Prepared {
        let id = UUID()
        let identity: MusicTrackIdentity
        let revision: UInt64
        let selection: MusicPlaybackSelection
        let lease: CodaSourceLease?
        let preparedAt: Date

        var lxSourceID: String? {
            guard let value = selection.stream.upstream, value.hasPrefix("lx:") else { return nil }
            return String(value.dropFirst(3))
        }

        // An installed stream retains authority, not a requirement to reopen an
        // already-consumed expiring URL every two minutes.
        func checkAuthority() throws {
            try Task.checkCancellation()
            guard revision == YingxiaMusicSettings.shared.configurationRevision else { throw CancellationError() }
            if let lease { try CodaDeviceMediaLibrary.shared.checkLease(lease) }
        }

        func check() throws {
            try checkAuthority()
            guard Date().timeIntervalSince(preparedAt) < 120,
                  selection.stream.expiresAt.map({ $0 > Date() }) ?? true else {
                throw CancellationError()
            }
        }
    }

    private static var prepared: [UUID: Prepared] = [:]

    /// Each request gets a fresh settings snapshot/resolver. A stale prefetch can
    /// never reuse an enabled-channel list or an HYW key from an earlier revision.
    static func select(_ track: Track, sourceID: String? = nil) async throws -> SongURLData {
        let settings = YingxiaMusicSettings.shared
        let revision = settings.configurationRevision
        var configuration = settings.configuration
        if sourceID != nil {
            guard configuration.enabled(.lx) else { throw CodaDeviceMediaError.unavailable }
            configuration.enabledProviders = [.lx]
        }
        // Reject known restricted inputs before lookup; refresh persisted NetEase
        // metadata before any built-in/LX resolver, not only before the LX leg.
        _ = try CodaYingxiaCatalog.upstreamTrack(track)
        let hydrated = try await CodaYingxiaCatalog.track(id: track.id, provider: track.musicProvider)
        try Task.checkCancellation()
        guard settings.configurationRevision == revision else { throw CancellationError() }
        let song = try CodaYingxiaCatalog.upstreamTrack(hydrated)
        let lx = CodaYingxiaLXProvider(sourceID: sourceID)
        let resolver = configuration.makeResolver(lxProvider: lx)
        let selected = try await resolver.select(song, preference: configuration.quality)
        try Task.checkCancellation()
        guard settings.configurationRevision == revision else { throw CancellationError() }
        let entry = Prepared(identity: track.musicIdentity, revision: revision,
            selection: selected, lease: lx.lease(for: selected.stream), preparedAt: Date())
        try entry.check()
        guard selected.candidate.provider != .lx || entry.lease != nil else {
            throw CodaDeviceMediaError.unavailable
        }
        let format = selected.probe.format
        let tier: AudioQuality = format.isLossless ? .lossless :
            ((format.bitrate ?? 0) >= 256 ? .exhigh : ((format.bitrate ?? 0) >= 160 ? .higher : .standard))
        let object: [String: Any] = [
            "id": track.id, "url": selected.stream.url.absoluteString,
            "br": (format.bitrate ?? 0) * 1000,
            "size": selected.probe.byteLength ?? 0, "type": format.codec.rawValue,
            "level": tier.rawValue, "fee": 0,
            "time": Int((selected.probe.duration ?? song.duration ?? 0) * 1000), "code": 200
        ]
        var data = try JSONDecoder().decode(SongURLData.self,
            from: JSONSerialization.data(withJSONObject: object))
        let token = UUID()
        // URLs are short-lived capabilities. Keep only bounded, recent, current
        // revisions; no persistent cache is shared across configuration changes.
        prepared = prepared.filter { $0.value.revision == revision &&
            Date().timeIntervalSince($0.value.preparedAt) < 120 }
        if prepared.count >= 64, let oldest = prepared.min(by: { $0.value.preparedAt < $1.value.preparedAt })?.key {
            prepared[oldest] = nil
        }
        prepared[token] = entry
        data.yingxiaToken = token
        data.httpHeaders = selected.stream.headers
        return data
    }

    static func check(_ data: SongURLData) throws {
        guard let token = data.yingxiaToken, let entry = prepared[token],
              entry.selection.stream.url.absoluteString == data.url else {
            throw CodaDeviceMediaError.unavailable
        }
        try entry.check()
    }

    /// A bare online URL is not enough: it must still belong to the exact track,
    /// current configuration and a non-revoked LX lease. Preserve request headers.
    static func preparedSelection(for url: URL, track: Track) throws -> Prepared {
        guard let entry = prepared.values.filter({
            $0.identity == track.musicIdentity && $0.selection.stream.url == url
        }).max(by: { $0.preparedAt < $1.preparedAt }) else { throw CodaDeviceMediaError.unavailable }
        try entry.check()
        return entry
    }

    static func asset(_ url: URL, for track: Track) throws -> AVURLAsset {
        let entry = try preparedSelection(for: url, track: track)
        let headers = entry.selection.stream.headers
        return AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
    }

    static func headers(for url: URL, track: Track) throws -> [String: String] {
        guard !url.isFileURL else { return [:] }
        return try preparedSelection(for: url, track: track).selection.stream.headers
    }

    static func sourceName(_ data: SongURLData) -> String? {
        guard let token = data.yingxiaToken, let entry = prepared[token] else { return nil }
        if let upstream = entry.selection.stream.upstream, upstream.hasPrefix("lx:") {
            let id = String(upstream.dropFirst(3))
            return CodaDeviceMediaLibrary.shared.sources.first { $0.id == id }?.name ?? "映匣 LX"
        }
        return "映匣 · " + entry.selection.candidate.provider.rawValue
    }

    /// Availability is proved by probing, not by advertising every possible tier.
    static func qualityOptions(for track: Track, sourceID: String? = nil) async throws -> [AudioQualityOption] {
        let data = try await select(track, sourceID: sourceID)
        try check(data)
        guard let quality = data.resolvedAudioQuality else { return [] }
        return [.qishui(quality: quality, bitrate: data.br, byteCount: data.size, durationMS: data.time)]
    }
}
