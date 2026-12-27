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
    let movie: Bool?
    let width: CGFloat
    var episodeChoice: FilmEpisodeChoice? = nil
    var initialSource: LocalFilmSourceOption? = nil
    var bridge: FilmPlaybackBridge? = nil
    var hint: MediaMetadataHint? = nil
    @State private var search = SearchModel()
    @State private var cards: [LocalFilmSearchCard] = []
    @State private var selectedID: String?
    @State private var loadedScope: ResourceScope?
    private enum RefreshStage { case allSites, retryFailures }
    @State private var refreshStage: RefreshStage?
    private struct Publication: Equatable {
        let revision: UInt64
        let busy: Bool
    }
    private var refreshing: Bool { search.busy || refreshStage != nil || loadedScope != scope }

    /// Value identity includes the real source members, not only the merged
    /// timestamp (removing a non-newest document need not change that timestamp).
    private struct ResourceScope: Equatable {
        let title: String
        let year: String?
        let movie: Bool?
        let seedID: String?
        let active: Bool
        let origin: URL?
        let importedAt: Date?
        let sites: [Site]
        let jarURL: URL?
        let hiddenRevision: Int
        let provenance: [String]
    }
    private var scope: ResourceScope {
        let config = store.subscription
        return ResourceScope(title: title, year: year, movie: movie, seedID: initialSource?.id, active: pageActive,
                             origin: config?.origin, importedAt: config?.importedAt,
                             sites: config?.sites ?? [], jarURL: config?.spiderURL,
                             hiddenRevision: store.hiddenSources.revision,
                             provenance: (config?.sites ?? []).map { site in
                                 "\(site.id)|\(site.provenance?.origin.absoluteString ?? "")|\(site.provenance?.spider?.absoluteString ?? "")"
                             })
    }
    private var options: [LocalFilmSourceOption] {
        guard let config = store.subscription, loadedScope == scope else { return [] }
        let currentSites = Dictionary(config.sites.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var available: [LocalFilmSourceOption] = []
        // A clicked playable site stays first even if it cannot itself be searched.
        if let seed = initialSource, let site = currentSites[seed.site.id], site == seed.site,
           site.provenance == seed.site.provenance, site.origin(or: config.origin) == seed.origin,
           !store.hiddenSources.contains(site, origin: config.origin) {
            available.append(LocalFilmSourceOption(id: seed.id, video: seed.video, site: site,
                                                   origin: config.origin, jarURL: config.spiderURL))
        }
        let seedID = available.first?.id
        available += cards.flatMap { $0.group.resources }.compactMap {
            guard let currentSite = currentSites[$0.site.id], currentSite == $0.site,
                  $0.id != seedID, (currentSite.raw["indexs"]?.int ?? 0) != 1,
                  !store.hiddenSources.contains(currentSite, origin: config.origin),
                  currentSite.provenance == $0.site.provenance else { return nil }
            return LocalFilmSourceOption(id: $0.id, video: $0.video, site: $0.site,
                                         origin: config.origin, jarURL: config.spiderURL)
        }
        return available
    }
    private var selected: LocalFilmSourceOption? {
        options.first { $0.id == selectedID }
    }

    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                if store.subscription == nil {
                    Text("添加站点后可搜索此作品的播放资源。").font(.footnote).foregroundStyle(.secondary)
                } else if let selected {
                    VideoDetailView(video: selected.video, client: selected.client,
                                    metadataHint: hint, autoPlayOnOpen: false, embeddedResourcesOnly: true,
                                    catalogChoice: episodeChoice, playbackBridge: bridge,
                                    resourcesRefreshing: refreshing, onRefreshResources: refreshResources)
                        .id(selected.id)
                    LocalFilmResourcesView(options: options, selectedID: selected.id,
                                           width: width, selectResource: { selectedID = $0 },
                                           showsHeading: false)
                } else {
                    LocalCatalogEpisodeToolbar(count: nil, reversed: .constant(false), list: .constant(false),
                                               refreshing: refreshing, refresh: refreshResources)
                    Text(refreshing ? "正在搜索片源…" : "当前站点未找到同名片源，可重试，或使用下方盘搜查找网盘资源。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .task(id: scope) {
                guard !Task.isCancelled else { return }
                refreshStage = nil
                guard pageActive else { search.suspend(); return }
                beginSearch()
            }
            .task(id: Publication(revision: search.publicationRevision, busy: search.busy)) {
                let requestedScope = scope
                guard !Task.isCancelled, pageActive, loadedScope == requestedScope else { return }
                // Keep the selected source and pills mounted through partial refreshes.
                // Observe the revision as well as busy: an all-paused search never goes busy.
                if refreshStage != nil {
                    guard !search.busy else { return }
                    if refreshStage == .allSites, let config = store.subscription,
                       !search.failures.isEmpty || !search.paused.isEmpty {
                        refreshStage = .retryFailures
                        search.resume(config: config, retryFailures: true)
                        guard !search.busy else { return }
                    }
                }
                let revision = search.publicationRevision
                let items = search.items, title = title, year = year, movie = movie
                // A transient failure is not a deletion. Only retain hits from this
                // same scope; options still validates current provenance and visibility.
                let failed = Set(search.failures.map(\.id))
                let previous = failed.isEmpty ? [] : cards
                let work = Task.detached(priority: .utility) {
                    let wanted = Self.key(title)
                    let retained = previous.flatMap { $0.group.resources }.filter { failed.contains($0.site.id) }
                    let matching = (items + retained).filter { item in
                        guard Self.key(item.video.name) == wanted, item.video.action == nil, !item.video.isFolder else { return false }
                        if let year, let actual = item.video.year, !actual.isEmpty, actual != year { return false }
                        if let movie = movie, Self.conflictsWithMediaType(item.video.category, movie: movie) { return false }
                        return true
                    }
                    return LocalFilmSearchPresentation.build(items: matching, filters: LocalFilmSearchFilters()).cards
                }
                let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, requestedScope == scope, loadedScope == requestedScope,
                      revision == search.publicationRevision else { return }
                refreshStage = nil
                cards = result
                let ids = options.map(\.id)
                // Freeze the first selection. A higher-ranked site answering late
                // must not tear down the detail currently resolving a file.
                if selectedID == nil || !ids.contains(selectedID ?? "") { selectedID = ids.first }
            }
            .onDisappear { refreshStage = nil; search.suspend() }
            .accessibilityIdentifier("discover.playback.resources")
        }
    }

    private func refreshResources() {
        guard pageActive, !refreshing, store.subscription != nil else { return }
        refreshStage = .allSites
        // This view owns this SearchModel. Bypass its five-minute cache only
        // on explicit refresh, without touching the shared search or sources.
        search.reset()
        beginSearch()
    }

    private func beginSearch() {
        guard pageActive else { return }
        let currentScope = scope
        if loadedScope != currentScope { cards = []; selectedID = initialSource?.id }
        loadedScope = currentScope
        let owner = store
        search.currentCatalog = { [weak owner] in owner?.subscription }
        guard let config = store.subscription else { search.reset(); cards = []; selectedID = nil; return }
        search.search(title, config: config) { [hidden = store.hiddenSources] site in
            (site.raw["indexs"]?.int ?? 0) == 1 || hidden.contains(site, origin: config.origin)
        }
        search.selectedSource = nil
        search.selectGroup(nil)
    }
    nonisolated private static func conflictsWithMediaType(_ category: String?, movie: Bool) -> Bool {
        // Source metadata is external; cap scalar count before splitting to bound allocations.
        let bounded = String((category ?? "").unicodeScalars.prefix(512))
        let parts = bounded.components(separatedBy: CharacterSet(charactersIn: ",，、/／;；|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let movies: Set<String> = ["movie", "film", "电影", "電影"]
        let series: Set<String> = ["tv", "series", "剧集", "劇集", "电视剧", "電視劇", "番剧", "番劇"]
        return movie ? parts.contains { series.contains($0) } : parts.contains { movies.contains($0) }
    }

    nonisolated private static func key(_ title: String) -> String {
        title.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
#endif
