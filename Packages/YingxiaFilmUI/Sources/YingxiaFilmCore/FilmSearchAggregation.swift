import Foundation

/// One title, with every source-scoped resource retained. This is a value snapshot:
/// a destination never looks its title up in a live, streaming SearchModel again.
public struct SearchVideoGroup: Identifiable, Sendable {
    public let id: String
    public let representative: SearchVideoResult
    public let resources: [SearchVideoResult]
    public var video: Video { representative.video }
    public var site: Site { representative.site }
    public init(id: String, representative: SearchVideoResult, resources: [SearchVideoResult]) {
        self.id = id; self.representative = representative; self.resources = resources
    }
}

public enum FilmSearchAggregation {
    /// Intentionally not fuzzy matching: season numbers, years, punctuation and subtitles
    /// stay significant. A folder or plugin action is never merged into a playable title.
    public static func titleKey(_ video: Video) -> String? {
        guard video.action == nil, !video.isFolder else { return nil }
        let units = Array(video.name.utf16.prefix(4_097))
        guard units.count <= 4_096 else { return nil }
        let title = video.name.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? nil : title
    }

    public static func groups(_ items: [SearchVideoResult]) -> [SearchVideoGroup] {
        var seen = Set<String>()
        var titleIndices: [String: Int] = [:]
        var titleBuckets: [(title: String, resources: [SearchVideoResult])] = []
        for item in items where seen.insert(item.id).inserted {
            let key = titleKey(item.video).map { "title:\($0)" } ?? "resource:\(item.id)"
            if let index = titleIndices[key] { titleBuckets[index].resources.append(item) }
            else {
                titleIndices[key] = titleBuckets.count
                titleBuckets.append((key, [item]))
            }
        }

        var result: [SearchVideoGroup] = []
        for bucket in titleBuckets {
            let keyed = bucket.resources.map { (resource: $0, identity: Identity(video: $0.video)) }
            var identityIndices: [Identity: Int] = [:]
            var identities: [Identity] = []
            var identityResources: [[SearchVideoResult]] = []
            for entry in keyed {
                if let index = identityIndices[entry.identity] { identityResources[index].append(entry.resource) }
                else {
                    identityIndices[entry.identity] = identities.count
                    identities.append(entry.identity)
                    identityResources.append([entry.resource])
                }
            }

            // Unknown year/type/season can join a uniquely identified work, but never bridge
            // two contradictory candidates (e.g. same title from two release years).
            var roots = Array(identities.indices)
            let specificFirst = identities.indices.sorted {
                identities[$0].specificity == identities[$1].specificity
                    ? $0 < $1 : identities[$0].specificity > identities[$1].specificity
            }
            for index in specificFirst where identities[index].specificity < 3 {
                // Only add evidence: a target must retain every known field of
                // this identity. Merely non-conflicting partial identities can
                // otherwise bridge 2020 -> unknown year -> 2021 transitively.
                let candidates = Set(identities.indices.compactMap { candidate -> Int? in
                    guard identities[candidate].specificity > identities[index].specificity else { return nil }
                    let root = roots[candidate]
                    return identities[index].isRefined(by: identities[root]) ? root : nil
                })
                if candidates.count == 1, let target = candidates.first { roots[index] = target }
            }
            // Resolve links only after every identity has been considered.
            for index in roots.indices {
                var root = roots[index]
                while roots[root] != root { root = roots[root] }
                roots[index] = root
            }

            var grouped: [Int: [SearchVideoResult]] = [:]
            for (index, resources) in identityResources.enumerated() {
                grouped[roots[index], default: []].append(contentsOf: resources)
            }
            let orderedRoots = identities.indices.map { roots[$0] }.reduce(into: [Int]()) { values, root in
                if !values.contains(root) { values.append(root) }
            }
            for root in orderedRoots {
                guard let resources = grouped[root], let first = resources.first else { continue }
                let identity = identities[root]
                let title = bucket.resources.first.flatMap { titleKey($0.video) } ?? first.id
                let groupKey = "\(title)|year:\(identity.year ?? "?")|type:\(identity.mediaType ?? "?")|season:\(identity.season ?? "?")"
                let posterOwner = resources.first { resource in
                    PosterPresentation.imageURL(resource.video.poster,
                                                excluding: [resource.video.id] + resource.video.episodes.map(\.address)) != nil
                } ?? first
                let id = "title:\(PluginChecksum.sha256(Data(groupKey.utf8)))"
                result.append(SearchVideoGroup(id: id, representative: posterOwner, resources: resources))
            }
        }
        return result
    }

    private struct Identity: Hashable {
        let year: String?
        let mediaType: String?
        let season: String?

        init(video: Video) {
            let value = video.year?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            year = value.utf8.count == 4 && value.utf8.allSatisfy { (48...57).contains($0) } ? value : nil
            mediaType = Self.mediaType(video.category)
            season = Self.season(video.name + " " + video.remarks)
        }

        var specificity: Int { [year, mediaType, season].compactMap { $0 }.count }

        func isRefined(by other: Identity) -> Bool {
            (year == nil || year == other.year)
                && (mediaType == nil || mediaType == other.mediaType)
                && (season == nil || season == other.season)
        }

        private static func mediaType(_ category: String?) -> String? {
            let known: [String: String] = [
                "movie": "movie", "film": "movie", "电影": "movie", "電影": "movie",
                "tv": "series", "series": "series", "剧集": "series", "劇集": "series",
                "电视剧": "series", "電視劇": "series", "番剧": "series", "番劇": "series",
                "anime": "anime", "动漫": "anime", "動畫": "anime", "动画": "anime",
                "variety": "variety", "综艺": "variety", "綜藝": "variety",
                "documentary": "documentary", "纪录片": "documentary", "紀錄片": "documentary",
                "short drama": "short-drama", "短剧": "short-drama", "短劇": "short-drama"
            ]
            let parts = (category ?? "").components(separatedBy: CharacterSet(charactersIn: ",，、/／;；|"))
            return parts.compactMap { known[$0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] }.first
        }

        private static func season(_ value: String) -> String? {
            let bounded = String(decoding: value.utf16.prefix(1_024), as: UTF16.self)
            let patterns = [
                #"(?i)\bS0*(\d{1,3})\b"#,
                #"(?i)\bSEASON\s+0*(\d{1,3})\b"#,
                #"第\s*([0-9一二三四五六七八九十百]+)\s*季"#
            ]
            for pattern in patterns {
                guard let expression = try? NSRegularExpression(pattern: pattern),
                      let match = expression.firstMatch(in: bounded, range: NSRange(bounded.startIndex..., in: bounded)),
                      let range = Range(match.range(at: 1), in: bounded) else { continue }
                let number = String(bounded[range])
                if let integer = Int(number) { return "season:\(integer)" }
                let chinese: [String: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10]
                if let value = chinese[number] { return "season:\(value)" }
                if number.hasPrefix("十"), let unit = chinese[String(number.dropFirst())] { return "season:\(10 + unit)" }
                return "season-label:\(number)"
            }
            return nil
        }
    }
}

/// Provider-declared hints, not a decoder/probe result. Never invent a resolution.
/// Inspect bounded labels only; do not scan entire file lists or URL query secrets.
/// Preselected from bounded provider-declared labels off-main; no probing or quality claims.
public struct FilmPlaybackQuality: Sendable {
    public let label: String
    public let rank: Int
    public let flag: String?
    public let episodeID: String?
}

public enum FilmResourceQuality {
    public static func label(for video: Video) -> String { label(in: hint(video)) ?? "画质待确认" }
    public static func rank(for video: Video) -> Int { rank(in: hint(video)) }
    public static func best(for video: Video) -> FilmPlaybackQuality {
        var best: Episode?
        var bestRank = -1
        for episode in video.episodes.prefix(256) {
            let candidate = rank(for: episode, video: video)
            if candidate > bestRank { best = episode; bestRank = candidate }
        }
        guard let best else {
            return FilmPlaybackQuality(label: label(for: video), rank: rank(for: video), flag: nil, episodeID: nil)
        }
        return FilmPlaybackQuality(label: label(for: best, video: video), rank: max(bestRank, rank(for: video)),
                                   flag: best.flag, episodeID: best.id)
    }
    public static func bestLabel(for video: Video) -> String { best(for: video).label }
    public static func bestRank(for video: Video) -> Int { best(for: video).rank }
    public static func label(for episode: Episode, video: Video) -> String {
        label(in: bounded(episode.flag) + " " + bounded(episode.name)) ?? label(for: video)
    }
    public static func rank(for episode: Episode, video: Video) -> Int {
        let value = rank(in: bounded(episode.flag) + " " + bounded(episode.name))
        return value == 0 ? rank(for: video) : value
    }
    private static func bounded(_ text: String) -> String {
        String(decoding: text.utf16.prefix(512), as: UTF16.self).uppercased()
    }
    private static func hint(_ video: Video) -> String {
        bounded(video.remarks) + " " + bounded(video.name)
    }
    private static func label(in text: String) -> String? {
        let value = rank(in: text)
        let base: String
        switch value {
        case 8: base = "8K"
        case 6: base = "4K"
        case 5: base = "2K"
        case 4: base = "1080P"
        case 3: base = "720P"
        case 2: base = "蓝光"
        case 1: base = "高清"
        default: return nil
        }
        var labels = [base]
        if text.contains("DOLBY VISION") || text.contains("杜比视界") || text.contains("DOVI") { labels.append("Dolby Vision") }
        else if text.contains("HDR") { labels.append("HDR") }
        return labels.joined(separator: " · ")
    }
    private static func hasToken(_ token: String, in text: String) -> Bool {
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            while index < bytes.count && !((65...90).contains(bytes[index]) || (48...57).contains(bytes[index])) {
                index += 1
            }
            let start = index
            while index < bytes.count && ((65...90).contains(bytes[index]) || (48...57).contains(bytes[index])) {
                index += 1
            }
            if start < index && String(decoding: bytes[start..<index], as: UTF8.self) == token { return true }
        }
        return false
    }

    private static func rank(in text: String) -> Int {
        if text.contains("4320") || hasToken("8K", in: text) { return 8 }
        if text.contains("2160") || text.contains("超高清") || hasToken("4K", in: text) { return 6 }
        if text.contains("1440") || hasToken("2K", in: text) { return 5 }
        if text.contains("1080") { return 4 }
        if text.contains("720") { return 3 }
        if text.contains("蓝光") || text.contains("BLURAY") || text.contains("BLU-RAY") { return 2 }
        if text.contains("高清") { return 1 }
        return 0
    }
}
