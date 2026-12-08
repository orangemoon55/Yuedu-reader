// SPDX-License-Identifier: GPL-3.0-only
// VOD wire mapping adapted from iDuanJu TVBox VodModels/SiteSpiders and MacCMS line conventions.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

enum SDTVBoxOutput {
    static func detail(_ raw: [String: Any], item: SDItem, record: SDRecord) throws -> SDDetail {
        guard let row = (raw["list"] as? [[String: Any]])?.first,
              SDValue.string(row["vod_id"], max: 2000) == item.id,
              !SDContentFilter.blocks([SDValue.string(row["vod_name"]), SDValue.string(row["type_name"])]) else { throw SDError.invalid("TVBox详情ID不符或内容已过滤") }
        let names = SDValue.string(row["vod_play_from"], max: 4000).components(separatedBy: "$$$")
        let chunks = SDValue.string(row["vod_play_url"], max: 4 << 20).components(separatedBy: "$$$")
        guard chunks.count <= 20 else { throw SDError.limit }
        var lines: [SDLine] = []
        for (i, chunk) in chunks.enumerated() {
            let flag = i < names.count ? names[i] : "线路\(i + 1)", values = chunk.split(separator: "#")
            guard values.count <= 3000 else { throw SDError.limit }
            let episodes = values.enumerated().compactMap { j, value -> SDEpisode? in
                let p = value.split(separator: "$", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                let id = p.count == 2 ? p[1] : p[0], title = p.count == 2 ? p[0] : "第\(j + 1)集"
                return id.isEmpty ? nil : SDEpisode(id: "\(i):\(j)", title: title, providerID: id, lineName: flag)
            }
            if !episodes.isEmpty { lines.append(SDLine(id: "\(i)", name: flag, episodes: episodes)) }
        }
        guard !lines.isEmpty else { throw SDError.unsupported("TVBox没有分集") }
        let title = SDValue.string(row["vod_name"], max: 200), cover = SDCMS.cover(row["vod_pic"], record: record)
        return SDDetail(item: SDItem(id: item.id, sourceID: item.sourceID, title: title.isEmpty ? item.title : title, cover: cover.isEmpty ? item.cover : cover, subtitle: item.subtitle), description: SDHTML.clean(SDValue.string(row["vod_content"], max: 6000)), lines: lines)
    }
    static func streams(_ value: [String: Any]) throws -> [SDPluginOutput.Candidate] {
        let parse = SDValue.string(value["parse"])
        guard parse.isEmpty || parse == "0", value["jx"] as? Bool != true, value["proxy"] == nil else { throw SDError.unsupported("TVBox解析链或代理返回值未移植") }
        let url = try SDPolicy.publicURL(SDValue.string(value["url"], max: 8192))
        var headers = value["header"] as? [String: String] ?? [:]
        if let text = value["header"] as? String, let object = try? SDValue.object(Data(text.utf8)), let parsed = object as? [String: String] { headers = parsed }
        return [SDPluginOutput.Candidate(url: url, headers: try SDPolicy.headers(headers), quality: "TVBox原始流")]
    }
}
