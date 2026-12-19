import Foundation
import YingxiaFilmCore

/// These choices only inspect already-returned metadata. They never change a source request.
struct LocalFilmSearchFilters: Equatable, Sendable {
    var type = ""
    var category = ""
    var year = ""
    var isActive: Bool { !type.isEmpty || !category.isEmpty || !year.isEmpty }
}

/// Cheap invalidation values from SearchModel's publication boundaries, not a scan in body.
struct LocalFilmSearchRevision: Equatable, Sendable {
    let keyword: String
    let source: String?
    let group: String?
    let resultCount: Int
    let batchCount: Int
    let publicationRevision: UInt64
    let origin: URL?
    let importedAt: Date?
    let filters: LocalFilmSearchFilters

    func hasSameScope(as other: Self) -> Bool {
        keyword == other.keyword && source == other.source && group == other.group
            && resultCount == other.resultCount && batchCount == other.batchCount
            && publicationRevision == other.publicationRevision
            && origin == other.origin && importedAt == other.importedAt && filters == other.filters
    }
}

struct LocalFilmSearchCard: Identifiable, Sendable {
    let group: SearchVideoGroup
    let title: String
    let detail: String
    let synopsis: String
    let sourceSummary: String
    let qualitySummary: String
    let choices: [String: FilmPlaybackQuality]
    var id: String { group.id }
}

/// A display-only derived index, built once off-main per publication/filter change.
/// Retains the original resource group for navigation; no metadata is written back to Video.
struct LocalFilmSearchPresentation: Sendable {
    var cards: [LocalFilmSearchCard] = []
    var types: [String] = []
    var categories: [String] = []
    var years: [String] = []
    var totalCount = 0

    static func build(items: [SearchVideoResult], filters: LocalFilmSearchFilters) -> Self {
        let began = ContinuousClock.now
        let groups = FilmSearchAggregation.groups(items)
        Diagnostics.shared.record(.debug, "search.presentation", "begin main=\(Thread.isMainThread) items=\(items.count) groups=\(groups.count)")
        defer {
            Diagnostics.shared.record(.debug, "search.presentation", "end main=\(Thread.isMainThread) items=\(items.count) groups=\(groups.count) elapsed=\(began.duration(to: .now))")
        }
        var result = Self()
        result.totalCount = groups.count
        var types = Set<String>(), categories = Set<String>(), years = Set<String>()
        for group in groups {
            if Task.isCancelled { return Self() }
            var facets: [Facet] = []
            var sourceIDs = Set<String>()
            var qualities: [(label: String, rank: Int)] = []
            var seenQuality = Set<String>()
            var choices: [String: FilmPlaybackQuality] = [:]
            var synopsis = bounded(group.video.synopsis, limit: 512)
            for resource in group.resources {
                if Task.isCancelled { return Self() }
                let facet = Facet(video: resource.video)
                facets.append(facet)
                if let type = facet.type { types.insert(type) }
                categories.formUnion(facet.categories)
                if let year = facet.year { years.insert(year) }
                sourceIDs.insert(resource.site.id)
                let choice = FilmResourceQuality.best(for: resource.video)
                choices[resource.id] = choice
                let rank = choice.rank
                let quality = choice.label
                if rank > 0, seenQuality.insert(quality).inserted { qualities.append((quality, rank)) }
                if synopsis.isEmpty { synopsis = bounded(resource.video.synopsis, limit: 512) }
            }
            // All active choices must match the SAME resource, not different years/genres in a title group.
            guard !filters.isActive || facets.contains(where: { $0.matches(filters) }) else { continue }
            let primary = facets.first(where: { $0.matches(filters) }) ?? facets.first ?? Facet(video: group.video)
            let labels = [primary.type, primary.year].compactMap { $0 } + Array(primary.categories.prefix(2))
            let detail = labels.joined(separator: " · ")
            qualities.sort { $0.rank == $1.rank ? $0.label < $1.label : $0.rank > $1.rank }
            let quality = qualities.isEmpty ? "" : "站点标注：" + qualities.prefix(3).map(\.label).joined(separator: " / ")
            let sourceSummary = "\(sourceIDs.count) 个来源" + (group.resources.count > sourceIDs.count ? " · \(group.resources.count) 个资源" : "")
            result.cards.append(LocalFilmSearchCard(group: group, title: bounded(group.video.name, limit: 256),
                                                    detail: detail, synopsis: synopsis,
                                                    sourceSummary: sourceSummary, qualitySummary: quality, choices: choices))
        }
        // Keep a selected choice valid even when a newly selected source does not supply it.
        if !filters.type.isEmpty { types.insert(filters.type) }
        if !filters.category.isEmpty { categories.insert(filters.category) }
        if !filters.year.isEmpty { years.insert(filters.year) }
        result.types = types.sorted()
        result.categories = categories.sorted()
        result.years = years.sorted(by: >)
        return result
    }

    private struct Facet {
        let type: String?
        let categories: [String]
        let year: String?

        init(video: Video) {
            let tags = Self.tags(video.category ?? "")
            type = tags.compactMap(Self.mediaType).first
            let genericTypes: Set<String> = ["电影", "電影", "剧集", "劇集", "电视剧", "電視劇", "综艺", "綜藝", "动漫", "动画", "動畫", "短剧", "短劇", "纪录片", "紀錄片", "movie", "film", "tv", "series", "anime", "variety", "documentary"]
            categories = tags.filter { !genericTypes.contains($0.lowercased()) }
            let value = LocalFilmSearchPresentation.bounded(video.year ?? "", limit: 32)
            year = value.utf8.count == 4 && value.utf8.allSatisfy { (48...57).contains($0) } ? value : nil
        }

        func matches(_ filters: LocalFilmSearchFilters) -> Bool {
            (filters.type.isEmpty || type == filters.type)
                && (filters.category.isEmpty || categories.contains(filters.category))
                && (filters.year.isEmpty || year == filters.year)
        }

        private static func tags(_ value: String) -> [String] {
            let raw = LocalFilmSearchPresentation.bounded(value, limit: 512)
            var seen = Set<String>()
            return raw.components(separatedBy: CharacterSet(charactersIn: ",，、/／;；|"))
                .map { LocalFilmSearchPresentation.bounded($0, limit: 40) }
                .filter { !$0.isEmpty && $0.lowercased() != "vod" && $0.lowercased() != "folder" && seen.insert($0).inserted }
        }

        /// Normalize only provider-declared type tags. Never infer a genre from the title/synopsis.
        private static func mediaType(_ tag: String) -> String? {
            let value = tag.lowercased()
            if ["喜剧", "喜劇", "悲剧", "悲劇", "戏剧", "戲劇", "歌剧", "歌劇", "舞台剧", "舞臺劇"].contains(value) { return nil }
            if value.contains("短剧") || value.contains("短劇") { return "短剧" }
            if value.contains("纪录") || value.contains("紀錄") || value == "documentary" { return "纪录片" }
            if value.contains("动漫") || value.contains("動畫") || value.contains("动画") || value == "anime" { return "动漫" }
            if value.contains("综艺") || value.contains("綜藝") || value == "variety" { return "综艺" }
            if value == "剧集" || value.contains("电视剧") || value.contains("電視劇") || value.hasSuffix("剧") || value.hasSuffix("劇") || value == "tv" || value == "series" { return "剧集" }
            if value.contains("电影") || value.contains("電影") || value.hasSuffix("片") || value == "movie" || value == "film" { return "电影" }
            return nil
        }
    }

    private static func bounded(_ value: String, limit: Int) -> String {
        var units = Array(value.utf16.prefix(limit + 1))
        let truncated = units.count > limit
        if truncated { units.removeLast() }
        if truncated, let last = units.last, (0xD800...0xDBFF).contains(last) { units.removeLast() }
        let text = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text + (truncated ? "…" : "")
    }
}
