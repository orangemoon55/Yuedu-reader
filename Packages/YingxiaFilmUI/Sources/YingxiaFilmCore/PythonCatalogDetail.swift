import Foundation

/// Only `detailContent([id])` results. A search hit, poster or update notice is
/// not a playlist. Preserve opaque IDs for the same spider's playerContent.
enum PythonCatalogDetail {
    typealias Fields = [String: JSONValue]

    // IDs can be JSON integers. Preserve their decimal digits before JSONValue
    // can round them through Double; keep this conversion local to PY details.
    private struct DetailValue: Decodable {
        let value: JSONValue
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { value = .null }
            else if let s = try? c.decode(String.self) { value = .string(s) }
            else if let b = try? c.decode(Bool.self) { value = .bool(b) }
            else if let n = try? c.decode(Int64.self) { value = .string(String(n)) }
            else if let n = try? c.decode(UInt64.self) { value = .string(String(n)) }
            else if let n = try? c.decode(Double.self) { value = .number(n) }
            else if let fields = try? c.decode([String: DetailValue].self) {
                value = .object(fields.mapValues { $0.value })
            } else { value = .array(try c.decode([DetailValue].self).map { $0.value }) }
        }
    }

    private static func decode(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(DetailValue.self, from: data).value
    }

    static func envelope(_ data: Data) throws -> Fields {
        let result = try decode(data)
        if let fields = result.object { return fields }
        return ["list": result]
    }

    /// Accept a bare VOD, a list, or a wrapped list. Never pick the first
    /// recommendation when a response contains several works. Only a lone
    /// anonymous detail can inherit the ID of the request.
    static func row(_ response: Fields, id: String) -> Fields? {
        var current = JSONValue.object(response)
        for _ in 0..<5 {
            if case .string(let text) = current,
               let nested = try? decode(Data(text.utf8)) {
                current = nested
                continue
            }
            if let fields = current.object, fields["vod_play_url"] == nil, fields["vod_play_list"] == nil,
               let nested = fields["list"] ?? fields["data"] {
                current = nested
                continue
            }
            break
        }
        let rows = current.array ?? [current]
        var match: Fields?
        for item in rows {
            guard var fields = item.object else { continue }
            let identity = fields["vod_id"]?.string ?? fields["id"]?.string ?? ""
            guard identity == id || (identity.isEmpty && rows.count == 1) else { continue }
            guard fields["vod_name"] != nil || fields["name"] != nil || fields["vod_play_url"] != nil ||
                    fields["vod_play_list"] != nil || fields["vod_id"] != nil else { continue }
            fields["vod_id"] = .string(id)
            if match == nil { match = fields }
            if rows.count == 1 || groups(fields, videoID: id).contains(where: { !$0.isEmpty }) { return fields }
        }
        return match
    }

    /// Some spiders return the unjoined line/episode arrays. Decode these
    /// directly: joining them into a TVBox string would corrupt '#' and '$'
    /// inside a structured file ID. For string playlists keep original indexes.
    static func groups(_ fields: Fields, videoID: String) -> [[Episode]] {
        let flags = parts(fields["vod_play_from"]).map { $0.string ?? "" }
        let primary = parse(fields["vod_play_url"], flags: flags, videoID: videoID)
        if primary.contains(where: { !$0.isEmpty }) { return primary }
        return parse(fields["vod_play_list"], flags: flags, videoID: videoID)
    }

    private static func parse(_ raw: JSONValue?, flags: [String], videoID: String) -> [[Episode]] {
        var lines = parts(raw)
        // With a single flag, a flat array contains episodes, not one line per file.
        // Never flatten an already-delimited TVBox line or an embedded route.
        if flags.count <= 1, !lines.isEmpty, raw?.string?.contains("$$$") != true,
           lines.allSatisfy({ item in
               if let text = item.string { return !text.contains("#") }
               guard let entry = item.object else { return false }
               return entry["urls"] == nil && entry["episodes"] == nil && entry["from"] == nil && entry["flag"] == nil
           }) { lines = [.array(lines)] }
        return lines.enumerated().map { group, line -> [Episode] in
            let fields = line.object
            let entries = fields?["urls"] ?? fields?["episodes"] ?? line
            let supplied = group < flags.count ? flags[group] : ""
            let embedded = fields?["flag"]?.string ?? fields?["from"]?.string ?? fields?["player_info"]?.object?["from"]?.string
            let flag = supplied.isEmpty ? (embedded ?? "") : supplied
            let items: [JSONValue]
            if let text = entries.string { items = text.components(separatedBy: "#").map(JSONValue.string) }
            else { items = entries.array ?? [entries] }
            return items.enumerated().compactMap { index, item -> Episode? in
                let name: String
                let address: String
                if let file = item.object {
                    guard let value = file["url"]?.string ?? file["address"]?.string ?? file["id"]?.string else { return nil }
                    address = value
                    name = file["name"]?.string ?? file["title"]?.string ?? ""
                } else if let text = item.string {
                    if let split = text.firstIndex(of: "$") {
                        name = String(text[..<split])
                        address = String(text[text.index(after: split)...])
                    } else { name = ""; address = text }
                } else { return nil }
                guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let title = HTMLText.name(name)
                return Episode(id: "\(group)-\(index)", name: title.isEmpty ? L10n.text("Play") : title,
                               address: address, flag: flag, videoID: videoID)
            }
        }
    }

    private static func parts(_ value: JSONValue?) -> [JSONValue] {
        if let array = value?.array { return array }
        guard let text = value?.string, !text.isEmpty else { return [] }
        if text.first == "[", let decoded = try? decode(Data(text.utf8)), let array = decoded.array { return array }
        return text.components(separatedBy: "$$$").map(JSONValue.string)
    }
}
