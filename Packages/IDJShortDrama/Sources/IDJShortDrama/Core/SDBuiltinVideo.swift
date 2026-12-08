// SPDX-License-Identifier: GPL-3.0-only
// Video-site slice from iDuanJu HuangguoClient.swift (video only; no AI/legacy/account/crypto bypass).
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

enum SDBuiltinVideo {
    static let id = "builtin:huangguo-video"
    static let base = "https://huangguo.video"
    static let categories = [SDCategory(id: "0", name: "全部"), SDCategory(id: "1", name: "MV/音乐剧"), SDCategory(id: "2", name: "短片"), SDCategory(id: "3", name: "连续剧"), SDCategory(id: "4", name: "片段")]
    static func importRecord(_ object: [String: Any]) throws -> SDRecord {
        guard object["builtin"] as? String == "huangguo-video" else { throw SDError.unsupported("仅移植黄果视频站的公开HTML/data-hls链；红果Medusa、黄果AI/App源未移植") }
        guard let p = object["permissions"] as? [String: Any], let media = p["media"] as? [String] else { throw SDError.permission("内置源仍须明确声明permissions.media；不能猜测CDN权限") }
        let http = (p["http"] as? [String]) ?? ["huangguo.video"]
        try SDPolicy.validate(http); try SDPolicy.validate(media)
        guard SDPolicy(domains: http).allows("huangguo.video") else { throw SDError.permission("缺少huangguo.video请求授权") }
        return SDRecord(source: SDSource(id: id, name: "黄果·视频站（部分内置能力）", kind: .builtin, enabled: true, httpDomains: http, mediaDomains: media), api: base, headers: ["Referer": base + "/", "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.6 Mobile/15E148 Safari/604.1"])
    }
    static func text(_ url: URL, record: SDRecord, client: SDClient, revision: Int) async throws -> String {
        let response = try await client.fetch(url, domains: record.source.httpDomains, sourceID: record.source.id, revision: revision, headers: record.headers, limit: 2 << 20)
        let text = String(decoding: response.body, as: UTF8.self)
        if text.contains("cf-chl-") || text.localizedCaseInsensitiveContains("just a moment") { throw SDError.unsupported("此站要求Cloudflare验证，尚未移植其隔离验证链") }
        guard (200..<300).contains(response.status) else { throw SDError.network("内置视频站HTTP \(response.status)") }
        return text
    }
    static func page(_ record: SDRecord, client: SDClient, revision: Int, query: String, category: String?, number: Int) async throws -> SDPage {
        guard record.source.id == id else { throw SDError.unsupported("未知内置提供者") }
        var c = URLComponents(string: base + (query.isEmpty ? "/videos" : "/search"))!
        var parameters: [URLQueryItem] = []
        if !query.isEmpty { parameters.append(URLQueryItem(name: "q", value: query)) }
        else if let category, category != "0", !category.isEmpty {
            guard categories.contains(where: { $0.id == category }) else { throw SDError.invalid("未知视频站分类") }
            parameters.append(URLQueryItem(name: "category", value: category))
        }
        if number > 1 { parameters.append(URLQueryItem(name: "page", value: String(number))) }
        c.queryItems = parameters.isEmpty ? nil : parameters
        let url = c.url!, html = try await text(url, record: record, client: client, revision: revision)
        let items = cards(html, record: record)
        return SDPage(items: items, categories: categories, hasMore: !items.isEmpty)
    }
    static func cards(_ html: String, record: SDRecord) -> [SDItem] {
        SDValue.unique(blocks(html).compactMap { block -> SDItem? in
            guard let path = mediaPath(block) else { return nil }
            let title = SDHTML.attr(block, names: ["title", "alt", "aria-label"])
            let clean = title.isEmpty ? SDHTML.clean(block) : title
            guard !clean.isEmpty, !SDContentFilter.blocks([clean]) else { return nil }
            let cover = absolute(SDHTML.attr(block, names: ["data-src", "data-original", "src"])) ?? ""
            return SDItem(id: path, sourceID: record.source.id, title: String(clean.prefix(200)), cover: SDCMS.cover(cover, record: record), subtitle: "")
        }, key: { $0.id })
    }
    static func detail(_ item: SDItem, record: SDRecord, client: SDClient, revision: Int) async throws -> SDDetail {
        guard validPath(item.id) else { throw SDError.invalid("内置视频ID不是series/video路径") }
        let html = try await text(URL(string: base + "/" + item.id)!, record: record, client: client, revision: revision)
        var episodes: [SDEpisode] = []
        if item.id.hasPrefix("series/") {
            var seen = Set<String>()
            for block in blocks(html) {
                guard let path = mediaPath(block), path.hasPrefix("video/"), seen.insert(path).inserted else { continue }
                let name = SDHTML.attr(block, names: ["title", "alt"]), clean = SDHTML.clean(block)
                let title = name.isEmpty ? clean : name
                guard !SDContentFilter.blocks([title]) else { continue }
                episodes.append(SDEpisode(id: path, title: title.isEmpty ? "第\(episodes.count + 1)集" : String(title.prefix(100)), providerID: path, lineName: "视频站", directURL: hls(block)))
            }
            episodes.sort { SDHTML.episode($0.title) < SDHTML.episode($1.title) }
        }
        if episodes.isEmpty, let url = hls(html) { episodes = [SDEpisode(id: item.id + "#1", title: "第1集", providerID: item.id, lineName: "视频站", directURL: url)] }
        guard !episodes.isEmpty else { throw SDError.unsupported("内置站未提供可播放分集；可能需验证或上游改版") }
        let title = SDHTML.first("<h1[^>]*>(.*?)</h1>", html).map { SDHTML.clean($0) } ?? item.title
        guard !SDContentFilter.blocks([title]) else { throw SDError.unsupported("上游内容过滤规则已阻止该条目") }
        let description = SDHTML.first("<meta\\b[^>]*(?:name|property)=[\"'](?:description|og:description)[\"'][^>]*content=[\"']([^\"']+)[\"']", html) ?? ""
        let updated = SDItem(id: item.id, sourceID: item.sourceID, title: title, cover: item.cover, subtitle: item.subtitle)
        return SDDetail(item: updated, description: SDHTML.unescape(description), lines: [SDLine(id: "video", name: "视频站", episodes: episodes)])
    }
    static func stream(_ episode: SDEpisode, record: SDRecord, client: SDClient, revision: Int) async throws -> SDPluginOutput.Candidate {
        var media = episode.directURL
        if media == nil {
            guard validPath(episode.providerID) else { throw SDError.invalid("视频分集路径") }
            media = hls(try await text(URL(string: base + "/" + episode.providerID)!, record: record, client: client, revision: revision))
        }
        guard let media else { throw SDError.unsupported("播放页没有data-hls；不伪造播放地址") }
        return SDPluginOutput.Candidate(url: try SDPolicy.publicURL(media), headers: try SDPolicy.headers(record.headers), quality: "原始视频站流")
    }
    private static func blocks(_ html: String) -> [String] {
        let articles = SDHTML.matches("<article\\b[^>]*class=[\"'][^\"']*\\bvideo-card\\b[^\"']*[\"'][^>]*>.*?</article>", html).map { $0[0] }
        return articles.isEmpty ? SDHTML.matches("<a\\b[^>]*href=[\"'][^\"']*/(?:series|video)/[^\"'/?#]+[^\"']*[\"'][^>]*>.*?</a>", html).map { $0[0] } : articles
    }
    private static func mediaPath(_ block: String) -> String? {
        guard let ref = SDHTML.first("href=[\"']([^\"']*/(?:series|video)/[^\"'/?#]+)[\"']", block), let url = URL(string: SDHTML.unescape(ref), relativeTo: URL(string: base)), url.host == "huangguo.video" else { return nil }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")); return validPath(path) ? path : nil
    }
    private static func validPath(_ path: String) -> Bool { path.range(of: #"^(series|video)/[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil }
    private static func absolute(_ raw: String) -> String? { raw.isEmpty ? nil : URL(string: SDHTML.unescape(raw), relativeTo: URL(string: base))?.absoluteURL.absoluteString }
    private static func hls(_ html: String) -> String? {
        guard let value = SDHTML.first("data-hls=[\"']([^\"']+)[\"']", html), let raw = absolute(value), (raw.lowercased().contains(".m3u8") || raw.lowercased().contains(".mp4")) else { return nil }; return raw
    }
}
