// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu PluginManifest.DomainRule and PluginNet.NetGuard; stricter HTTPS-only policy.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import Darwin

struct SDPolicy: Sendable {
    let domains: [String]
    static func validate(_ domains: [String]) throws {
        guard !domains.isEmpty, domains.count <= 64 else { throw SDError.invalid("域名权限须包含1–64条") }
        for raw in domains {
            let d = raw.hasPrefix("*.") ? String(raw.dropFirst(2)) : raw
            guard raw == raw.lowercased(), raw.count <= 253,
                  d.range(of: #"^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$"#, options: .regularExpression) != nil,
                  d.rangeOfCharacter(from: .letters) != nil, !local(d), !["com", "co.uk", "com.cn", "github.io", "pages.dev", "workers.dev", "cloudfront.net"].contains(d) else { throw SDError.invalid("非法或过宽域名权限：" + raw) }
        }
    }
    func allows(_ host: String) -> Bool {
        let h = host.lowercased()
        return domains.contains { d in d.hasPrefix("*.") ? (h == String(d.dropFirst(2)) || h.hasSuffix("." + d.dropFirst(2))) : h == d }
    }
    static func local(_ h: String) -> Bool {
        ["localhost", "local", "internal", "lan", "home", "test", "invalid"].contains { h == $0 || h.hasSuffix("." + $0) }
    }
    static func publicURL(_ raw: String) throws -> URL {
        guard raw.utf8.count <= 8192, let c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              c.user == nil, c.password == nil, c.fragment == nil, c.port == nil || c.port == 443,
              let h = c.host?.lowercased(), !local(h), h.range(of: #"^[a-z0-9-]+(\.[a-z0-9-]+)+$"#, options: .regularExpression) != nil,
              h.rangeOfCharacter(from: .letters) != nil, !h.hasSuffix("."), let u = c.url else { throw SDError.permission("只允许无凭据的公网域名 HTTPS:443 URL") }
        return u
    }
    static let headerNames: Set<String> = ["referer", "origin", "user-agent", "accept", "accept-language", "content-type", "range"]
    static func headers(_ raw: [String: String]) throws -> [String: String] {
        guard raw.count <= 16 else { throw SDError.limit }
        var out: [String: String] = [:]
        for (k, v) in raw {
            guard headerNames.contains(k.lowercased()), v.utf8.count <= 2048,
                  !v.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { throw SDError.permission("禁止请求头：" + k) }
            guard !out.keys.contains(where: { $0.lowercased() == k.lowercased() }) else { throw SDError.invalid("重复请求头") }
            out[k] = v
        }
        if !out.keys.contains(where: { $0.lowercased() == "user-agent" }) { out["User-Agent"] = "Readcc-IDJShortDrama/1.0" }
        return out
    }
}

public protocol SDHostResolver: Sendable { func addresses(for host: String) async throws -> [String] }
public struct SDSystemResolver: SDHostResolver {
    public init() {}
    public func addresses(for host: String) async throws -> [String] {
        try await Task.detached(priority: .utility) {
            var hints = addrinfo(); hints.ai_family = AF_UNSPEC; hints.ai_socktype = SOCK_STREAM
            var result: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { throw SDError.network("DNS解析失败") }
            defer { freeaddrinfo(first) }
            var addresses: [String] = []; var p: UnsafeMutablePointer<addrinfo>? = first
            while let entry = p {
                var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(entry.pointee.ai_addr, entry.pointee.ai_addrlen, &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 { addresses.append(String(cString: buf)) }
                p = entry.pointee.ai_next
            }
            return addresses
        }.value
    }
}
enum SDAddress {
    static func isPublic(_ raw: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, raw, &v4) == 1 {
            let b = withUnsafeBytes(of: v4.s_addr) { Array($0) }
            switch (b[0], b[1]) {
            case (0, _), (10, _), (127, _), (169, 254), (192, 168), (172, 16...31), (100, 64...127), (198, 18...19), (192, 0), (192, 2), (198, 51), (203, 0), (224...255, _): return false
            default: return true
            }
        }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, raw, &v6) == 1 else { return false }
        let b = withUnsafeBytes(of: v6) { Array($0) }
        // Global unicast only; reject documentation, mapped, local, link-local, multicast and unspecified.
        return b[0] & 0xe0 == 0x20 && !(b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0d && b[3] == 0xb8)
    }
}
/// Immediate lock-protected revocation check usable by the plugin worker and async transport.
final class SDGate: @unchecked Sendable {
    private let lock = NSLock()
    private var revision = 0
    private var sources: [String: SDSource] = [:]
    private var selection: String?
    func update(_ list: [SDSource], revision: Int, selection: String?) {
        lock.lock(); defer { lock.unlock() }; self.sources = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) }); self.revision = revision; self.selection = selection
    }
    func check(_ id: String, revision: Int) throws {
        lock.lock(); defer { lock.unlock() }
        guard self.revision == revision, selection == id, sources[id]?.enabled == true else { throw SDError.stale }
    }
}
