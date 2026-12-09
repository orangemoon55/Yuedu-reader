import Foundation

// Foundation-only value types shared by the Readcc50 UI and data layer.
struct CatVodCategory: Identifiable, Sendable, Hashable {
    let id: String
    let name: String
}

struct CatVodFilterOption: Sendable, Hashable {
    let name: String
    let value: String
}

struct CatVodFilter: Identifiable, Sendable, Hashable {
    let key: String
    let name: String
    let initial: String
    let options: [CatVodFilterOption]
    var id: String { key }
}

struct CatVodVideo: Identifiable, Sendable, Hashable {
    let id: String
    let title: String
    let poster: String
    let remarks: String
    let summary: String
    let actor: String
    let director: String
    let year: String
    let area: String
    let routes: [CatVodRoute]
}

struct CatVodRoute: Identifiable, Sendable, Hashable {
    let id: String
    let flag: String
    let name: String
    let episodes: [CatVodEpisode]
}

struct CatVodEpisode: Identifiable, Sendable, Hashable {
    let id: String
    let title: String
    let playID: String
}

struct CatVodHome: Sendable, Hashable {
    let categories: [CatVodCategory]
    let filters: [String: [CatVodFilter]]
    let videos: [CatVodVideo]
}

struct CatVodPage: Sendable, Hashable {
    let videos: [CatVodVideo]
    let page: Int
    let pageCount: Int?
    let hasMore: Bool
}

struct CatVodExternalSubtitle: Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let url: String
    let language: String?

    init(id: String? = nil, name: String, url: String, language: String? = nil) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: url)?.lastPathComponent ?? url) : name
        self.url = url
        self.language = language
        self.id = id ?? (url + "\n" + (language ?? ""))
    }
}

struct CatVodPlayback: Sendable, Hashable {
    let url: String
    let headers: [String: String]
    let requiresWebParsing: Bool
    let subtitles: [CatVodExternalSubtitle]
}

enum CatVodContentError: Error, LocalizedError, Sendable, Equatable {
    case invalidJSON
    case invalidResponse(String)
    case businessFailure(String)
    case invalidPlaybackURL

    var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "猫源响应不是有效的 JSON。"
        case .invalidResponse(let detail):
            return "猫源响应格式无效：\(detail)"
        case .businessFailure(let detail):
            return "猫源请求失败：\(detail)"
        case .invalidPlaybackURL:
            return "播放响应中没有有效的 HTTP(S) 媒体 URL。"
        }
    }
}

enum CatVodContentParser {
    static func home(_ data: Data) throws -> CatVodHome {
        let root = try normalizedRoot(data)
        try checkBusinessStatus(root)
        guard let object = root as? [String: Any] else {
            throw CatVodContentError.invalidResponse("首页应为对象")
        }

        let categoryValues = (object["class"] as? [Any]) ?? (object["type"] as? [Any]) ?? []
        var seenCategories = Set<String>()
        let categories = categoryValues.compactMap { value -> CatVodCategory? in
            guard let item = value as? [String: Any] else { return nil }
            let id = string(item["type_id"] ?? item["id"])
            let name = string(item["type_name"] ?? item["name"])
            guard !id.isEmpty, !name.isEmpty, seenCategories.insert(id).inserted else { return nil }
            return CatVodCategory(id: id, name: name)
        }

        let filters = parseFilters(object["filters"])
        let videos = parseVideos(videoList(in: object))
        return CatVodHome(categories: categories, filters: filters, videos: videos)
    }

    static func page(_ data: Data, requestedPage: Int) throws -> CatVodPage {
        let root = try normalizedRoot(data)
        try checkBusinessStatus(root)
        guard let object = root as? [String: Any] else {
            throw CatVodContentError.invalidResponse("分页响应应为对象")
        }
        let pageNumber = max(1, positiveInt(object["page"] ?? object["page_num"] ?? object["current"]) ?? requestedPage)
        let videos = parseVideos(videoList(in: object))
        let pageCount = nonnegativeInt(object["pagecount"] ?? object["page_count"] ?? object["pages"])
        let hasMore = !videos.isEmpty && paginationHasMore(object, page: pageNumber, pageCount: pageCount)
        return CatVodPage(videos: videos, page: pageNumber, pageCount: pageCount, hasMore: hasMore)
    }

    static func detail(_ data: Data) throws -> CatVodVideo {
        let root = try normalizedRoot(data)
        try checkBusinessStatus(root)
        let item: [String: Any]
        if let object = root as? [String: Any] {
            if let list = object["list"] as? [Any], let first = list.first as? [String: Any] {
                item = first
            } else {
                item = object
            }
        } else if let list = root as? [Any], let first = list.first as? [String: Any] {
            item = first
        } else {
            throw CatVodContentError.invalidResponse("详情应包含影片对象")
        }
        guard ["vod_id", "vod_name", "vod_play_url"].contains(where: { item[$0] != nil }) else {
            throw CatVodContentError.invalidResponse("详情缺少影片字段")
        }
        return parseVideo(item, includeRoutes: true)
    }

    static func playback(_ data: Data) throws -> CatVodPlayback {
        let root = try normalizedRoot(data)
        guard let selected = try selectPlayback(root, headers: [:], requiresParsing: false, depth: 0) else {
            throw CatVodContentError.invalidPlaybackURL
        }
        return selected
    }

    // Unwrap at most one `data` envelope and one stringified JSON value.
    // Check status before discarding each envelope so errors cannot be hidden.
    private static func normalizedRoot(_ data: Data) throws -> Any {
        var value = try jsonObject(data)
        var usedEnvelope = false
        var usedString = false
        for _ in 0..<3 {
            try checkBusinessStatus(value)
            if let text = value as? String, isJSONContainer(text) {
                guard !usedString else {
                    throw CatVodContentError.invalidResponse("字符串化 JSON 超过一层")
                }
                value = try jsonObject(Data(text.utf8))
                usedString = true
            } else if let object = value as? [String: Any], let wrapped = object["data"] {
                guard !usedEnvelope else {
                    throw CatVodContentError.invalidResponse("data 包裹超过一层")
                }
                value = wrapped
                usedEnvelope = true
            } else {
                return value
            }
        }
        try checkBusinessStatus(value)
        throw CatVodContentError.invalidResponse("响应包裹超过允许层数")
    }

    private static func jsonObject(_ data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw CatVodContentError.invalidJSON
        }
    }

    private static func isJSONContainer(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
    }

    private static func checkBusinessStatus(_ value: Any) throws {
        guard let object = value as? [String: Any] else { return }
        if let error = object["error"], isMeaningfulError(error) {
            let detail = string(error).isEmpty ? "服务器返回 error" : string(error)
            throw CatVodContentError.businessFailure(detail)
        }
        if let status = object["status"], let failure = failureStatus(status) {
            throw CatVodContentError.businessFailure(message(in: object, fallback: failure))
        }
        for key in ["code", "status_code", "error_code", "errno"] {
            guard let raw = object[key], failureStatus(raw) != nil else { continue }
            throw CatVodContentError.businessFailure(message(in: object, fallback: "\(key)=\(string(raw))"))
        }
        if let success = object["success"], booleanFlag(success) == false {
            throw CatVodContentError.businessFailure(message(in: object, fallback: "success=false"))
        }
    }

    private static func isMeaningfulError(_ value: Any) -> Bool {
        if value is NSNull { return false }
        if let number = value as? NSNumber { return number.doubleValue != 0 }
        if let object = value as? [String: Any] { return !object.isEmpty }
        if let array = value as? [Any] { return !array.isEmpty }
        let text = string(value).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !text.isEmpty && text != "false" && text != "null" && text != "0"
    }

    // 0, the conventional HTTP success status 200, and textual success markers
    // are accepted; other explicit status/code values are treated as failures.
    private static func failureStatus(_ value: Any) -> String? {
        if value is NSNull { return nil }
        if let number = value as? NSNumber {
            let n = number.doubleValue
            return (n == 0 || n == 200) ? nil : "状态码 \(number.stringValue)"
        }
        let text = string(value).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.isEmpty || ["0", "200", "ok", "success", "true"].contains(text) { return nil }
        if let number = Double(text), number == 0 || number == 200 { return nil }
        return "状态码 \(text)"
    }

    private static func message(in object: [String: Any], fallback: String) -> String {
        let text = string(object["message"] ?? object["msg"])
        return text.isEmpty ? fallback : text
    }

    private static func string(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func positiveInt(_ value: Any?) -> Int? {
        let text = string(value).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Int(text), number > 0 else { return nil }
        return number
    }

    private static func videoList(in object: [String: Any]) -> [Any] {
        if let list = object["list"] as? [Any] { return list }
        if let videos = object["videos"] as? [Any] { return videos }
        // An explicit null/missing list is a successful empty result unless a
        // business error/status was returned above.
        return []
    }

    private static func parseVideos(_ values: [Any]) -> [CatVodVideo] {
        var seen = Set<String>()
        return values.compactMap { value in
            guard let item = value as? [String: Any] else { return nil }
            let video = parseVideo(item, includeRoutes: false)
            guard !video.id.isEmpty, !video.title.isEmpty, seen.insert(video.id).inserted else { return nil }; return video
        }
    }

    private static func parseVideo(_ item: [String: Any], includeRoutes: Bool) -> CatVodVideo {
        CatVodVideo(
            id: string(item["vod_id"] ?? item["id"]),
            title: string(item["vod_name"] ?? item["title"]),
            poster: string(item["vod_pic"] ?? item["poster"]),
            remarks: string(item["vod_remarks"] ?? item["remarks"]),
            summary: string(item["vod_content"] ?? item["summary"]),
            actor: string(item["actor"] ?? item["vod_actor"]),
            director: string(item["director"] ?? item["vod_director"]),
            year: string(item["year"] ?? item["vod_year"]),
            area: string(item["area"] ?? item["vod_area"]),
            routes: includeRoutes ? parseRoutes(item) : []
        )
    }

    private static func parseFilters(_ value: Any?) -> [String: [CatVodFilter]] {
        guard let value else { return [:] }
        var result: [String: [CatVodFilter]] = [:]
        if let groups = value as? [String: Any] {
            for (categoryID, rawFilters) in groups {
                let items = rawFilters as? [Any] ?? (rawFilters as? [String: Any]).map { [$0] } ?? []
                result[categoryID] = items.compactMap(parseFilter)
            }
        } else if let items = value as? [Any] {
            for raw in items {
                guard let item = raw as? [String: Any] else { continue }
                let categoryID = string(item["type_id"] ?? item["category_id"])
                if let filter = parseFilter(item) {
                    result[categoryID, default: []].append(filter)
                }
            }
        }
        return result.filter { !$0.value.isEmpty }
    }

    private static func parseFilter(_ value: Any) -> CatVodFilter? {
        guard let item = value as? [String: Any] else { return nil }
        let key = string(item["key"])
        guard !key.isEmpty else { return nil }
        let optionValues = item["value"] as? [Any] ?? item["options"] as? [Any] ?? []
        let options = optionValues.compactMap { raw -> CatVodFilterOption? in
            guard let option = raw as? [String: Any] else { return nil }
            let name = string(option["n"] ?? option["name"])
            let value = string(option["v"] ?? option["value"])
            guard !name.isEmpty || !value.isEmpty else { return nil }
            return CatVodFilterOption(name: name, value: value)
        }
        let explicitInitial = string(item["initial"] ?? item["init"] ?? item["default"])
        return CatVodFilter(
            key: key,
            name: string(item["name"] ?? item["label"]),
            initial: explicitInitial.isEmpty ? (options.first?.value ?? "") : explicitInitial,
            options: options
        )
    }

    private static func parseRoutes(_ item: [String: Any]) -> [CatVodRoute] {
        let flags = string(item["vod_play_from"]).components(separatedBy: "$$$")
        let groupValues = string(item["vod_play_url"]).components(separatedBy: "$$$")
        let groupCount = max(flags.count, groupValues.count)
        guard groupCount > 0 else { return [] }
        return (0..<groupCount).compactMap { groupIndex -> CatVodRoute? in
            let flag = groupIndex < flags.count ? flags[groupIndex].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let routeName = flag.isEmpty ? "线路 \(groupIndex + 1)" : flag
            let rawGroup = groupIndex < groupValues.count ? groupValues[groupIndex] : ""
            let episodes = rawGroup.components(separatedBy: "#").enumerated().compactMap { offset, raw -> CatVodEpisode? in
                let segment = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !segment.isEmpty else { return nil }
                if let separator = segment.firstIndex(of: "$") {
                    let title = String(segment[..<separator]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let playID = String(segment[segment.index(after: separator)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !playID.isEmpty else { return nil }
                    return CatVodEpisode(id: "route-\(groupIndex + 1)-episode-\(offset + 1)", title: title.isEmpty ? "第\(offset + 1)集" : title, playID: playID)
                }
                return CatVodEpisode(id: "route-\(groupIndex + 1)-episode-\(offset + 1)", title: "第\(offset + 1)集", playID: segment)
            }
            guard !episodes.isEmpty else { return nil }
            return CatVodRoute(id: "route-\(groupIndex + 1)", flag: flag, name: routeName, episodes: episodes)
        }
    }

    private static func paginationHasMore(_ object: [String: Any], page: Int, pageCount: Int?) -> Bool {
        if let pageCount { return page < pageCount }
        for key in ["has_more", "hasMore"] {
            if let value = object[key], let explicit = booleanFlag(value) { return explicit }
        }
        if let next = object["next"] ?? object["next_page"] {
            if let number = positiveInt(next) { return number > page }
            if let flag = booleanFlag(next) { return flag }
            return false
        }
        if let total = nonnegativeInt(object["total"]),
           let size = positiveInt(object["limit"] ?? object["pagesize"] ?? object["page_size"] ?? object["pageSize"]) {
            return page <= Int.max / size && page * size < total
        }
        return false
    }

    private static func nonnegativeInt(_ value: Any?) -> Int? {
        let text = string(value).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Int(text), number >= 0 else { return nil }
        return number
    }

    private static func booleanFlag(_ value: Any) -> Bool? {
        if let number = value as? NSNumber { return number.doubleValue != 0 }
        let text = string(value).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["true", "yes", "on"].contains(text) { return true }
        if ["false", "no", "off", "", "0"].contains(text) { return false }
        if let number = Double(text) { return number != 0 }
        return nil
    }

    private static func selectPlayback(
        _ value: Any, headers: [String: String], requiresParsing: Bool, depth: Int
    ) throws -> CatVodPlayback? {
        guard depth < 8 else {
            throw CatVodContentError.invalidResponse("播放 URL 嵌套超过允许层数")
        }
        if let text = value as? String {
            let url = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isHTTPMediaURL(url) else { return nil }
            return CatVodPlayback(url: url, headers: headers, requiresWebParsing: requiresParsing, subtitles: [])
        }
        if let array = value as? [Any] {
            // Quality labels and URLs alternate in many TVBox responses. Only
            // HTTP(S) values qualify, and their order is retained.
            for candidate in array {
                if let result = try selectPlayback(candidate, headers: headers, requiresParsing: requiresParsing, depth: depth + 1) {
                    return result
                }
            }
        }
        if let object = value as? [String: Any] {
            try checkBusinessStatus(object)
            var mergedHeaders = headers
            for (key, value) in parseHeaders(object["header"]) { mergedHeaders[key] = value }
            for (key, value) in parseHeaders(object["headers"]) { mergedHeaders[key] = value }
            let parsing = requiresParsing || parseFlag(object["parse"]) || parseFlag(object["jx"])
            for key in ["url", "play", "play_url"] {
                if let payload = object[key],
                   var result = try selectPlayback(payload, headers: mergedHeaders, requiresParsing: parsing, depth: depth + 1) {
                    result = CatVodPlayback(url: result.url, headers: result.headers,
                                            requiresWebParsing: result.requiresWebParsing,
                                            subtitles: safeExternalSubtitles(object["subtitles"] ?? object["subs"] ?? object["subtitle"]))
                    return result
                }
            }
        }
        return nil
    }

    /// Only source-declared absolute HTTP(S) sidecars are surfaced. Do not fetch them here:
    /// the video page lets the media adapter apply an explicit public-host policy first.
    private static func safeExternalSubtitles(_ value: Any?) -> [CatVodExternalSubtitle] {
        let values = value as? [Any] ?? (value.map { [$0] } ?? [])
        var seen = Set<String>()
        return values.prefix(16).compactMap { raw -> CatVodExternalSubtitle? in
            let object = raw as? [String: Any]
            let rawURL = (object?["url"] ?? object?["src"] ?? raw) as? String ?? ""
            let text = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isHTTPMediaURL(text), let parts = URLComponents(string: text),
                  let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
            // Avoid loopback, private, link-local, and local DNS targets in sidecar fetch paths.
            let blocked = ["localhost", "127.", "10.", "192.168.", "169.254.", "0.", "::1", "fc", "fd", "fe80:"]
            guard !blocked.contains(where: host.hasPrefix), !host.hasSuffix(".local") else { return nil }
            let ext = (parts.path as NSString).pathExtension.lowercased()
            guard ["srt", "vtt", "ass", "ssa", "ttml", "xml"].contains(ext) else { return nil }
            guard seen.insert(text).inserted else { return nil }
            let name = (object?["name"] as? String) ?? (object?["title"] as? String) ?? (parts.path as NSString).lastPathComponent
            let language = (object?["lang"] as? String) ?? (object?["language"] as? String)
            return CatVodExternalSubtitle(id: text, name: name, url: text, language: language)
        }
    }

    private static func isHTTPMediaURL(_ text: String) -> Bool {
        if text.hasPrefix("/"), !text.hasPrefix("//"), !text.contains("\\") { return true } // resolve only against the activated bundle
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty else { return false }
        return true
    }

    private static func parseHeaders(_ value: Any?) -> [String: String] {
        guard let value else { return [:] }
        var raw: [String: Any]?
        if let dictionary = value as? [String: Any] {
            raw = dictionary
        } else if let text = value as? String, let data = text.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            raw = parsed as? [String: Any]
        }
        guard let raw else { return [:] }
        var headers: [String: String] = [:]
        for (key, item) in raw {
            let headerValue = string(item)
            if !key.isEmpty && !headerValue.isEmpty { headers[key] = headerValue }
        }
        return headers
    }

    private static func parseFlag(_ value: Any?) -> Bool {
        guard let value else { return false }
        if let number = value as? NSNumber { return number.doubleValue != 0 }
        let text = string(value).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["1", "true", "yes", "on", "parse", "jx"].contains(text) { return true }
        if ["", "0", "false", "no", "off", "null", "none"].contains(text) { return false }
        if let number = Double(text) { return number != 0 }
        return false
    }
}
