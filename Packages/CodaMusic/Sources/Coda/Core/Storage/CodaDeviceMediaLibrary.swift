import Foundation
import Combine
import AVFoundation
import CryptoKit

@MainActor
final class CodaDeviceMediaLibrary: ObservableObject {
    static let shared = CodaDeviceMediaLibrary()
    @Published private(set) var sources: [CodaSourceManifest] = []
    @Published private(set) var audio: [CodaImportedAudio] = []
    @Published private(set) var selectedSourceID: String?
    @Published private(set) var selectedProviderID: String?
    @Published private(set) var errorMessage: String?
    private var store: CodaDeviceMediaStore?
    private static let providerSelectionPrefix = "coda.deviceMedia.selectedLXProvider."

    init(directory: URL? = nil) {
        do {
            let directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Coda/Music/DeviceMedia", isDirectory: true)
            store = try CodaDeviceMediaStore(directory: directory)
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }
    private func requireStore() throws -> CodaDeviceMediaStore {
        guard let store else { throw CodaDeviceMediaError.invalidManifest }; return store
    }
    private func refresh() {
        guard let store else { return }
        sources = store.manifest.sources; audio = store.manifest.audio
        selectedSourceID = store.manifest.selectedSourceID
        selectedProviderID = selectedSourceID.flatMap { sourceID in
            let entries = sources.first(where: { $0.id == sourceID })?.providers ?? []
            let saved = UserDefaults.standard.string(forKey: Self.providerSelectionPrefix + sourceID)
            return entries.first(where: { $0.id == saved && $0.actions.contains("musicUrl") })?.id
                ?? entries.first(where: { $0.actions.contains("musicUrl") })?.id
        }
        errorMessage = nil
    }
    func selectProvider(sourceID: String, providerID: String) throws {
        guard sourceID == selectedSourceID,
              let entry = sources.first(where: { $0.id == sourceID })?.providers.first(where: { $0.id == providerID }),
              entry.actions.contains("musicUrl") else { throw CodaDeviceMediaError.unavailable }
        UserDefaults.standard.set(providerID, forKey: Self.providerSelectionPrefix + sourceID)
        selectedProviderID = providerID
    }
    func makeLXBoundTrack(from nativeTrack: Track, sourceID: String, providerID: String) throws -> Track {
        guard sourceID == selectedSourceID, providerID == selectedProviderID,
              sources.first(where: { $0.id == sourceID })?.providers.contains(where: {
                  $0.id == providerID && $0.actions.contains("musicUrl")
              }) == true else { throw CodaDeviceMediaError.unavailable }
        let json = try Self.nativeLXMetadata(for: nativeTrack, targetProvider: providerID)
        let reference = CodaCustomTrackReference(sourceID: sourceID, provider: providerID, musicInfoJSON: json)
        try reference.validate()
        return Track(deviceName: nativeTrack.name, artist: nativeTrack.artistNames, album: nativeTrack.album.name,
                     duration: nativeTrack.duration, localID: nil, custom: reference)
    }
    func makeSelectedLXBoundTrack(from nativeTrack: Track) throws -> Track {
        guard let sourceID = selectedSourceID, let providerID = selectedProviderID else {
            throw CodaDeviceMediaError.unavailable
        }
        return try makeLXBoundTrack(from: nativeTrack, sourceID: sourceID, providerID: providerID)
    }
    func canMakeSelectedLXBoundTrack(from nativeTrack: Track) -> Bool {
        guard let sourceID = selectedSourceID, let providerID = selectedProviderID else { return false }
        return (try? makeLXBoundTrack(from: nativeTrack, sourceID: sourceID, providerID: providerID)) != nil
    }
    static func nativeLXMetadata(for track: Track, targetProvider: String) throws -> String {
        let song = track.platformSong
        guard track.localAudioID == nil, track.customSource == nil,
              !track.isCloud, !track.noCopyright, track.fee == 0, (song?.fee ?? 0) == 0,
              song?.kugouCloud == nil,
              (track.embeddedPrivilege?.fee ?? 0) == 0,
              track.embeddedPrivilege?.st.map({ $0 >= 0 }) ?? true,
              CodaMediaPolicy.displayText(track.name) else { throw CodaDeviceMediaError.unavailable }
        // NetEase catalog JSON decodes directly as Track without a ProviderSong wrapper.
        let source = song?.source ?? .netease
        let expected: String
        switch source {
        case .netease: expected = "wy"
        case .qq: expected = "tx"
        case .kugou: expected = "kg"
        case .qishui: throw CodaDeviceMediaError.unavailable
        }
        guard targetProvider == expected else { throw CodaDeviceMediaError.unavailable }
        var value: [String: Any] = ["name": CodaMediaPolicy.normalizedDisplayText(track.name),
                                    "source": expected]
        let artist = CodaMediaPolicy.normalizedDisplayText(track.artistNames)
        let album = CodaMediaPolicy.normalizedDisplayText(track.album.name)
        if !artist.isEmpty { value["singer"] = artist }
        if !album.isEmpty { value["albumName"] = album }
        switch source {
        case .netease:
            let id = song?.id ?? track.id
            guard id > 0 else { throw CodaDeviceMediaError.unavailable }
            value["id"] = id
        case .qq:
            guard let mid = song?.qqMid, CodaMediaPolicy.identifier(mid) else { throw CodaDeviceMediaError.unavailable }
            value["songmid"] = mid
            if let mediaMid = song?.qqMediaMid, !mediaMid.isEmpty {
                guard CodaMediaPolicy.identifier(mediaMid) else { throw CodaDeviceMediaError.unavailable }
                value["strMediaMid"] = mediaMid
            }
        case .kugou:
            guard let hash = song?.kugouHash, hash.utf8.count == 32,
                  hash.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else {
                throw CodaDeviceMediaError.unavailable
            }
            value["hash"] = hash.lowercased()
        case .qishui: throw CodaDeviceMediaError.unavailable
        }
        let json = try CodaMediaPolicy.canonicalMetadata(value)
        guard CodaMediaPolicy.safeMetadata(json) else { throw CodaDeviceMediaError.unsafeMetadata }
        return json
    }
    func importSource(_ url: URL) async throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let script = try CodaMediaPolicy.readScript(url)
        let runtime = try await CodaCustomSourceRuntime.load(script: script)
        defer { runtime.close() }
        try Task.checkCancellation()
        let name = String(url.deletingPathExtension().lastPathComponent.prefix(200))
        _ = try requireStore().install(script: script, name: name, initializationJSON: runtime.initializationJSON)
        refresh()
    }
    func selectSource(_ id: String?) throws { try requireStore().selectSource(id); refresh() }
    func removeSource(_ id: String) throws {
        defer { refresh() }; try requireStore().removeSource(id)
    }
    func importAudio(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        _ = try requireStore().importAudio(from: url) { ownedURL in
            // Metadata is read from the app-owned copy, not an external bookmark.
            // Synchronous APIs retain iOS 16/macOS compatibility; native QA is required.
            let asset = AVURLAsset(url: ownedURL)
            var info = CodaAudioMetadata(title: "")
            for item in asset.commonMetadata {
                switch item.commonKey {
                case .commonKeyTitle: info.title = item.stringValue ?? ""
                case .commonKeyArtist: info.artist = item.stringValue ?? ""
                case .commonKeyAlbumName: info.album = item.stringValue ?? ""
                default: break
                }
            }
            let seconds = CMTimeGetSeconds(asset.duration)
            info.duration = seconds.isFinite ? max(0, seconds) : 0
            return info
        }
        refresh()
    }
    func removeAudio(_ id: String) throws { defer { refresh() }; try requireStore().removeAudio(id) }
    func audioURL(_ id: String) throws -> URL { try requireStore().audioURL(id: id) }

    /// Each operation gets its own isolated runtime. Selecting a different source
    /// never closes a runtime in another queue or changes that queue's identity.
    private func runtime(_ sourceID: String, provider: String) async throws -> (CodaCustomSourceRuntime, CodaSourceProvider) {
        let store = try requireStore()
        guard let source = store.manifest.sources.first(where: { $0.id == sourceID }),
              let entry = source.providers.first(where: { $0.id == provider }) else { throw CodaDeviceMediaError.unavailable }
        let engine = try await CodaCustomSourceRuntime.load(script: store.script(for: sourceID))
        do {
            let live = try CodaSourceManifest.providers(from: engine.initializationJSON)
            guard live == source.providers, sources.contains(where: { $0.id == sourceID }) else { throw CodaDeviceMediaError.invalidManifest }
            return (engine, entry)
        } catch { engine.close(); throw error }
    }
    func search(sourceID: String, provider: String, query: String) async throws -> [Track] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 300 else { throw CodaDeviceMediaError.unsafeMetadata }
        let (runtime, entry) = try await runtime(sourceID, provider: provider)
        defer { runtime.close() }
        guard entry.canSearch else { throw CodaDeviceMediaError.unavailable }
        let info = try JSONSerialization.data(withJSONObject: ["keyword": query, "limit": 30])
        let response = try await runtime.invoke(action: "search", provider: provider, infoJSON: String(decoding: info, as: UTF8.self))
        try Task.checkCancellation()
        guard sources.contains(where: { $0.id == sourceID }) else { throw CodaDeviceMediaError.unavailable }
        let raw = try JSONSerialization.jsonObject(with: Data(response.utf8))
        let object = raw as? [String: Any]
        guard let list = raw as? [[String: Any]] ?? object?["list"] as? [[String: Any]] ?? object?["data"] as? [[String: Any]] else { throw CodaDeviceMediaError.unsafeMetadata }
        var seen = Set<String>()
        return try list.prefix(100).compactMap { value in
            // Keep only stable LX identifiers and metadata, never artwork/URL/header blobs.
            let json = try CodaMediaPolicy.canonicalMetadata(value)
            guard CodaMediaPolicy.safeMetadata(json),
                  let title = value["name"] as? String ?? value["title"] as? String,
                  CodaMediaPolicy.displayText(title) else { return nil }
            let ref = CodaCustomTrackReference(sourceID: sourceID, provider: provider, musicInfoJSON: json)
            guard seen.insert(ref.scopedIdentity).inserted else { return nil }
            let artist = value["singer"] as? String ?? value["artist"] as? String ?? ""
            let album = value["albumName"] as? String ?? value["album"] as? String ?? ""
            return Track(deviceName: title, artist: String(artist.prefix(250)), album: String(album.prefix(250)), duration: 0, localID: nil, custom: ref)
        }
    }
    /// Resolver results are volatile. No URL or headers enter Track or either manifest.
    /// For compatibility/safety this first native contract accepts headerless streams only.
    func resolve(_ ref: CodaCustomTrackReference, quality: String? = nil) async throws -> URL {
        try ref.validate()
        let (runtime, entry) = try await runtime(ref.sourceID, provider: ref.provider)
        defer { runtime.close() }
        let quality = quality ?? entry.qualities[0]
        guard entry.actions.contains("musicUrl"), entry.qualities.contains(quality) else { throw CodaDeviceMediaError.unavailable }
        let metadata = try JSONSerialization.jsonObject(with: Data(ref.musicInfoJSON.utf8))
        let info = try JSONSerialization.data(withJSONObject: ["musicInfo": metadata, "type": quality])
        let raw = try await runtime.invoke(action: "musicUrl", provider: ref.provider, infoJSON: String(decoding: info, as: UTF8.self))
        let value = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])
        let object = value as? [String: Any]
        let address = value as? String ?? object?["url"] as? String ?? ""
        guard sources.contains(where: { $0.id == ref.sourceID }),
              object?["headers"] == nil, object?["header"] == nil,
              let url = URL(string: address), CodaSourceNetworkPolicy.allowedURL(url) else { throw CodaDeviceMediaError.unsafeMetadata }
        try Task.checkCancellation()
        return url
    }
}

extension Track {
    var isDeviceMedia: Bool { localAudioID != nil || customSource != nil }
    static func isDeviceMediaID(_ id: Int) -> Bool { id < Int.min + (1 << 56) }
    var deviceQueueScope: String {
        if localAudioID != nil { return "local" }
        if let ref = customSource { return "custom:\(ref.sourceID):\(ref.provider)" }
        return "provider:" + musicProvider.rawValue
    }
    init(deviceName: String, artist: String, album: String, duration: Double, localID: String?, custom: CodaCustomTrackReference?) {
        let key = localID.map { "local:" + $0 } ?? custom.map { "custom:" + $0.scopedIdentity } ?? "invalid"
        // Keep the Int-based legacy queue namespace away from remote IDs. Full
        // scopedIdentity remains the authority for validation/equality boundaries.
        let digest = SHA256.hash(data: Data(key.utf8))
        let bits = digest.prefix(7).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        id = Int.min + Int(bits)
        name = deviceName; platformSong = nil; localAudioID = localID; customSource = custom
        artists = artist.isEmpty ? [] : [ArtistRef(id: 0, name: artist)]
        self.album = AlbumRef(id: 0, name: album, picUrl: nil)
        durationMS = Int(max(0, min(duration.isFinite ? duration : 0, 100000000)) * 1000)
        alias = []; transNames = []; fee = 0; mvID = 0; trackNo = 0; disc = nil
        noCopyright = false; isCloud = false; embeddedPrivilege = nil
    }
}

extension CodaImportedAudio {
    func makeTrack() -> Track {
        Track(deviceName: title, artist: artist, album: album, duration: duration, localID: id, custom: nil)
    }
}
