import Foundation
import CoreFoundation
import Combine
import AVFoundation
import CryptoKit

@MainActor
final class CodaDeviceMediaLibrary: ObservableObject {
    static let shared = CodaDeviceMediaLibrary()
    static let sourceRevokedNotification = Notification.Name("CodaDeviceMedia.sourceRevoked")
    @Published private(set) var sources: [CodaSourceManifest] = []
    @Published private(set) var audio: [CodaImportedAudio] = []
    @Published private(set) var selectedSourceID: String?
    @Published private(set) var selectedProviderID: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var sourceUpdateNotices: [String: String] = [:]
    static let automaticSourceFallbackKey = "coda.deviceMedia.automaticSourceFallback"
    @Published var automaticSourceFallback: Bool {
        didSet { UserDefaults.standard.set(automaticSourceFallback, forKey: Self.automaticSourceFallbackKey) }
    }
    /// Selected source first; stored ordering determines subsequent safe attempts.
    var fallbackSources: [CodaSourceManifest] {
        let enabled = sources.filter { $0.isEnabled && $0.isApproved }
        let ordered = enabled.filter { $0.id == selectedSourceID } + enabled.filter { $0.id != selectedSourceID }
        return automaticSourceFallback ? ordered : Array(ordered.prefix(1))
    }
    private var store: CodaDeviceMediaStore?
    private var downloads: [UUID: (sourceID: String, task: Task<CodaEphemeralAudio, Error>)] = [:]
    private static let providerSelectionPrefix = "coda.deviceMedia.selectedLXProvider."

    init(directory: URL? = nil) {
        SettingsManager.migrateAutomaticHighestSourceDefaults(UserDefaults.standard)
        automaticSourceFallback = UserDefaults.standard.object(forKey: Self.automaticSourceFallbackKey) as? Bool ?? true
        do {
            let regularDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Coda/Music/DeviceMedia", isDirectory: true)
            #if DEBUG
            let directory = directory ?? (CodaPaths.isNowPlayingUITestFixture
                ? CodaPaths.applicationSupport.appendingPathComponent("DeviceMedia", isDirectory: true) : regularDirectory)
            #else
            let directory = directory ?? regularDirectory
            #endif
            store = try CodaDeviceMediaStore(directory: directory)
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }
    private func requireStore() throws -> CodaDeviceMediaStore {
        guard let store else { throw CodaDeviceMediaError.invalidManifest }; return store
    }
    private func refresh() {
        guard let store else { return }
        for old in sources where store.manifest.sources.first(where: { $0.id == old.id }) != old {
            LXScriptRuntime.revokeSource(old.id)
            NotificationCenter.default.post(name: Self.sourceRevokedNotification, object: old.id)
            for entry in downloads.values where entry.sourceID == old.id { entry.task.cancel() }
        }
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
        case .qishui: expected = targetProvider == "sd" ? "sd" : "qs"
        }
        guard targetProvider == expected, track.durationMS >= 0,
              track.durationMS <= 100_000_000_000 else { throw CodaDeviceMediaError.unavailable }
        let seconds = track.durationMS / 1000
        var value: [String: Any] = ["name": CodaMediaPolicy.normalizedDisplayText(track.name),
                                    "source": expected,
                                    "interval": String(format: "%02d:%02d", seconds / 60, seconds % 60),
                                    "types": [] as [Any]]
        let artist = CodaMediaPolicy.normalizedDisplayText(track.artistNames)
        let album = CodaMediaPolicy.normalizedDisplayText(track.album.name)
        value["singer"] = artist; value["albumName"] = album
        if track.album.id > 0 { value["albumId"] = String(track.album.id) }
        switch source {
        case .netease:
            let id = song?.id ?? track.id
            guard id > 0 else { throw CodaDeviceMediaError.unavailable }
            value["id"] = id
            // Official LX expects songmid even for NetEase's numeric song ID.
            value["songmid"] = String(id)
        case .qq:
            guard let mid = song?.qqMid, CodaMediaPolicy.identifier(mid) else { throw CodaDeviceMediaError.unavailable }
            value["songmid"] = mid
            value["strMediaMid"] = mid // official same-song fallback, never another provider ID
            if let mediaMid = song?.qqMediaMid, !mediaMid.isEmpty {
                guard CodaMediaPolicy.identifier(mediaMid) else { throw CodaDeviceMediaError.unavailable }
                value["strMediaMid"] = mediaMid
            }
            if let id = song?.id, id > 0 { value["songId"] = id }
        case .kugou:
            guard let hash = song?.kugouHash, hash.utf8.count == 32,
                  hash.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else {
                throw CodaDeviceMediaError.unavailable
            }
            value["hash"] = hash.uppercased()
            value["songmid"] = hash.uppercased()
            if let audioID = song?.kugouAlbumAudioId, !audioID.isEmpty {
                guard CodaMediaPolicy.identifier(audioID) else { throw CodaDeviceMediaError.unavailable }
                value["songmid"] = audioID
            }
            if let albumID = song?.kugouAlbumId, !albumID.isEmpty {
                guard CodaMediaPolicy.identifier(albumID) else { throw CodaDeviceMediaError.unavailable }
                value["albumId"] = albumID
            }
        case .qishui:
            guard let id = song?.qishui?.trackID, CodaMediaPolicy.identifier(id), id != "0" else {
                throw CodaDeviceMediaError.unavailable
            }
            value["id"] = id; value["songmid"] = id
        }
        let json = try CodaMediaPolicy.canonicalMetadata(value)
        guard CodaMediaPolicy.safeMetadata(json) else { throw CodaDeviceMediaError.unsafeMetadata }
        return json
    }
    /// A user-initiated file import grants trust by default, but only after
    /// bounded initialization and durable approval succeed. Staging stays inert.
    func importSource(_ url: URL) async throws {
        let id = try stageSourceFile(url)
        try await approveSource(id)
    }
    @discardableResult
    func stageSourceFile(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let script = try CodaMediaPolicy.readScript(url)
        let source = try requireStore().stageSource(script: script, fallbackName: url.deletingPathExtension().lastPathComponent)
        refresh(); return source.id
    }
    @discardableResult
    func importScript(_ script: String, name: String = "", sourceURL: String? = nil) throws -> CodaSourceManifest {
        let source = try requireStore().stageSource(script: script, fallbackName: name, sourceURL: sourceURL)
        refresh(); return source
    }
    /// User import runs initialization only after staging and validating its bytes.
    /// A failure/cancellation leaves the staged source disabled and unapproved.
    @discardableResult
    func importAndEnableScript(_ script: String, name: String = "", sourceURL: String? = nil) async throws -> CodaSourceManifest {
        try Task.checkCancellation()
        let staged = try importScript(script, name: name, sourceURL: sourceURL)
        try await approveSource(staged.id)
        guard let enabled = sources.first(where: { $0.id == staged.id && $0.isEnabled && $0.isApproved }) else {
            throw CodaDeviceMediaError.unavailable
        }
        return enabled
    }
    /// Explicit user download only. Download itself never evaluates the script.
    private func downloadSourceScript(_ url: URL) async throws -> String {
        let response = try await CodaPinnedHTTP.perform(url: url, method: "GET", headers: ["Accept": "text/javascript,text/plain"], body: nil)
        try Task.checkCancellation()
        guard let status = response["statusCode"] as? Int, (200..<300).contains(status),
              let script = response["body"] as? String, script.utf8.count <= CodaMediaPolicy.remoteScriptDownloadLimit else {
            throw CustomSourceStore.ImportError.download
        }
        try CodaMediaPolicy.validateScript(script)
        return script
    }
    func importOnline(_ address: String) async throws {
        let url = try CustomSourceStore.scriptURL(address)
        let script = try await downloadSourceScript(url)
        _ = try await importAndEnableScript(script, name: url.deletingPathExtension().lastPathComponent, sourceURL: url.absoluteString)
    }
    func bindSourceURL(_ id: String, address: String?) throws {
        try requireStore().bindSourceURL(id, address: address); refresh()
    }
    /// Returns false for identical bytes. Changed content retains identity but is
    /// disabled/unapproved; no download path can silently re-grant script trust.
    @discardableResult
    func refreshSource(_ id: String) async throws -> Bool {
        let store = try requireStore()
        guard let expected = store.manifest.sources.first(where: { $0.id == id }),
              let address = expected.sourceURL else { throw CodaDeviceMediaError.unavailable }
        let script = try await downloadSourceScript(CustomSourceStore.scriptURL(address))
        try Task.checkCancellation()
        let changed = try store.refreshSource(expected, script: script)
        refresh()
        if changed { sourceUpdateNotices[id] = nil }
        return changed
    }
    func exportSources() throws -> String {
        let store = try requireStore()
        let items = try sources.map { source in
            CustomSourceStore.Export.Item(name: source.name, script: try store.script(for: source.id),
                sourceURL: source.sourceURL, isEnabled: source.isEnabled)
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(CustomSourceStore.Export(sources: items)), as: UTF8.self)
    }
    @discardableResult
    func importClipboard(_ text: String) async throws -> Int {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CustomSourceStore.ImportError.empty }
        guard trimmed.utf8.count <= CustomSourceStore.maximumClipboardSize else { throw CustomSourceStore.ImportError.invalidExport }
        if let items = try CustomSourceStore.decodeClipboard(trimmed) {
            for item in items {
                try Task.checkCancellation()
                _ = try await importAndEnableScript(item.script, name: item.name ?? "", sourceURL: item.sourceURL)
            }
            return items.count
        }
        let lines = trimmed.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if lines.allSatisfy({ $0.lowercased().hasPrefix("https://") }) {
            guard lines.count <= 50 else { throw CustomSourceStore.ImportError.invalidExport }
            for line in lines { try await importOnline(line) }
            return lines.count
        }
        _ = try await importAndEnableScript(trimmed); return 1
    }
    /// Shared execution/approval entry for explicit imports and manual approval.
    /// Changed refresh payloads still require a separate grant; never skip byte CAS.
    func approveSource(_ id: String) async throws {
        let store = try requireStore(); let script = try store.script(for: id)
        let runtime = try await LXScriptRuntime.load(script: script,
            name: store.manifest.sources.first(where: { $0.id == id })?.name ?? "")
        defer { runtime.close() }
        try Task.checkCancellation()
        try store.approveSource(id, expectedScript: script, initializationJSON: runtime.initializationJSON)
        refresh()
        sourceUpdateNotices[id] = runtime.updateNotice
    }
    func setSourceEnabled(_ id: String, _ enabled: Bool) throws {
        try requireStore().setSourceEnabled(id, enabled); refresh()
    }
    func moveSources(from offsets: IndexSet, to destination: Int) throws {
        try requireStore().moveSources(from: offsets, to: destination); refresh()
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
    private func runtime(_ sourceID: String, provider: String) async throws -> (LXScriptRuntime, CodaSourceProvider, CodaSourceLease) {
        let store = try requireStore()
        guard let source = store.manifest.sources.first(where: { $0.id == sourceID }),
              let entry = source.providers.first(where: { $0.id == provider }),
              source.isEnabled, source.isApproved else { throw CodaDeviceMediaError.unavailable }
        let lease = try store.lease(sourceID: sourceID, provider: provider)
        let engine = try await LXScriptRuntime.load(script: store.script(for: sourceID), name: source.name,
            lease: lease, checkTrust: { try self.checkLease(lease) })
        do {
            let live = try CodaSourceManifest.providers(from: engine.initializationJSON)
            guard live == source.providers, sources.contains(where: { $0.id == sourceID && $0.isEnabled && $0.isApproved }) else { throw CodaDeviceMediaError.invalidManifest }
            try checkLease(lease)
            return (engine, entry, lease)
        } catch { engine.close(); throw error }
    }
    func search(sourceID: String, provider: String, query: String) async throws -> [Track] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 300 else { throw CodaDeviceMediaError.unsafeMetadata }
        let (runtime, entry, lease) = try await runtime(sourceID, provider: provider)
        defer { runtime.close() }
        guard entry.canSearch else { throw CodaDeviceMediaError.unavailable }
        let info = try JSONSerialization.data(withJSONObject: ["keyword": query, "limit": 30])
        let response = try await runtime.invoke(action: "search", provider: provider, infoJSON: String(decoding: info, as: UTF8.self))
        try Task.checkCancellation()
        try checkLease(lease)
        let raw = try JSONSerialization.jsonObject(with: Data(response.utf8))
        let object = raw as? [String: Any]
        guard let list = raw as? [[String: Any]] ?? object?["list"] as? [[String: Any]] ?? object?["data"] as? [[String: Any]] else { throw CodaDeviceMediaError.unsafeMetadata }
        var seen = Set<String>()
        return try list.prefix(100).compactMap { item in
            // Never erase a known restriction while canonicalizing a new
            // provider's search row. Unknown rights are not an entitlement claim.
            guard Self.lxSearchItemIsEligible(item) else { return nil }
            var value = item
            // Some adapters return an ephemeral row ID plus a real provider ID
            // in meta. Persist only that real identity, never timestamp row IDs,
            // artwork URLs, headers or the entire plugin-controlled meta object.
            let platform = provider == "mg" ? "mg" : provider == "kw" ? "kw" : provider
            if let meta = item["meta"] as? [String: Any], let own = meta[platform] as? [String: Any],
               let rawID = own["id"], let id = Self.searchIdentifier(rawID) {
                value["id"] = id
                if provider == "mg" { value["copyrightId"] = id }
            }
            if provider == "mg" || provider == "kw", let id = value["id"] as? String,
               id.hasPrefix(provider + "_") { return nil }
            // Keep only stable LX identifiers and metadata, never artwork/URL/header blobs.
            let json = try CodaMediaPolicy.canonicalMetadata(value)
            guard CodaMediaPolicy.safeMetadata(json),
                  let title = value["name"] as? String ?? value["title"] as? String,
                  CodaMediaPolicy.displayText(title) else { return nil }
            let ref = CodaCustomTrackReference(sourceID: sourceID, provider: provider, musicInfoJSON: json)
            guard let key = ref.searchDedupIdentity, seen.insert(key).inserted else { return nil }
            let artist = value["singer"] as? String ?? value["artist"] as? String ?? ""
            let album = value["albumName"] as? String ?? value["album"] as? String ?? ""
            return Track(deviceName: title, artist: String(artist.prefix(250)), album: String(album.prefix(250)),
                         duration: Self.lxSearchDuration(value), localID: nil, custom: ref)
        }
    }
    static func lxSearchItemIsEligible(_ item: [String: Any]) -> Bool {
        func zeroFee(_ value: Any?) -> Bool {
            guard let value, !(value is NSNull) else { return true }
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                return number.doubleValue.isFinite && number.doubleValue == 0
            }
            return (value as? String) == "0"
        }
        guard zeroFee(item["fee"]), item["isCloud"] as? Bool != true,
              item["noCopyright"] as? Bool != true else { return false }
        for key in ["pc", "kugouCloud", "noCopyrightRcmd"] {
            if let value = item[key], !(value is NSNull) { return false }
        }
        if let privilege = item["privilege"] as? [String: Any] {
            guard zeroFee(privilege["fee"]) else { return false }
            if let status = privilege["st"] as? NSNumber, status.doubleValue < 0 { return false }
        }
        return true
    }

    /// LX interval is mm:ss (or hh:mm:ss); duration, when supplied, is seconds.
    /// Unknown/malformed duration stays unknown so strict recording matching rejects it.
    static func lxSearchDuration(_ value: [String: Any]) -> Double {
        if let number = value["duration"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
           number.doubleValue.isFinite, number.doubleValue > 0, number.doubleValue <= 86_400 {
            return number.doubleValue
        }
        guard let interval = value["interval"] as? String else { return 0 }
        let fields = interval.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(fields.count), fields.allSatisfy({
            !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return 0 }
        let parts = fields.compactMap { Int($0) }
        guard parts.count == fields.count, parts.dropFirst().allSatisfy({ $0 < 60 }),
              parts.allSatisfy({ $0 <= 86_400 }) else { return 0 }
        let seconds = parts.reduce(0) { $0 * 60 + $1 }
        return seconds > 0 && seconds <= 86_400 ? Double(seconds) : 0
    }
    private static func searchIdentifier(_ value: Any) -> String? {
        let text: String
        if let string = value as? String { text = string }
        else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                number.doubleValue.isFinite, number.doubleValue > 0,
                number.doubleValue <= 9_007_199_254_740_991,
                number.doubleValue.rounded() == number.doubleValue { text = number.stringValue }
        else { return nil }
        return CodaMediaPolicy.identifier(text) && text != "0" ? text : nil
    }
    /// Build the transient official LX shape from already validated, same-source metadata.
    /// Empty compatibility fields never enter the persisted reference or carry URLs/headers.
    static func runtimeLXMusicInfo(_ ref: CodaCustomTrackReference) throws -> [String: Any] {
        try ref.validate()
        guard var value = try JSONSerialization.jsonObject(with: Data(ref.musicInfoJSON.utf8)) as? [String: Any] else {
            throw CodaDeviceMediaError.unsafeMetadata
        }
        if let source = value["source"] as? String, source != ref.provider { throw CodaDeviceMediaError.unavailable }
        value["source"] = ref.provider
        for key in ["name", "singer", "albumName", "albumId"] where value[key] == nil { value[key] = "" }
        if value["interval"] == nil { value["interval"] = "00:00" }
        if value["types"] == nil { value["types"] = [] as [Any] }
        // These keys are intentionally runtime-only: the persistence policy remains strict.
        value["img"] = ""; value["_types"] = [:] as [String: Any]; value["typeUrl"] = [:] as [String: Any]
        if ref.provider == "kg", let hash = value["hash"] as? String {
            let mid = value["songmid"] as? String ?? hash.uppercased()
            value["songmid"] = mid
            value["albumAudioId"] = mid.uppercased() == hash.uppercased() ? "" : mid
        }
        return value
    }

    /// Volatile Yingxia LX result. Reuse the exact installed payload, approval
    /// and lease checks, but retain bounded validated headers for the resolver.
    /// No URL, header or credential is saved to Track/the source manifest.
    func yingxiaLXStream(sourceID: String, provider: String,
                         musicInfo: [String: Any], quality: String) async throws -> (url: URL, headers: [String: String], lease: CodaSourceLease) {
        let (runtime, entry, lease) = try await runtime(sourceID, provider: provider)
        defer { runtime.close() }
        guard entry.actions.contains("musicUrl"), entry.qualities.contains(quality) else {
            throw CodaDeviceMediaError.unavailable
        }
        let info = try JSONSerialization.data(withJSONObject: ["musicInfo": musicInfo, "type": quality])
        let raw = try await runtime.invoke(action: "musicUrl", provider: provider,
            infoJSON: String(decoding: info, as: UTF8.self))
        try Task.checkCancellation(); try checkLease(lease)
        let value = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])
        let object = value as? [String: Any]
        let address = value as? String ?? object?["url"] as? String ?? ""
        guard let url = URL(string: address), CodaSourceNetworkPolicy.allowedURL(url) else {
            throw CodaDeviceMediaError.unsafeMetadata
        }
        var headers: [String: String] = [:]
        if let rawHeaders = object?["headers"] ?? object?["header"] {
            guard let parsed = rawHeaders as? [String: String] else { throw CodaDeviceMediaError.unsafeMetadata }
            try CodaSourceNetworkPolicy.validateHeaders(parsed)
            headers = parsed
        }
        try Task.checkCancellation(); try checkLease(lease)
        return (url, headers, lease)
    }

    /// Resolver results are volatile. No URL or headers enter Track or either manifest.
    /// An explicit token stays exact; a preference maps only to this provider's declared tiers.
    func resolve(_ ref: CodaCustomTrackReference, quality: String? = nil,
                 preferredQuality: AudioQuality = .standard) async throws -> URL {
        try ref.validate()
        let (runtime, entry, lease) = try await runtime(ref.sourceID, provider: ref.provider)
        defer { runtime.close() }
        let quality = quality ?? CustomUnblockSource.token(for: preferredQuality, declared: entry.qualities)
        guard entry.actions.contains("musicUrl"), entry.qualities.contains(quality) else { throw CodaDeviceMediaError.unavailable }
        let metadata = try Self.runtimeLXMusicInfo(ref)
        let info = try JSONSerialization.data(withJSONObject: ["musicInfo": metadata, "type": quality])
        let raw = try await runtime.invoke(action: "musicUrl", provider: ref.provider, infoJSON: String(decoding: info, as: UTF8.self))
        let value = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])
        let object = value as? [String: Any]
        let address = value as? String ?? object?["url"] as? String ?? ""
        try checkLease(lease)
        guard
              object?["headers"] == nil, object?["header"] == nil,
              let url = URL(string: address), CodaSourceNetworkPolicy.allowedURL(url) else { throw CodaDeviceMediaError.unsafeMetadata }
        try Task.checkCancellation()
        return url
    }
    func checkLease(_ lease: CodaSourceLease) throws { try requireStore().checkLease(lease) }
    func lease(for ref: CodaCustomTrackReference) throws -> CodaSourceLease {
        try ref.validate()
        return try requireStore().lease(sourceID: ref.sourceID, provider: ref.provider)
    }
    func acquire(_ ref: CodaCustomTrackReference, preferredQuality: AudioQuality,
                 alwaysHighest: Bool, durationMS: Int, requestedToken: String? = nil,
                 routingValidation: @escaping @MainActor () throws -> Void = {}) async throws -> CodaSourceAcquisition {
        if alwaysHighest {
            return try await acquireHighest([ref], durationMS: durationMS, validate: routingValidation)
        }
        try Task.checkCancellation(); try routingValidation()
        let lease = try self.lease(for: ref)
        let url = try await resolve(ref, quality: requestedToken, preferredQuality: preferredQuality)
        try checkLease(lease); try routingValidation()
        let id = UUID()
        let task = Task { try await CodaPinnedMediaDownload.download(url) }
        downloads[id] = (ref.sourceID, task)
        defer { downloads[id] = nil }
        let media = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation(); try checkLease(lease); try routingValidation()
        return try CodaSourceAcquisition(reference: ref, lease: lease, media: media, durationMS: durationMS,
            validate: { try self.checkLease(lease); try routingValidation() })
    }
    func qualityOptions(_ ref: CodaCustomTrackReference, durationMS: Int) async throws -> [AudioQualityOption] {
        let lease = try self.lease(for: ref)
        guard let entry = try requireStore().manifest.sources.first(where: { $0.id == ref.sourceID && $0.isEnabled && $0.isApproved })?.providers.first(where: { $0.id == ref.provider }) else { throw CodaDeviceMediaError.unavailable }
        let mapped: [(String, AudioQuality)] = [
            ("128k", .standard), ("192k", .higher), ("320k", .exhigh),
            ("ape", .lossless), ("wav", .lossless), ("flac", .lossless),
            ("flac24bit", .hires), ("hires", .hires), ("jyeffect", .jyeffect),
            ("atmos", .jyeffect), ("atmos_plus", .jyeffect),
            ("sky", .sky), ("spatial", .sky), ("jymaster", .jymaster), ("master", .jymaster),
        ]
        var options: [AudioQualityOption] = []
        var seen = Set<AudioQuality>()
        for (token, quality) in mapped where entry.qualities.contains(token) {
            try checkLease(lease)
            guard seen.insert(quality).inserted else { continue }
            options.append(.init(quality: quality, title: AudioQualityOption.unifiedTitle(quality: quality)))
        }
        try checkLease(lease)
        return AudioQualityOption.selectableTiers(options)
    }
    func supplements(for ref: CodaCustomTrackReference) async throws -> CodaSourceSupplement {
        let (runtime, entry, lease) = try await runtime(ref.sourceID, provider: ref.provider)
        defer { runtime.close() }
        var lyric: String?
        var artworkData: Data?
        if entry.actions.contains("lyric") {
            do {
                let info = try JSONSerialization.data(withJSONObject: ["musicInfo": Self.runtimeLXMusicInfo(ref)])
                let raw = try await runtime.invoke(action: "lyric", provider: ref.provider, infoJSON: String(decoding: info, as: UTF8.self))
                try checkLease(lease)
                lyric = try CodaSourceSupplement.lyricText(raw)
            } catch is CancellationError { throw CancellationError() }
            catch { try Task.checkCancellation(); try checkLease(lease) } // Optional lyric failure must not hide an available cover.
        }
        try checkLease(lease)
        if entry.actions.contains("pic") {
            do {
                let info = try JSONSerialization.data(withJSONObject: ["musicInfo": Self.runtimeLXMusicInfo(ref)])
                // QuickJS invalidates a session after an evaluation failure.
                // Optional lyric failure must not prevent an independent cover request.
                let picRuntime: LXScriptRuntime
                if runtime.isUsable { picRuntime = runtime }
                else { let (fresh, _, _) = try await self.runtime(ref.sourceID, provider: ref.provider); picRuntime = fresh }
                defer { if picRuntime !== runtime { picRuntime.close() } }
                let raw = try await picRuntime.invoke(action: "pic", provider: ref.provider, infoJSON: String(decoding: info, as: UTF8.self))
                try checkLease(lease)
                let value = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])
                let object = value as? [String: Any]
                let address = value as? String ?? object?["url"] as? String ?? object?["pic"] as? String ?? ""
                guard object?["headers"] == nil, object?["header"] == nil,
                      let url = URL(string: address), CodaSourceNetworkPolicy.allowedURL(url) else { throw CodaDeviceMediaError.unsafeMetadata }
                let response = try await CodaPinnedHTTP.perform(url: url, method: "GET", headers: ["Accept": "image/png,image/jpeg"], body: nil, binary: true)
                try checkLease(lease)
                guard let status = response["statusCode"] as? Int, status == 200,
                      let encoded = response["bodyBase64"] as? String, let data = Data(base64Encoded: encoded) else { throw CodaDeviceMediaError.unsafeMetadata }
                artworkData = try CodaSourceSupplement.validatedArtwork(data)
            } catch is CancellationError { throw CancellationError() }
            catch { try checkLease(lease) } // Artwork is optional; never replace valid lyrics with a network error.
        }
        try checkLease(lease)
        return CodaSourceSupplement(identity: ref.scopedIdentity, lease: lease, lyric: lyric, artworkData: artworkData)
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
