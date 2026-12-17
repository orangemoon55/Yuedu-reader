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
        var seen = Set<String>(), indices: [String: Int] = [:]
        var buckets: [[SearchVideoResult]] = []
        for item in items where seen.insert(item.id).inserted {
            let key = titleKey(item.video).map { "title:\(PluginChecksum.sha256(Data($0.utf8)))" } ?? "resource:\(item.id)"
            if let index = indices[key] { buckets[index].append(item) }
            else { indices[key] = buckets.count; buckets.append([item]) }
        }
        return buckets.compactMap { resources in
            guard let first = resources.first else { return nil }
            let key = titleKey(first.video).map { "title:\(PluginChecksum.sha256(Data($0.utf8)))" } ?? "resource:\(first.id)"
            return SearchVideoGroup(id: key, representative: first, resources: resources)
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
