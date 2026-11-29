import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Deliberately narrow: public HTTPS only; credentials and redirect chains are not
/// part of the custom-source contract. The transport pins a checked DNS result.
enum CodaSourceNetworkPolicy {
    static func publicIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let numbers = parts.compactMap { part -> Int? in
            guard let n = Int(part), (0...255).contains(n), String(n) == part else { return nil }; return n
        }
        guard numbers.count == 4 else { return false }
        let a = numbers[0], b = numbers[1]
        if [0, 10, 127].contains(a) || a >= 224 { return false }
        if a == 100 && (64...127).contains(b) { return false }
        if a == 169 && b == 254 || a == 172 && (16...31).contains(b) || a == 192 && b == 168 { return false }
        let address = numbers.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        // Exact CIDRs replace only the old overly broad /16 refusals. Keep the
        // whole IETF 192.0.0.0/24 fail-closed, including its public exceptions.
        let special: [(UInt32, UInt32)] = [
            (0xc0000000, 0xffffff00), // 192.0.0.0/24
            (0xc0000200, 0xffffff00), // 192.0.2.0/24 TEST-NET-1
            (0xc6120000, 0xfffe0000), // 198.18.0.0/15 benchmark
            (0xc6336400, 0xffffff00), // 198.51.100.0/24 TEST-NET-2
            (0xcb007100, 0xffffff00)  // 203.0.113.0/24 TEST-NET-3
        ]
        if special.contains(where: { address & $0.1 == $0.0 }) { return false }
        return true
    }
    static func allowedURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.fragment == nil, (url.port == nil || url.port == 443),
              let host = url.host?.lowercased(), host.count <= 253, !host.hasSuffix("."),
              !host.contains(":"), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
              !host.hasSuffix(".internal"), !host.hasSuffix(".lan"), host != "localhost",
              host.split(separator: ".").count >= 2,
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }) else { return false }
        if host.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }) { return publicIPv4(host) }
        guard !host.split(separator: ".").contains(where: { $0.hasPrefix("0x") || $0.isEmpty }),
              host.split(separator: ".").last?.allSatisfy({ $0.isNumber }) != true else { return false }
        return true
    }
    static func safeHeader(_ name: String, _ value: String) -> Bool {
        // Allowlist, not a blacklist. Cookie/Auth/Host/Forwarded and arbitrary X-* are excluded.
        ["accept", "accept-language", "content-type", "user-agent", "referer", "range"].contains(name.lowercased())
            && !value.isEmpty && value.utf8.count <= 2048
            && value.utf8.allSatisfy { (32...126).contains($0) }
            && (name.lowercased() != "referer" || URL(string: value).map(allowedURL) == true)
    }
    static func validateHeaders(_ headers: [String: String]) throws {
        guard headers.count <= 12, headers.allSatisfy({ safeHeader($0.key, $0.value) }) else { throw CodaDeviceMediaError.unsafeMetadata }
    }
}
