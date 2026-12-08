// SPDX-License-Identifier: MPL-2.0
// Adapted from original Readcc Packages/CodaMusic/Sources/Coda/Core/Storage/CodaPinnedHTTP.swift.
// Source is generic Readcc storage infrastructure, not the imported music-86 implementation.
// Modifications: independent SD errors, checked all-address resolver, HTTPS-only, bounded identity HTTP parser.
// Original MPL rights remain; no Coda/music target dependency. Source SHA is recorded in package PROVENANCE.json.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import Network
import Security

/// Connects to a checked literal address; original hostname is retained for TLS SNI and certificate trust.
/// No second hostname lookup, proxy, cookies, compression, automatic redirects or credential store.
public struct SDPinnedHTTPTransport: SDHTTPTransport {
    public init() {}
    public func send(_ request: URLRequest, limit: Int) async throws -> SDHTTPResponse {
        guard let raw = request.url else { throw SDError.invalid("URL") }
        let url = try SDPolicy.publicURL(raw.absoluteString)
        let headers = try SDPolicy.headers(request.allHTTPHeaderFields ?? [:])
        let method = request.httpMethod ?? "GET", body = request.httpBody
        guard ["GET", "HEAD", "POST"].contains(method), method == "POST" || body == nil, (body?.count ?? 0) <= 1 << 20 else { throw SDError.permission("请求方法/正文") }
        let host = url.host!, addresses = try await SDSystemResolver().addresses(for: host)
        guard !addresses.isEmpty, addresses.allSatisfy(SDAddress.isPublic), let ip = addresses.first else { throw SDError.permission("DNS不能固定到公网IP") }
        try Task.checkCancellation()
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            let object = sec_trust_copy_ref(trust).takeRetainedValue()
            SecTrustSetPolicies(object, SecPolicyCreateSSL(true, host as CFString))
            complete(SecTrustEvaluateWithError(object, nil))
        }, DispatchQueue.global(qos: .utility))
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        let connection = NWConnection(host: NWEndpoint.Host(ip), port: 443, using: parameters)
        let c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        var path = c.percentEncodedPath.isEmpty ? "/" : c.percentEncodedPath
        if let q = c.percentEncodedQuery { path += "?" + q }
        guard path.utf8.count <= 16384, path.utf8.allSatisfy({ (33...126).contains($0) }) else { throw SDError.invalid("HTTP路径") }
        var payload = "\(method) \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nAccept-Encoding: identity\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) { payload += "\(k): \(v)\r\n" }
        if let body { payload += "Content-Length: \(body.count)\r\n" }
        else if method == "POST" { payload += "Content-Length: 0\r\n" }
        payload += "\r\n"; var data = Data(payload.utf8); if let body { data.append(body) }
        return try await SDPinnedExchange(connection: connection, url: url, limit: limit, head: method == "HEAD").run(data)
    }
}
private final class SDPinnedExchange: @unchecked Sendable {
    let queue = DispatchQueue(label: "readcc.shortdrama.pinned-http")
    let connection: NWConnection
    let url: URL
    let limit: Int
    let head: Bool
    var continuation: CheckedContinuation<SDHTTPResponse, Error>?
    var ended = false
    var bytes = Data()
    init(connection: NWConnection, url: URL, limit: Int, head: Bool) { self.connection = connection; self.url = url; self.limit = limit; self.head = head }
    func run(_ data: Data) async throws -> SDHTTPResponse {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.ended else { continuation.resume(throwing: CancellationError()); return }
                    self.continuation = continuation
                    self.connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            self.connection.send(content: data, completion: .contentProcessed { e in if let e { self.finish(.failure(e)) } else { self.receive() } })
                        case .failed(let e): self.finish(.failure(e))
                        case .cancelled: self.finish(.failure(CancellationError()))
                        default: break
                        }
                    }
                    self.connection.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + 20) { self.finish(.failure(SDError.network("固定IP请求超时"))) }
                }
            }
        } onCancel: { self.queue.async { self.finish(.failure(CancellationError())) } }
    }
    func receive() {
        guard !ended else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, complete, error in
            guard !self.ended else { return }
            if let error { self.finish(.failure(error)); return }
            if let data { self.bytes.append(data) }
            do {
                guard self.bytes.count <= self.limit + 131072 else { throw SDError.limit }
                if let reply = try SDHTTPWire.decode(self.bytes, url: self.url, limit: self.limit, head: self.head, eof: complete) { self.finish(.success(reply)) }
                else if complete { throw SDError.network("HTTP响应未完整结束") }
                else { self.receive() }
            } catch { self.finish(.failure(error)) }
        }
    }
    func finish(_ result: Result<SDHTTPResponse, Error>) {
        guard !ended else { return }; ended = true
        let pending = continuation; continuation = nil
        connection.stateUpdateHandler = nil; connection.cancel(); bytes = Data(); pending?.resume(with: result)
    }
}
