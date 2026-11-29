import Foundation

/// Foundation-only policy/storage layer. No account, browser, credentials, or media network.
enum CodaDeviceMediaError: LocalizedError {
    case invalidFile, invalidScript, invalidManifest, unsafeMetadata, unavailable
    var errorDescription: String? {
        switch self {
        case .invalidFile: return "请选择支持的本地音频文件。"
        case .invalidScript: return "请选择不超过 512 KiB 的 UTF-8 LX .js 音源（不含凭据）。"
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
                  !qualities.isEmpty, Set(qualities).count == qualities.count,
                  Set(qualities).isSubset(of: ["128k", "192k", "320k", "flac", "flac24bit", "hires", "ape", "wav"])
            else { throw CodaDeviceMediaError.invalidManifest }
            let name = value["name"] as? String ?? key
            guard CodaMediaPolicy.displayText(name) else { throw CodaDeviceMediaError.invalidManifest }
            return CodaSourceProvider(id: key, name: name, actions: actions, qualities: qualities)
        }
    }

    func validate() throws {
        guard CodaMediaPolicy.uuid(id), CodaMediaPolicy.displayText(name),
              !providers.isEmpty, providers.count <= 30,
              Set(providers.map(\.id)).count == providers.count else { throw CodaDeviceMediaError.invalidManifest }
        let values = Dictionary(uniqueKeysWithValues: providers.map { p in
            (p.id, ["name": p.name, "actions": p.actions, "qualitys": p.qualities, "type": "music"] as [String: Any])
        })
        let data = try JSONSerialization.data(withJSONObject: ["sources": values])
        _ = try Self.providers(from: String(decoding: data, as: UTF8.self))
    }
}

struct CodaCustomTrackReference: Codable, Hashable {
    let sourceID: String
    let provider: String
    /// Safe resolver metadata only: never an address, header, cookie or token.
    let musicInfoJSON: String
    var scopedIdentity: String {
        // Length-prefixed identity is unambiguous even when song metadata contains separators.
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
    static let scriptLimit = 512 * 1024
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
        guard file.pathExtension.lowercased() == "js" else { throw CodaDeviceMediaError.invalidScript }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= scriptLimit {
            let chunk = try handle.read(upToCount: min(65536, scriptLimit + 1 - data.count)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw CodaDeviceMediaError.invalidScript }
        try validateScript(text)
        return text
    }
    static func validateScript(_ text: String) throws {
        guard !text.isEmpty, text.utf8.count <= scriptLimit, !text.contains("\0"),
              text.contains("lx"), text.contains("inited"), text.contains("request") else { throw CodaDeviceMediaError.invalidScript }
        // Scripts are code, not credential storage. Conservative admission; not a JS sandbox.
        let patterns = [
            #"(?i)(?:authorization|cookie|password|secret|api[_-]?key|access[_-]?token|refresh[_-]?token|token|sign|signature|credential)\s*['\"]?\s*[:=]\s*['\"][^'\"]+['\"]"#,
            #"(?i)https?://[^\s'\"<>]*(?:@|[?&](?:token|sign|signature|key|auth|hdnts|hdnea|wssecret|expires)=)"#,
            #"(?i)\b(?:document\.cookie|localStorage|sessionStorage|indexedDB|XMLHttpRequest|WebSocket|importScripts)\b"#
        ]
        guard !patterns.contains(where: { text.range(of: $0, options: .regularExpression) != nil }) else { throw CodaDeviceMediaError.invalidScript }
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
        for source in next.sources { try source.validate(); try CodaMediaPolicy.regularFile(payload(source.id + ".js")) }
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
        manifest = next
    }
    @discardableResult
    func install(script: String, name: String, initializationJSON: String) throws -> CodaSourceManifest {
        try CodaMediaPolicy.validateScript(script)
        let source = CodaSourceManifest(id: UUID().uuidString.lowercased(), name: name,
            providers: try CodaSourceManifest.providers(from: initializationJSON))
        try source.validate()
        let file = try payload(source.id + ".js")
        guard !fm.fileExists(atPath: file.path) else { throw CodaDeviceMediaError.invalidFile }
        do {
            try Data(script.utf8).write(to: file, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            var next = manifest; next.sources.append(source); next.selectedSourceID = source.id
            try commit(next)
            return source
        } catch { try? fm.removeItem(at: file); throw error }
    }
    func script(for id: String) throws -> String {
        guard manifest.sources.contains(where: { $0.id == id }) else { throw CodaDeviceMediaError.unavailable }
        return try CodaMediaPolicy.readScript(payload(id + ".js"))
    }
    func selectSource(_ id: String?) throws {
        var next = manifest; next.selectedSourceID = id; try commit(next)
    }
    func removeSource(_ id: String) throws {
        guard manifest.sources.contains(where: { $0.id == id }) else { throw CodaDeviceMediaError.unavailable }
        let file = try payload(id + ".js")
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
