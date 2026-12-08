import Foundation
import Network
import Security
import Darwin
import Dispatch

/// DNS is resolved before connecting; every returned IPv4 must be public. Connect
/// to the checked literal, with the original hostname used for TLS SNI/trust. This
/// avoids URLSession's second DNS lookup (and private-address DNS rebinding).
/// IPv6, proxies and redirects are unsupported. Only script-owned credentials
/// are accepted; there is no app credential store, shared cookie jar or cache.
enum CodaPinnedHTTP {
    static func perform(url: URL, method: String, headers: [String: String], body: Data?, binary: Bool = false,
                        timeout: TimeInterval = 20) async throws -> [String: Any] {
        guard timeout.isFinite, timeout > 0, timeout <= 30 else { throw CodaDeviceMediaError.unsafeMetadata }
        let payload = try requestPayload(url: url, method: method, headers: headers, body: body)
        let deadline = DispatchTime.now() + timeout
        try Task.checkCancellation()
        let connection = try await connection(for: url, deadline: deadline, permitScriptRequest: true)
        let exchange = CodaPinnedHTTPExchange(connection: connection)
        return try await exchange.run(payload, headOnly: method == "HEAD", deadline: deadline, binary: binary)
    }
    /// Pure serialization seam: native tests can check bytes without DNS/I/O.
    static func requestPayload(url: URL, method: String, headers: [String: String], body: Data?) throws -> Data {
        guard CodaSourceNetworkPolicy.allowedRequestURL(url), CodaSourceNetworkPolicy.allowedRequestMethod(method),
              CodaSourceNetworkPolicy.requestMethodAllowsBody(method) || body == nil,
              (body?.count ?? 0) <= 256 * 1024, let host = url.host?.lowercased() else { throw CodaDeviceMediaError.unsafeMetadata }
        try CodaSourceNetworkPolicy.validateRequestHeaders(headers)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var path = components?.percentEncodedPath ?? "/"; if path.isEmpty { path = "/" }
        if let query = components?.percentEncodedQuery { path += "?" + query }
        guard path.utf8.count <= 16384, path.utf8.allSatisfy({ (33...126).contains($0) }) else { throw CodaDeviceMediaError.unsafeMetadata }
        let defaultPort = url.scheme?.lowercased() == "https" ? 443 : 80
        let authority = host + (url.port.map { $0 == defaultPort ? "" : ":\($0)" } ?? "")
        var request = "\(method) \(path) HTTP/1.1\r\nHost: \(authority)\r\nConnection: close\r\n"
        if !headers.keys.contains(where: { $0.lowercased() == "accept-encoding" }) { request += "Accept-Encoding: gzip, deflate\r\n" }
        for (key, value) in headers.sorted(by: { $0.key < $1.key }) { request += "\(key): \(value)\r\n" }
        if let body { request += "Content-Length: \(body.count)\r\n" }
        else if CodaSourceNetworkPolicy.requestMethodAllowsBody(method) { request += "Content-Length: 0\r\n" }
        request += "\r\n"
        var payload = Data(request.utf8); if let body { payload.append(body) }
        return payload
    }
    private static let dns = CodaBoundedDNSResolver(limit: 4, lookup: systemIPv4)

    static func connection(for url: URL, deadline: DispatchTime, permitScriptRequest: Bool = false) async throws -> NWConnection {
        guard permitScriptRequest ? CodaSourceNetworkPolicy.allowedRequestURL(url) : CodaSourceNetworkPolicy.allowedURL(url),
              let host = url.host,
              let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80))) else { throw CodaDeviceMediaError.unsafeMetadata }
        let dnsDeadline = DispatchTime(uptimeNanoseconds: min(deadline.uptimeNanoseconds, (DispatchTime.now() + 10).uptimeNanoseconds))
        let addresses = try await dns.resolve(host, deadline: dnsDeadline)
        try Task.checkCancellation()
        guard DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds,
              !addresses.isEmpty, addresses.allSatisfy(CodaSourceNetworkPolicy.publicIPv4),
              let address = addresses.first else { throw CodaDeviceMediaError.unavailable }
        let parameters: NWParameters
        if url.scheme?.lowercased() == "https" {
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
            // System TLS validation remains enabled. Never install a permissive verify block.
            parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        } else {
            // Reachable ONLY after explicit script-policy opt-in; never a TLS fallback.
            parameters = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        }
        return NWConnection(host: NWEndpoint.Host(address), port: port, using: parameters)
    }

    private static func systemIPv4(_ host: String) throws -> [String] {
        var hints = addrinfo(); hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        let code = getaddrinfo(host, nil, &hints, &result)
        defer { if let result { freeaddrinfo(result) } }
        guard code == 0, let first = result else { throw CodaDeviceMediaError.unavailable }
        var addresses: [String] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let node = cursor {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(node.pointee.ai_addr, node.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { throw CodaDeviceMediaError.unsafeMetadata }
            let address = String(cString: buffer)
            guard CodaSourceNetworkPolicy.publicIPv4(address) else { throw CodaDeviceMediaError.unsafeMetadata }
            addresses.append(address); cursor = node.pointee.ai_next
        }
        return addresses
    }
}

private final class CodaPinnedHTTPExchange: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Coda.custom-source.https")
    private let connection: NWConnection
    private var continuation: CheckedContinuation<[String: Any], Error>?
    private var ended = false
    private var deadline = DispatchTime.now()
    private var response = CodaScriptHTTPResponse.Stream()
    init(connection: NWConnection) { self.connection = connection }
    func run(_ request: Data, headOnly: Bool, deadline: DispatchTime, binary: Bool) async throws -> [String: Any] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.ended else { continuation.resume(throwing: CancellationError()); return }
                    self.continuation = continuation
                    self.deadline = deadline
                    self.response = CodaScriptHTTPResponse.Stream(headOnly: headOnly, binary: binary)
                    guard DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds else { self.finish(.failure(CodaDeviceMediaError.unavailable)); return }
                    self.connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            self.connection.send(content: request, completion: .contentProcessed { error in
                                if let error { self.finish(.failure(error)); return }; self.receive()
                            })
                        case .failed(let error): self.finish(.failure(error))
                        case .cancelled: self.finish(.failure(CancellationError()))
                        default: break
                        }
                    }
                    self.connection.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: deadline) { self.finish(.failure(CodaDeviceMediaError.unavailable)) }
                }
            }
        } onCancel: { self.queue.async { self.finish(.failure(CancellationError())) } }
    }
    private func receive() {
        guard !ended else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { chunk, _, complete, error in
            guard !self.ended else { return }
            guard DispatchTime.now().uptimeNanoseconds < self.deadline.uptimeNanoseconds else { self.finish(.failure(CodaDeviceMediaError.unavailable)); return }
            if let error { self.finish(.failure(error)); return }
            do {
                if let result = try self.response.append(chunk ?? Data(), endOfStream: complete) {
                    self.finish(.success(result))
                } else { self.receive() }
            } catch { self.finish(.failure(error)) }
        }
    }
    private func finish(_ result: Result<[String: Any], Error>) {
        guard !ended else { return }; ended = true
        let pending = continuation; continuation = nil
        connection.stateUpdateHandler = nil; connection.cancel(); response = CodaScriptHTTPResponse.Stream()
        pending?.resume(with: result)
    }
}
