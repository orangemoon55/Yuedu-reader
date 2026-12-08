// SPDX-License-Identifier: GPL-3.0-only
// Store facade adapted from iDuanJu CMSStore/PluginStore; independent, video-only and fail-closed.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import Combine

@MainActor public final class SDStore: ObservableObject {
    @Published public private(set) var sources: [SDSource] = []
    @Published public private(set) var items: [SDItem] = []
    @Published public private(set) var categories: [SDCategory] = []
    @Published public private(set) var selectedSourceID: String?
    @Published public private(set) var hasMore = false
    @Published public private(set) var busy = false
    @Published public private(set) var message: String?
    @Published public private(set) var authorizationRevision = 0
    private let persistence: any SDPersistence
    private let client: SDClient
    private let gate: SDGate
    private let storageDirectory: URL?
    private let issuer = UUID()
    private var records: [SDRecord] = []
    private var pending = Set<UUID>()
    private var engines: [String: SDPluginEngine] = [:]
    private var tvEngines: [String: SDTVBoxEngine] = [:]
    private var knownDetails: [String: SDDetail] = [:]
    private var issued: [String: SDStream] = [:]
    private var query = "", category: String?, pageNumber = 1
    private var requestGeneration = 0, activity = 0
    private var paging = false

    public convenience init() {
        let disk = SDFilePersistence.standard
        self.init(persistence: disk, storageDirectory: disk.url.deletingLastPathComponent().appendingPathComponent("video-plugin-storage", isDirectory: true))
    }
    public init(persistence: any SDPersistence, transport: any SDHTTPTransport = SDPinnedHTTPTransport(), resolver: any SDHostResolver = SDSystemResolver(), storageDirectory: URL? = nil) {
        self.persistence = persistence; self.storageDirectory = storageDirectory
        let gate = SDGate(); self.gate = gate; client = SDClient(transport: transport, resolver: resolver, gate: gate)
        do {
            if let data = try persistence.load() {
                let envelope = try JSONDecoder().decode(SDEnvelope.self, from: data)
                guard envelope.schema == 1 else { throw SDError.invalid("未知持久化版本") }
                try SDImporter.validateRestored(envelope.records); records = envelope.records; sources = records.map(\.source)
            }
        } catch { message = "源文件未加载（拒绝使用损坏授权）：" + error.localizedDescription }
        gate.update(sources, revision: authorizationRevision, selection: selectedSourceID)
    }
    /// Acquisition only. Does not install, enable, execute code, validate real media or invoke a provider.
    public func previewImport(_ text: String) async throws -> SDImportPreview {
        let revision = authorizationRevision
        let (name, candidates, note) = try await SDImporter(client: client).prepare(text)
        guard revision == authorizationRevision else { throw SDError.stale }
        let bytes = try SDImporter.validatedBytes(candidates)
        let token = UUID(); guard pending.count < 16 else { throw SDError.limit }; pending.insert(token)
        let http = Array(Set(candidates.flatMap { $0.source.httpDomains })).sorted()
        let media = Array(Set(candidates.flatMap { $0.source.mediaDomains })).sorted()
        let signed = candidates.filter { $0.signer != nil }.count
        let names = candidates.map { $0.source.name }.joined(separator: "、")
        let summary = "\(candidates.count)个视频源：\(names)\n\(note)\n作者签名：\(signed)/\(candidates.filter { $0.manifest != nil }.count)个插件；无签名不代表可信。更新也须重新明确批准。\n仅支持声明的HTTPS域名与安全请求头，不自动扩大CDN权限。"
        return SDImportPreview(name: name.isEmpty ? (candidates.count == 1 ? candidates[0].source.name : "视频源导入") : name, summary: summary, httpDomains: http, mediaDomains: media, bytes: bytes, digest: SDVideoManifest.fileHash(bytes), issuer: issuer, token: token, revision: revision, created: Date())
    }
    /// Sole installation/permission-grant boundary. UI MUST call only after its explicit approval action.
    public func commitImport(_ preview: SDImportPreview) throws {
        guard preview.issuer == issuer, preview.revision == authorizationRevision,
              pending.contains(preview.token), Date().timeIntervalSince(preview.created) < 600,
              SDVideoManifest.fileHash(preview.bytes) == preview.digest else { throw SDError.stale }
        let incoming = try JSONDecoder().decode([SDRecord].self, from: preview.bytes)
        try SDImporter.validateRestored(incoming)
        var next = records
        for var record in incoming {
            if let index = next.firstIndex(where: { $0.source.id == record.source.id }) {
                let old = next[index]
                if let pinned = old.signer, pinned != record.signer { throw SDError.permission("已固定作者签名，禁止更换作者或去掉签名") }
                if let a = old.manifest?.version, let b = record.manifest?.version, SDVideoManifest.compare(b, a) < 0 { throw SDError.invalid("禁止插件版本回退") }
                record.source.enabled = old.source.enabled // Updates never silently re-enable a revoked source.
                next[index] = record
            } else {
                // Installing source bytes is separate from granting execution.
                // Persist newly approved sources disabled on the FIRST write.
                record.source.enabled = false
                next.append(record)
            }
        }
        guard next.count <= 32 else { throw SDError.limit }
        try save(next) // Disk first: failed commits grant nothing and preserve the old state.
        records = next; sources = records.map(\.source); invalidate(); message = "已导入\(incoming.count)个视频源；新源保持停用，需单独启用"
    }
    public func setEnabled(_ id: String, enabled: Bool) {
        guard let i = records.firstIndex(where: { $0.source.id == id }), records[i].source.enabled != enabled else { return }
        var next = records; next[i].source.enabled = enabled
        do { try save(next) }
        catch {
            message = error.localizedDescription
            if enabled { return } // Never enable on a failed write. Revocation still takes effect immediately in memory.
        }
        records = next; sources = records.map(\.source)
        if !enabled, selectedSourceID == id { selectedSourceID = nil; clearResults() }
        invalidate()
    }
    public func remove(_ id: String) {
        guard records.contains(where: { $0.source.id == id }) else { return }
        let next = records.filter { $0.source.id != id }
        do { try save(next) } catch { message = error.localizedDescription }
        records = next; sources = records.map(\.source)
        if selectedSourceID == id { selectedSourceID = nil; clearResults() }
        invalidate()
        if let url = storageURL(id) { try? FileManager.default.removeItem(at: url) }
    }
    public func selectSource(_ id: String) async {
        guard records.contains(where: { $0.source.id == id && $0.source.enabled }) else { message = "视频源未启用"; return }
        selectedSourceID = id; clearResults(); invalidate()
        await search("")
    }
    private func save(_ next: [SDRecord]) throws {
        do { try persistence.save(JSONEncoder().encode(SDEnvelope(schema: 1, records: next))) }
        catch { throw SDError.persistence(error.localizedDescription) }
    }
    private func invalidate() {
        authorizationRevision += 1; requestGeneration += 1; pending.removeAll(); issued.removeAll(); knownDetails.removeAll()
        gate.update(sources, revision: authorizationRevision, selection: selectedSourceID)
        tvEngines.values.forEach { $0.cancel() }; tvEngines.removeAll(); engines.removeAll()
    }
    private func clearResults() { items = []; categories = []; hasMore = false; query = ""; category = nil; pageNumber = 1; message = nil }
    private func start() { activity += 1; busy = true }
    private func end() { activity = max(0, activity - 1); busy = activity > 0 }
    private func record(_ id: String) throws -> SDRecord {
        guard let record = records.first(where: { $0.source.id == id && $0.source.enabled }), selectedSourceID == id else { throw SDError.stale }; return record
    }
    private func storageURL(_ id: String) -> URL? {
        guard let directory = storageDirectory else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(SDVideoManifest.hexHash(Data(id.utf8)) + ".json")
    }
    private func engine(_ record: SDRecord) -> SDPluginEngine {
        if let engine = engines[record.source.id] { return engine }
        let engine = SDPluginEngine(record: record, client: client, revision: authorizationRevision, storageURL: storageURL(record.source.id))
        engines[record.source.id] = engine; return engine
    }
    public func search(_ query: String, categoryID: String? = nil) async {
        guard let id = selectedSourceID else { message = "请先选择已启用的视频源"; return }
        guard query.utf8.count <= 1024 else { message = SDError.limit.localizedDescription; return }
        requestGeneration += 1; let generation = requestGeneration, revision = authorizationRevision
        self.query = query.trimmingCharacters(in: .whitespacesAndNewlines); category = categoryID; pageNumber = 1
        items = []; hasMore = false; message = nil; start(); defer { end() }
        do {
            let record = try record(id)
            let result = try await fetchPage(record, number: 1)
            try gate.check(id, revision: revision)
            guard generation == requestGeneration else { return }
            items = result.items; if categoryID == nil, self.query.isEmpty { categories = result.categories }
            hasMore = result.hasMore
        } catch {
            if generation == requestGeneration, revision == authorizationRevision { message = error is CancellationError ? nil : error.localizedDescription }
        }
    }
    public func loadMore() async {
        guard hasMore, !paging, let id = selectedSourceID else { return }
        let generation = requestGeneration, revision = authorizationRevision, next = pageNumber + 1
        guard next <= 500, items.count < 2000 else { hasMore = false; message = SDError.limit.localizedDescription; return }
        paging = true; start(); defer { paging = false; end() }
        do {
            let result = try await fetchPage(record(id), number: next)
            try gate.check(id, revision: revision)
            guard generation == requestGeneration else { return }
            let ids = Set(items.map(\.id)); let fresh = result.items.filter { !ids.contains($0.id) }
            items.append(contentsOf: fresh); pageNumber = next; hasMore = result.hasMore && !fresh.isEmpty
        } catch {
            if generation == requestGeneration, revision == authorizationRevision { message = error is CancellationError ? nil : error.localizedDescription }
        }
    }
    private func tvEngine(_ record: SDRecord) -> SDTVBoxEngine {
        if let engine = tvEngines[record.source.id] { return engine }
        let engine = SDTVBoxEngine(record: record, client: client, revision: authorizationRevision)
        tvEngines[record.source.id] = engine; return engine
    }
    private func fetchPage(_ record: SDRecord, number: Int) async throws -> SDPage {
        if record.tvboxScript == true {
            let engine = tvEngine(record), raw: [String: Any]
            if !query.isEmpty { raw = try await engine.call("searchContent", [query, false, String(number)]) }
            else if let category, !category.isEmpty { raw = try await engine.call("categoryContent", [category, String(number), false, [String: String]()]) }
            else {
                var home = try await engine.call("homeContent", [false])
                let videos = try await engine.call("homeVideoContent", [])
                home["list"] = videos["list"] ?? home["list"] ?? []
                raw = home
            }
            return SDCMS.page(raw, record: record, number: number)
        }
        switch record.source.kind {
        case .cms, .tvbox:
            var q = ["ac": "detail", "pg": String(number)]
            if !query.isEmpty { q["wd"] = query }
            if let category, !category.isEmpty { q["t"] = category }
            let raw = try await SDCMS.fetch(record, client: client, revision: authorizationRevision, query: q)
            return SDCMS.page(raw, record: record, number: number)
        case .plugin:
            let function: String, args: [String: Any]
            if !query.isEmpty { function = "search"; args = ["keyword": query, "page": number] }
            else if let category, !category.isEmpty { function = "category"; args = ["id": category, "page": number, "filters": [String: String]()] }
            else if number == 1 { function = "home"; args = [:] }
            else { function = "category"; args = ["id": "", "page": number, "filters": [String: String]()] }
            return try SDPluginOutput.page(await engine(record).call(function, args), record: record)
        case .builtin:
            return try await SDBuiltinVideo.page(record, client: client, revision: authorizationRevision, query: query, category: category, number: number)
        }
    }
    public func detail(_ item: SDItem) async throws -> SDDetail {
        let record = try record(item.sourceID), revision = authorizationRevision
        start(); defer { end() }
        let result: SDDetail
        switch record.source.kind {
        case .cms, .tvbox:
            if record.tvboxScript == true {
                let raw = try await tvEngine(record).call("detailContent", [[item.id]])
                result = try SDTVBoxOutput.detail(raw, item: item, record: record)
            } else {
                let raw = try await SDCMS.fetch(record, client: client, revision: revision, query: ["ac": "detail", "ids": item.id])
                result = try SDCMS.detail(raw, item: item, record: record)
            }
        case .plugin: result = try SDPluginOutput.detail(await engine(record).call("detail", ["id": item.id]), item: item, record: record)
        case .builtin: result = try await SDBuiltinVideo.detail(item, record: record, client: client, revision: revision)
        }
        try gate.check(item.sourceID, revision: revision); try Task.checkCancellation()
        knownDetails[item.sourceID + "|" + item.id] = result
        return result
    }
    public func resolve(_ item: SDItem, episode: SDEpisode) async throws -> [SDStream] {
        let record = try record(item.sourceID), revision = authorizationRevision
        guard let detail = knownDetails[item.sourceID + "|" + item.id], detail.lines.contains(where: { $0.episodes.contains(episode) }) else { throw SDError.permission("分集不是当前已加载详情的授权分集") }
        start(); defer { end() }
        let candidates: [SDPluginOutput.Candidate]
        if record.tvboxScript == true {
            let raw = try await tvEngine(record).call("playerContent", [episode.lineName, episode.providerID, [String]()])
            candidates = try SDTVBoxOutput.streams(raw)
        } else if record.source.kind == .plugin {
            let raw = try await engine(record).call("play", ["id": item.id, "episodeId": episode.providerID, "line": episode.lineName])
            candidates = try SDPluginOutput.streams(raw)
        } else if record.source.kind == .builtin {
            candidates = [try await SDBuiltinVideo.stream(episode, record: record, client: client, revision: revision)]
        } else {
            guard let raw = episode.directURL else { throw SDError.unsupported("分集需要未移植的解析器") }
            candidates = [SDPluginOutput.Candidate(url: try SDPolicy.publicURL(raw), headers: try SDPolicy.headers(record.headers), quality: episode.lineName)]
        }
        var streams: [SDStream] = []
        for candidate in candidates {
            try await client.verify(candidate.url, domains: record.source.mediaDomains)
            try gate.check(item.sourceID, revision: revision); try Task.checkCancellation()
            streams.append(SDStream(id: UUID().uuidString, url: candidate.url, headers: candidate.headers, quality: candidate.quality, sourceID: item.sourceID, authorizationRevision: revision))
        }
        guard !streams.isEmpty else { throw SDError.unsupported("没有可播放流") }
        for stream in streams { issued[stream.id] = stream }
        return streams
    }
    public func checkAuthority(_ stream: SDStream) throws {
        try gate.check(stream.sourceID, revision: stream.authorizationRevision)
        guard stream.authorizationRevision == authorizationRevision, issued[stream.id] == stream else { throw SDError.permission("播放凭证被改变或从未签发") }
        let record = try record(stream.sourceID), url = try SDPolicy.publicURL(stream.url.absoluteString)
        guard let host = url.host, SDPolicy(domains: record.source.mediaDomains).allows(host), try SDPolicy.headers(stream.headers) == stream.headers else { throw SDError.permission("流地址或请求头不在权限范围内") }
    }
    /// Checked fetch for poster loaders. UI must not bypass this via unrestricted AsyncImage if strict networking is required.
    public func coverData(_ item: SDItem) async throws -> Data { try await coverData(for: item) }
    public func coverData(for item: SDItem) async throws -> Data {
        let record = try record(item.sourceID), revision = authorizationRevision, generation = requestGeneration
        let url = try SDPolicy.publicURL(item.cover)
        let r = try await client.fetch(url, domains: record.source.mediaDomains, sourceID: item.sourceID, revision: revision, headers: record.headers, limit: 6 << 20)
        try Task.checkCancellation(); try gate.check(item.sourceID, revision: revision)
        guard generation == requestGeneration else { throw SDError.stale }
        guard (200..<300).contains(r.status) else { throw SDError.network("封面HTTP \(r.status)") }; return r.body
    }
    /// Fetch one checked HLS playlist/key/segment/MP4 resource under the issued source policy.
    /// A UI AVAssetResourceLoader must route every URI through this method.
    public func mediaResource(for stream: SDStream, url: URL,
                              range: Range<Int64>? = nil) async throws -> SDMediaResource {
        try Task.checkCancellation()
        guard let issuedStream = issued[stream.id], issuedStream == stream else {
            throw SDError.stale
        }
        try checkAuthority(stream)
        let source = try record(stream.sourceID)
        let target = try SDPolicy.publicURL(url.absoluteString)
        let cap = 4 * 1024 * 1024
        var limit = cap
        var headers = stream.headers.filter { $0.key.lowercased() != "range" }
        if let range {
            guard range.lowerBound >= 0, range.upperBound > range.lowerBound,
                  range.upperBound - range.lowerBound <= Int64(cap) else {
                throw SDError.limit
            }
            limit = Int(range.upperBound - range.lowerBound)
            headers["Range"] = "bytes=\(range.lowerBound)-\(range.upperBound - 1)"
        }
        headers = try SDPolicy.headers(headers)
        let response = try await client.fetch(target,
            domains: source.source.mediaDomains, sourceID: stream.sourceID,
            revision: stream.authorizationRevision, headers: headers, limit: limit)
        try Task.checkCancellation()
        guard let after = issued[stream.id], after == stream else { throw SDError.stale }
        try checkAuthority(stream)
        guard response.body.count <= cap, response.body.count <= limit else { throw SDError.limit }
        var normalized: [String: String] = [:]
        guard response.headers.count <= 100 else { throw SDError.limit }
        for (rawName, value) in response.headers {
            let name = rawName.lowercased()
            guard !name.isEmpty, name.utf8.allSatisfy({
                (97...122).contains($0) || (48...57).contains($0) || $0 == 45
            }), value.utf8.count <= 8192,
            !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else {
                throw SDError.invalid("媒体响应头无效")
            }
            if name == "set-cookie" { continue }
            guard normalized[name] == nil else { throw SDError.invalid("媒体响应头重复") }
            normalized[name] = value
        }
        if let encoding = normalized["content-encoding"],
           !["", "identity"].contains(encoding.lowercased()) {
            throw SDError.unsupported("媒体压缩响应尚未移植")
        }
        if let value = normalized["content-length"] {
            guard let count = Int64(value), count >= 0, count == Int64(response.body.count) else {
                throw SDError.invalid("媒体Content-Length无效")
            }
        } else { normalized["content-length"] = String(response.body.count) }
        if normalized["content-type"] == nil { normalized["content-type"] = "application/octet-stream" }
        if response.status == 206 {
            guard let value = normalized["content-range"],
                  let match = value.range(of: #"^bytes ([0-9]+)-([0-9]+)/([0-9]+|\*)$"#, options: .regularExpression) else {
                throw SDError.invalid("206缺少Content-Range")
            }
            let parts = value[match].split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "/" })
            guard parts.count == 4, let first = Int64(parts[1]), let last = Int64(parts[2]),
                  first >= 0, last >= first, last-first < Int64(cap),
                  last-first+1 == Int64(response.body.count) else { throw SDError.invalid("Content-Range与响应长度不匹配") }
            if parts[3] != "*" { guard let total = Int64(parts[3]), total > last else { throw SDError.invalid("Content-Range总长度无效") } }
            if let range { guard first == range.lowerBound, last < range.upperBound else { throw SDError.invalid("Content-Range超出请求") } }
        }
        try checkAuthority(stream)
        return SDMediaResource(status: response.status, finalURL: response.url,
                               headers: normalized, data: response.body)
    }

    /// A checked finite media read, not an AVFoundation interception layer; HLS subresources require a checked player adapter.
    public func mediaData(_ stream: SDStream, limit: Int = 8 << 20) async throws -> Data {
        try checkAuthority(stream); guard (1...(8 << 20)).contains(limit) else { throw SDError.limit }
        let record = try record(stream.sourceID)
        let response = try await client.fetch(stream.url, domains: record.source.mediaDomains, sourceID: stream.sourceID, revision: stream.authorizationRevision, headers: stream.headers, limit: limit)
        try checkAuthority(stream)
        guard (200..<300).contains(response.status) else { throw SDError.network("媒体HTTP \(response.status)") }; return response.body
    }
}
