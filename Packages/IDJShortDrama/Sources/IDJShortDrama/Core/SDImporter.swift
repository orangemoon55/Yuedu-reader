// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu PluginStore (.idjplugin/subscription/integrity) and TVBoxConfig (CMS sites only).
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

struct SDImporter {
    let client: SDClient
    static let maxInput = 2 << 20
    static let maxRecords = 32
    func prepare(_ input: String) async throws -> (String, [SDRecord], String) {
        guard input.utf8.count <= Self.maxInput else { throw SDError.limit }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SDError.invalid("导入为空") }
        if text.hasPrefix("https://") {
            let base = try SDPolicy.publicURL(text)
            let data = try await download(base)
            return try await parse(data, base: base)
        }
        guard text.hasPrefix("{") else { throw SDError.unsupported("请粘贴idj1包、JSON订阅、CMS/TVBox配置或HTTPS地址；不支持私有加密/压缩格式") }
        return try await parse(Data(text.utf8), base: nil)
    }
    private func download(_ url: URL) async throws -> Data {
        // Acquisition is explicitly initiated by previewImport. Pin bootstrap to exactly that host;
        // no cookies, execution, provider requests, CDN inference or cross-host redirects.
        let r = try await client.fetch(url, domains: [url.host!], limit: Self.maxInput)
        guard (200..<300).contains(r.status) else { throw SDError.network("导入下载 HTTP \(r.status)") }
        return r.body
    }
    private func parse(_ data: Data, base: URL?) async throws -> (String, [SDRecord], String) {
        let o = try SDValue.object(data)
        let name = SDValue.string(o["name"], max: 60)
        if o["builtin"] != nil { return (name, [try SDBuiltinVideo.importRecord(o)], "仅黄果视频站HTML/data-hls链；红果、AI/App子源、CF验证、增强解密仍为验收阻塞项") }
        if o["manifest"] is [String: Any], o["files"] != nil { return (name, [try bundle(o)], "idj1 脚本未在预览中执行") }
        if o["schema"] != nil {
            guard let base else { throw SDError.invalid("单独manifest需要同目录脚本URL；本地请导入完整.idjplugin包") }
            return (name, [try await remoteManifest(o, base: base)], "idj1 脚本未在预览中执行")
        }
        if let sites = o["sites"] as? [[String: Any]] {
            guard !sites.isEmpty, sites.count <= Self.maxRecords else { throw SDError.limit }
            guard o["lives"] == nil, o["parses"] == nil, o["spider"] == nil, o["hosts"] == nil, o["doh"] == nil else { throw SDError.unsupported("TVBox直播/解析链/执行代码/自定义DNS配置") }
            var records: [SDRecord] = []
            for site in sites {
                let type = site["type"] as? Int ?? -1
                guard SDValue.string(site["playUrl"]).isEmpty else { throw SDError.unsupported("TVBox外部解析器未移植") }
                if [0, 1].contains(type) { records.append(try cms(site, kind: .tvbox)) }
                else if type == 3 { records.append(try await tvbox(site, base: base)) }
                else { throw SDError.unsupported("TVBox仅支持CMS和固定单文件JS；JAR/Python未移植") }
            }
            return (name, records, "TVBox CMS/单文件JS点播；脚本SHA固定且未执行。外部JS依赖、drpy原生HTML、直播和解析链仍为阻塞项")
        }
        if o["api"] != nil { return (name, [try cms(o)], "CMS媒体域名未声明时仅授权API原域名；其他CDN需重新导入明确权限") }
        if o["plugins"] != nil || o["cms"] != nil {
            guard o["plugins"] == nil || o["plugins"] is [[String: Any]], o["cms"] == nil || o["cms"] is [[String: Any]] else { throw SDError.invalid("plugins/cms必须是对象数组") }
            let plugins = (o["plugins"] as? [[String: Any]]) ?? [], entries = (o["cms"] as? [[String: Any]]) ?? []
            guard plugins.count + entries.count <= Self.maxRecords, plugins.count <= 8 else { throw SDError.limit }
            var records = try entries.map { try cms($0) }; var skipped = 0
            for p in plugins {
                if let type = p["type"] as? String, !["video", "shortdrama"].contains(type) { skipped += 1; continue }
                if p["files"] != nil { records.append(try bundle(p)); continue }
                guard let path = p["manifest"] as? String, let url = URL(string: path, relativeTo: base)?.absoluteURL else { throw SDError.invalid("订阅插件缺少manifest URL") }
                _ = try SDPolicy.publicURL(url.absoluteString)
                if let base, base.host != url.host { throw SDError.unsupported("订阅跨域脚本获取须分别粘贴manifest地址进行审阅") }
                let object = try SDValue.object(try await download(url))
                let rec: SDRecord
                if object["files"] != nil { rec = try bundle(object) }
                else { rec = try await remoteManifest(object, base: url) }
                if let declared = p["id"] as? String, declared != rec.source.id { throw SDError.invalid("订阅ID与真实manifest不一致") }
                records.append(rec)
            }
            return (name, records, "仅导入视频/短剧；已排除\(skipped)个非视频条目。所有权限须明确批准；没有自动订阅刷新")
        }
        if (o["class"] != nil || o["list"] != nil), let base {
            return (base.host ?? "CMS", [try cms(["api": base.absoluteString])], "检测到CMS响应；媒体仅授权API原域名")
        }
        throw SDError.unsupported("不是受支持的idj1视频包、订阅或CMS配置")
    }
    private func remoteManifest(_ object: [String: Any], base: URL) async throws -> SDRecord {
        let m = try SDVideoManifest.decode(SDValue.json(object))
        guard let entry = URL(string: m.entry, relativeTo: base)?.absoluteURL, entry.host == base.host else { throw SDError.invalid("脚本必须在manifest同目录同域名") }
        guard let script = String(data: try await download(entry), encoding: .utf8) else { throw SDError.invalid("脚本不是UTF-8") }
        return try plugin(m, script: script)
    }
    private func bundle(_ object: [String: Any]) throws -> SDRecord {
        guard let raw = object["manifest"] as? [String: Any], let files = object["files"] as? [String: String], files.count == 1 else { throw SDError.invalid("idj1包仅允许一个入口脚本") }
        let m = try SDVideoManifest.decode(SDValue.json(raw))
        guard let script = files[m.entry] else { throw SDError.invalid("缺少入口脚本") }
        return try plugin(m, script: script)
    }
    private func plugin(_ m: SDVideoManifest, script: String) throws -> SDRecord {
        guard script.utf8.count <= 1 << 20, !script.utf8.contains(0) else { throw SDError.limit }
        let signer = try m.verify(script: script)
        return SDRecord(source: SDSource(id: m.id, name: m.name, kind: .plugin, enabled: true, httpDomains: m.permissions.http, mediaDomains: m.media), manifest: m, script: script, scriptHash: SDVideoManifest.fileHash(Data(script.utf8)), signer: signer)
    }
    private func tvbox(_ site: [String: Any], base: URL?) async throws -> SDRecord {
        guard let raw = site["api"] as? String, let url = URL(string: raw, relativeTo: base)?.absoluteURL, url.path.lowercased().hasSuffix(".js") else { throw SDError.unsupported("仅支持HTTP .js ES模块；非JS蜘蛛未移植") }
        _ = try SDPolicy.publicURL(url.absoluteString)
        if let base, base.host != url.host { throw SDError.permission("TVBox跨域脚本须单独明确导入") }
        guard let p = site["permissions"] as? [String: Any], let http = p["http"] as? [String], let media = p["media"] as? [String] else { throw SDError.permission("TVBox JS须显式声明permissions.http/media") }
        try SDPolicy.validate(http); try SDPolicy.validate(media)
        guard SDPolicy(domains: http).allows(url.host!) else { throw SDError.permission("JS脚本域名不在http权限内") }
        let source: String
        if let inline = site["script"] as? String { source = inline }
        else { guard let text = String(data: try await download(url), encoding: .utf8) else { throw SDError.invalid("JS不是UTF8") }; source = text }
        guard source.utf8.count <= 1 << 20, !source.utf8.contains(0), !source.hasPrefix("//bb") else { throw SDError.unsupported("JS过大或为外国字节码") }
        let ext = (site["ext"] as? String) ?? (site["ext"].flatMap { try? SDValue.json($0) }.map { String(decoding: $0, as: UTF8.self) } ?? "")
        guard ext.utf8.count <= 65536 else { throw SDError.limit }
        let key = SDValue.string(site["key"]), name = SDValue.string(site["name"], max: 60)
        let id = "tvbox-js:" + SDVideoManifest.hexHash(Data((url.absoluteString + "|" + key).utf8)).prefix(24)
        return SDRecord(source: SDSource(id: id, name: name.isEmpty ? url.host! : name, kind: .tvbox, enabled: true, httpDomains: http, mediaDomains: media), api: url.absoluteString, script: source, scriptHash: SDVideoManifest.fileHash(Data(source.utf8)), tvboxScript: true, scriptExtension: ext, headers: try SDPolicy.headers((site["headers"] as? [String: String]) ?? [:]))
    }
    private func cms(_ o: [String: Any], kind: SDSourceKind = .cms) throws -> SDRecord {
        guard o["adult"] as? Bool != true else { throw SDError.unsupported("成人门禁尚未移植") }
        let raw = SDValue.string(o["api"], max: 8192)
        let url = try SDPolicy.publicURL(raw)
        var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        c.queryItems = c.queryItems?.filter { !["ac", "t", "pg", "wd", "ids", "h"].contains($0.name) }
        if c.queryItems?.isEmpty == true { c.queryItems = nil }
        guard let api = c.url?.absoluteString else { throw SDError.invalid("CMS API") }
        let permissions = (o["permissions"] as? [String: Any]) ?? [:]
        let http = (permissions["http"] as? [String]) ?? (o["httpDomains"] as? [String]) ?? [url.host!]
        let media = (permissions["media"] as? [String]) ?? (o["mediaDomains"] as? [String]) ?? http
        try SDPolicy.validate(http); try SDPolicy.validate(media)
        guard SDPolicy(domains: http).allows(url.host!) else { throw SDError.permission("CMS API不在声明http白名单内") }
        let headers = try SDPolicy.headers((o["header"] as? [String: String]) ?? (o["headers"] as? [String: String]) ?? [:])
        let name = SDValue.string(o["name"], max: 60)
        let id = kind.rawValue + ":" + SDVideoManifest.hexHash(Data(api.utf8)).prefix(24)
        return SDRecord(source: SDSource(id: id, name: name.isEmpty ? url.host! : name, kind: kind, enabled: true, httpDomains: http, mediaDomains: media), api: api, headers: headers)
    }
    static func validatedBytes(_ records: [SDRecord]) throws -> Data {
        guard !records.isEmpty, records.count <= maxRecords, Set(records.map { $0.source.id }).count == records.count else { throw SDError.invalid("没有视频源或源ID重复") }
        let data = try JSONEncoder().encode(records)
        guard data.count <= 8 << 20 else { throw SDError.limit }
        return data
    }
    static func validateRestored(_ records: [SDRecord]) throws {
        if records.isEmpty { return }
        _ = try validatedBytes(records)
        for r in records {
            try SDPolicy.validate(r.source.httpDomains); try SDPolicy.validate(r.source.mediaDomains)
            switch r.source.kind {
            case .plugin:
                guard let m = r.manifest, let script = r.script, m.id == r.source.id,
                      m.permissions.http == r.source.httpDomains, m.media == r.source.mediaDomains,
                      SDVideoManifest.fileHash(Data(script.utf8)) == r.scriptHash else { throw SDError.invalid("持久化插件被改变") }
                try m.validate(); guard try m.verify(script: script) == r.signer else { throw SDError.invalid("持久化签名变化") }
            case .cms, .tvbox:
                guard let api = r.api else { throw SDError.invalid("缺少CMS API") }
                let url = try SDPolicy.publicURL(api)
                guard SDPolicy(domains: r.source.httpDomains).allows(url.host!) else { throw SDError.permission("持久化API不在白名单内") }
                if r.tvboxScript == true {
                    guard r.source.kind == .tvbox, let script = r.script, script.utf8.count <= 1 << 20,
                          SDVideoManifest.fileHash(Data(script.utf8)) == r.scriptHash, r.manifest == nil else { throw SDError.invalid("TVBox固定脚本被改变") }
                } else if r.script != nil { throw SDError.invalid("CMS不能携带可执行脚本") }
            case .builtin:
                guard r.source.id == SDBuiltinVideo.id, r.api == SDBuiltinVideo.base,
                      SDPolicy(domains: r.source.httpDomains).allows("huangguo.video"), r.script == nil, r.manifest == nil else { throw SDError.invalid("未移植或被改变的内置提供者") }
            }
            _ = try SDPolicy.headers(r.headers)
        }
    }
}
