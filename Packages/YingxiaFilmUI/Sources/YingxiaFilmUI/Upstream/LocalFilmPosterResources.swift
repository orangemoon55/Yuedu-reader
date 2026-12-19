#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// A metadata poster owns an independent source search. Its results stay here;
/// selecting a hit loads actual flags/files through that hit's CatalogClient.
struct LocalFilmPosterResources: View {
    @Environment(Store.self) private var store
    @Environment(\.isLocalPageActive) private var pageActive
    let title: String
    let year: String?
    let movie: Bool
    let width: CGFloat
    @State private var search = SearchModel()
    @State private var cards: [LocalFilmSearchCard] = []
    @State private var selectedID: String?
    @State private var loadedScope: ResourceScope?

    /// Value identity includes the real source members, not only the merged
    /// timestamp (removing a non-newest document need not change that timestamp).
    private struct ResourceScope: Equatable {
        let title: String
        let year: String?
        let movie: Bool
        let active: Bool
        let origin: URL?
        let importedAt: Date?
        let sites: [Site]
        let jarURL: URL?
    }
    private var scope: ResourceScope {
        let config = store.subscription
        return ResourceScope(title: title, year: year, movie: movie, active: pageActive,
                             origin: config?.origin, importedAt: config?.importedAt,
                             sites: config?.sites ?? [], jarURL: config?.spiderURL)
    }
    private var options: [LocalFilmSourceOption] {
        guard let config = store.subscription, loadedScope == scope else { return [] }
        let currentSites = Dictionary(config.sites.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return cards.flatMap { $0.group.resources }.compactMap {
            guard currentSites[$0.site.id] == $0.site else { return nil }
            return LocalFilmSourceOption(id: $0.id, video: $0.video, site: $0.site,
                                         origin: config.origin, jarURL: config.spiderURL)
        }
    }
    private var sites: [LocalFilmSiteOption] {
        var order: [String] = [], names: [String: String] = [:], counts: [String: Int] = [:]
        for option in options {
            if counts[option.site.id] == nil { order.append(option.site.id); names[option.site.id] = option.label }
            counts[option.site.id, default: 0] += 1
        }
        return order.map { LocalFilmSiteOption(id: $0, name: names[$0] ?? $0, count: counts[$0] ?? 0) }
    }
    private var selected: LocalFilmSourceOption? {
        options.first { $0.id == selectedID }
    }

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("播放资源").font(.title3.weight(.bold))
                    Spacer()
                    if search.busy { ProgressView().controlSize(.small) }
                    Text("\(search.completed)/\(search.total)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if store.subscription == nil {
                    Text("添加站点后可搜索此作品的播放资源。").font(.footnote).foregroundStyle(.secondary)
                } else if let selected {
                    LocalFilmResourcesView(options: options, sites: sites, selectedID: selected.id,
                                           width: width,
                                           selectResource: { selectedID = $0 }, selectSite: { id in
                        selectedID = options.first { $0.site.id == id }?.id
                    })
                    VideoDetailView(video: selected.video, client: selected.client,
                                    autoPlayOnOpen: false, embeddedResourcesOnly: true)
                        .id(selected.id)
                } else if !search.busy {
                    Text("当前站点未找到同名作品资源，可重试或使用全局搜索。").font(.footnote).foregroundStyle(.secondary)
                }
                if store.subscription != nil {
                    HStack(spacing: 16) {
                        if search.busy {
                            Button("停止搜索") { search.stop() }
                        } else {
                            Button("重新搜索") { beginSearch() }
                        }
                        if !search.failures.isEmpty || !search.paused.isEmpty {
                            Button("重试失败站点") {
                                if let config = store.subscription { search.resume(config: config, retryFailures: true) }
                            }.disabled(search.busy)
                        }
                    }.font(.subheadline).frame(minHeight: 44)
                }
            }
            .task(id: scope) {
                guard pageActive else { search.suspend(); return }
                beginSearch()
            }
            .task(id: search.publicationRevision) {
                let requestedScope = scope
                let items = search.items, title = title, year = year, movie = movie
                let work = Task.detached(priority: .utility) {
                    let wanted = Self.key(title)
                    let matching = items.filter { item in
                        guard Self.key(item.video.name) == wanted, item.video.action == nil, !item.video.isFolder else { return false }
                        if let year, let actual = item.video.year, !actual.isEmpty, actual != year { return false }
                        let kind = (item.video.category ?? "").lowercased()
                        if movie && ["tv", "series", "剧集", "电视剧", "電視劇"].contains(kind) { return false }
                        if !movie && ["movie", "film", "电影", "電影"].contains(kind) { return false }
                        return true
                    }
                    return LocalFilmSearchPresentation.build(items: matching, filters: LocalFilmSearchFilters()).cards
                }
                let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, requestedScope == scope, loadedScope == requestedScope else { return }
                let ids = result.flatMap { $0.group.resources }.map(\.id)
                cards = result
                // Freeze the first selection. A higher-ranked site answering late
                // must not tear down the detail currently resolving a file.
                if selectedID == nil || !ids.contains(selectedID ?? "") { selectedID = ids.first }
            }
            .onDisappear { search.suspend() }
            .accessibilityIdentifier("discover.playback.resources")
        }
    }

    private func beginSearch() {
        guard pageActive else { return }
        let currentScope = scope
        if loadedScope != currentScope { cards = []; selectedID = nil }
        loadedScope = currentScope
        let owner = store
        search.currentCatalog = { [weak owner] in owner?.subscription }
        guard let config = store.subscription else { search.reset(); cards = []; selectedID = nil; return }
        search.search(title, config: config) { [hidden = store.hiddenSources] site in
            hidden.contains(site, origin: config.origin)
        }
        search.selectedSource = nil
        search.selectGroup(nil)
    }
    nonisolated private static func key(_ title: String) -> String {
        title.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
#endif
