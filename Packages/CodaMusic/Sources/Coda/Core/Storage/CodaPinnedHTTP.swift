import Foundation
import Network
import Security
import Darwin
import Dispatch

/// DNS is resolved before connecting; every returned IPv4 must be public. Connect
/// to the checked literal, with the original hostname used for TLS SNI/trust. This
/// avoids URLSession's second DNS lookup (and private-address DNS rebinding).
/// IPv6, proxies, redirects, cookies, credentials and compression are unsupported.
enum CodaPinnedHTTP {
    static func perform(url: URL, method: String, headers: [String: String], body: Data?, binary: Bool = false,
                        timeout: TimeInterval = 20) async throws -> [String: Any] {
        guard timeout.isFinite, timeout > 0, timeout <= 30,
              CodaSourceNetworkPolicy.allowedURL(url), ["GET", "HEAD", "POST"].contains(method),
              (body?.count ?? 0) <= 256 * 1024, let host = url.host else { throw CodaDeviceMediaError.unsafeMetadata }
        try CodaSourceNetworkPolicy.validateHeaders(headers)
        let deadline = DispatchTime.now() + timeout
        let connection = try await connection(for: url, deadline: deadline)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var path = components?.percentEncodedPath ?? "/"; if path.isEmpty { path = "/" }
        if let query = components?.percentEncodedQuery { path += "?" + query }
        guard !path.contains("\r"), !path.contains("\n") else { throw CodaDeviceMediaError.unsafeMetadata }
        var request = "\(method) \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nAccept-Encoding: identity\r\n"
        for (key, value) in headers.sorted(by: { $0.key < $1.key }) { request += "\(key): \(value)\r\n" }
        if let body { request += "Content-Length: \(body.count)\r\n" }
        request += "\r\n"
        var payload = Data(request.utf8); if let body { payload.append(body) }
        let exchange = CodaPinnedHTTPExchange(connection: connection)
        return try await exchange.run(payload, headOnly: method == "HEAD", deadline: deadline, binary: binary)
    }
    private static let dns = CodaBoundedDNSResolver(limit: 4, lookup: systemIPv4)

    static func connection(for url: URL, deadline: DispatchTime) async throws -> NWConnection {
        guard CodaSourceNetworkPolicy.allowedURL(url), let host = url.host else { throw CodaDeviceMediaError.unsafeMetadata }
        let dnsDeadline = DispatchTime(uptimeNanoseconds: min(deadline.uptimeNanoseconds, (DispatchTime.now() + 10).uptimeNanoseconds))
        let addresses = try await dns.resolve(host, deadline: dnsDeadline)
        try Task.checkCancellation()
        guard DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds,
              !addresses.isEmpty, addresses.allSatisfy(CodaSourceNetworkPolicy.publicIPv4),
              let address = addresses.first else { throw CodaDeviceMediaError.unavailable }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
        // System TLS validation remains enabled. Never install a permissive verify block.
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        return NWConnection(host: NWEndpoint.Host(address), port: 443, using: parameters)
    }

    private static func systemIPv4(_ host: String) throws -> [String] {
        var hints = addrinfo(); hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        let code = getaddrinfo(host, "443", &hints, &result)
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
    private var data = Data()
    private var binary = false
    init(connection: NWConnection) { self.connection = connection }
    func run(_ request: Data, headOnly: Bool, deadline: DispatchTime, binary: Bool) async throws -> [String: Any] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.ended else { continuation.resume(throwing: CancellationError()); return }
                    self.continuation = continuation
                    self.deadline = deadline
                    self.binary = binary
                    guard DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds else { self.finish(.failure(CodaDeviceMediaError.unavailable)); return }
                    self.connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            self.connection.send(content: request, completion: .contentProcessed { error in
                                if let error { self.finish(.failure(error)); return }; self.receive(headOnly: headOnly)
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
    private func receive(headOnly: Bool) {
        guard !ended else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { chunk, _, complete, error in
            guard !self.ended else { return }
            guard DispatchTime.now().uptimeNanoseconds < self.deadline.uptimeNanoseconds else { self.finish(.failure(CodaDeviceMediaError.unavailable)); return }
            if let chunk { self.data.append(chunk) }
            guard self.data.count <= 2 * 1024 * 1024 + 65536 else { self.finish(.failure(CodaDeviceMediaError.unsafeMetadata)); return }
            if let error { self.finish(.failure(error)); return }
            if complete {
                do { self.finish(.success(try Self.parse(self.data, headOnly: headOnly, binary: self.binary))) }
                catch { self.finish(.failure(error)) }
            } else { self.receive(headOnly: headOnly) }
        }
    }
    private func finish(_ result: Result<[String: Any], Error>) {
        guard !ended else { return }; ended = true
        let pending = continuation; continuation = nil
        connection.stateUpdateHandler = nil; connection.cancel(); data.removeAll()
        pending?.resume(with: result)
    }
    private static func parse(_ data: Data, headOnly: Bool, binary: Bool) throws -> [String: Any] {
        var parser = CodaHTTPResponseFraming(bodyLimit: 2 * 1024 * 1024, headOnly: headOnly)
        var body = Data()
        try parser.append(data, endOfStream: true, emit: { body.append($0) })
        guard parser.isComplete, let head = parser.head else { throw CodaDeviceMediaError.unsafeMetadata }
        var headers = head.headers
        headers.removeValue(forKey: "set-cookie"); headers.removeValue(forKey: "authorization")
        var result: [String: Any] = ["statusCode": head.status, "status": head.status, "headers": headers]
        if binary { result["bodyBase64"] = body.base64EncodedString() }
        else {
            guard let text = String(data: body, encoding: .utf8) else { throw CodaDeviceMediaError.unsafeMetadata }
            result["body"] = text
        }
        return result
    }
}
