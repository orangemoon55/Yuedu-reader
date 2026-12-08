// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu PluginNet and PluginStore download; per-hop policy, bounded streaming, no shared cookies.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

public struct SDHTTPResponse: Sendable {
    public let status: Int
    public let url: URL
    public let headers: [String: String]
    public let body: Data
    public init(status: Int, url: URL, headers: [String: String] = [:], body: Data) { self.status = status; self.url = url; self.headers = headers; self.body = body }
}
/// Transport must NOT follow redirects. The checked client handles and reauthorizes each hop.
public protocol SDHTTPTransport: Sendable { func send(_ request: URLRequest, limit: Int) async throws -> SDHTTPResponse }
private final class SDNoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
public final class SDURLSessionTransport: SDHTTPTransport, @unchecked Sendable {
    private let session: URLSession
    public init() {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never
        c.urlCache = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 30; c.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: c, delegate: SDNoRedirects(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }
    public func send(_ request: URLRequest, limit: Int) async throws -> SDHTTPResponse {
        let (bytes, response) = try await session.bytes(for: request)
        guard let r = response as? HTTPURLResponse, let u = r.url else { throw SDError.network("非HTTP响应") }
        guard response.expectedContentLength <= Int64(limit) else { throw SDError.limit }
        var data = Data(); data.reserveCapacity(min(limit, 65536))
        for try await byte in bytes {
            if data.count >= limit { throw SDError.limit }
            if data.count % 16384 == 0 { try Task.checkCancellation() }
            data.append(byte)
        }
        var headers: [String: String] = [:]
        for (key, value) in r.allHeaderFields { if let key = key as? String { headers[key.lowercased()] = String(describing: value) } }
        return SDHTTPResponse(status: r.statusCode, url: u, headers: headers, body: data)
    }
}
struct SDClient: Sendable {
    let transport: any SDHTTPTransport
    let resolver: any SDHostResolver
    let gate: SDGate
    func verify(_ url: URL, domains: [String]) async throws {
        let u = try SDPolicy.publicURL(url.absoluteString)
        guard let host = u.host, SDPolicy(domains: domains).allows(host) else { throw SDError.permission("域名不在已批准白名单内：" + (url.host ?? "")) }
        let addresses = try await resolver.addresses(for: host)
        guard !addresses.isEmpty, addresses.allSatisfy(SDAddress.isPublic) else { throw SDError.permission("DNS返回私网、保留地址或无地址") }
    }
    func fetch(_ initial: URL, domains: [String], sourceID: String? = nil, revision: Int = 0, headers: [String: String] = [:], method: String = "GET", body: Data? = nil, limit: Int = 2 << 20) async throws -> SDHTTPResponse {
        guard ["GET", "POST", "HEAD"].contains(method), (body?.count ?? 0) <= 1 << 20 else { throw SDError.limit }
        let safeHeaders = try SDPolicy.headers(headers)
        var url = initial
        for hop in 0...5 {
            try Task.checkCancellation()
            if let id = sourceID { try gate.check(id, revision: revision) }
            try await verify(url, domains: domains)
            if let id = sourceID { try gate.check(id, revision: revision) }
            var request = URLRequest(url: url); request.httpMethod = method; request.httpBody = body; request.timeoutInterval = 15
            for (k, v) in safeHeaders { request.setValue(v, forHTTPHeaderField: k) }
            let response = try await transport.send(request, limit: limit)
            try Task.checkCancellation()
            if let id = sourceID { try gate.check(id, revision: revision) }
            guard response.body.count <= limit, response.url == url else { throw SDError.permission("传输器越过受控跳转或大小限制") }
            if (300..<400).contains(response.status) {
                guard hop < 5, method != "POST", let location = response.headers.first(where: { $0.key.lowercased() == "location" })?.value,
                      let target = URL(string: location, relativeTo: url)?.absoluteURL else { throw SDError.network("跳转无效、过多或POST跳转未获批准") }
                // Never forward caller-supplied headers across origins, even to another allowlisted domain.
                guard target.host?.lowercased() == url.host?.lowercased() || headers.isEmpty else { throw SDError.permission("带自定义请求头的跨域跳转被阻止") }
                url = target; continue
            }
            return response
        }
        throw SDError.network("跳转过多")
    }
    func data(_ url: URL, record: SDRecord, revision: Int, media: Bool = false, query: [String: String] = [:]) async throws -> Data {
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        c.queryItems = (c.queryItems ?? []).filter { !query.keys.contains($0.name) } + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let target = c.url else { throw SDError.invalid("URL参数") }
        let r = try await fetch(target, domains: media ? record.source.mediaDomains : record.source.httpDomains, sourceID: record.source.id, revision: revision, headers: record.headers, limit: 8 << 20)
        guard (200..<300).contains(r.status) else { throw SDError.network("HTTP \(r.status)") }
        return r.body
    }
}
