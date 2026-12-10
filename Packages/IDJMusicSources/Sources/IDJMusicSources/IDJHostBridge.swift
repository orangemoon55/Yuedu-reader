// Native capability subset adapted from iDuanJu LXMusicRuntime.HostBridge (GPL-3.0).
import Foundation
import CoreFoundation
import Security
import zlib

internal final class IDJHTTPReply: @unchecked Sendable {
    private let lock = NSLock()
    private let ready = DispatchSemaphore(value: 0)
    private var value: Result<String, Error>?
    func finish(_ result: Result<String, Error>) {
        lock.lock(); guard value == nil else { lock.unlock(); return }
        value = result; lock.unlock(); ready.signal()
    }
    func wait(timeout: Double) throws -> String {
        guard ready.wait(timeout: .now() + timeout) == .success else {
            throw IDJRuntimeError(code: "E_HTTP_TIMEOUT", message: "transport deadline", stage: "http")
        }
        lock.lock(); let result = value!; lock.unlock()
        return try result.get()
    }
}

internal final class IDJHostBridge: @unchecked Sendable {
    private let session: IDJSession
    private let transport: IDJSourceRuntime.HTTPTransport?
    private var requestCount = 0
    private var window = ProcessInfo.processInfo.systemUptime
    private var calls = 0, bytes = 0
    init(session: IDJSession, transport: IDJSourceRuntime.HTTPTransport?) { self.session = session; self.transport = transport }
    func resetOperation() { requestCount = 0 }
    private func charge(_ count: Int) throws {
        let now = ProcessInfo.processInfo.systemUptime
        if now - window >= 1 { window = now; calls = 0; bytes = 0 }
        guard count >= 0, calls < 512, count <= 8 * 1024 * 1024 - bytes else {
            throw IDJRuntimeError(code: "E_LIMIT", message: "host work budget exceeded", stage: "host")
        }
        calls += 1; bytes += count
    }
    func handle(_ name: String, _ json: String) throws -> String {
        try session.check()
        try charge(json.utf8.count)
        let args = (try IDJJSON.parse(json)) as? [String: Any] ?? [:]
        func str(_ key: String) -> String { args[key] as? String ?? "" }
        func output(_ value: Any) throws -> String {
            let text = try IDJJSON.encode(value); try charge(text.utf8.count); return text
        }
        func decoded(_ key: String) throws -> Data { try IDJCrypto.decode(str(key), "base64") }
        switch name {
        case "b64.enc": return try output(IDJCrypto.decode(str("text"), str("enc")).base64EncodedString())
        case "b64.dec": return try output(IDJCrypto.encode(try decoded("b64"), str("enc")))
        case "crypto.md5": return try output(IDJCrypto.encode(try IDJCrypto.hash(alg: "md5", Data(str("text").utf8)), "hex"))
        case "crypto.randomBytes":
            guard let n = args["size"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
                  n.doubleValue.rounded() == n.doubleValue, (0...65536).contains(n.intValue) else {
                throw IDJRuntimeError(code: "E_CRYPTO", message: "invalid random byte count", stage: name)
            }
            var random = [UInt8](repeating: 0, count: n.intValue)
            if !random.isEmpty, SecRandomCopyBytes(kSecRandomDefault, random.count, &random) != errSecSuccess {
                throw IDJRuntimeError(code: "E_CRYPTO", message: "secure random unavailable", stage: name)
            }
            return try output(Data(random).base64EncodedString())
        case "crypto.aes":
            let mode = str("mode").lowercased()
            let selected = mode.contains("ecb") ? "ecb" : mode.contains("ctr") ? "ctr" : mode.contains("gcm") ? "gcm" : "cbc"
            let key = try decoded("key")
            let parts = mode.split(separator: "-")
            if parts.count > 1, let bits = Int(parts[1]), key.count * 8 != bits { throw IDJCrypto.fail("AES mode and key width disagree") }
            let iv = str("iv").isEmpty ? nil : try decoded("iv")
            let result = try IDJCrypto.aes(encrypt: str("op") != "decrypt", mode: selected,
                                           key: key, iv: iv, data: decoded("data"), padding: true)
            return try output(result.base64EncodedString())
        case "crypto.rsa":
            guard str("key").utf8.count <= 8192 else { throw IDJRuntimeError(code: "E_LIMIT", message: "RSA key too large", stage: name) }
            return try output(IDJCrypto.rsaEncrypt(pem: str("key"), data: decoded("data"), oaep: false).base64EncodedString())
        case "zlib.gzip", "zlib.gunzip", "zlib.deflate", "zlib.inflate", "zlib.deflateRaw", "zlib.inflateRaw":
            guard let result = IDJBoundedZlib.zlib(data: str("data"), operation: String(name.dropFirst(5))) else {
                throw IDJRuntimeError(code: "E_ZLIB", message: "invalid stream, input/output/time limit", stage: name)
            }
            return try output(result)
        case "timer.wait":
            guard let ms = args["ms"] as? Double else { throw IDJRuntimeError(code: "E_TIMER", message: "missing delay", stage: name) }
            try session.wait(milliseconds: ms); return "null"
        case "http": return try http(args)
        default: throw IDJRuntimeError(code: "E_UNSUPPORTED", message: "unsupported host capability: \(name)", stage: "host")
        }
    }

    private func http(_ args: [String: Any]) throws -> String {
        requestCount += 1
        guard requestCount <= 32 else { throw IDJRuntimeError(code: "E_LIMIT", message: "32 requests per operation", stage: "http") }
        guard let transport else { throw IDJRuntimeError(code: "E_HTTP_DISABLED", message: "caller must inject its approved bounded HTTP transport", stage: "http") }
        guard let text = args["url"] as? String, text.utf8.count <= 16384, let url = URL(string: text),
              url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http",
              url.host != nil, url.user == nil, url.password == nil else {
            throw IDJRuntimeError(code: "E_HTTP_URL", message: "invalid HTTP URL", stage: "http")
        }
        let method = (args["method"] as? String ?? "GET").uppercased()
        var headers: [String: String] = [:]
        if let values = args["headers"] as? [String: Any] {
            guard values.count <= 64 else { throw IDJRuntimeError(code: "E_LIMIT", message: "too many headers", stage: "http") }
            for (key, value) in values { headers[key] = value as? String ?? String(describing: value) }
        }
        if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) { headers["User-Agent"] = "lx-music-request/2.0.0" }
        var body: Data?
        if let encoded = args["bodyBase64"] as? String {
            guard let decoded = Data(base64Encoded: encoded) else { throw IDJRuntimeError(code: "E_HTTP_BODY", message: "invalid binary request body", stage: "http") }
            body = decoded
        } else if args["hasBody"] as? Bool == true, let raw = args["body"] {
            if let text = raw as? String { body = Data(text.utf8) }
            else { body = try JSONSerialization.data(withJSONObject: raw, options: [.fragmentsAllowed]) }
        } else if let form = (args["form"] as? [String: Any]) ?? (args["formData"] as? [String: Any]) {
            let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
            func escape(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: safe) ?? "" }
            body = Data(form.sorted(by: { $0.key < $1.key }).map { escape($0.key) + "=" + escape(String(describing: $0.value)) }.joined(separator: "&").utf8)
            if !headers.keys.contains(where: { $0.lowercased() == "content-type" }) { headers["Content-Type"] = "application/x-www-form-urlencoded; charset=utf-8" }
        }
        guard (body?.count ?? 0) <= 256 * 1024 else { throw IDJRuntimeError(code: "E_LIMIT", message: "request body exceeds 256 KiB", stage: "http") }
        let ms = (args["timeout"] as? Double) ?? 15000
        guard ms.isFinite, ms > 0 else { throw IDJRuntimeError(code: "E_HTTP_TIMEOUT", message: "invalid timeout", stage: "http") }
        let seconds = min(20, max(0.001, ms / 1000))
        let reply = IDJHTTPReply()
        let requestHeaders = headers, requestBody = body
        let binary = args["binary"] as? Bool == true
        let task = Task { @MainActor in
            do {
                try Task.checkCancellation()
                let result = try await transport(url, method, requestHeaders, requestBody, binary, seconds)
                try Task.checkCancellation()
                reply.finish(.success(try IDJJSON.encode(result)))
            } catch { reply.finish(.failure(error)) }
        }
        session.setHTTP {
            task.cancel()
            reply.finish(.failure(IDJRuntimeError(code: "E_CANCELLED", message: "HTTP cancelled", stage: "http")))
        }
        defer { task.cancel(); session.setHTTP(nil) }
        let result = try reply.wait(timeout: seconds + 1)
        try session.check()
        guard result.utf8.count <= 3 * 1024 * 1024 else { throw IDJRuntimeError(code: "E_LIMIT", message: "HTTP reply exceeds 3 MiB", stage: "http") }
        return result
    }

}
