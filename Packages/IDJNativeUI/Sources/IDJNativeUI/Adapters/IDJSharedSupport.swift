// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import SwiftUI

/// Retains excluded upstream role data in backup wire formats without linking their UI/stores.
/// It cannot activate Reading, Coda, Telegram or a second media owner.
indirect enum IDJOpaqueValue: Codable, Equatable, Sendable {
    case null, bool(Bool), int(Int64), number(Double), string(String)
    case array([IDJOpaqueValue]), object([String: IDJOpaqueValue])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int64.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([IDJOpaqueValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: IDJOpaqueValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

// Source-shared URL check extracted from LegadoMedia.checkedURL. No novel/book source runtime.
enum IDJMediaAddressPolicy {
    static func checkedURL(_ raw: String) throws -> URL {
        guard let url = URL(string: raw), let rawHost = url.host,
              ["https", "http"].contains(url.scheme ?? ""), url.user == nil, url.password == nil,
              url.port == nil || url.port == (url.scheme == "https" ? 443 : 80) else {
            throw ProviderError.upstream("媒体地址、端口或凭证不允许")
        }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !NetGuard.isBlockedIP(host), !NetGuard.resolvesToBlocked(host) else {
            throw ProviderError.upstream("媒体地址指向内网")
        }
        return url
    }
}

/// Original debug-only scroll anchor, separated from @main and screenshot/network hosts.
enum DebugScroll {
    static var anchor: UnitPoint {
        guard let v = Double(ProcessInfo.processInfo.environment["STV_SCROLL"] ?? "") else { return .top }
        return UnitPoint(x: 0.5, y: v)
    }
}
