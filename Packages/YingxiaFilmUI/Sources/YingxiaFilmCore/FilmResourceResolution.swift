import Foundation

/// Display-only resolution categories for returned resources. These are provider
/// labels, not probed decoder dimensions, access permissions or a playback plan.
public enum FilmResourceResolution: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all, uhd4K, fullHD, hd720, other, unconfirmed

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .all: return "全部"
        case .uhd4K: return "4K"
        case .fullHD: return "1080P"
        case .hd720: return "720P"
        case .other: return "其他画质"
        case .unconfirmed: return "待确认"
        }
    }

    /// Prefer returned line/file labels to a broad search-title claim. One
    /// resource may have several declared variants and appears in each bucket.
    /// Keep the original resource ID; selecting a bucket never selects a file.
    public static func categories(for video: Video) -> [Self] {
        var declared = Set<Self>()
        var unknownVariant = false
        for episode in video.episodes.prefix(256) {
            let file = labels(episode.name)
            let line = file.isEmpty ? labels(episode.flag) : file
            if line.isEmpty { unknownVariant = true }
            declared.formUnion(line)
        }
        if !declared.isEmpty {
            // A file explicitly labelled 1080P must not inherit a broader 4K
            // line/title claim. Unlabelled variants remain visible as uncertain.
            if unknownVariant || video.episodes.count > 256 { declared.insert(.unconfirmed) }
        } else {
            declared = labels(video.remarks)
            if declared.isEmpty { declared = labels(video.name) }
        }
        if declared.isEmpty { return [.unconfirmed] }
        return allCases.filter { $0 != .all && declared.contains($0) }
    }

    /// Inspect bounded display labels only: never the site name, video ID,
    /// episode address, signed URL/query, plot synopsis or a remote host.
    private static func labels(_ value: String) -> Set<Self> {
        let text = String(decoding: value.utf16.prefix(512), as: UTF16.self)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let range = NSRange(text.startIndex..., in: text)
        var result = Set<Self>()
        for rule in rules where rule.expression.firstMatch(in: text, range: range) != nil {
            result.insert(rule.category)
        }
        return result
    }

    private static let rules: [(category: FilmResourceResolution, expression: NSRegularExpression)] = {
        let patterns: [(FilmResourceResolution, String)] = [
            (.uhd4K, #"(?<![a-z0-9])(?:4k|2160p|(?:3840|4096)\s*[x×]\s*2160)(?![a-z0-9])"#),
            (.fullHD, #"(?<![a-z0-9])(?:1080p|1920\s*[x×]\s*1080)(?![a-z0-9])"#),
            (.hd720, #"(?<![a-z0-9])(?:720p|1280\s*[x×]\s*720)(?![a-z0-9])"#),
            (.other, #"(?<![a-z0-9])(?:8k|4320p|2k|1440p|576p|480p|360p|7680\s*[x×]\s*4320|2560\s*[x×]\s*1440)(?![a-z0-9])"#)
        ]
        return patterns.compactMap { category, pattern in
            guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
            return (category, expression)
        }
    }()
}

/// Immutable, derived once per result publication off the UI thread. Counts are
/// unique resource counts, not episodes or claims of verified playback. A multi-
/// resolution resource is counted once in each applicable category, once in all.
public struct FilmResolutionIndex: Sendable {
    public struct Input: Equatable, Sendable {
        public let id: String
        public let sourceID: String
        public let video: Video
        public init(id: String, sourceID: String, video: Video) {
            self.id = id; self.sourceID = sourceID; self.video = video
        }
    }

    public private(set) var resourceIDs: [FilmResourceResolution: [String]] = [:]
    public private(set) var categoriesByResource: [String: [FilmResourceResolution]] = [:]
    private var sources: [FilmResourceResolution: Set<String>] = [:]
    public init() {}

    public var available: [FilmResourceResolution] {
        FilmResourceResolution.allCases.filter { $0 == .all || count(in: $0) > 0 }
    }
    public func count(in category: FilmResourceResolution) -> Int {
        resourceIDs[category]?.count ?? 0
    }
    public func sourceCount(in category: FilmResourceResolution) -> Int {
        sources[category]?.count ?? 0
    }
    public func visibleIDs(in category: FilmResourceResolution) -> Set<String> {
        Set(resourceIDs[category] ?? [])
    }

    public static func build(_ inputs: [Input]) -> Self {
        var result = Self(), seen = Set<String>()
        for item in inputs {
            if Task.isCancelled { return Self() }
            guard seen.insert(item.id).inserted else { continue }
            let categories = FilmResourceResolution.categories(for: item.video)
            result.categoriesByResource[item.id] = categories
            for category in [FilmResourceResolution.all] + categories {
                result.resourceIDs[category, default: []].append(item.id)
                result.sources[category, default: []].insert(item.sourceID)
            }
        }
        return result
    }
}
