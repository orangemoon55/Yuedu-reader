#if os(iOS)
import SwiftUI
import Perception
import CryptoKit
import YingxiaFilmCore

private typealias ModuleCategory = YingxiaFilmCore.Category

private struct ModuleRow: Identifiable {
    let id: String
    let name: String
    var category: ModuleCategory? = nil
    static func categoryKey(_ category: ModuleCategory) -> String {
        "c." + SHA256.hash(data: Data(category.id.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Only visible rails request category previews. At most two first pages at a
/// time, regardless of how many sections a plugin returns. No per-card detail calls.
@MainActor @Perceptible private final class ModulePreviews {
    var videos: [String: [Video]] = [:]
    var failed = Set<String>()
    @PerceptionIgnored private var loading = Set<String>()
    func fetch(_ category: ModuleCategory, client: CatalogClient) async {
        let key = category.id
        guard videos[key] == nil, !failed.contains(key) else { return }
        while loading.count >= 2 || loading.contains(key) {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard !Task.isCancelled, videos[key] == nil, !failed.contains(key) else { return }
        loading.insert(key)
        defer { loading.remove(key) }
        do {
            let filters = client.site.isCatPawOpen ? CategoryFilter.initialChoices(category.filters) : [:]
            let page = try await client.list(category: key, query: "", page: 1, filters: filters)
            try Task.checkCancellation()
            videos[key] = FilmModuleLayout.preview(page.videos)
        } catch { if !Task.isCancelled { failed.insert(key) } }
    }
}

struct FilmModuleBoard: View {
    @Environment(Store.self) private var store
    @Environment(\.isLocalPageActive) private var active
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.localDockVisible) private var rootDockVisible
    @Environment(\.usesLocalDock) private var usesRootDock
    @Environment(\.scenePhase) private var phase
    let site: Site
    let origin: URL
    let jarURL: URL?
    @State private var home = CatalogBrowser(usesInitialFilters: false)
    @State private var previews = ModulePreviews()
    @State private var layout = FilmModuleLayout()
    private struct NetworkPreview: Identifiable, Sendable {
        let brand: TMDBCatalog.Brand
        let artworks: [URL]
        var id: TMDBCatalog.Feed { brand.feed }
    }
    @State private var brands: [NetworkPreview] = []
    private var wantsNetworks: Bool {
        editing || (!layout.removed.contains("networks") && !layout.hidden.contains("networks"))
    }
    @State private var editing = false
    @State private var visible = false
    @State private var copyTarget: ModuleRow?
    @State private var deletion: ModuleRow?
    @State private var copied: String?
    @State private var page = 0
    @State private var brandRevision = 0
    @State private var homeRevision = 0
    @State private var initialized = false
    private var client: CatalogClient { CatalogClient(site: site, origin: origin, jarURL: jarURL) }
    private var sourceName: String { SourceLabel(site.name).title }
    private var ownsControls: Bool { active && visible }
    private var running: Bool { active && visible && phase == .active }
    private func storageKey(for target: Site) -> String {
        let owner = LocalHomeSourceSelection.stableOrigin(target.origin(or: origin).absoluteString)
        let data = Data((owner + "\u{0}" + target.sourceKey).utf8)
        return "film.module.v1." + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private func saved(_ target: Site) -> FilmModuleLayout {
        let data = YingxiaFilmStorage.defaults.data(forKey: storageKey(for: target)) ?? Data()
        return (try? JSONDecoder().decode(FilmModuleLayout.self, from: data)) ?? FilmModuleLayout()
    }
    private func write(_ value: FilmModuleLayout, to target: Site) {
        if let data = try? JSONEncoder().encode(value) { YingxiaFilmStorage.defaults.set(data, forKey: storageKey(for: target)) }
    }
    private var categories: [ModuleCategory] {
        var seen = Set<String>()
        return home.categories.filter { !($0.id.isEmpty || (site.isCatPawOpen && CatPawOpen.isWebsiteCategory($0))) && seen.insert($0.id).inserted }
    }
    private var rows: [ModuleRow] {
        [ModuleRow(id: "resume", name: "继续观看"), ModuleRow(id: "favorites", name: "我的收藏"),
         ModuleRow(id: "updates", name: "最近更新"), ModuleRow(id: "media", name: "我的媒体")]
        + (brands.isEmpty ? [] : [ModuleRow(id: "networks", name: "播出平台")])
        + categories.map { ModuleRow(id: ModuleRow.categoryKey($0), name: $0.name, category: $0) }
    }
    private var ordered: [ModuleRow] {
        let entries = rows
        let all = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return layout.arranged(entries.map(\.id), editing: editing).compactMap { all[$0] }
    }
    private func belongs(_ url: URL, _ key: String) -> Bool {
        key == site.sourceKey && LocalHomeSourceSelection.stableOrigin(url.absoluteString) == LocalHomeSourceSelection.stableOrigin(client.origin.absoluteString)
    }
    private func contents(_ row: ModuleRow) -> [Video] {
        var seen = Set<String>()
        switch row.id {
        case "resume":
            return store.visibleHistory.compactMap { entry -> Video? in
                let v = entry.context
                guard v.readingProgress == nil, belongs(v.origin, v.sourceKey), seen.insert(v.videoID).inserted else { return nil }
                return Video(id: v.videoID, name: v.videoName, poster: v.poster, posterHeaders: v.posterHeaders ?? [:], year: v.year, remarks: v.episodeName)
            }
        case "favorites":
            return store.favorites.titleVideos.compactMap { v -> Video? in
                guard belongs(v.origin, v.sourceKey), seen.insert(v.videoID).inserted else { return nil }
                return Video(id: v.videoID, name: v.videoName, poster: v.poster, posterHeaders: v.posterHeaders, year: v.year)
            }
        case "updates": return home.videos
        default: return row.category.flatMap { previews.videos[$0.id] } ?? []
        }
    }
    private var bannerData: [Video] {
        guard !layout.bannerOff, !editing else { return [] }
        let candidates = rows.first(where: { $0.id == layout.banner }).map(contents) ?? []
        let titles = candidates.filter { $0.action == nil && !$0.isFolder && $0.poster != nil }
        return Array(titles.prefix(10))
    }
    var body: some View {
        WithPerceptionTracking {
            GeometryReader { geo in
                if geo.size.width.isFinite, geo.size.height.isFinite, geo.size.width > 0, geo.size.height > 0 {
                    WithPerceptionTracking { board(width: geo.size.width, height: geo.size.height) }
                }
            }
            .background { FilmBoardBackground() }
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .overlay(alignment: .bottom) {
                if ownsControls && !editing && (!usesRootDock || !rootDockVisible) {
                    floatingControls.transition(.identity)
                }
            }
            .preference(key: FilmModuleChromeKey.self, value: active && visible)
            .onAppear { if !initialized { layout = saved(site); initialized = true }; visible = true }
            .onDisappear { visible = false; home.cancel() }
            .appOnChange(of: layout) { _, value in if initialized { write(value, to: site) } }
            .task(id: running ? homeRevision : -1) {
                guard running, !home.loaded else { return }
                await home.load(.home, client: client)
            }
            .task(id: running && home.loaded && !layout.bannerOff ? layout.banner : "") {
                guard running, !layout.bannerOff, let category = rows.first(where: { $0.id == layout.banner })?.category else { return }
                await previews.fetch(category, client: client)
            }
            // The optional row cannot own its own fetch: no data means no row.
            .task(id: running && wantsNetworks ? brandRevision : -1) {
                guard running, wantsNetworks, brands.isEmpty else { return }
                await loadNetworks(revision: brandRevision)
            }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in
                brands = []; brandRevision += 1
            }
            .confirmationDialog("从看板删除此栏目？可在编辑页恢复，不会删除原始内容。", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), presenting: deletion) { row in
                Button("删除“\(row.name)”", role: .destructive) { layout.remove(row.id) }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $copyTarget) { row in WithPerceptionTracking { copySheet(row) } }
            .accessibilityIdentifier("film.module.board")
        }
    }
    private func board(width: CGFloat, height: CGFloat) -> some View {
        let data = bannerData
        let heroHeight = min(width * 1.51, max(350, height * 0.78))
        let items = ordered
        let first = data.isEmpty ? nil : items.first { $0.category != nil || !contents($0).isEmpty || $0.id == "media" || $0.id == "networks" }?.id
        let autoplay = running && !reduceMotion && store.playing == nil
        return VStack(spacing: 0) {
            if ownsControls { moduleHeader }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: editing ? 38 : 26) {
                        if editing { editor.frame(width: width, height: max(350, height * 0.57)).id("top") }
                        else if !data.isEmpty {
                            FilmModuleHero(videos: data, client: client, page: $page,
                                running: autoplay, width: width, height: heroHeight)
                                .id("top")
                        }
                        if home.busy || !home.loaded {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                        } else if home.error != nil {
                            Button { reload() } label: { Label("站点加载失败，重新加载", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 90) }
                        }
                        ForEach(items) { row in
                            WithPerceptionTracking {
                                section(row, width: width, items: items, tinted: first == row.id)
                            }
                        }
                        if editing {
                            Button("恢复默认布局") { layout = FilmModuleLayout() }.frame(maxWidth: .infinity, minHeight: 44)
                        } else if items.isEmpty {
                            Button("编辑栏目") { editing = true }.frame(maxWidth: .infinity, minHeight: 88)
                        }
                    }
                    .padding(.top, data.isEmpty ? 14 : 0).padding(.bottom, 112)
                    .frame(width: width, alignment: .topLeading)
                    .background(alignment: .top) {
                        if !data.isEmpty, !editing {
                            let index = min(max(page, 0), data.count - 1)
                            PosterImage(url: data[index].poster, headers: data[index].posterHeaders)
                                .frame(width: width, height: heroHeight + 285).clipped().blur(radius: 42)
                                .overlay(Color.black.opacity(0.36))
                                .mask(LinearGradient(stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                                .allowsHitTesting(false)
                        }
                    }
                }
                .clipped()
                .appOnChange(of: editing) { _, value in if value || !data.isEmpty { reader.scrollTo("top", anchor: .top) } }
                .refreshable { await refresh() }
            }

        }
    }
    // A logo alone does not imply that the destination has a catalogue.
    // Probe at most two first pages concurrently, in catalogue order. Reuse
    // their art in the cards instead of issuing a second series of requests.
    private static func preview(_ brand: TMDBCatalog.Brand) async -> NetworkPreview? {
        guard !Task.isCancelled else { return nil }
        let filter = brand.feed.brandFilter
        guard let page = try? await TMDBCatalog.search(page: 1, filter: filter),
              !Task.isCancelled, page.page == 1 else { return nil }
        let entries = page.items.filter { item in
            item.id > 0 && !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                (filter.kind == .tv ? item.mediaType == .tv : item.mediaType == .movie)
        }
        guard !entries.isEmpty else { return nil }
        var seen = Set<URL>()
        let art = entries.compactMap { $0.poster ?? $0.backdrop }.filter { seen.insert($0).inserted }
        return NetworkPreview(brand: brand, artworks: Array(art.prefix(2)))
    }
    private func loadNetworks(revision: Int) async {
        let owner = TMDBServiceSettings.identity
        guard let collection = try? await TMDBCatalog.collections(),
              !Task.isCancelled, revision == brandRevision, owner == TMDBServiceSettings.identity else { return }
        let supported: Set<TMDBCatalog.Feed> = [.netflix, .disney, .appleTV, .hbo, .warner, .universal, .paramount, .sony]
        var seen = Set<TMDBCatalog.Feed>()
        let candidates = collection.networks.filter {
            supported.contains($0.feed) && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0.feed).inserted
        }
        var verified: [NetworkPreview] = []
        for i in stride(from: 0, to: candidates.count, by: 2) {
            guard !Task.isCancelled, revision == brandRevision, owner == TMDBServiceSettings.identity else { return }
            async let first = Self.preview(candidates[i])
            var second: NetworkPreview?
            if i + 1 < candidates.count {
                second = await Self.preview(candidates[i + 1])
            }
            let firstResult = await first
            if let result = firstResult { verified.append(result) }
            if let result = second { verified.append(result) }
        }
        guard !Task.isCancelled, running, wantsNetworks, revision == brandRevision,
              owner == TMDBServiceSettings.identity else { return }
        brands = verified
    }
    private func reload() {
        brands = []; brandRevision += 1
        home = CatalogBrowser(usesInitialFilters: false); previews = ModulePreviews(); homeRevision += 1; page = 0
    }
    private func refresh() async {
        guard running else { return }
        previews = ModulePreviews(); page = 0; brands = []; brandRevision += 1
        await home.load(.home, client: client)
        if !Task.isCancelled { homeRevision += 1 }
    }
    @ViewBuilder private func section(_ row: ModuleRow, width: CGFloat, items: [ModuleRow], tinted: Bool) -> some View {
        let videos = contents(row)
        let pending = row.category.map { previews.videos[$0.id] == nil } ?? false
        let hasContent = !videos.isEmpty || pending || (row.id == "media" && !categories.isEmpty) || (row.id == "networks" && !brands.isEmpty)
        if editing || hasContent {
            VStack(alignment: .leading, spacing: 9) {
                if !editing && (row.category != nil || !videos.isEmpty) {
                    RouteLink { FilmModuleGrid(client: client, title: row.name, category: row.category, initial: videos) } label: {
                        HStack {
                            Text(row.name).font(.headline).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                        }.padding(.horizontal, 16).frame(minHeight: 30).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                } else { Text(row.name).font(.headline).padding(.horizontal, 16) }
                if row.id == "media" && !categories.isEmpty { mediaShelf(width: width) }
                else if row.id == "networks" { networks(width: width) }
                else if let category = row.category, pending {
                    if previews.failed.contains(category.id) {
                        Button { previews.failed.remove(category.id) } label: { Label("重新加载", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 90) }
                    } else {
                        placeholders(width: width).task(id: running ? homeRevision : -1) {
                            if running { await previews.fetch(category, client: client) }
                        }
                    }
                } else if videos.isEmpty { emptyShelf }
                else {
                    let wide = row.id == "updates" || row.id == "resume"
                    let size = wide ? min(246, width * 0.405) : min(154, width * 0.264)
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(Array(videos.prefix(18))) { video in
                                FilmModuleLink(video: video, client: client) { FilmModuleTile(video: video, width: size, wide: wide) }
                            }
                        }.padding(.horizontal, 16)
                    }.scrollIndicators(.hidden)
                }
                if editing { actions(row, items: items) }
            }
            .foregroundStyle(tinted ? Color.white : Color.primary)
            .opacity(editing && layout.hidden.contains(row.id) ? 0.55 : 1)
            .padding(.horizontal, editing ? 12 : 0)
        }
    }
    private var emptyShelf: some View {
        VStack(spacing: 10) {
            Image(systemName: "questionmark.square.dashed").font(.largeTitle)
            Text("没有内容").font(.caption)
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
    }
    private func placeholders(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 12).fill(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.58)).frame(width: min(154, width * 0.264), height: min(231, width * 0.396))
            }
        }.padding(.horizontal, 16).overlay { ProgressView() }
    }
    private func mediaShelf(width: CGFloat) -> some View {
        let size = min(width * 0.685, 344)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(categories) { category in
                    WithPerceptionTracking {
                        let videos = previews.videos[category.id] ?? []
                        RouteLink { FilmModuleGrid(client: client, title: category.name, category: category, initial: videos) } label: {
                            ZStack(alignment: .bottomLeading) {
                                if let image = videos.first(where: { $0.poster != nil }) {
                                    PosterImage(url: image.poster, headers: image.posterHeaders).frame(width: size, height: size * 0.55).clipped()
                                } else { Color.indigo.opacity(0.42) }
                                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                                Text(category.name).font(.title2.bold()).foregroundStyle(.white).lineLimit(1).padding(14)
                            }.frame(width: size, height: size * 0.55).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                        }.buttonStyle(.plain)
                        .task(id: running ? homeRevision : -1) { if running { await previews.fetch(category, client: client) } }
                    }
                }
            }.padding(.horizontal, 16)
        }.scrollIndicators(.hidden)
    }
    private func networks(width: CGFloat) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(brands) { preview in
                    let brand = preview.brand
                    RouteLink { DiscoverBrowseView(title: brand.name, filter: brand.feed.brandFilter, logo: brand.logo) } label: {
                        FilmModuleNetwork(brand: brand, width: min(width * 0.685, 344), artworks: preview.artworks)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 16)
        }.scrollIndicators(.hidden)
    }
    private func badge(_ size: CGFloat) -> some View {
        Group {
            if let symbol = layout.symbol {
                Image(systemName: symbol).resizable().scaledToFit().foregroundStyle(.green).frame(width: size, height: size)
            } else { SourceIcon(site: site, label: SourceLabel(site.name), size: size) }
        }
    }
    // Page-owned, not contributed to the NavigationStack toolbar by retained pages.
    private var moduleHeader: some View {
        HStack(spacing: 12) {
            Text(sourceName).font(.headline).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            Button {
                editing.toggle(); page = 0
            } label: {
                Group {
                    if editing { Text("完成").fontWeight(.semibold) }
                    else { Image(systemName: "slider.horizontal.3").font(.headline) }
                }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(editing ? "完成" : "编辑栏目")
                .accessibilityIdentifier("film.module.edit")
        }.padding(.leading, 16).padding(.trailing, 8)
            .background(Color(uiColor: .systemGroupedBackground))
    }
    private var floatingControls: some View {
        HStack {
            Menu {
                RouteLink { SiteView(site: site, origin: origin, jarURL: jarURL) } label: { Label("站点分类与设置", systemImage: "square.grid.2x2") }
                Button { editing = true } label: { Label("编辑栏目", systemImage: "slider.horizontal.3") }
                Button(action: reload) { Label("重新加载", systemImage: "arrow.clockwise") }
            } label: {
                HStack(spacing: 8) {
                    badge(29).frame(width: 29, height: 29).clipShape(Circle())
                    Text(sourceName).font(.subheadline.bold()).lineLimit(1)
                }.padding(.leading, 9).padding(.trailing, 15).frame(height: 46).background(.regularMaterial, in: Capsule()).clipShape(Capsule())
            }.accessibilityIdentifier("film.module.source")
            Spacer(minLength: 12)
            RouteLink { FilmModuleGrid(client: client, title: "", category: nil, initial: [], searching: true) } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 21, weight: .bold)).frame(width: 46, height: 46).background(.regularMaterial, in: Circle()).clipShape(Circle())
            }.fixedSize().layoutPriority(1).accessibilityLabel("搜索当前站点").accessibilityIdentifier("film.module.search")
        }.buttonStyle(.plain).tint(.primary).padding(.horizontal, 16).padding(.bottom, 6)
    }
    private var editor: some View {
        VStack(spacing: 18) {
            Menu {
                Button("站点默认图标") { layout.symbol = nil }
                ForEach(["play.diamond.fill", "film.fill", "sparkles.tv.fill", "play.rectangle.fill"], id: \.self) { symbol in
                    Button { layout.symbol = symbol } label: { Image(systemName: symbol) }
                }
            } label: {
                badge(58).overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill").font(.caption).padding(4).background(.thinMaterial, in: Circle())
                }
            }.accessibilityLabel("选择站点图标")
            Text(sourceName).font(.headline)
            Menu {
                ForEach(rows.filter { !["media", "networks"].contains($0.id) && !layout.removed.contains($0.id) }) { row in
                    Button { layout.selectBanner(row.id); page = 0 } label: {
                        if !layout.bannerOff && layout.banner == row.id { Label(row.name, systemImage: "checkmark") }
                        else { Text(row.name) }
                    }
                }
            } label: { Text("选择轮播数据").font(.headline).frame(minHeight: 44) }
            Button(layout.bannerOff ? "开启轮播图" : "关闭轮播图") {
                if layout.bannerOff { layout.selectBanner(layout.removed.contains(layout.banner) ? "updates" : layout.banner) }
                else { layout.bannerOff = true }
            }.frame(minHeight: 44).foregroundStyle(.secondary)
            if !layout.removed.isEmpty {
                Menu("恢复已删除栏目") {
                    ForEach(rows.filter { layout.removed.contains($0.id) }) { row in
                        Button(row.name) { layout.removed.remove(row.id) }
                    }
                }
            }
            if let copied { Text(copied).font(.footnote).foregroundStyle(.secondary) }
        }.tint(.primary)
    }
    private func actions(_ row: ModuleRow, items: [ModuleRow]) -> some View {
        let hidden = layout.hidden.contains(row.id)
        return ScrollView(.horizontal) {
            HStack(spacing: 15) {
                Button { layout.toggle(row.id) } label: { Label(hidden ? "显示" : "隐藏", systemImage: hidden ? "eye" : "eye.slash") }
                Button { layout.move(row.id, step: -1, within: rows.map(\.id)) } label: { Label("上移", systemImage: "arrow.up") }.disabled(items.first?.id == row.id)
                Button { layout.move(row.id, step: 1, within: rows.map(\.id)) } label: { Label("下移", systemImage: "arrow.down") }.disabled(items.last?.id == row.id)
                Button("复制到") { copyTarget = row }
                Button(role: .destructive) { deletion = row } label: { Label("删除", systemImage: "trash").foregroundStyle(.red) }
            }.font(.system(size: 13)).frame(minHeight: 44).padding(.horizontal, 14)
        }.scrollIndicators(.hidden).foregroundStyle(.secondary).padding(.horizontal, 14)
    }
    private func copySheet(_ row: ModuleRow) -> some View {
        NavigationStack {
            WithPerceptionTracking {
                List {
                    Section("只复制栏目位置和显示设置；目标站点须有对应分类。") {
                        if let config = store.subscription {
                            ForEach(store.homeSourceSites(config).filter { $0.id != site.id }) { target in
                                Button(SourceLabel(target.name).title) {
                                    var targetLayout = saved(target)
                                    var source = layout
                                    source.order = ordered.map(\.id)
                                    if targetLayout.order.isEmpty { targetLayout.order = FilmModuleLayout.fixed }
                                    targetLayout.copyRow(row.id, from: source)
                                    write(targetLayout, to: target)
                                    copied = "已复制到 " + SourceLabel(target.name).title
                                    copyTarget = nil
                                }
                            }
                        }
                    }
                }
                .navigationTitle("复制到").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { copyTarget = nil } } }
            }
        }
    }
}
#endif
