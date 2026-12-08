// SPDX-License-Identifier: GPL-3.0-only
// Video-only adaptation of iDuanJu 8c7bea88: PluginManifest/PluginProviders/MacCMS.
// Actual input paths, hashes and limitations: package PROVENANCE.json; core author map is unavailable.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

public enum SDSourceKind: String, Codable, Hashable { case cms, plugin, builtin, tvbox }
public struct SDSource: Identifiable, Codable, Hashable {
    public let id: String
    public let name: String
    public let kind: SDSourceKind
    public internal(set) var enabled: Bool
    public let httpDomains: [String]
    public let mediaDomains: [String]
    public init(id: String, name: String, kind: SDSourceKind, enabled: Bool, httpDomains: [String], mediaDomains: [String]) {
        self.id = id; self.name = name; self.kind = kind; self.enabled = enabled
        self.httpDomains = httpDomains; self.mediaDomains = mediaDomains
    }
}
public struct SDCategory: Identifiable, Hashable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}
public struct SDItem: Identifiable, Hashable, Codable {
    public let id: String
    public let sourceID: String
    public let title: String
    public let cover: String
    public let subtitle: String
    public init(id: String, sourceID: String, title: String, cover: String, subtitle: String) {
        self.id = id; self.sourceID = sourceID; self.title = title; self.cover = cover; self.subtitle = subtitle
    }
}
public struct SDEpisode: Identifiable, Hashable {
    public let id: String
    public let title: String
    let providerID: String
    let lineName: String
    let directURL: String?
    init(id: String, title: String, providerID: String, lineName: String, directURL: String? = nil) {
        self.id = id; self.title = title; self.providerID = providerID; self.lineName = lineName; self.directURL = directURL
    }
    public init(id: String, title: String) { self.init(id: id, title: title, providerID: id, lineName: "") }
}
public struct SDLine: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let episodes: [SDEpisode]
    public init(id: String, name: String, episodes: [SDEpisode]) { self.id = id; self.name = name; self.episodes = episodes }
}
public struct SDDetail: Hashable {
    public let item: SDItem
    public let description: String
    public let lines: [SDLine]
    public init(item: SDItem, description: String, lines: [SDLine]) { self.item = item; self.description = description; self.lines = lines }
}
public struct SDStream: Identifiable, Hashable {
    public let id: String
    public let url: URL
    public let headers: [String: String]
    public let quality: String
    public let sourceID: String
    public let authorizationRevision: Int
    public init(id: String, url: URL, headers: [String: String], quality: String, sourceID: String, authorizationRevision: Int) {
        self.id = id; self.url = url; self.headers = headers; self.quality = quality
        self.sourceID = sourceID; self.authorizationRevision = authorizationRevision
    }
}
/// Only the importer can construct this immutable, hash-bound approval candidate.
public struct SDImportPreview {
    public let name: String
    public let summary: String
    public let httpDomains: [String]
    public let mediaDomains: [String]
    let bytes: Data
    let digest: String
    let issuer: UUID
    let token: UUID
    let revision: Int
    let created: Date
}
/// One bounded response routed through the owning video source's media policy.
public struct SDMediaResource {
    public let status: Int
    public let finalURL: URL
    public let headers: [String: String]
    public let data: Data
    public init(status: Int, finalURL: URL, headers: [String: String], data: Data) {
        self.status = status; self.finalURL = finalURL; self.headers = headers; self.data = data
    }
}
public enum SDError: LocalizedError, Equatable {
    case invalid(String), unsupported(String), permission(String), network(String), stale, limit, persistence(String)
    public var errorDescription: String? {
        switch self {
        case .invalid(let s): return "源格式无效：" + s
        case .unsupported(let s): return "尚不支持：" + s
        case .permission(let s): return "未授权：" + s
        case .network(let s): return "请求失败：" + s
        case .stale: return "源授权或选择已改变，请重试"
        case .limit: return "内容超出安全大小或数量限制"
        case .persistence(let s): return "保存失败：" + s
        }
    }
}
struct SDRecord: Codable {
    var source: SDSource
    var api: String?
    var manifest: SDVideoManifest?
    var script: String?
    var scriptHash: String?
    var signer: String?
    var tvboxScript: Bool?
    var scriptExtension: String?
    var headers: [String: String] = [:]
}
enum SDValue {
    static func string(_ value: Any?, max: Int = 300) -> String {
        let s = (value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
        return String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
    }
    static func unique<T, K: Hashable>(_ input: [T], key: (T) -> K) -> [T] {
        var seen = Set<K>(); return input.filter { seen.insert(key($0)).inserted }
    }
    static func object(_ data: Data) throws -> [String: Any] {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw SDError.invalid("需要 JSON 对象") }
        return o
    }
    static func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed]) }
}
