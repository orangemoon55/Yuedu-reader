import Foundation
import YingxiaMusic

/// Yingxia's resolver owns candidate/matching/quality policy; the installed,
/// approved Readcc QuickJS host remains the only JavaScript engine and store.
final class CodaYingxiaLXProvider: MusicStreamAlternatives, @unchecked Sendable {
    @MainActor private var leases: [String: CodaSourceLease] = [:]
    @MainActor func lease(for stream: ResolvedMusicStream) -> CodaSourceLease? {
        guard let upstream = stream.upstream else { return nil }
        return leases[upstream + "\n" + stream.url.absoluteString]
    }
    /// An explicit source is independent of automatic fallback preferences.
    static func sourceCandidates(all: [CodaSourceManifest], automatic: [CodaSourceManifest],
                                 requestedSourceID: String?) -> [CodaSourceManifest] {
        if let requestedSourceID { return all.filter { $0.id == requestedSourceID } }
        return automatic
    }
    let requestedSourceID: String?
    init(sourceID: String? = nil) { self.requestedSourceID = sourceID }
    let id = YingxiaMusic.MusicProviderID.lx
    let platforms: Set<MusicPlatform> = [.netease, .qq, .migu, .kuwo]

    func resolve(_ songID: String, platform: MusicPlatform,
                 quality: MusicAudioQuality) async throws -> ResolvedMusicStream {
        try await resolve(songID, platform: platform, track: nil, quality: quality, skipping: [])
    }
    func resolve(_ songID: String, platform: MusicPlatform, track: MusicTrack?,
                 quality: MusicAudioQuality) async throws -> ResolvedMusicStream {
        try await resolve(songID, platform: platform, track: track, quality: quality, skipping: [])
    }
    func resolve(_ songID: String, platform: MusicPlatform, track: MusicTrack?,
                 quality: MusicAudioQuality, skipping: Set<String>) async throws -> ResolvedMusicStream {
        try await onMain(songID, platform: platform, track: track, quality: quality, skipping: skipping)
    }

    @MainActor
    private func onMain(_ songID: String, platform: MusicPlatform, track: MusicTrack?,
                               quality: MusicAudioQuality, skipping: Set<String>) async throws -> ResolvedMusicStream {
        guard !songID.isEmpty else { throw YingxiaMusic.MusicProviderError.noMatch }
        let library = CodaDeviceMediaLibrary.shared
        let key = LXSourceKey.key(platform)
        guard !key.isEmpty else { throw YingxiaMusic.MusicProviderError.noResource }
        // Match Yingxia's own script ordering, using the existing selected/enabled
        // store. A source rejected by probing must never be retried as another one.
        let sources = Self.sourceCandidates(all: library.sources, automatic: library.fallbackSources,
            requestedSourceID: requestedSourceID)
        var lastError: Error = YingxiaMusic.MusicProviderError.noResource
        for source in sources {
            try Task.checkCancellation()
            let upstream = "lx:" + source.id
            guard !skipping.contains(upstream), source.isEnabled, source.isApproved,
                  let declaration = source.providers.first(where: { $0.id == key && $0.actions.contains("musicUrl") }),
                  let token = LXSourceKey.quality(from: declaration.qualities, for: quality),
                  declaration.qualities.contains(token) else { continue }
            do {
                var metadata = LXSourceKey.musicInfo(songID: songID, platform: platform, track: track)
                // Catalog MID is not QQ media_mid. Do not manufacture that ID;
                // scripts may fetch it themselves through their approved host.
                if platform == .qq { metadata.removeValue(forKey: "strMediaMid") }
                let data = try JSONEncoder().encode(metadata)
                let musicInfo = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                let stream = try await library.yingxiaLXStream(sourceID: source.id,
                    provider: key, musicInfo: musicInfo, quality: token)
                try Task.checkCancellation()
                leases[upstream + "\n" + stream.url.absoluteString] = stream.lease
                return ResolvedMusicStream(url: stream.url, headers: stream.headers,
                    claimedQuality: token, upstream: upstream)
            } catch is CancellationError { throw CancellationError() }
            catch {
                // Imported-code business failures are not native vendor failures;
                // no fallback into old Coda QQ/Kugou/Qishui resolvers occurs here.
                lastError = error
            }
        }
        throw lastError
    }
}
