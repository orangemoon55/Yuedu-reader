import Foundation
import CoreFoundation
import CryptoKit

/// Foundation-only policy/storage layer. No account, browser, credentials, or media network.
enum CodaDeviceMediaError: LocalizedError {
    case invalidFile, invalidScript, invalidManifest, unsafeMetadata, unavailable
    case scriptExtension, scriptEncoding, emptyScript, unsupportedLXScript, scriptCredentials, unsupportedScriptAPI
    var errorDescription: String? {
        switch self {
        case .invalidFile: return "请选择支持的本地音频文件。"
        case .invalidScript: return "音源脚本无效；请检查 LX 格式。"
        case .scriptExtension: return "请选择 .js 音源文件；不支持 .txt、压缩包或网页。"
        case .scriptEncoding: return "音源不是有效的 UTF-8 文本或含 NUL 字节；请另存为 UTF-8（可带 BOM）。"
        case .emptyScript: return "音源文件为空或只有空白；请选择包含代码的 LX .js 文件。"
        case .unsupportedLXScript: return "未识别到 LX 事件接口或 CommonJS sources/musicUrl 入口；仅有说明文字或其他格式不能作为音源。"
        case .scriptCredentials: return "音源包含硬编码认证值或带凭据的链接；请移除凭据后重新导入。"
        case .unsupportedScriptAPI: return "音源调用了不支持的浏览器存储或直连 API；请使用 lx.request，不能读取账户或 Cookie。"
        case .invalidManifest: return "本机清单无效；原文件已保留，未覆盖。"
        case .unsafeMetadata: return "音源返回了不安全的元数据或网络请求。"
        case .unavailable: return "本机文件或自定义音源已被移除。"
        }
    }
}

struct CodaSourceProvider: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let actions: [String]
    let qualities: [String]
    var canSearch: Bool { actions.contains("search") }
}

struct CodaSourceManifest: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let providers: [CodaSourceProvider]
    // Optional additions preserve the existing manifest-v1 and UUID payloads.
    var enabled: Bool? = nil
    var approved: Bool? = nil
    var payloadName: String? = nil
    var summary: String? = nil
    var version: String? = nil
    var author: String? = nil
    var homepage: String? = nil
    var sourceURL: String? = nil
    var importedAt: Date? = nil
    /// Digest of the exact installed UTF-8 bytes. Nil is legacy-only.
    var scriptSHA256: String? = nil
    var isEnabled: Bool { enabled ?? true }
    var isApproved: Bool { approved ?? true }

    static func providers(from json: String) throws -> [CodaSourceProvider] {
        guard json.utf8.count <= 64 * 1024,
              let root = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let sources = root["sources"] as? [String: [String: Any]],
              !sources.isEmpty, sources.count <= 30 else { throw CodaDeviceMediaError.invalidManifest }
        return try sources.keys.sorted().map { key in
            let value = sources[key]!
            guard CodaMediaPolicy.identifier(key),
                  (value["type"] as? String ?? "music") == "music",
                  let actions = value["actions"] as? [String], !actions.isEmpty,
                  Set(actions).count == actions.count,
                  Set(actions).isSubset(of: ["search", "musicUrl", "lyric", "pic"]),
                  actions.contains("musicUrl"),
                  let qualities = (value["qualitys"] ?? value["qualities"]) as? [String],
                  !qualities.isEmpty, qualities.count <= 32, Set(qualities).count == qualities.count,
                  // Quality tokens are protocol data, not a fixed native codec
                  // enum. Preserve master/atmos/spatial and future safe tokens;
                  // actual audio quality is classified from downloaded bytes.
                  qualities.allSatisfy({ $0.utf8.count <= 32 && CodaMediaPolicy.identifier($0) })
            else { throw CodaDeviceMediaError.invalidManifest }
            let name = value["name"] as? String ?? key
            guard CodaMediaPolicy.displayText(name) else { throw CodaDeviceMediaError.invalidManifest }
            return CodaSourceProvider(id: key, name: name, actions: actions, qualities: qualities)
        }
    }

    func validate() throws {
        guard CodaMediaPolicy.uuid(id), CodaMediaPolicy.displayText(name),
              providers.count <= 30,
              Set(providers.map(\.id)).count == providers.count,
              isApproved || !isEnabled else { throw CodaDeviceMediaError.invalidManifest }
        if let digest = scriptSHA256 {
            guard digest.utf8.count == 64, digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw CodaDeviceMediaError.invalidManifest
            }
        }
        if let payloadName {
            guard payloadName.hasSuffix(".js"), CodaMediaPolicy.uuid(String(payloadName.dropLast(3))) else {
                throw CodaDeviceMediaError.invalidManifest
            }
        }
        if let sourceURL {
            guard let url = URL(string: sourceURL), CodaSourceNetworkPolicy.allowedURL(url) else {
                throw CodaDeviceMediaError.invalidManifest
            }
        }
        if providers.isEmpty {
            guard !isEnabled, !isApproved else { throw CodaDeviceMediaError.invalidManifest }
            return
        }
        let values = Dictionary(uniqueKeysWithValues: providers.map { p in
            (p.id, ["name": p.name, "actions": p.actions, "qualitys": p.qualities, "type": "music"] as [String: Any])
        })
        let data = try JSONSerialization.data(withJSONObject: ["sources": values])
        _ = try Self.providers(from: String(decoding: data, as: UTF8.self))
    }
}

/// Volatile authority; never persisted with tracks, URLs or credentials.
struct CodaSourceLease: Hashable, Sendable {
    let sourceID: String
    let provider: String
    let payloadName: String
    let trustEpoch: UUID
}

struct CodaCustomTrackReference: Codable, Hashable {
    let sourceID: String
    let provider: String
    /// Safe resolver metadata only: never an address, header, cookie or token.
    let musicInfoJSON: String

    /// The provider-owned song key is deliberately separate from resolver metadata.
    /// It is extracted only from fields that the provider uses as a song identifier;
    /// titles, artists, albums, quality and duration are never fallback identity.
    var stableSongID: String? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(musicInfoJSON.utf8)) as? [String: Any] else {
            return nil
        }
        return Self.stableSongID(in: object, provider: provider)
    }

    private static func scalar(_ value: Any?) -> String? {
        let text: String
        if let string = value as? String {
            text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let number = value as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite,
                  number.doubleValue.rounded() == number.doubleValue {
            text = number.stringValue
        } else { return nil }
        guard CodaMediaPolicy.identifier(text), text != "0" else { return nil }
        return text
    }
    private static func firstScalar(_ keys: [String], in object: [String: Any]) -> String? {
        for key in keys { if let value = scalar(object[key]) { return value } }
        return nil
    }
    private static func stableSongID(in object: [String: Any], provider: String) -> String? {
        guard object["source"] == nil || object["source"] as? String == provider else { return nil }
        switch provider {
        case "wy":
            return firstScalar(["id", "songmid"], in: object)
        case "kw":
            return firstScalar(["id"], in: object)
        case "tx":
            return firstScalar(["songmid", "strMediaMid", "songId"], in: object)
        case "kg":
            // nativeLXMetadata emits hash plus songmid = hash OR a real audio ID.
            // albumAudioId is runtime-only, not a persisted identifier field.
            guard let hash = firstScalar(["hash"], in: object), hash.utf8.count == 32,
                  hash.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { return nil }
            guard let mid = firstScalar(["songmid"], in: object) else { return "hash:" + hash.lowercased() }
            return mid.caseInsensitiveCompare(hash) == .orderedSame ? "hash:" + hash.lowercased() : "audio:" + mid
        case "mg":
            return firstScalar(["copyrightId", "id", "songmid"], in: object)
        case "qs", "sd", "joox":
            return firstScalar(["id", "songmid", "songId"], in: object)
        default: return nil
        }
    }
    /// Stable search key only. Full payload identity still protects async results.
    var searchDedupIdentity: String? {
        guard let stableSongID else { return nil }
        return [sourceID, provider, stableSongID].map { "\($0.utf8.count):\($0)" }.joined()
    }
    var scopedIdentity: String {
        // Resolver metadata remains opaque; this helper is only for transient caches.
        [sourceID, provider, musicInfoJSON].map { "\($0.utf8.count):\($0)" }.joined()
    }
    func validate() throws {
        guard CodaMediaPolicy.uuid(sourceID), CodaMediaPolicy.identifier(provider),
              CodaMediaPolicy.safeMetadata(musicInfoJSON) else { throw CodaDeviceMediaError.unsafeMetadata }
    }
}

struct CodaImportedAudio: Codable, Hashable, Identifiable {
    let id: String
    let filename: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    func validate() throws {
        guard CodaMediaPolicy.uuid(id), filename == id + "." + URL(fileURLWithPath: filename).pathExtension,
              CodaMediaPolicy.audioExtensions.contains(URL(fileURLWithPath: filename).pathExtension),
              CodaMediaPolicy.displayText(title), artist.count <= 1000, album.count <= 1000,
              duration.isFinite, duration >= 0 else { throw CodaDeviceMediaError.invalidManifest }
    }
}

struct CodaAudioMetadata {
    var title: String
    var artist: String = ""
    var album: String = ""
    var duration: Double = 0
}

enum CodaMediaPolicy {
    // Applies only to explicit network downloads, never local files or runtime validation.
    static let remoteScriptDownloadLimit = 512 * 1024
    static let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "flac", "wav", "caf", "aiff", "aif"]
    static func uuid(_ value: String) -> Bool { UUID(uuidString: value)?.uuidString.lowercased() == value }
    static func identifier(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 64 && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }
    static func displayText(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= 1000
            && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    /// Display metadata is not a reason to reject otherwise valid local audio.
    /// Preserve complete grapheme clusters while satisfying the manifest byte bound.
    static func normalizedDisplayText(_ value: String) -> String {
        let clean = value.unicodeScalars.map {
            CharacterSet.controlCharacters.contains($0) ? " " : String($0)
        }.joined().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .precomposedStringWithCanonicalMapping
        var result = ""
        var bytes = 0
        var count = 0
        for character in clean {
            let size = String(character).utf8.count
            guard count < 250, bytes + size <= 1000 else { break }
            result.append(character)
            bytes += size
            count += 1
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func regularFile(_ url: URL) throws {
        guard url.isFileURL else { throw CodaDeviceMediaError.invalidFile }
        let v = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true else { throw CodaDeviceMediaError.invalidFile }
    }
    static func readScript(_ file: URL) throws -> String {
        try regularFile(file)
        guard file.pathExtension.lowercased() == "js" else { throw CodaDeviceMediaError.scriptExtension }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var data = Data()
        // Fixed-size reads are chunks, not a total file-size ceiling. Read through EOF.
        while true {
            let chunk = try handle.read(upToCount: 65536) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw CodaDeviceMediaError.scriptEncoding }
        try validateScript(text)
        return text
    }
    static func validateScript(_ text: String) throws {
        try CodaLXImportValidation.validate(text)
    }
    static func canonicalMetadata(_ object: [String: Any]) throws -> String {
        let keys: Set<String> = ["id", "name", "title", "singer", "artist", "album", "albumName", "albumId", "albumid", "albumMid", "interval", "duration", "source", "meta", "musicInfo", "hash", "hash128", "hash320", "hashflac", "hash24bit", "hashhires", "types", "type", "songmid", "songId", "songid", "songIdStr", "strMediaMid", "copyrightId", "mid", "size", "bitrate", "fileSize", "quality", "qualitys"]
        func clean(_ value: Any, depth: Int) -> Any? {
            guard depth < 10 else { return nil }
            if let object = value as? [String: Any] {
                var result: [String: Any] = [:]
                for (key, value) in object where keys.contains(key) {
                    if let safe = clean(value, depth: depth + 1) { result[key] = safe }
                }
                return result
            }
            if let array = value as? [Any] { return Array(array.prefix(100)).compactMap { clean($0, depth: depth + 1) } }
            if let string = value as? String {
                let decoded = string.removingPercentEncoding ?? string
                return string.utf8.count <= 4000 && !decoded.contains("://") && !decoded.hasPrefix("//") ? string : nil
            }
            return value is NSNumber || value is NSNull ? value : nil
        }
        let data = try JSONSerialization.data(withJSONObject: clean(object, depth: 0) ?? [:], options: [.sortedKeys])
        let json = String(decoding: data, as: UTF8.self)
        guard safeMetadata(json) else { throw CodaDeviceMediaError.unsafeMetadata }
        return json
    }
    static func safeMetadata(_ json: String) -> Bool {
        guard json.utf8.count <= 32 * 1024,
              let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)), root is [String: Any] else { return false }
        func safe(_ value: Any, depth: Int) -> Bool {
            guard depth < 12 else { return false }
            if let object = value as? [String: Any] {
                return object.count <= 100 && object.allSatisfy { key, value in
                    let key = key.lowercased().filter { $0.isLetter || $0.isNumber }
                    let blocked = ["url", "uri", "header", "cookie", "auth", "token", "sign", "secret", "password", "credential", "apikey", "session"]
                    return !blocked.contains(where: { key.contains($0) }) && safe(value, depth: depth + 1)
                }
            }
            if let array = value as? [Any] { return array.count <= 100 && array.allSatisfy { safe($0, depth: depth + 1) } }
            if let string = value as? String {
                // No address-shaped values, including encoded signed URLs, may be checkpointed.
                let decoded = string.removingPercentEncoding ?? string
                return string.utf8.count <= 4000 && !decoded.contains("://") && !decoded.hasPrefix("//")
            }
            return value is NSNumber || value is NSNull
        }
        return safe(root, depth: 0)
    }
}

/// Manifest commit is the transaction boundary. Payloads are immutable, UUID-named and
/// written first; a failed manifest replacement removes only the newly staged payload.
/// Existing/corrupt manifests are never silently replaced. All calls are serialized by
/// the main-actor facade (tests may instantiate this Foundation-only store directly).
final class CodaDeviceMediaStore {
    struct Manifest: Codable {
        var version = 1
        var sources: [CodaSourceManifest] = []
        var selectedSourceID: String?
        var audio: [CodaImportedAudio] = []
    }
    let directory: URL
    private(set) var manifest: Manifest
    private let fm = FileManager.default
    private let manifestWriter: (Data, URL) throws -> Void
    private var manifestURL: URL { directory.appendingPathComponent("manifest-v1.json") }
    private var trustEpochs: [String: UUID] = [:]

    func lease(sourceID: String, provider: String) throws -> CodaSourceLease {
        guard let source = manifest.sources.first(where: { $0.id == sourceID }),
              source.isEnabled, source.isApproved,
              source.providers.contains(where: { $0.id == provider }) else { throw CodaDeviceMediaError.unavailable }
        let epoch = trustEpochs[sourceID] ?? UUID()
        trustEpochs[sourceID] = epoch
        return CodaSourceLease(sourceID: sourceID, provider: provider,
            payloadName: source.payloadName ?? source.id + ".js", trustEpoch: epoch)
    }
    func checkLease(_ lease: CodaSourceLease) throws {
        try Task.checkCancellation()
        guard let source = manifest.sources.first(where: { $0.id == lease.sourceID }),
              source.isEnabled, source.isApproved,
              (source.payloadName ?? source.id + ".js") == lease.payloadName,
              trustEpochs[lease.sourceID] == lease.trustEpoch,
              source.providers.contains(where: { $0.id == lease.provider }) else { throw CodaDeviceMediaError.unavailable }
    }

    init(directory: URL, manifestWriter: @escaping (Data, URL) throws -> Void = { try $0.write(to: $1, options: [.atomic]) }) throws {
        self.manifestWriter = manifestWriter
        guard directory.isFileURL else { throw CodaDeviceMediaError.invalidFile }
        self.directory = directory.standardizedFileURL
        manifest = Manifest()
        if fm.fileExists(atPath: self.directory.path) {
            let values = try self.directory.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { throw CodaDeviceMediaError.invalidFile }
        }
        try fm.createDirectory(at: self.directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: manifestURL.path) {
            try CodaMediaPolicy.regularFile(manifestURL)
            guard (try manifestURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 4 * 1024 * 1024 else { throw CodaDeviceMediaError.invalidManifest }
            let next = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
            try validate(next)
            manifest = next
        }
    }
    private func validate(_ next: Manifest) throws {
        guard next.version == 1, next.sources.count <= 50, next.audio.count <= 10000,
              Set(next.sources.map(\.id)).count == next.sources.count,
              Set(next.audio.map(\.id)).count == next.audio.count,
              next.selectedSourceID == nil || next.sources.contains(where: { $0.id == next.selectedSourceID }) else { throw CodaDeviceMediaError.invalidManifest }
        for source in next.sources { try source.validate(); try CodaMediaPolicy.regularFile(payload(source.payloadName ?? source.id + ".js")) }
        for audio in next.audio { try audio.validate(); try CodaMediaPolicy.regularFile(payload(audio.filename)) }
    }
    private func payload(_ filename: String) throws -> URL {
        guard !filename.isEmpty, !filename.contains("/"), !filename.contains("\\"), filename != ".", filename != ".." else { throw CodaDeviceMediaError.invalidFile }
        let file = directory.appendingPathComponent(filename).standardizedFileURL
        guard file.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path else { throw CodaDeviceMediaError.invalidFile }
        return file
    }
    private func commit(_ next: Manifest) throws {
        try validate(next)
        let data = try JSONEncoder().encode(next)
        guard data.count <= 4 * 1024 * 1024 else { throw CodaDeviceMediaError.invalidManifest }
        try manifestWriter(data, manifestURL)
        // Rotate only after a successful durable mutation. Disable/re-enable is
        // a new trust grant even when the immutable payload did not change.
        for old in manifest.sources where next.sources.first(where: { $0.id == old.id }) != old {
            trustEpochs[old.id] = UUID()
        }
        manifest = next
    }
    @discardableResult
    func install(script: String, name: String, initializationJSON: String) throws -> CodaSourceManifest {
        try CodaMediaPolicy.validateScript(script)
        let source = CodaSourceManifest(id: UUID().uuidString.lowercased(), name: name,
            providers: try CodaSourceManifest.providers(from: initializationJSON), scriptSHA256: Self.digest(script))
        try source.validate()
        let file = try payload(source.payloadName ?? source.id + ".js")
        guard !fm.fileExists(atPath: file.path) else { throw CodaDeviceMediaError.invalidFile }
        do {
            try Data(script.utf8).write(to: file, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            var next = manifest; next.sources.append(source); next.selectedSourceID = source.id
            try commit(next)
            return source
        } catch { try? fm.removeItem(at: file); throw error }
    }
    /// Import never evaluates code. A replacement preserves its stable source ID,
    /// but stages a new immutable payload and requires fresh explicit approval.
    @discardableResult
    func stageSource(script: String, fallbackName: String, sourceURL: String? = nil,
                     replacingSourceID: String? = nil) throws -> CodaSourceManifest {
        try CodaMediaPolicy.validateScript(script)
        let address = try sourceURL.map { try CustomSourceStore.scriptURL($0).absoluteString }
        let header = CustomSourceStore.header(of: script)
        let title = CodaMediaPolicy.normalizedDisplayText(header["name"] ?? fallbackName)
        let name = title.isEmpty ? "未命名音源" : String(title.prefix(48))
        // A display-name collision is NEVER update authority. Only an explicit ID
        // may replace an installed source; ordinary imports get a fresh identity.
        let previous = manifest.sources.first { $0.id == replacingSourceID }
        guard replacingSourceID == nil || previous != nil else { throw CodaDeviceMediaError.unavailable }
        var source = CodaSourceManifest(id: previous?.id ?? UUID().uuidString.lowercased(), name: name, providers: [])
        source.enabled = false; source.approved = false
        source.payloadName = UUID().uuidString.lowercased() + ".js"
        source.summary = String((header["description"] ?? "").prefix(200))
        source.version = String((header["version"] ?? "").prefix(24))
        source.author = String((header["author"] ?? "").prefix(48))
        source.homepage = String((header["homepage"] ?? "").prefix(200))
        source.sourceURL = address; source.importedAt = Date()
        source.scriptSHA256 = Self.digest(script)
        let file = try payload(source.payloadName!)
        guard !fm.fileExists(atPath: file.path) else { throw CodaDeviceMediaError.invalidFile }
        do {
            try Data(script.utf8).write(to: file, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            var next = manifest
            if let index = next.sources.firstIndex(where: { $0.id == source.id }) { next.sources[index] = source }
            else { next.sources.append(source) }
            if next.selectedSourceID == source.id { next.selectedSourceID = nil }
            try commit(next)
        } catch { try? fm.removeItem(at: file); throw error }
        if let previous { try? fm.removeItem(at: payload(previous.payloadName ?? previous.id + ".js")) }
        return source
    }
    func approveSource(_ id: String, expectedScript: String, initializationJSON: String) throws {
        guard let index = manifest.sources.firstIndex(where: { $0.id == id }),
              try script(for: id) == expectedScript else { throw CodaDeviceMediaError.unavailable }
        let old = manifest.sources[index]
        var source = CodaSourceManifest(id: old.id, name: old.name,
            providers: try CodaSourceManifest.providers(from: initializationJSON), enabled: true, approved: true,
            payloadName: old.payloadName, summary: old.summary, version: old.version, author: old.author,
            homepage: old.homepage, sourceURL: old.sourceURL, importedAt: old.importedAt,
            scriptSHA256: Self.digest(expectedScript))
        source.enabled = true
        var next = manifest; next.sources[index] = source; next.selectedSourceID = id; try commit(next)
    }
    func setSourceEnabled(_ id: String, _ enabled: Bool) throws {
        guard let index = manifest.sources.firstIndex(where: { $0.id == id }),
              !enabled || manifest.sources[index].isApproved else { throw CodaDeviceMediaError.unavailable }
        var next = manifest; next.sources[index].enabled = enabled
        if !enabled && next.selectedSourceID == id { next.selectedSourceID = nil }
        try commit(next)
    }
    func moveSources(from offsets: IndexSet, to destination: Int) throws {
        guard destination >= 0, destination <= manifest.sources.count,
              offsets.allSatisfy({ manifest.sources.indices.contains($0) }) else { throw CodaDeviceMediaError.invalidManifest }
        let moving = offsets.sorted().map { manifest.sources[$0] }
        var next = manifest
        for index in offsets.sorted(by: >) { next.sources.remove(at: index) }
        next.sources.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        try commit(next)
    }
    static func digest(_ script: String) -> String {
        SHA256.hash(data: Data(script.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func script(for id: String) throws -> String {
        guard let source = manifest.sources.first(where: { $0.id == id }) else { throw CodaDeviceMediaError.unavailable }
        let text = try CodaMediaPolicy.readScript(payload(source.payloadName ?? id + ".js"))
        guard source.scriptSHA256 == nil || source.scriptSHA256 == Self.digest(text) else { throw CodaDeviceMediaError.invalidScript }
        return text
    }
    /// Binding only changes update provenance. No download, JS evaluation or trust grant.
    func bindSourceURL(_ id: String, address: String?) throws {
        guard let index = manifest.sources.firstIndex(where: { $0.id == id }) else { throw CodaDeviceMediaError.unavailable }
        let url = try address.map { try CustomSourceStore.scriptURL($0).absoluteString }
        var next = manifest; next.sources[index].sourceURL = url
        try commit(next)
    }
    /// Compare-and-swap prevents stale refreshes resurrecting deletion, overriding a
    /// newer script, or rebinding after the user changed the address while awaiting I/O.
    @discardableResult
    func refreshSource(_ expected: CodaSourceManifest, script: String) throws -> Bool {
        guard manifest.sources.first(where: { $0.id == expected.id }) == expected,
              let address = expected.sourceURL else { throw CodaDeviceMediaError.unavailable }
        try CodaMediaPolicy.validateScript(script)
        if try self.script(for: expected.id) == script { return false }
        _ = try stageSource(script: script, fallbackName: expected.name, sourceURL: address, replacingSourceID: expected.id)
        return true
    }
    func selectSource(_ id: String?) throws {
        if let id {
            guard manifest.sources.contains(where: { $0.id == id && $0.isEnabled && $0.isApproved }) else { throw CodaDeviceMediaError.unavailable }
        }
        var next = manifest; next.selectedSourceID = id; try commit(next)
    }
    func removeSource(_ id: String) throws {
        guard let source = manifest.sources.first(where: { $0.id == id }) else { throw CodaDeviceMediaError.unavailable }
        let file = try payload(source.payloadName ?? id + ".js")
        var next = manifest; next.sources.removeAll { $0.id == id }
        if next.selectedSourceID == id { next.selectedSourceID = nil }
        try commit(next)
        try fm.removeItem(at: file)
    }
    @discardableResult
    func importAudio(from source: URL, metadata: (URL) throws -> CodaAudioMetadata) throws -> CodaImportedAudio {
        try CodaMediaPolicy.regularFile(source)
        let ext = source.pathExtension.lowercased()
        guard CodaMediaPolicy.audioExtensions.contains(ext) else { throw CodaDeviceMediaError.invalidFile }
        let id = UUID().uuidString.lowercased()
        let filename = id + "." + ext
        let destination = try payload(filename)
        do {
            // UUID destination: same-name imports never overwrite either payload.
            try fm.copyItem(at: source, to: destination)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
            let info = try metadata(destination)
            let title = CodaMediaPolicy.normalizedDisplayText(info.title)
            let fallback = CodaMediaPolicy.normalizedDisplayText(source.deletingPathExtension().lastPathComponent)
            let audio = CodaImportedAudio(id: id, filename: filename,
                title: !title.isEmpty ? title : (!fallback.isEmpty ? fallback : "本地音频"),
                artist: CodaMediaPolicy.normalizedDisplayText(info.artist),
                album: CodaMediaPolicy.normalizedDisplayText(info.album),
                duration: info.duration.isFinite ? max(0, info.duration) : 0)
            var next = manifest; next.audio.append(audio); try commit(next)
            return audio
        } catch { try? fm.removeItem(at: destination); throw error }
    }
    func audioURL(id: String) throws -> URL {
        guard let record = manifest.audio.first(where: { $0.id == id }) else { throw CodaDeviceMediaError.unavailable }
        try record.validate()
        let file = try payload(record.filename)
        try CodaMediaPolicy.regularFile(file)
        guard file.resolvingSymlinksInPath().deletingLastPathComponent().path == directory.resolvingSymlinksInPath().path else { throw CodaDeviceMediaError.invalidFile }
        return file
    }
    func removeAudio(_ id: String) throws {
        let file = try audioURL(id: id)
        var next = manifest; next.audio.removeAll { $0.id == id }; try commit(next)
        try fm.removeItem(at: file)
    }
}
