// SPDX-License-Identifier: GPL-3.0-only
// Video-only split of iDuanJu STV/Plugins/PluginProviders.swift JSVideoProvider/PluginOut.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

enum SDPluginOutput {
    static func item(_ o: [String: Any], record: SDRecord) -> SDItem? {
        let id = SDValue.string(o["id"], max: 2000), title = SDValue.string(o["title"], max: 200)
        guard !id.isEmpty, !title.isEmpty, !SDContentFilter.blocks([title] + ((o["tags"] as? [String]) ?? [])) else { return nil }
        let cover = o["coverTransform"] == nil ? SDCMS.cover(o["cover"], record: record) : ""
        return SDItem(id: id, sourceID: record.source.id, title: title, cover: cover, subtitle: SDValue.string(o["remarks"], max: 100))
    }
    static func page(_ raw: Any, record: SDRecord) throws -> SDPage {
        guard let o = raw as? [String: Any] else { throw SDError.invalid("插件列表返回值不是对象") }
        let list = (o["items"] as? [[String: Any]]) ?? []
        guard list.count <= 200 else { throw SDError.limit }
        let items = SDValue.unique(list.compactMap { item($0, record: record) }, key: { $0.id })
        let categories = SDValue.unique(((o["categories"] as? [[String: Any]]) ?? []).prefix(100).compactMap { v -> SDCategory? in
            let id = SDValue.string(v["id"]), name = SDValue.string(v["name"], max: 40)
            return id.isEmpty || name.isEmpty ? nil : SDCategory(id: id, name: name)
        }, key: { $0.id })
        return SDPage(items: items, categories: categories, hasMore: !items.isEmpty && (o["hasMore"] as? Bool ?? false))
    }
    static func detail(_ raw: Any, item base: SDItem, record: SDRecord) throws -> SDDetail {
        guard let o = raw as? [String: Any] else { throw SDError.invalid("插件详情返回值不是对象") }
        guard !SDContentFilter.blocks([SDValue.string(o["title"]), base.title] + ((o["tags"] as? [String]) ?? [])) else { throw SDError.unsupported("插件条目被视频内容过滤规则阻止") }
        guard SDValue.string(o["mode"]) != "list", (o["blocks"] as? [Any] ?? []).isEmpty else { throw SDError.unsupported("递归专题/图文混合详情尚未进入固定视频facade") }
        let rawLines = (o["lines"] as? [[String: Any]]) ?? []
        guard rawLines.count <= 20 else { throw SDError.limit }
        var lines: [SDLine] = []
        for (i, line) in rawLines.enumerated() {
            let name = SDValue.string(line["name"], max: 80)
            let entries = (line["episodes"] as? [[String: Any]]) ?? []
            guard entries.count <= 3000 else { throw SDError.limit }
            let episodes = entries.enumerated().compactMap { j, value -> SDEpisode? in
                let id = SDValue.string(value["id"], max: 2000)
                guard !id.isEmpty else { return nil }
                let title = SDValue.string(value["name"], max: 100)
                return SDEpisode(id: "\(i):\(j)", title: title.isEmpty ? "第\(j + 1)集" : title, providerID: id, lineName: name)
            }
            if !episodes.isEmpty { lines.append(SDLine(id: "\(i)", name: name.isEmpty ? "线路\(i + 1)" : name, episodes: episodes)) }
        }
        guard !lines.isEmpty else { throw SDError.unsupported("插件没有返回可播放分集") }
        let title = SDValue.string(o["title"], max: 200), cover = SDCMS.cover(o["cover"], record: record)
        let updated = SDItem(id: base.id, sourceID: base.sourceID, title: title.isEmpty ? base.title : title, cover: cover.isEmpty ? base.cover : cover, subtitle: base.subtitle)
        return SDDetail(item: updated, description: SDValue.string(o["desc"], max: 6000), lines: lines)
    }
    struct Candidate { let url: URL; let headers: [String: String]; let quality: String }
    static func streams(_ raw: Any) throws -> [Candidate] {
        guard let o = raw as? [String: Any], let entries = o["streams"] as? [[String: Any]], !entries.isEmpty else { throw SDError.invalid("插件没有返回streams") }
        guard entries.count <= 12 else { throw SDError.limit }
        return try entries.map { value in
            if let proxy = value["proxy"] as? [String: Any], !proxy.isEmpty { throw SDError.unsupported("视频代理/去假头/解密/DRM链尚未移植") }
            let format = SDValue.string(value["format"]).lowercased()
            guard ["", "hls", "mp4"].contains(format) else { throw SDError.unsupported("AVKit不支持的媒体格式：" + format) }
            let url = try SDPolicy.publicURL(SDValue.string(value["url"], max: 8192))
            let headers = try SDPolicy.headers((value["headers"] as? [String: String]) ?? [:])
            let name = SDValue.string(value["name"] ?? value["quality"], max: 100)
            return Candidate(url: url, headers: headers, quality: name.isEmpty ? (format.isEmpty ? "原画" : format.uppercased()) : name)
        }
    }
}
