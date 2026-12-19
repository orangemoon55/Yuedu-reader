import Combine
import SwiftUI

/// 发现页：玻璃搜索栏/筛选 + 来源分类条浮在内容上，下方按来源横滑翻页（红果 / 黄果 / AI剧 / 已开启的长视频站 / 频道），
/// 分类条联动（选中项自动滚到居中、指示条跟随）。每页：二级榜单选择 → 竖海报 hero → 真实榜单分段。
/// 横滑冲突：hero 轮播区域内的横滑归轮播；其它区域横滑翻来源页；首页是根页面，没有系统侧滑返回。
struct HomeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var gate = SourceGate.shared
    @ObservedObject private var pluginStore = PluginStore.shared
    @ObservedObject private var cmsStore = CMSStore.shared
    @State private var pager: HomePagerState<HomeSource>
    @State private var subs: [HomeSource: HomeTab]
    private var source: HomeSource { pager.selection ?? .discoverEmpty }
    private var sources: [HomeSource] { pager.pages }
    /// Cached: building it walks every site, plugin and 采集站, and it used to run several times per body.
    @State private var topEntries: [HomeTopEntry] = HomeSource.topBarEntries
    @State private var editingFolder: HomeFolder? = nil
    @State private var creatingFolderSeedKey: String? = nil
    @State private var showNewFolderSheet = false
    @State private var renamingSource: HomeSource? = nil
    @State private var aliasDraft = ""
    @State private var pushSearchFolderID: String? = nil
    @State private var homeToast: String? = nil
    /// Lazy page mounting: only build the active page, its immediate ±1 swipe neighbors, and previously visited pages
    /// so jumping across tabs or installing a new plugin never instantiates all intermediate pages on the main thread.
    @State private var visited: Set<HomeSource>
    @State private var scrolled: [HomeSource: Bool] = [:]
    @State private var headerSpan: VSpan?
    @State private var safeSpan: VSpan?
    @State private var showChannels = false
    @State private var novelSearching = false
    @State private var reorderingSources = false
    @State private var draggingSourceRow = false
    @State private var channelFilter = "全部"
    @State private var expandedChannelBuckets: Set<String> = []
    @State private var didInitChannelBuckets = false
    @State private var featuresBucketExpanded = false
    @AppStorage("stv.onboarding.done") private var onboardingDone = false
    @State private var showOnboarding = false
    @State private var pushOnboardingPlugins = false
    @State private var pushOnboardingWebDAV = false
    @Environment(\.layoutMetrics) private var layout
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.railLeadingInset) private var railInset
    @Environment(\.rootTabActive) private var rootTabActive
    private var rest: VSpan? {
        guard let h = headerSpan, let s = safeSpan else { return nil }
        return VSpan(top: h.bottom, bottom: s.bottom)
    }
    private var bottomInset: CGFloat { safeSpan?.inset ?? GlassTabBar.clearance + 34 }
    /// Home-indicator part of the bottom safe area; the rest is the floating tab bar (none next to the iPad rail).
    private var indicator: CGFloat { bottomInset >= GlassTabBar.clearance ? bottomInset - GlassTabBar.clearance : bottomInset }
    private var pinned: Bool { scrolled[source] ?? false }
    private var sourceRevisionToken: String {
        "\(gate.revision)-\(pluginStore.revision)-\(cmsStore.revision)"
    }

    init() {
        let e = ProcessInfo.processInfo.environment["STV_HOME_TAB"] ?? ""
        let initialSources = HomeSource.all
        var src = initialSources.first ?? .discoverEmpty, sub: [HomeSource: HomeTab] = [:]
        if e == "actorRank" { src = .hongguo; sub[.hongguo] = .actorRank }
        #if DEBUG
        if let s = DramaSource(rawValue: e), s.isLongVideo { src = .site(s) }
        if e == "huangguo" { src = .huangguo }
        if e == "ai" { src = .ai }
        #endif
        let initialPager = HomePagerState(pages: initialSources, selection: src)
        _pager = State(initialValue: initialPager)
        _subs = State(initialValue: sub)
        _visited = State(initialValue: Set(initialPager.selection.map { [$0] } ?? []))
    }

    private func shouldMount(_ s: HomeSource) -> Bool {
        visited.contains(s) || pager.isNeighbor(s)
    }

    private func pageCell(_ s: HomeSource) -> some View {
        let firstMediaSource = sources.first {
            switch $0 { case .hongguo, .huangguo, .ai, .site: return true; default: return false }
        }
        return HomePageSlot(
            source: s,
            mounted: shouldMount(s),
            isPrimary: s == firstMediaSource,
            tab: Binding(get: { subs[s] ?? s.subs.first ?? .hongguo(.all) }, set: { subs[s] = $0 })
        )
        .environment(\.homeHeader, HomeHeader(active: true, pageVisible: rootTabActive && s == source, rest: rest, pagerTop: safeSpan?.top ?? 0, tabBar: bottomInset - indicator, onScrolled: { v in
            guard s == source else { return }
            if scrolled[s] != v { scrolled[s] = v }
        }))
    }

    private struct HomePagerLayoutID: Hashable {
        let revision: UInt64
        let width: CGFloat
        let height: CGFloat
    }

    @ViewBuilder
    private var pagerContent: some View {
        if #available(iOS 17.0, *) {
            GeometryReader { geo in
                let revision = pager.revision
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            // ForEach and scrollPosition use the SAME private ID type, not feed/category Strings.
                            ForEach(pager.pageIDs) { pageID in
                                ZStack {
                                    pageCell(pageID.page)
                                        // The outer target is the page shell, never a nested feed/hero layout.
                                        .scrollTargetLayout(isEnabled: false)
                                }
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .id(pageID)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, 0, for: .scrollContent)
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: Binding(
                        get: { pager.position },
                        set: { receivePagePosition($0, revision: revision) }
                    ), anchor: .leading)
                    .scrollIndicators(.hidden)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    // Observe only intent; do not replace the native pan or a nested carousel's gesture.
                    .simultaneousGesture(DragGesture().onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height), pager.pendingSelection != nil {
                            pager.beginUserInteraction()
                        }
                    })
                    .task(id: HomePagerLayoutID(revision: revision, width: geo.size.width, height: geo.size.height)) {
                        guard geo.size.width > 0, geo.size.height > 0 else { return }
                        // Re-anchor after layout on rotation/reorder/removal, including an unchanged selected ID.
                        // No identity reset: visited pages and per-source state keep their stable identities.
                        var transaction = Transaction(animation: nil)
                        transaction.disablesAnimations = true
                        let command = pager.commandSerial &+ 1
                        transaction.addAnimationCompletion(criteria: .removed) { pager.finishCommand(command) }
                        withTransaction(transaction) {
                            if let target = pager.reanchor() { proxy.scrollTo(target, anchor: .leading) }
                        }
                    }
                }
            }
        } else {
            TabView(selection: Binding(get: { source }, set: { selectSource($0) })) {
                ForEach(sources) { s in
                    pageCell(s)
                        .tag(s)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .id(sources.map(\.key).joined(separator: "|"))
        }
    }

    var body: some View {
        pagerContent
        // Pages run under the floating tab bar and dissolve behind its lower edge. The pager stops at the home indicator:
        // iOS 26 centres pages in the UIKit safe region, so overlapping the indicator lifts every page by half its inset.
        .overlay(alignment: .bottom) {
            if bottomInset > indicator {
                LinearGradient(colors: [STVTheme.bg.opacity(0), STVTheme.bg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 36).allowsHitTesting(false)
            }
        }
        .padding(.bottom, indicator)
        .ignoresSafeArea(.container, edges: .bottom)
        .background { SpanReader(span: $safeSpan).ignoresSafeArea(.keyboard) }
        .overlay(alignment: .top) { header }
        .dsAmbient(visible: !pinned)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showChannels, onDismiss: { reorderingSources = false; draggingSourceRow = false }) { channelPanel }
        .sheet(item: $editingFolder) { f in
            HomeFolderEditorSheet(initialFolder: f, allSources: HomeSource.allManageable) { saved in
                gate.updateFolder(saved)
                refreshSources()
            } onDissolve: {
                gate.dissolveFolder(f.id)
                refreshSources()
            }
        }
        .sheet(isPresented: $showNewFolderSheet) {
            HomeFolderEditorSheet(
                initialFolder: nil,
                seedSourceKey: creatingFolderSeedKey,
                allSources: HomeSource.allManageable
            ) { created in
                let f = gate.createFolder(
                    name: created.name,
                    icon: created.icon,
                    sourceKeys: created.sourceKeys,
                    locked: created.locked,
                    insertNearKey: creatingFolderSeedKey
                )
                refreshSources()
                if let firstKey = f.sourceKeys.first, let target = sources.first(where: { $0.key == firstKey }) {
                    selectSource(target)
                }
            }
        }
        .alert("修改顶栏短别名", isPresented: Binding(get: { renamingSource != nil }, set: { if !$0 { renamingSource = nil } })) {
            TextField("留空恢复原名", text: $aliasDraft)
            Button("取消", role: .cancel) { renamingSource = nil }
            if let s = renamingSource, gate.homeAliases[s.key] != nil {
                Button("恢复原名") {
                    gate.setAlias(for: s.key, alias: nil)
                    renamingSource = nil
                    refreshSources()
                }
            }
            Button("保存") {
                if let s = renamingSource {
                    gate.setAlias(for: s.key, alias: aliasDraft)
                    renamingSource = nil
                    refreshSources()
                }
            }
        } message: {
            if let s = renamingSource {
                Text("原名：\(s.rawLabel)。仅修改首页与搜索栏显示名称，不影响插件底层配置。")
            }
        }
        .navigationDestination(isPresented: Binding(get: { pushSearchFolderID != nil }, set: { if !$0 { pushSearchFolderID = nil } })) {
            if let fid = pushSearchFolderID {
                SearchView(initialFolderID: fid)
            }
        }
        .dsToast($homeToast, icon: "checkmark.circle.fill")
        .sheet(isPresented: $showOnboarding, onDismiss: { onboardingDone = true }) { onboardingSheet }
        .navigationDestination(isPresented: $pushOnboardingPlugins) { PluginsView() }
        .navigationDestination(isPresented: $pushOnboardingWebDAV) { WebDAVSyncView() }
        .compatOnChange(of: sourceRevisionToken) { _ in refreshSources() }
        .task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
        .onAppear {
            refreshSources()
            if !onboardingDone {
                if pluginStore.plugins.isEmpty && cmsStore.sites.isEmpty {
                    showOnboarding = true
                } else {
                    onboardingDone = true
                }
            }
        }
    }

    /// Commands originate only in explicit source controls. Scroll feedback below never calls this path.
    private func selectSource(_ next: HomeSource) {
        guard pager.contains(next), next != source else { return }
        let adjacent = pager.isNeighbor(next)
        var transaction = Transaction(animation: adjacent ? DS.motion(DS.select, reduce: reduceMotion) : nil)
        transaction.disablesAnimations = !adjacent || reduceMotion
        let command = pager.commandSerial &+ 1
        transaction.addAnimationCompletion(criteria: .removed) { pager.finishCommand(command) }
        withTransaction(transaction) {
            pager.select(next)
            rememberSelection(next)
        }
    }

    private func receivePagePosition(_ id: HomePagerPageID<HomeSource>?, revision: UInt64) {
        guard pager.accepts(id, revision: revision) else { return }
        let previous = pager.selection
        pager.receive(id, revision: revision)
        if let next = pager.selection, next != previous { rememberSelection(next) }
    }

    private func rememberSelection(_ next: HomeSource) {
        if !visited.contains(next) { visited.insert(next) }
        if let folder = gate.folderContaining(next.key) {
            gate.setFolderLastActive(folder.id, sourceKey: next.key)
        }
    }

    private func refreshSources() {
        let nextTop = HomeSource.topBarEntries
        if nextTop != topEntries { topEntries = nextTop }
        let now = HomeSource.all
        if pager.replacePages(now) {
            visited.formIntersection(Set(now))
            if let next = pager.selection { rememberSelection(next) }
        }
    }

    private func replaceHomeSources(_ next: [HomeSource]) {
        _ = pager.replacePages(next)
        visited.formIntersection(Set(pager.pages))
        if let next = pager.selection { rememberSelection(next) }
    }

    private var activeFolderEntry: (folder: HomeFolder, members: [HomeSource])? {
        for entry in topEntries {
            if case .folder(let f, let members) = entry, members.contains(source), gate.isFolderUnlocked(f) {
                return (f, members)
            }
        }
        return nil
    }

    /// Use the currently visible home source as the initial search provider.
    private var activeSearchSource: DramaSource {
        switch source {
        case .site(let site): return site
        default: return SourceGate.shared.searchSources.first ?? .hongguo
        }
    }

    // MARK: Header (search + filter, source bar)

    private var channelButtonLabel: String {
        let total = HomeSource.allManageable.count
        let hidden = HomeSource.allManageable.count - sources.count
        if total > 7 || hidden > 0 { return "频道 · \(total)" }
        return "频道"
    }

    private var hasCustomChannels: Bool {
        HomeSource.allManageable.count > sources.count || HomeSource.allManageable.count > 7
    }

    private var header: some View {
        VStack(spacing: 0) {
            if layout.useRail {
                HStack(spacing: 12) {
                    topChannelBar
                    Button { showChannels = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "line.3.horizontal.decrease").font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(hasCustomChannels || !gate.homeFolders.isEmpty ? STVTheme.accent : STVTheme.secondary)
                            Text(channelButtonLabel).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(STVTheme.text)
                        .padding(.horizontal, 14).frame(height: 38).contentShape(Capsule())
                        .ymControlSurface(Capsule(style: .continuous), floating: true)
                    }
                    .buttonStyle(GlassPress()).accessibilityLabel("筛选与全部频道").accessibilityIdentifier("home.filter")
                    .padding(.trailing, layout.pagePadding)
                }
                .padding(.top, 6)
                if let activeFolderEntry {
                    folderMemberBar(folder: activeFolderEntry.folder, members: activeFolderEntry.members)
                        .padding(.top, 6)
                }
            } else {
                HStack(spacing: 10) {
                    if let activeFolderEntry {
                        NavigationLink(value: Route.searchInFolder(activeFolderEntry.folder.id)) {
                            DSSearchBarLabel(placeholder: "在「\(activeFolderEntry.folder.name)」\(activeFolderEntry.members.count) 个片源中搜索")
                                .padding(.horizontal, 14).frame(height: 42).contentShape(Capsule())
                                .ymControlSurface(Capsule(style: .continuous), floating: true)
                        }
                        .buttonStyle(GlassPress()).accessibilityLabel("搜索当前文件夹").accessibilityIdentifier("home.search")
                    } else {
                        NavigationLink(value: Route.searchFromSource(activeSearchSource)) {
                            DSSearchBarLabel()
                                .padding(.horizontal, 14).frame(height: 42).contentShape(Capsule())
                                .ymControlSurface(Capsule(style: .continuous), floating: true)
                        }
                        .buttonStyle(GlassPress()).accessibilityLabel("搜索").accessibilityIdentifier("home.search")
                    }
                    Button { showChannels = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "line.3.horizontal.decrease").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(hasCustomChannels || !gate.homeFolders.isEmpty ? STVTheme.accent : STVTheme.secondary)
                            Text(channelButtonLabel).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(STVTheme.text)
                        .padding(.horizontal, 14).frame(height: 42).contentShape(Capsule())
                        .ymControlSurface(Capsule(style: .continuous), floating: true)
                    }
                    .buttonStyle(GlassPress()).accessibilityLabel("筛选与全部频道").accessibilityIdentifier("home.filter")
                    .contextMenu {
                        Button {
                            creatingFolderSeedKey = nil
                            showNewFolderSheet = true
                        } label: { Label("新建文件夹", systemImage: "folder.badge.plus") }
                        Button {
                            autoCreateTypeFolders()
                        } label: { Label("按类型一键归组", systemImage: "sparkles.rectangle.stack") }
                        Button {
                            reorderingSources = true
                            showChannels = true
                        } label: { Label("调整顶栏顺序", systemImage: "arrow.up.arrow.down") }
                    }
                }
                .frame(height: 42)
                .padding(.horizontal, layout.pagePadding)
                topChannelBar
                    .padding(.top, 4)
                if let activeFolderEntry {
                    folderMemberBar(folder: activeFolderEntry.folder, members: activeFolderEntry.members)
                        .padding(.top, 6)
                }
            }
        }
        .padding(.top, 8)
        // Feed pages already add their own spacing below the source strip.
        .padding(.bottom, layout.useRail || activeFolderEntry != nil ? 8 : 0)
        // The floating overlay may receive a compressed vertical proposal. Keep both header rows
        // at their intrinsic heights so the source strip cannot collapse into the search/filter row.
        .fixedSize(horizontal: false, vertical: true)
        .background { LiquidEdgeFade(visible: pinned) }
        .background { SpanReader(span: $headerSpan) }
    }

    private var topChannelBar: some View {
        HomeTopChannelBar(
            entries: topEntries,
            activeSource: source,
            horizontalPadding: layout.pagePadding,
            isUnlocked: { gate.isFolderUnlocked($0) },
            onSelectSource: { s in
                if source != s {
                    DS.tick()
                    selectSource(s)
                }
            },
            onSelectFolder: { f, members in
                DS.tick()
                if !gate.isFolderUnlocked(f) {
                    Task {
                        if await gate.unlockFolder(f.id) {
                            refreshSources()
                            let targetKey = f.lastActiveKey
                            if let m = members.first(where: { $0.key == targetKey }) ?? members.first {
                                selectSource(m)
                            }
                        }
                    }
                    return
                }
                if members.contains(source) {
                    editingFolder = f
                } else {
                    let targetKey = f.lastActiveKey
                    if let m = members.first(where: { $0.key == targetKey }) ?? members.first {
                        gate.setFolderLastActive(f.id, sourceKey: m.key)
                        selectSource(m)
                    }
                }
            },
            sourceMenu: { s in sourceContextMenu(s, inFolder: nil) },
            folderMenu: { f, members in folderContextMenu(f, members: members) }
        )
    }

    private func folderMemberBar(folder: HomeFolder, members: [HomeSource]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(members, id: \.key) { m in
                        let on = m == source
                        Button {
                            if !on {
                                DS.tick()
                                gate.setFolderLastActive(folder.id, sourceKey: m.key)
                                selectSource(m)
                            }
                        } label: {
                            Text(m.label)
                                .font(.system(size: 12.5, weight: on ? .bold : .medium))
                                .foregroundStyle(on ? STVTheme.accent : STVTheme.secondary)
                                .padding(.horizontal, 12).frame(height: 29)
                                .background {
                                    if on {
                                        Capsule().fill(STVTheme.accentSoft)
                                            .overlay(Capsule().strokeBorder(STVTheme.accentLine, lineWidth: 1))
                                    } else {
                                        Capsule().fill(STVTheme.glass)
                                            .overlay(Capsule().strokeBorder(STVTheme.cardBorder, lineWidth: 0.8))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .id(m.key)
                        .contextMenu { sourceContextMenu(m, inFolder: folder) }
                    }
                    Button {
                        DS.tick()
                        editingFolder = folder
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus").font(.system(size: 10.5, weight: .bold))
                            Text("管理").font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(STVTheme.secondary)
                        .padding(.horizontal, 10).frame(height: 29)
                        .ymControlSurface(Capsule(style: .continuous), floating: false)
                    }
                    .buttonStyle(PressScale())
                }
                .padding(.horizontal, layout.pagePadding)
            }
            .compatOnChange(of: source) { cur in
                if members.contains(cur) {
                    withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { proxy.scrollTo(cur.key, anchor: .center) }
                }
            }
            .onAppear { proxy.scrollTo(source.key, anchor: .center) }
        }
        .frame(height: 31)
    }

    @ViewBuilder
    private func folderContextMenu(_ folder: HomeFolder, members: [HomeSource]) -> some View {
        Button {
            editingFolder = folder
        } label: { Label("编辑文件夹", systemImage: "square.and.pencil") }

        Button {
            editingFolder = folder
        } label: { Label("添加 / 移出片源", systemImage: "plus.circle") }

        Button {
            pushSearchFolderID = folder.id
        } label: { Label("仅搜此文件夹", systemImage: "magnifyingglass") }

        let siteMembers = members.compactMap { item -> DramaSource? in
            if case .site(let ds) = item { return ds }
            return nil
        }
        if !siteMembers.isEmpty {
            Button {
                for ds in siteMembers { gate.set(ds, on: false) }
                refreshSources()
                homeToast = "已整组停用「\(folder.name)」内 \(siteMembers.count) 个片源"
            } label: { Label("整组停用片源（暂停搜剧）", systemImage: "pause.circle") }
        }

        Button {
            var copy = folder
            copy.locked.toggle()
            gate.updateFolder(copy)
            refreshSources()
            homeToast = copy.locked ? "已为「\(folder.name)」开启隐私锁" : "已关闭「\(folder.name)」隐私锁"
        } label: {
            Label(folder.locked ? "关闭隐私锁" : "开启 Face ID 隐私锁", systemImage: folder.locked ? "lock.open" : "lock")
        }

        Button {
            gate.pinTopBarToken("folder:" + folder.id, allVisibleTokens: topEntries.map(\.token))
            refreshSources()
            homeToast = "已置顶「\(folder.name)」文件夹"
        } label: { Label("置顶此文件夹", systemImage: "pin") }

        Divider()

        Button(role: .destructive) {
            gate.dissolveFolder(folder.id, foldMembers: false)
            refreshSources()
            homeToast = "已解散「\(folder.name)」，片源已放回顶栏"
        } label: { Label("解散文件夹", systemImage: "trash") }
    }

    @ViewBuilder
    private func sourceContextMenu(_ item: HomeSource, inFolder: HomeFolder?) -> some View {
        if let folder = inFolder {
            Button {
                gate.removeSourceFromFolder(item.key)
                refreshSources()
                homeToast = "已将「\(item.label)」移出「\(folder.name)」"
            } label: { Label("移出文件夹到顶栏", systemImage: "tray.and.arrow.up") }
        } else {
            Button {
                gate.pinTopBarToken(item.key, allVisibleTokens: topEntries.map(\.token))
                refreshSources()
                homeToast = "已将「\(item.label)」置顶"
            } label: { Label("置顶到最前", systemImage: "pin") }
        }

        if item != .discoverEmpty {
            Menu {
                ForEach(gate.homeFolders) { f in
                    if f.id != inFolder?.id {
                        Button {
                            gate.moveSource(item.key, toFolder: f.id)
                            refreshSources()
                            homeToast = "已将「\(item.label)」加入「\(f.name)」"
                        } label: {
                            Label("\(f.name)（\(f.sourceKeys.count)）", systemImage: HomeTopEntry.sfSymbol(for: f.icon, locked: f.locked))
                        }
                    }
                }
                Button {
                    creatingFolderSeedKey = item.key
                    showNewFolderSheet = true
                } label: { Label("新建文件夹并移入…", systemImage: "folder.badge.plus") }
            } label: {
                Label("加入文件夹", systemImage: "folder.badge.plus")
            }

            Button {
                aliasDraft = gate.homeAliases[item.key] ?? item.rawLabel
                renamingSource = item
            } label: { Label("修改顶栏短别名", systemImage: "pencil") }
        }

        Button {
            BoardCache.shared.clearAll()
            homeToast = "已刷新「\(item.label)」缓存"
        } label: { Label("刷新片源缓存", systemImage: "arrow.clockwise") }

        if inFolder == nil, item.canHideFromHome, topEntries.count > 1 {
            Button {
                gate.setHomeHidden(item.key, hidden: true)
                refreshSources()
                homeToast = "已从顶栏收起「\(item.label)」（全局搜剧仍可用）"
            } label: { Label("仅从顶栏收起", systemImage: "eye.slash") }
        }

        Divider()

        switch item {
        case .site(let ds):
            Button(role: .destructive) {
                gate.set(ds, on: false)
                refreshSources()
                homeToast = "已停用「\(item.label)」（不再参与搜剧）"
            } label: { Label("停用该片源", systemImage: "pause.circle") }

            if let pid = ds.pluginID {
                Button(role: .destructive) {
                    pluginStore.uninstall(pid)
                    refreshSources()
                    homeToast = "已彻底卸载「\(item.rawLabel)」"
                } label: { Label("彻底卸载插件", systemImage: "trash") }
            } else if let ck = ds.cmsKey {
                Button(role: .destructive) {
                    cmsStore.remove(ck)
                    refreshSources()
                    homeToast = "已删除采集站「\(item.rawLabel)」"
                } label: { Label("删除采集站", systemImage: "trash") }
            }
        default:
            EmptyView()
        }
    }

    private func autoCreateTypeFolders() {
        let all = HomeSource.allManageable
        let shorts = all.filter { channelBucket(for: $0) == .shortdrama }.map(\.key)
        let videos = all.filter { channelBucket(for: $0) == .video }.map(\.key)
        let cms = all.filter { channelBucket(for: $0) == .cms }.map(\.key)
        var created = 0
        if shorts.count >= 2 { _ = gate.createFolder(name: "短剧", icon: "bolt", sourceKeys: shorts); created += 1 }
        if videos.count >= 2 { _ = gate.createFolder(name: "影视", icon: "film", sourceKeys: videos); created += 1 }
        if cms.count >= 2 { _ = gate.createFolder(name: "采集站", icon: "server", sourceKeys: cms); created += 1 }
        refreshSources()
        homeToast = created > 0 ? "已按类型自动生成 \(created) 个顶栏文件夹" : "同类型片源不足 2 个，可长按任意标签手动建组"
    }

    private enum HomeChannelBucket: String, CaseIterable {
        case shortdrama, video, cms, builtin, other

        var label: String {
            switch self {
            case .shortdrama: "短剧插件"
            case .video: "长视频插件"
            case .cms: "采集站"
            case .builtin: "内置与功能"
            case .other: "其他片源"
            }
        }

        var icon: String {
            switch self {
            case .shortdrama: "film.stack"
            case .video: "play.rectangle.fill"
            case .cms: "server.rack"
            case .builtin: "square.grid.2x2.fill"
            case .other: "puzzlepiece.extension"
            }
        }

        var tint: Color {
            switch self {
            case .shortdrama: STVTheme.accent
            case .video: Color(red: 0.35, green: 0.56, blue: 0.96)
            case .cms: STVTheme.accentWarm
            case .builtin: STVTheme.ok
            case .other: Color(red: 0.62, green: 0.48, blue: 0.95)
            }
        }

        var soft: Color {
            switch self {
            case .shortdrama: STVTheme.accentSoft
            case .video: Color(red: 0.35, green: 0.56, blue: 0.96).opacity(0.14)
            case .cms: STVTheme.warmSoft
            case .builtin: STVTheme.okSoft
            case .other: Color(red: 0.62, green: 0.48, blue: 0.95).opacity(0.14)
            }
        }
    }

    private func channelBucket(for item: HomeSource) -> HomeChannelBucket {
        switch item {
        case .hongguo, .huangguo, .ai, .discoverEmpty:
            return .builtin
        case .site(let s):
            if let pid = s.pluginID, let p = pluginStore.plugin(pid) {
                switch p.manifest.type {
                case .shortdrama: return .shortdrama
                case .video: return .video
                default: return .other
                }
            }
            if s.cmsKey != nil { return .cms }
            return .builtin
        }
    }

    private func channelOverviewCard(
        title: String,
        value: String,
        suffix: String = "",
        dot: Color,
        valueColor: Color = STVTheme.text,
        active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            DS.tick()
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { action() }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle().fill(dot).frame(width: 6, height: 6)
                    Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(STVTheme.secondary).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(value).font(.system(size: 18, weight: .bold, design: .monospaced)).foregroundStyle(valueColor)
                    if !suffix.isEmpty {
                        Text(suffix).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(STVTheme.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(active ? STVTheme.accentSoft : STVTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(active ? STVTheme.accent.opacity(0.55) : STVTheme.cardBorder, lineWidth: 0.8)
            )
        }
        .buttonStyle(PressScale(scale: 0.98))
    }

    /// Own the query and focus state alongside the TextField. Keystrokes only update this panel,
    /// never re-render the presenting HomeView/sheet builder and risk resigning first responder.
    private struct ChannelPanelScrollView<Content: View>: View {
        @State private var query = ""
        @FocusState private var searchFocused: Bool
        let isDragging: Bool
        private let content: (Binding<String>) -> Content

        init(isDragging: Bool, @ViewBuilder content: @escaping (Binding<String>) -> Content) {
            self.isDragging = isDragging
            self.content = content
        }

        var body: some View {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(STVTheme.tertiary)
                        .accessibilityHidden(true)
                    TextField("搜索频道、片源或分组…", text: $query)
                        .font(.body)
                        .foregroundStyle(STVTheme.text)
                        .tint(STVTheme.accent)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { searchFocused = false }
                        .accessibilityIdentifier("home.channelPanel.search")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if searchFocused && !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(STVTheme.tertiary)
                                .frame(width: 30, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.leading, 14).padding(.trailing, 8)
                .frame(minHeight: 46)
                .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(searchFocused ? STVTheme.accentLine : STVTheme.glassBorder, lineWidth: 1)
                }
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 8)

                ScrollView { content($query) }
                    .scrollDisabled(isDragging)
                    .scrollDismissesKeyboard(.never)
            }
        }
    }

    private var channelPanel: some View {
        let allItems = HomeSource.allManageable
        let visibleItems = sources
        let hiddenItems = allItems.filter { gate.isHiddenOnHome($0.key) }
        let importedItems = allItems.filter(\.isImported)
        let importedVisibleCount = importedItems.filter { !gate.isHiddenOnHome($0.key) }.count
        let enabledFeatureCount = [
            gate.showChannelsTab, gate.showMangaTab, gate.showNovelTab,
            gate.showMusicTab, gate.showTVBoxTab, gate.enableCMS,
        ].filter { $0 }.count
        return DSSheet("频道管理", subtitle: "首页显示 \(visibleItems.count) 个 · 已收起 \(hiddenItems.count) 个（搜索均可用）") {
            ChannelPanelScrollView(isDragging: draggingSourceRow) { query in
                let q = query.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)

                func matches(_ item: HomeSource) -> Bool {
                    let bucket = channelBucket(for: item)
                    if !q.isEmpty
                        && !item.label.localizedCaseInsensitiveContains(q)
                        && !item.categoryTag.localizedCaseInsensitiveContains(q)
                        && !bucket.label.localizedCaseInsensitiveContains(q) {
                        return false
                    }
                    switch channelFilter {
                    case "首页显示": return !gate.isHiddenOnHome(item.key)
                    case "已收起": return gate.isHiddenOnHome(item.key)
                    default: return true
                    }
                }

                let filteredAll = allItems.filter(matches)
                let filteredVisible = visibleItems.filter(matches)
                let grouped = Dictionary(grouping: filteredAll, by: channelBucket(for:))
                let activeBuckets = HomeChannelBucket.allCases.filter { !(grouped[$0] ?? []).isEmpty }
                let autoExpand = !q.isEmpty || channelFilter != "全部"
                let anyCollapsed = activeBuckets.contains { !expandedChannelBuckets.contains($0.rawValue) }
                let multiSubBuiltins = visibleItems.filter { $0.subs.count > 1 && matches($0) }

                LazyVStack(alignment: .leading, spacing: 14) {
                    // 1. 3-Card Health Overview Strip
                    HStack(spacing: 8) {
                        channelOverviewCard(
                            title: "首页显示",
                            value: "\(visibleItems.count)",
                            suffix: "/\(allItems.count)",
                            dot: STVTheme.ok,
                            active: !reorderingSources && channelFilter == "首页显示"
                        ) {
                            reorderingSources = false
                            channelFilter = channelFilter == "首页显示" ? "全部" : "首页显示"
                        }
                        channelOverviewCard(
                            title: "已收起",
                            value: "\(hiddenItems.count)",
                            dot: hiddenItems.isEmpty ? STVTheme.tertiary : STVTheme.accentWarm,
                            valueColor: hiddenItems.isEmpty ? STVTheme.text : STVTheme.accentWarm,
                            active: !reorderingSources && channelFilter == "已收起"
                        ) {
                            reorderingSources = false
                            channelFilter = channelFilter == "已收起" ? "全部" : "已收起"
                        }
                        channelOverviewCard(
                            title: "导入片源",
                            value: "\(importedVisibleCount)",
                            suffix: "/\(importedItems.count)",
                            dot: importedItems.isEmpty ? STVTheme.tertiary : STVTheme.accent,
                            active: reorderingSources
                        ) {
                            reorderingSources.toggle()
                        }
                    }

                    // 2. Mode switcher: 频道工作台 | 顶栏排序
                    SegmentedTabs(
                        items: [false, true],
                        selection: $reorderingSources,
                        label: { $0 ? "顶栏排序 (\(visibleItems.count))" : "频道工作台 (\(allItems.count))" }
                    )
                    .accessibilityIdentifier("home.order.toggle")

                    if !reorderingSources {
                        // Status filter chips + expand/collapse all
                        HStack(spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    let chips: [(String, Int)] = [
                                        ("全部", allItems.count),
                                        ("首页显示", visibleItems.count),
                                        ("已收起", hiddenItems.count),
                                    ]
                                    ForEach(chips, id: \.0) { tab, count in
                                        if tab != "已收起" || count > 0 || channelFilter == "已收起" {
                                            let on = channelFilter == tab
                                            Button {
                                                DS.tick()
                                                withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { channelFilter = tab }
                                            } label: {
                                                Text("\(tab) \(count)")
                                                    .font(.system(size: 12.5, weight: on ? .bold : .medium))
                                                    .foregroundStyle(on ? STVTheme.onAccent : STVTheme.secondary)
                                                    .padding(.horizontal, 11).frame(height: 29)
                                                    .background(on ? STVTheme.accent : STVTheme.glass, in: Capsule())
                                            }
                                            .buttonStyle(PressScale())
                                        }
                                    }
                                }
                            }
                            if !activeBuckets.isEmpty && !autoExpand {
                                Button {
                                    DS.tick()
                                    withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                        if anyCollapsed {
                                            expandedChannelBuckets = Set(activeBuckets.map(\.rawValue))
                                        } else {
                                            expandedChannelBuckets.removeAll()
                                        }
                                    }
                                } label: {
                                    Text(anyCollapsed ? "全展开" : "全收起")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(STVTheme.secondary)
                                        .padding(.horizontal, 10).frame(height: 29)
                                        .background(STVTheme.glass, in: Capsule())
                                }
                                .buttonStyle(PressScale())
                            }
                        }

                        // Folder Quick Actions & Active Folders Bar inside Workbench
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Label("顶栏文件夹分组", systemImage: "folder.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(STVTheme.text)
                                Spacer()
                                Button {
                                    DS.tick()
                                    autoCreateTypeFolders()
                                } label: {
                                    Text("一键按类型建组")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(STVTheme.secondary)
                                        .padding(.horizontal, 10).frame(height: 27)
                                        .background(STVTheme.glass, in: Capsule())
                                }
                                .buttonStyle(PressScale())
                                Button {
                                    DS.tick()
                                    creatingFolderSeedKey = nil
                                    showChannels = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                        showNewFolderSheet = true
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "plus").font(.system(size: 10.5, weight: .bold))
                                        Text("新建文件夹").font(.system(size: 11.5, weight: .bold))
                                    }
                                    .foregroundStyle(STVTheme.onAccent)
                                    .padding(.horizontal, 11).frame(height: 27)
                                    .background(STVTheme.accent, in: Capsule())
                                }
                                .buttonStyle(PressScale())
                            }

                            if gate.homeFolders.isEmpty {
                                Text("在首页长按任意片源标签，或点击右上角「新建文件夹」，即可像 Telegram 一样把片源归入顶栏分组。")
                                    .font(.system(size: 12))
                                    .foregroundStyle(STVTheme.tertiary)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(gate.homeFolders) { f in
                                            Button {
                                                DS.tick()
                                                showChannels = false
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                                    editingFolder = f
                                                }
                                            } label: {
                                                HStack(spacing: 6) {
                                                    Image(systemName: HomeTopEntry.sfSymbol(for: f.icon, locked: f.locked))
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .foregroundStyle(STVTheme.accent)
                                                    Text(f.name)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(STVTheme.text)
                                                    Text("\(f.sourceKeys.count)")
                                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                        .foregroundStyle(STVTheme.secondary)
                                                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                                                        .background(STVTheme.glass, in: Capsule())
                                                }
                                                .padding(.horizontal, 11).frame(height: 32)
                                                .background(STVTheme.glass, in: Capsule())
                                            }
                                            .buttonStyle(PressScale())
                                        }
                                    }
                                }
                            }
                        }
                        .padding(13)
                        .dsCard(16)

                        // Collapsible channel buckets
                        if activeBuckets.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "line.3.horizontal.decrease.circle")
                                    .font(.system(size: 26))
                                    .foregroundStyle(STVTheme.tertiary)
                                Text("没有匹配的频道或片源")
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(STVTheme.secondary)
                                Button {
                                    DS.tick()
                                    query.wrappedValue = ""
                                    channelFilter = "全部"
                                } label: {
                                    MiniButtonLabel(title: "重置筛选")
                                }
                                .buttonStyle(PressScale())
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .dsCard(16)
                        } else {
                            ForEach(activeBuckets, id: \.rawValue) { bucket in
                                let items = grouped[bucket] ?? []
                                let isOpen = autoExpand || expandedChannelBuckets.contains(bucket.rawValue)
                                let shownCount = items.filter { !gate.isHiddenOnHome($0.key) }.count
                                let hideableKeys = items.filter(\.canHideFromHome).map(\.key)

                                VStack(spacing: 0) {
                                    // Bucket Header
                                    HStack(spacing: 10) {
                                        Button {
                                            guard !autoExpand else { return }
                                            DS.tick()
                                            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                                if isOpen { expandedChannelBuckets.remove(bucket.rawValue) }
                                                else { expandedChannelBuckets.insert(bucket.rawValue) }
                                            }
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: bucket.icon)
                                                    .font(.system(size: 13.5, weight: .semibold))
                                                    .foregroundStyle(bucket.tint)
                                                    .frame(width: 28, height: 28)
                                                    .background(bucket.soft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                Text(bucket.label)
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(STVTheme.text)
                                                Text("\(shownCount)/\(items.count)")
                                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(STVTheme.secondary)
                                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                                    .background(STVTheme.glass, in: Capsule())
                                                Spacer(minLength: 4)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        if !hideableKeys.isEmpty {
                                            let targetHide = shownCount > 0
                                            Button {
                                                DS.tick()
                                                withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                                    gate.setHomeHiddenBatch(hideableKeys, hidden: targetHide)
                                                    refreshSources()
                                                }
                                            } label: {
                                                Text(targetHide ? "全收起" : "全放回")
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundStyle(targetHide ? STVTheme.secondary : bucket.tint)
                                                    .padding(.horizontal, 10).frame(height: 26)
                                                    .background(Capsule().fill(targetHide ? STVTheme.glass : bucket.soft))
                                            }
                                            .buttonStyle(PressScale())
                                        }

                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(STVTheme.tertiary)
                                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                                            .animation(DS.motion(DS.select, reduce: reduceMotion), value: isOpen)
                                            .allowsHitTesting(false)
                                    }
                                    .padding(.horizontal, 13).padding(.vertical, 11)

                                    if isOpen {
                                        ForEach(items, id: \.id) { item in
                                            Hairline().padding(.leading, 40)
                                            let isHidden = gate.isHiddenOnHome(item.key)
                                            let isCurrent = item == source
                                            let dotColor: Color = isCurrent ? STVTheme.accent : (isHidden ? STVTheme.tertiary : STVTheme.ok)
                                            let isFirstVisible = visibleItems.first?.key == item.key

                                            HStack(spacing: 8) {
                                                Button {
                                                    DS.tick()
                                                    if isHidden {
                                                        gate.setHomeHidden(item.key, hidden: false)
                                                        refreshSources()
                                                    }
                                                    selectSource(item)
                                                    showChannels = false
                                                } label: {
                                                    HStack(spacing: 10) {
                                                        Circle().fill(dotColor).frame(width: 7, height: 7)
                                                        Text(item.label)
                                                            .font(.system(size: 15, weight: isCurrent ? .semibold : .regular))
                                                            .foregroundStyle(isCurrent ? STVTheme.accent : (isHidden ? STVTheme.secondary : STVTheme.text))
                                                            .lineLimit(1)
                                                        if isCurrent {
                                                            DSStatus(text: "当前", tone: .accent)
                                                        } else if isHidden {
                                                            DSTag(text: "已收起")
                                                        }
                                                        Spacer(minLength: 4)
                                                    }
                                                    .frame(minHeight: 42)
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(PressScale(scale: 0.99))
                                                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                                                .accessibilityIdentifier("panel.source.\(item.label)")

                                                if !isHidden && !isFirstVisible && visibleItems.count > 1 {
                                                    Button {
                                                        DS.tick()
                                                        withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                                            var copy = visibleItems
                                                            copy.removeAll { $0.key == item.key }
                                                            copy.insert(item, at: 0)
                                                            replaceHomeSources(copy)
                                                            gate.setHomeOrder(copy.map(\.key))
                                                            refreshSources()
                                                        }
                                                    } label: {
                                                        Image(systemName: "arrow.up.to.line")
                                                            .font(.system(size: 12, weight: .semibold))
                                                            .foregroundStyle(STVTheme.secondary)
                                                            .frame(width: 28, height: 28)
                                                            .background(STVTheme.glass, in: Circle())
                                                    }
                                                    .buttonStyle(PressScale())
                                                    .accessibilityLabel("置顶 \(item.label)")
                                                }

                                                if item.canHideFromHome {
                                                    DSSwitchControl(
                                                        isOn: Binding(
                                                            get: { !gate.isHiddenOnHome(item.key) },
                                                            set: { showOnHome in
                                                                withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                                                    gate.setHomeHidden(item.key, hidden: !showOnHome)
                                                                    refreshSources()
                                                                }
                                                            }
                                                        ),
                                                        label: "首页显示 \(item.label)"
                                                    )
                                                }
                                            }
                                            .padding(.horizontal, 13).padding(.vertical, 3)
                                        }
                                    }
                                }
                                .dsCard(16)
                            }
                        }

                        // Built-in multi-sub quick jumps
                        if q.isEmpty && (channelFilter == "全部" || channelFilter == "首页显示") {
                            ForEach(multiSubBuiltins) { s in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(s.label + " · 板块").dsFont(13, .semibold, relativeTo: .footnote).foregroundStyle(STVTheme.secondary)
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                                        ForEach(s.subs, id: \.self) { t in
                                            let on = s == source && (subs[s] ?? s.subs[0]) == t
                                            Button { subs[s] = t; selectSource(s); showChannels = false } label: {
                                                Text(t.subLabel).dsFont(13.5, on ? .semibold : .regular, relativeTo: .subheadline)
                                                    .foregroundStyle(on ? STVTheme.accent : STVTheme.text)
                                                    .lineLimit(1).minimumScaleFactor(0.8)
                                                    .frame(maxWidth: .infinity, minHeight: 38)
                                                    .background(on ? STVTheme.accentSoft : STVTheme.glass,
                                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            }
                                            .buttonStyle(PressScale()).accessibilityAddTraits(on ? .isSelected : [])
                                            .accessibilityIdentifier("panel.\(s.label).\(t.subLabel)")
                                        }
                                    }
                                }
                            }
                        }

                        // Collapsible Feature & Navigation Toggles card
                        VStack(spacing: 0) {
                            Button {
                                DS.tick()
                                withAnimation(DS.motion(DS.select, reduce: reduceMotion)) { featuresBucketExpanded.toggle() }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "switch.2")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(STVTheme.secondary)
                                        .frame(width: 28, height: 28)
                                        .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    Text("功能频道与导航开关")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(STVTheme.text)
                                    Text("\(enabledFeatureCount)/6")
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(STVTheme.secondary)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(STVTheme.glass, in: Capsule())
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(STVTheme.tertiary)
                                        .rotationEffect(.degrees(featuresBucketExpanded ? 90 : 0))
                                        .animation(DS.motion(DS.select, reduce: reduceMotion), value: featuresBucketExpanded)
                                }
                                .padding(.horizontal, 13).padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if featuresBucketExpanded {
                                Hairline().padding(.leading, 13)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                                    homeFeatureChip("底部 TVBox", on: gate.showTVBoxTab) { gate.setShowTVBoxTab(!gate.showTVBoxTab) }
                                    homeFeatureChip("苹果 CMS", on: gate.enableCMS) { gate.setEnableCMS(!gate.enableCMS) }
                                }
                                .padding(12)
                            }
                        }
                        .dsCard(16)
                    } else {
                        // Mode 2: 顶栏排序（仅聚焦首页已显示标签的顺序整理）
                        if !importedItems.isEmpty || !gate.homeOrder.isEmpty || !hiddenItems.isEmpty {
                            HStack(spacing: 8) {
                                if !importedItems.isEmpty {
                                    let allImportedHidden = importedItems.allSatisfy { gate.isHiddenOnHome($0.key) }
                                    Button {
                                        DS.tick()
                                        withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                            gate.setHomeHiddenBatch(importedItems.map(\.key), hidden: !allImportedHidden)
                                            refreshSources()
                                        }
                                    } label: {
                                        Text(allImportedHidden ? "展开导入源" : "仅保留内置")
                                            .dsFont(12.5, .semibold, relativeTo: .caption)
                                            .foregroundStyle(STVTheme.accent)
                                            .frame(maxWidth: .infinity, minHeight: 34)
                                            .background(STVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    }
                                    .buttonStyle(PressScale())
                                }
                                if !hiddenItems.isEmpty {
                                    Button {
                                        DS.tick()
                                        withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                            gate.clearHomeHidden()
                                            refreshSources()
                                        }
                                    } label: {
                                        Text("全部放回")
                                            .dsFont(12.5, .medium, relativeTo: .caption)
                                            .foregroundStyle(STVTheme.text)
                                            .frame(maxWidth: .infinity, minHeight: 34)
                                            .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    }
                                    .buttonStyle(PressScale())
                                }
                                if !gate.homeOrder.isEmpty {
                                    Button {
                                        DS.tick()
                                        withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                            gate.resetHomeOrder()
                                            refreshSources()
                                        }
                                    } label: {
                                        Text("默认顺序")
                                            .dsFont(12.5, .medium, relativeTo: .caption)
                                            .foregroundStyle(STVTheme.secondary)
                                            .frame(maxWidth: .infinity, minHeight: 34)
                                            .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    }
                                    .buttonStyle(PressScale())
                                    .accessibilityIdentifier("home.order.reset")
                                }
                            }
                        }

                        if !filteredVisible.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("首页顶栏顺序（\(filteredVisible.count)）")
                                        .dsFont(13, .semibold, relativeTo: .footnote).foregroundStyle(STVTheme.secondary)
                                    Spacer()
                                    Text("按住右侧 ≡ 拖动排序")
                                        .dsFont(11.5, relativeTo: .caption).foregroundStyle(STVTheme.tertiary)
                                }
                                HomeSourceOrderRows(
                                    sources: filteredVisible,
                                    onChange: { updatedSubset in
                                        if q.isEmpty && (channelFilter == "全部" || channelFilter == "首页显示") {
                                            gate.setHomeOrder(updatedSubset.map(\.key))
                                            replaceHomeSources(updatedSubset)
                                            refreshSources()
                                        } else {
                                            let subsetKeys = Set(updatedSubset.map(\.key))
                                            var iter = updatedSubset.makeIterator()
                                            let merged = visibleItems.map { subsetKeys.contains($0.key) ? (iter.next() ?? $0) : $0 }
                                            gate.setHomeOrder(merged.map(\.key))
                                            replaceHomeSources(merged)
                                            refreshSources()
                                        }
                                    },
                                    onPinToTop: { item in
                                        var copy = visibleItems
                                        copy.removeAll { $0.key == item.key }
                                        copy.insert(item, at: 0)
                                        replaceHomeSources(copy)
                                        gate.setHomeOrder(copy.map(\.key))
                                        refreshSources()
                                    },
                                    onHideFromHome: { item in
                                        DS.tick()
                                        withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                            gate.setHomeHidden(item.key, hidden: true)
                                            refreshSources()
                                        }
                                    },
                                    onDraggingChange: { draggingSourceRow = $0 }
                                )
                            }
                        } else {
                            Text("当前筛选下没有首页显示的频道")
                                .dsFont(13.5, relativeTo: .subheadline).foregroundStyle(STVTheme.tertiary)
                                .frame(maxWidth: .infinity).padding(.vertical, 24).dsCard(16)
                        }

                        if !hiddenItems.isEmpty {
                            Button {
                                DS.tick()
                                withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                                    reorderingSources = false
                                    channelFilter = "已收起"
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "eye.slash").font(.system(size: 13)).foregroundStyle(STVTheme.secondary)
                                    Text("另有 \(hiddenItems.count) 个已从顶栏收起（搜索仍可用），去工作台按分类管理")
                                        .font(.system(size: 12.5)).foregroundStyle(STVTheme.secondary).lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(STVTheme.tertiary)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 11)
                                .dsCard(14)
                            }
                            .buttonStyle(PressScale(scale: 0.99))
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 28)
            }
            .onAppear {
                guard !didInitChannelBuckets else { return }
                didInitChannelBuckets = true
                let initialGroups = Dictionary(grouping: allItems, by: channelBucket(for:))
                expandedChannelBuckets = Set(
                    HomeChannelBucket.allCases.filter { bk in
                        let cnt = initialGroups[bk]?.count ?? 0
                        return cnt > 0 && cnt <= 8
                    }.map(\.rawValue)
                )
                if expandedChannelBuckets.isEmpty, let first = HomeChannelBucket.allCases.first(where: { !(initialGroups[$0] ?? []).isEmpty }) {
                    expandedChannelBuckets.insert(first.rawValue)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.channelPanel")
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var onboardingSheet: some View {
        let features: [(icon: String, title: String, detail: String)] = [
            ("puzzlepiece.extension", "零内置纯净空壳", "不内置任何第三方源，支持导入 .idjplugin 沙箱插件、订阅链接与苹果 CMS 采集站。"),
            ("arrow.triangle.2.circlepath", "与 PC / 手机 100% 备份互通", "支持导出或导入 .idjbackup 备份与 WebDAV 双向同步，一键迁移片源与观看进度。"),
            ("line.3.horizontal", "顶部频道拖动排序与收起", "点击首页右上角「频道」，按住右侧 ≡ 即可直接拖动顺序或隐藏不常用片源。"),
            ("slider.horizontal.3", "全局播放偏好与影音体验", "可在设置中固定默认倍速与弹幕外观。"),
        ]
        return VStack(spacing: 0) {
            HStack {
                Text("快速上手").dsFont(17, .semibold)
                Spacer()
                Button("跳过") {
                    DS.tick()
                    onboardingDone = true
                    showOnboarding = false
                }
                .dsFont(15, .medium).foregroundStyle(STVTheme.secondary)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("欢迎使用 i短剧")
                            .dsFont(26, .bold)
                            .foregroundStyle(STVTheme.text)
                        Text("几步接入你的插件订阅，或直接导入 PC / 手机备份即可开始追剧听歌。")
                            .dsFont(14, relativeTo: .subheadline)
                            .foregroundStyle(STVTheme.secondary)
                    }

                    VStack(spacing: 10) {
                        ForEach(features, id: \.title) { f in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: f.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(STVTheme.accent)
                                    .frame(width: 34, height: 34)
                                    .background(STVTheme.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(f.title)
                                        .dsFont(14.5, .semibold)
                                        .foregroundStyle(STVTheme.text)
                                    Text(f.detail)
                                        .dsFont(12.5, relativeTo: .footnote)
                                        .foregroundStyle(STVTheme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(STVTheme.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    VStack(spacing: 10) {
                        Button {
                            DS.tick()
                            onboardingDone = true
                            showOnboarding = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                                pushOnboardingPlugins = true
                            }
                        } label: {
                            PillButtonLabel(title: "去导入插件 / 订阅")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PressScale())

                        Button {
                            DS.tick()
                            onboardingDone = true
                            showOnboarding = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                                pushOnboardingWebDAV = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.doc")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("从 PC / 手机备份还原 (.idjbackup)")
                                    .dsFont(14.5, .semibold)
                            }
                            .foregroundStyle(STVTheme.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(STVTheme.glass, in: Capsule())
                        }
                        .buttonStyle(PressScale())

                        Button {
                            DS.tick()
                            onboardingDone = true
                            showOnboarding = false
                        } label: {
                            Text("先自己逛逛")
                                .dsFont(13.5, .medium)
                                .foregroundStyle(STVTheme.secondary)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 20).padding(.bottom, 28)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func homeFeatureChip(_ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DS.tick()
            withAnimation(DS.motion(DS.select, reduce: reduceMotion)) {
                action()
                refreshSources()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .semibold))
                Text(label).dsFont(13.5, on ? .semibold : .regular, relativeTo: .subheadline)
            }
            .foregroundStyle(on ? STVTheme.accent : STVTheme.secondary)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(on ? STVTheme.accentSoft : STVTheme.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScale())
    }
}

