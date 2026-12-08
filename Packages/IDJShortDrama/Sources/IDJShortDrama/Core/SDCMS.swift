// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu STV/Plugins/MacCMS.swift: real ac=list/detail, wd/t/pg/ids and $$$/#/$ lines.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

struct SDPage { let items: [SDItem]; let categories: [SDCategory]; let hasMore: Bool }
enum SDCMS {
    static func fetch(_ record: SDRecord, client: SDClient, revision: Int, query: [String: String]) async throws -> [String: Any] {
        guard let api = record.api, let url = URL(string: api) else { throw SDError.invalid("CMS API缺失") }
        let data = try await client.data(url, record: record, revision: revision, query: query)
        let o = (try? SDValue.object(data)) ?? SDCMSXML.decode(data)
        guard let o else { throw SDError.invalid("CMS未返回有效JSON/RSS XML") }
        if let code = o["code"], SDValue.string(code) != "1" { throw SDError.network(SDValue.string(o["msg"])) }
        guard o["class"] != nil || o["list"] != nil else { throw SDError.invalid("CMS缺少list/class字段") }
        return o
    }
    static func categories(_ o: [String: Any]) -> [SDCategory] {
        SDValue.unique(((o["class"] as? [[String: Any]]) ?? []).prefix(100).compactMap { c in
            let id = SDValue.string(c["type_id"]), name = SDValue.string(c["type_name"], max: 40)
            return id.isEmpty || name.isEmpty ? nil : SDCategory(id: id, name: name)
        }, key: { $0.id })
    }
    static func cover(_ raw: Any?, record: SDRecord) -> String {
        var text = SDValue.string(raw, max: 4000)
        if text.hasPrefix("//") { text = "https:" + text }
        guard let url = try? SDPolicy.publicURL(text), let host = url.host, SDPolicy(domains: record.source.mediaDomains).allows(host) else { return "" }
        // Only a declaration, never fetched by the core here. Use store.coverData for checked image loading.
        return text
    }
    static func item(_ o: [String: Any], record: SDRecord) -> SDItem? {
        let id = SDValue.string(o["vod_id"]), title = SDValue.string(o["vod_name"], max: 200)
        guard !id.isEmpty, !title.isEmpty, !SDContentFilter.blocks([title, SDValue.string(o["type_name"]), SDValue.string(o["vod_class"])]) else { return nil }
        return SDItem(id: id, sourceID: record.source.id, title: title, cover: cover(o["vod_pic"], record: record), subtitle: SDValue.string(o["vod_remarks"], max: 100))
    }
    static func page(_ o: [String: Any], record: SDRecord, number: Int) -> SDPage {
        let items = SDValue.unique(((o["list"] as? [[String: Any]]) ?? []).prefix(200).compactMap { item($0, record: record) }, key: { $0.id })
        let pageCount = Int(SDValue.string(o["pagecount"])) ?? 0
        return SDPage(items: items, categories: categories(o), hasMore: !items.isEmpty && (pageCount > 0 ? number < pageCount : items.count >= 10))
    }
    static func detail(_ o: [String: Any], item base: SDItem, record: SDRecord) throws -> SDDetail {
        guard let row = (o["list"] as? [[String: Any]])?.first, SDValue.string(row["vod_id"]) == base.id else { throw SDError.invalid("CMS详情ID与请求不一致") }
        guard item(row, record: record) != nil else { throw SDError.unsupported("CMS条目被视频内容过滤规则阻止") }
        let names = SDValue.string(row["vod_play_from"], max: 4000).components(separatedBy: "$$$")
        let chunks = SDValue.string(row["vod_play_url"], max: 4 << 20).components(separatedBy: "$$$")
        guard chunks.count <= 20 else { throw SDError.limit }
        var lines: [SDLine] = []
        for (i, chunk) in chunks.enumerated() {
            let name = i < names.count && !names[i].isEmpty ? names[i] : "线路\(i + 1)"
            let raw = chunk.split(separator: "#")
            guard raw.count <= 3000 else { throw SDError.limit }
            let episodes = raw.enumerated().compactMap { j, value -> SDEpisode? in
                let pair = value.split(separator: "$", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                let rawURL = pair.count == 2 ? pair[1] : pair[0]
                guard let url = try? SDPolicy.publicURL(rawURL) else { return nil }
                let title = pair.count == 2 && !pair[0].isEmpty ? String(pair[0].prefix(100)) : "第\(j + 1)集"
                return SDEpisode(id: "\(i):\(j)", title: title, providerID: "\(base.id)#\(j)", lineName: name, directURL: url.absoluteString)
            }
            if !episodes.isEmpty { lines.append(SDLine(id: "\(i)", name: name, episodes: episodes)) }
        }
        guard !lines.isEmpty else { throw SDError.unsupported("此CMS资源没有公网HTTPS直连线路，需要解析器的线路未移植") }
        var description = SDValue.string(row["vod_content"], max: 6000)
        description = description.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression).replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
        return SDDetail(item: item(row, record: record) ?? base, description: description, lines: lines)
    }
}

/// RSS decoder with external entities/DTDs rejected and bounded depth/text. No XML network capability.
final class SDCMSXML: NSObject, XMLParserDelegate {
    var output: [String: Any] = [:]
    var videos: [[String: String]] = [], classes: [[String: String]] = []
    var video: [String: String]?, flags: [String] = [], urls: [String] = []
    var text = "", categoryID = "", rootSeen = false, depth = 0
    static let fields = ["id":"vod_id", "name":"vod_name", "pic":"vod_pic", "type":"type_name", "note":"vod_remarks", "actor":"vod_actor", "director":"vod_director", "des":"vod_content", "year":"vod_year", "area":"vod_area", "tid":"type_id"]
    static func decode(_ data: Data) -> [String: Any]? {
        guard data.count <= 8 << 20, let xml = String(data: data, encoding: .utf8), !xml.localizedCaseInsensitiveContains("<!DOCTYPE"), !xml.localizedCaseInsensitiveContains("<!ENTITY") else { return nil }
        let d = SDCMSXML(), p = XMLParser(data: data); p.delegate = d; p.shouldResolveExternalEntities = false
        guard p.parse(), !d.output.isEmpty else { return nil }; return d.output
    }
    func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        depth += 1
        guard depth <= 32, videos.count <= 200, classes.count <= 100 else { p.abortParsing(); return }
        if !rootSeen { rootSeen = true; guard name == "rss" else { p.abortParsing(); return } }
        text = ""
        switch name {
        case "list": output["pagecount"] = a["pagecount"]
        case "ty": categoryID = a["id"] ?? ""
        case "video": video = [:]; flags = []; urls = []
        case "dd": flags.append(a["flag"] ?? "线路\(flags.count + 1)")
        default: break
        }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s; if text.utf8.count > 4 << 20 { p.abortParsing() } }
    func parser(_ p: XMLParser, foundCDATA data: Data) { self.parser(p, foundCharacters: String(decoding: data, as: UTF8.self)) }
    func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "ty": classes.append(["type_id": categoryID, "type_name": text])
        case "class": output["class"] = classes
        case "list": output["list"] = videos
        case "dd": urls.append(text)
        case "video":
            video?["vod_play_from"] = flags.joined(separator: "$$$"); video?["vod_play_url"] = urls.joined(separator: "$$$")
            if let video { videos.append(video) }; video = nil
        default: if let field = Self.fields[name] { video?[field] = text }
        }
        depth -= 1; text = ""
    }
}
