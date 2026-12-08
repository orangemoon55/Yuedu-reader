// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu STV/Plugins/PluginManifest.swift; video-only, no unrelated channel symbols.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import CryptoKit

public struct SDVideoManifest: Codable, Hashable {
    public enum VideoType: String, Codable, Hashable { case video, shortdrama }
    public struct Author: Codable, Hashable { public let name: String; public let contact: String? }
    public struct Permissions: Codable, Hashable {
        public let http: [String]
        public let media: [String]?
        public let cloudflare: Bool?
        public let storage: Bool?
        public let login: Bool?
        public let cookieShare: [CookieShare]?
        public struct CookieShare: Codable, Hashable { let from: String; let to: [String]; let names: [String] }
    }
    public struct Setting: Codable, Hashable { let key: String; let name: String; let type: String; let `default`: String?; let options: [String]? }
    public struct Update: Codable, Hashable { let url: String?; let channel: String? }
    public struct Signature: Codable, Hashable { let alg: String; let publicKey: String; let value: String }
    public struct Integrity: Codable, Hashable {
        let files: [String: String]?
        let signature: Signature?
        let hash: String?
        public init(from decoder: Decoder) throws {
            if let text = try? decoder.singleValueContainer().decode(String.self) { files = nil; signature = nil; hash = text; return }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            files = try c.decodeIfPresent([String: String].self, forKey: .files)
            signature = try c.decodeIfPresent(Signature.self, forKey: .signature)
            hash = try c.decodeIfPresent(String.self, forKey: .hash)
        }
    }
    public let schema: Int
    public let id: String
    public let name: String
    public let version: String
    public let author: Author
    public let description: String?
    public let type: VideoType
    public let adult: Bool
    public let minAppVersion: String
    public let entry: String
    public let permissions: Permissions
    public let capabilities: [String]
    public let settings: [Setting]?
    public let update: Update?
    public let integrity: Integrity?
    var media: [String] { permissions.media ?? permissions.http }
    static func decode(_ data: Data) throws -> Self {
        let o = try SDValue.object(data)
        if let compat = o["compat"] as? String, compat != "idj1" { throw SDError.unsupported("compat=" + compat) }
        if let type = o["type"] as? String, !["video", "shortdrama"].contains(type) { throw SDError.unsupported("仅接受 video/shortdrama 插件") }
        do { let m = try JSONDecoder().decode(Self.self, from: data); try m.validate(); return m }
        catch let e as SDError { throw e }
        catch { throw SDError.invalid("idj1 manifest 缺少字段或类型不正确") }
    }
    func validate() throws {
        guard schema == 1, id.count <= 100, id.range(of: #"^[a-z0-9]+(\.[a-z0-9-]+){2,}$"#, options: .regularExpression) != nil,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 40,
              !author.name.isEmpty, Self.semver(version) != nil,
              Self.semver(minAppVersion, loose: true) != nil,
              Self.compare(minAppVersion, "1.6.50") <= 0,
              entry.range(of: #"^[A-Za-z0-9_-]+\.js$"#, options: .regularExpression) != nil,
              capabilities.count <= 60, capabilities.contains("detail"), capabilities.contains("play") else { throw SDError.invalid("idj1 身份、版本、入口或必需能力不合法") }
        guard !adult else { throw SDError.unsupported("当前模块没有上游成人内容解锁门禁") }
        try SDPolicy.validate(permissions.http); try SDPolicy.validate(media)
        guard permissions.cloudflare != true, permissions.login != true, (permissions.cookieShare ?? []).isEmpty else {
            throw SDError.unsupported("Cloudflare/账号登录/Cookie共享尚未移植；不能接受后假称已实现")
        }
        for setting in settings ?? [] {
            guard setting.key.range(of: #"^[A-Za-z][A-Za-z0-9_]{0,31}$"#, options: .regularExpression) != nil,
                  ["text", "select"].contains(setting.type) else { throw SDError.unsupported("secret设置或非法设置") }
        }
        if let u = update?.url { _ = try SDPolicy.publicURL(u) }
    }
    func verify(script: String) throws -> String? {
        let hash = Self.fileHash(Data(script.utf8))
        if let declared = integrity?.files?[entry] ?? integrity?.hash, declared != hash { throw SDError.invalid("入口脚本 SHA-256 不匹配") }
        if let files = integrity?.files, Set(files.keys) != Set([entry]) { throw SDError.invalid("仅允许一个入口脚本") }
        guard let sig = integrity?.signature else { return nil }
        guard sig.alg == "ed25519", let pk = Data(base64Encoded: sig.publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: pk), let value = Data(base64Encoded: sig.value),
              key.isValidSignature(value, for: Data(["idj1", id, version, "\(entry):\(hash)"].joined(separator: "\n").utf8)) else { throw SDError.invalid("作者 Ed25519 签名无效") }
        return sig.publicKey
    }
    static func fileHash(_ data: Data) -> String { "sha256-" + Data(SHA256.hash(data: data)).base64EncodedString() }
    static func hexHash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func semver(_ text: String, loose: Bool = false) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (loose ? (1...3).contains(parts.count) : parts.count == 3), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) && Int($0) != nil }) else { return nil }
        return parts.compactMap { Int($0) }
    }
    static func compare(_ a: String, _ b: String) -> Int {
        let x = semver(a, loose: true) ?? [], y = semver(b, loose: true) ?? []
        for i in 0..<max(x.count, y.count) { let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0; if l != r { return l < r ? -1 : 1 } }
        return 0
    }
}
