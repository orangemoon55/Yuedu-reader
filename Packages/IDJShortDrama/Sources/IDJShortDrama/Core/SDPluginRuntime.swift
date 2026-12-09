// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu STV/Plugins/PluginRuntime.swift using the existing MIT CQuickJS sandbox.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import CQuickJS
import Darwin

final class SDPluginThread: Thread, @unchecked Sendable {
    private let condition = NSCondition()
    private var jobs: [() -> Void] = []
    private var stopped = false
    init(id: String) { super.init(); name = "readcc.idj." + id; stackSize = 8 << 20; qualityOfService = .userInitiated }
    override func main() {
        while true {
            condition.lock()
            while jobs.isEmpty && !stopped { condition.wait() }
            if jobs.isEmpty && stopped { condition.unlock(); return }
            let job = jobs.removeFirst(); condition.unlock(); autoreleasepool { job() }
        }
    }
    func enqueue(_ job: @escaping () -> Void) { condition.lock(); jobs.append(job); condition.signal(); condition.unlock() }
    func stop() { condition.lock(); stopped = true; condition.signal(); condition.unlock() }
}
private func sdHostCallback(_ opaque: UnsafeMutableRawPointer?, _ name: UnsafePointer<CChar>?, _ args: UnsafePointer<CChar>?, _ isError: UnsafeMutablePointer<Int32>?) -> UnsafeMutablePointer<CChar>? {
    guard let opaque, let name else { return nil }
    let host = Unmanaged<SDPluginHost>.fromOpaque(opaque).takeUnretainedValue()
    do { return strdup(try host.handle(String(cString: name), args.map { String(cString: $0) } ?? "null")) }
    catch {
        isError?.pointee = 1
        let data = (try? SDValue.json(["code": "E_HOST", "message": error.localizedDescription])) ?? Data("{}".utf8)
        return strdup(String(decoding: data, as: UTF8.self))
    }
}
final class SDPluginEngine: @unchecked Sendable {
    private let worker: SDPluginThread
    private let host: SDPluginHost
    private let record: SDRecord
    private var box: OpaquePointer?
    init(record: SDRecord, client: SDClient, revision: Int, storageURL: URL?) {
        self.record = record; host = SDPluginHost(record: record, client: client, revision: revision, storageURL: storageURL)
        worker = SDPluginThread(id: record.source.id); worker.start()
    }
    deinit {
        let b = box, h = host
        worker.enqueue { if let b { idj_free(b) }; _ = h }
        worker.stop()
    }
    func call(_ function: String, _ args: [String: Any]) async throws -> Any {
        let json = String(decoding: try SDValue.json(args), as: UTF8.self)
        try Task.checkCancellation()
        let value: Any = try await withCheckedThrowingContinuation { continuation in
            worker.enqueue { [self] in
                do {
                    try host.check(); host.begin()
                    if box == nil {
                        guard let m = record.manifest, let script = record.script,
                              SDVideoManifest.fileHash(Data(script.utf8)) == record.scriptHash else { throw SDError.invalid("脚本哈希变化") }
                        let b = idj_new(32 << 20, 1 << 20, sdHostCallback, Unmanaged.passUnretained(host).toOpaque())
                        guard let b else { throw SDError.limit }
                        var error: UnsafeMutablePointer<CChar>?
                        guard idj_load(b, SDPluginPrelude.source, script, m.entry, 3, &error) == 0 else {
                            let message = Self.message(error); idj_free(b); throw SDError.invalid(message)
                        }
                        guard idj_has(b, "detail") != 0, idj_has(b, "play") != 0 else { idj_free(b); throw SDError.invalid("脚本缺少detail/play导出") }
                        box = b
                        if idj_has(b, "init") != 0 { _ = try invoke("init", "{}", box: b) }
                    }
                    guard let b = box else { throw SDError.invalid("脚本已关闭") }
                    guard idj_has(b, function) != 0 else { throw SDError.unsupported("插件未导出\(function)") }
                    let result = try invoke(function, json, box: b)
                    try host.check(); continuation.resume(returning: result)
                } catch { continuation.resume(throwing: error) }
            }
        }
        try Task.checkCancellation(); return value
    }
    private func invoke(_ function: String, _ json: String, box: OpaquePointer) throws -> Any {
        var error: UnsafeMutablePointer<CChar>?
        guard let result = idj_call(box, function, json, 5, &error) else { throw SDError.network(Self.message(error)) }
        defer { idj_str_free(result) }
        let string = String(cString: result)
        guard string.utf8.count <= 8 << 20 else { throw SDError.limit }
        return try JSONSerialization.jsonObject(with: Data(string.utf8), options: [.fragmentsAllowed])
    }
    private static func message(_ error: UnsafeMutablePointer<CChar>?) -> String {
        guard let error else { return "QuickJS错误" }; defer { idj_str_free(error) }
        return String(String(cString: error).prefix(1000))
    }
}

/// Accessed exclusively on the dedicated plugin thread. No app cookies, keychain, UI, music or filesystem API.
final class SDPluginHost: @unchecked Sendable {
    let record: SDRecord
    let client: SDClient
    let revision: Int
    let storageURL: URL?
    var calls = 0
    var storage: [String: Any] = [:]
    var window: [Date] = []
    var deadline = ProcessInfo.processInfo.systemUptime + 30
    init(record: SDRecord, client: SDClient, revision: Int, storageURL: URL?) {
        self.record = record; self.client = client; self.revision = revision; self.storageURL = storageURL
        if let url = storageURL, let data = try? Data(contentsOf: url), data.count <= 1 << 20, let object = try? SDValue.object(data) { storage = object }
    }
    func check() throws { try client.gate.check(record.source.id, revision: revision) }
    func begin(budget: Double = 30) { calls = 0; deadline = ProcessInfo.processInfo.systemUptime + budget }
    func handle(_ name: String, _ text: String) throws -> String {
        try check()
        guard text.utf8.count <= 2 << 20 else { throw SDError.limit }
        let a = (try? SDValue.object(Data(text.utf8))) ?? [:]
        func s(_ k: String) -> String { SDValue.string(a[k], max: 2 << 20) }
        var value: Any = NSNull()
        switch name {
        case "host.version": value = ["app": "1.6.50", "spec": "idj1", "profile": "readcc-video-subset"]
        case "host.has": value = ["http", "crypto.hash", "crypto.hmac", "codec", "storage", "settings", "url"].contains(s("cap")) && (s("cap") != "storage" || record.manifest?.permissions.storage == true)
        case "http.allowed": value = (try? SDPolicy.publicURL(s("url"))).flatMap { $0.host }.map { SDPolicy(domains: record.source.httpDomains).allows($0) } ?? false
        case "http.request": value = try request(a)
        case "url.resolve": value = URL(string: s("rel"), relativeTo: URL(string: s("base")))?.absoluteString ?? s("rel")
        case "settings.all": value = Dictionary(uniqueKeysWithValues: (record.manifest?.settings ?? []).map { ($0.key, $0.default ?? "") })
        case "storage.get", "storage.set", "storage.remove":
            guard record.manifest?.permissions.storage == true else { throw SDError.permission("没有storage权限") }
            let key = s("k"); guard key.utf8.count <= 128 else { throw SDError.limit }
            if name == "storage.get" { value = storage[key] ?? NSNull() }
            else {
                var next = storage
                if name == "storage.remove" || a["v"] is NSNull { next[key] = nil } else { next[key] = a["v"] }
                let data = try SDValue.json(next); guard data.count <= 1 << 20 else { throw SDError.limit }
                if let url = storageURL { try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
                storage = next
            }
        case "codec.convert": value = try SDHostCodec.encode(SDHostCodec.decode(s("data"), encoding: s("from")), encoding: s("to"))
        case "crypto.hash": value = try SDHostCodec.hash(algorithm: s("alg"), data: SDHostCodec.decode(s("data"), encoding: s("in")), output: s("out"))
        case "crypto.hmac": value = try SDHostCodec.hmac(algorithm: s("alg"), key: SDHostCodec.decode(s("key"), encoding: s("keyEncoding")), data: SDHostCodec.decode(s("data"), encoding: s("in")), output: s("out"))
        case "log": break // Intentionally no script-controlled persistent log or private data output.
        default: throw SDError.unsupported("宿主能力 \(name) 未移植；host.has不会报告该能力")
        }
        return String(decoding: try SDValue.json(value), as: UTF8.self)
    }
    func request(_ a: [String: Any]) throws -> [String: Any] {
        calls += 1; window = window.filter { Date().timeIntervalSince($0) < 60 }
        guard calls <= 12, window.count < 60 else { throw SDError.limit }
        window.append(Date())
        guard a["cookies"] == nil, a["direct"] as? Bool != true, (a["redirect"] as? String ?? "follow") == "follow" else { throw SDError.unsupported("手动Cookie、绕过代理、手动跳转") }
        let url = try SDPolicy.publicURL(SDValue.string(a["url"], max: 8192))
        var headers = (a["headers"] as? [String: String]) ?? [:]
        let method = ((a["method"] as? String) ?? "GET").uppercased()
        var body: Data?
        if let value = a["body"], !(value is NSNull) {
            switch a["bodyType"] as? String ?? (value is String ? "text" : "json") {
            case "json": body = try SDValue.json(value); headers["Content-Type"] = headers["Content-Type"] ?? "application/json"
            case "base64": body = try SDHostCodec.decode(String(describing: value), encoding: "base64")
            case "form":
                guard let fields = value as? [String: Any] else { throw SDError.invalid("form对象") }
                var c = URLComponents(); c.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: String(describing: $0.value)) }
                body = Data((c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
                headers["Content-Type"] = headers["Content-Type"] ?? "application/x-www-form-urlencoded"
            default: body = Data(String(describing: value).utf8)
            }
        }
        _ = try SDPolicy.headers(headers)
        let semaphore = DispatchSemaphore(value: 0), result = SDResultBox<SDHTTPResponse>()
        let client = self.client, record = self.record, revision = self.revision
        let task = Task.detached {
            do { result.set(.success(try await client.fetch(url, domains: record.source.httpDomains, sourceID: record.source.id, revision: revision, headers: headers, method: method, body: body, limit: 2 << 20))) }
            catch { result.set(.failure(error)) }
            semaphore.signal()
        }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        let seconds = min(remaining, min(20, max(1, Double(a["timeout"] as? Int ?? 15000) / 1000)))
        guard seconds > 0, semaphore.wait(timeout: .now() + max(0, seconds)) == .success else { task.cancel(); throw SDError.network("插件HTTP或总预算超时") }
        try check()
        let r = try result.get().get()
        let output: Any
        switch a["responseType"] as? String ?? "text" {
        case "json": output = try JSONSerialization.jsonObject(with: r.body, options: [.fragmentsAllowed])
        case "base64": output = r.body.base64EncodedString()
        default: output = String(decoding: r.body, as: UTF8.self)
        }
        return ["status": r.status, "url": r.url.absoluteString, "headers": r.headers, "body": output]
    }
}
private final class SDResultBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Result<T, Error>?
    func set(_ value: Result<T, Error>) { lock.lock(); self.value = value; lock.unlock() }
    func get() throws -> Result<T, Error> { lock.lock(); defer { lock.unlock() }; guard let value else { throw SDError.network("请求结果丢失") }; return value }
}
