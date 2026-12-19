import ReadccMediaChrome
import SwiftUI
import Perception
import YingxiaFilmCore

#if os(iOS)
import UIKit
private struct LocalFloatingDockHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct LocalDockKey: EnvironmentKey { static let defaultValue = false }
private struct LocalDockInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct LocalDockTopKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private struct LocalHTMLDockClearanceKey: EnvironmentKey { static let defaultValue: CGFloat = 68 }
private struct LocalDockVisibleKey: EnvironmentKey { static let defaultValue = true }
private struct LocalHTMLDockHiddenKey: EnvironmentKey { static let defaultValue = Binding.constant(false) }
private struct LocalDockScrollEnabledKey: EnvironmentKey { static let defaultValue = false }
private struct LocalDockActivityKey: EnvironmentKey { static let defaultValue: (@MainActor @Sendable (UUID, Bool) -> Void)? = nil }
private struct LocalPageActiveKey: EnvironmentKey { static let defaultValue = true }
private struct LocalHomeSourcePanelKey: EnvironmentKey { static let defaultValue: (@MainActor @Sendable () -> Void)? = nil }
extension EnvironmentValues {
    var localDockScrollEnabled: Bool {
        get { self[LocalDockScrollEnabledKey.self] }
        set { self[LocalDockScrollEnabledKey.self] = newValue }
    }
    var localDockActivity: (@MainActor @Sendable (UUID, Bool) -> Void)? {
        get { self[LocalDockActivityKey.self] }
        set { self[LocalDockActivityKey.self] = newValue }
    }
    var localDockVisible: Bool {
        get { self[LocalDockVisibleKey.self] }
        set { self[LocalDockVisibleKey.self] = newValue }
    }
    var localHTMLDockHidden: Binding<Bool> {
        get { self[LocalHTMLDockHiddenKey.self] }
        set { self[LocalHTMLDockHiddenKey.self] = newValue }
    }
    var openLocalHomeSources: (@MainActor @Sendable () -> Void)? {
        get { self[LocalHomeSourcePanelKey.self] }
        set { self[LocalHomeSourcePanelKey.self] = newValue }
    }
    var localDockInset: CGFloat {
        get { self[LocalDockInsetKey.self] }
        set { self[LocalDockInsetKey.self] = newValue }
    }
    /// The reserved dock's top in global coordinates; pushed and full-bleed
    /// pages can have different safe-area origins but share this boundary.
    var localDockTop: CGFloat? {
        get { self[LocalDockTopKey.self] }
        set { self[LocalDockTopKey.self] = newValue }
    }
    /// Full dock clearance, including the music strip, even while the dock is hidden.
    var localHTMLDockClearance: CGFloat {
        get { self[LocalHTMLDockClearanceKey.self] }
        set { self[LocalHTMLDockClearanceKey.self] = newValue }
    }
    var isLocalPageActive: Bool {
        get { self[LocalPageActiveKey.self] }
        set { self[LocalPageActiveKey.self] = newValue }
    }
    var usesLocalDock: Bool {
        get { self[LocalDockKey.self] }
        set { self[LocalDockKey.self] = newValue }
    }
}

/// A stable stack per visited page. Switching tabs never destroys an in-flight detail or the music queue.
struct LocalAppNavigation: View {
    @Environment(Store.self) private var store
    @State private var visited: Set<AppSection> = [.home]
    @State private var sourcePicker = LocalHomeSourcePicker()
    @State private var pickedSites: [AppSection: Site] = [:]
    /// Discover is a stable tab, but subscription and Python keep independent remembered sites.
    /// This value only selects which of those two persisted runtimes is currently displayed.
    @State private var discoverSourceGroup: LocalSourceGroup = .subscription
    @State private var sourcePickerDestination: AppSection = .home
    @State private var metadataRevision = TMDBServiceSettings.identity
    @State private var keyboardVisible = false
    @State private var measuredDockHeight: CGFloat = 0
    @State private var dockHiddenByScroll = false
    @State private var activeScrollObservers: Set<UUID> = []
    @State private var htmlDockHidden = false
    @State private var restoredDestination = false
    @State private var preparedHomeSource = false
    @State private var homeRevision = 0
    @State private var homeResetID: UUID?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(LocalHTMLHomeStore.key) private var htmlHomeData = Data()
    let page: (AppSection) -> AnyView
    @Environment(\.filmCategoryMenu) private var categoryMenu
    private static let discoverSourceGroupKey = "local.discover.sourceGroup"
    private var current: AppSection {
        switch store.section {
        case .live: .home
        case .more: .settings
        default: store.section
        }
    }
    private var htmlHomeSelected: Bool {
        _ = htmlHomeData
        return current == .home && LocalHTMLHomeStore.load().active != nil
    }
    private var dockVisible: Bool { !keyboardVisible && !dockHiddenByScroll && !(htmlHomeSelected && htmlDockHidden) }

    var body: some View {
        WithPerceptionTracking {
            GeometryReader { viewport in
                WithPerceptionTracking {
                    ZStack {
                        ForEach(Array(visited).sorted { $0.rawValue < $1.rawValue }) { section in
                            WithPerceptionTracking {
                                RouteStack(reset: section == .home ? homeResetID : nil) {
                                    WithPerceptionTracking {
                                        if section == .sites || section == .python || section == .discover {
                                            sourcePage(section)
                                        } else if section == .home {
                                            if preparedHomeSource { LocalHTMLHomeContent { page(section) } }
                                            else { Color.clear }
                                        } else { page(section) }
                                    }
                                    .modifier(LocalHomeSourceToolbar(enabled: section == .home || section == .discover || section == .sites || section == .python))
                                }
                                .frame(width: viewport.size.width, height: viewport.size.height)
                                .environment(\.isLocalPageActive, current == section && !sourcePicker.blocksInput)
                                .environment(\.localDockInset, keyboardVisible ? 0 : dockInset)
                                .id(stackIdentity(section))
                                .opacity(current == section ? 1 : 0)
                                .disabled(current != section || sourcePicker.blocksInput)
                                .allowsHitTesting(current == section && !sourcePicker.blocksInput)
                                .accessibilityHidden(current != section || sourcePicker.blocksInput)
                                .zIndex(current == section ? 1 : 0)
                            }
                        }
                    }
                    .environment(\.localDockTop, keyboardVisible ? nil : viewport.frame(in: .global).maxY - dockInset)
                    .frame(width: viewport.size.width, height: viewport.size.height)
                    // HTML home intentionally hides the native navigation bar; keep its
                    // independent source switch visible outside the WKWebView either way.
                    .overlay(alignment: .topTrailing) {
                        if htmlHomeSelected && !sourcePicker.blocksInput {
                            Button { openHomeSources() } label: {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 17, weight: .semibold))
                                    .frame(width: 44, height: 44)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .overlay { Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1) }
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.text("Sources"))
                            .accessibilityIdentifier("home.source.list")
                            .padding(.top, viewport.safeAreaInsets.top + 8)
                            .padding(.trailing, 18)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        WithPerceptionTracking {
                            if dockVisible {
                                VStack(spacing: LocalDockLayout.musicSpacing) {
                                    if store.music.showsStrip(videoPlaying: store.playing != nil) {
                                        MusicMiniPlayer().frame(height: LocalDockLayout.musicHeight)
                                            .localGlassSurface(cornerRadius: 28)
                                            .padding(.horizontal, LocalDockLayout.horizontalPadding)
                                    }
                                    MediaFloatingTabBar(
                                        items: floatingDockItems,
                                        selection: floatingDockSelection,
                                        hidesLabels: hidesFloatingDockLabels,
                                        tint: Brand.accent,
                                        onReselect: reselectDockItem
                                    )
                                    .padding(.top, 4)
                                }
                                .frame(maxWidth: .infinity)
                                .background {
                                    GeometryReader { geometry in
                                        Color.clear.preference(key: LocalFloatingDockHeightKey.self, value: geometry.size.height)
                                    }
                                }
                                .disabled(sourcePicker.blocksInput)
                                .allowsHitTesting(!sourcePicker.blocksInput)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                    }
                }
            }
            .environment(\.usesLocalDock, true)
            .environment(\.localDockVisible, dockVisible)
            .environment(\.localHTMLDockClearance, dockInset)
            .environment(\.localHTMLDockHidden, $htmlDockHidden)
            .environment(\.localDockScrollEnabled, !keyboardVisible && !sourcePicker.blocksInput)
            .environment(\.localDockActivity, { id, active in scrolled(id: id, active: active) })
            .environment(\.openLocalHomeSources, { openHomeSources() })
            .onAppear { prepareHomeDestination(); visited.insert(current); revealDock() }
            .task(id: sourceRevision) { prepareHomeDestination(); synchronizeSources() }
            .appOnChange(of: store.section) { _, _ in
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                visited.insert(current)
                revealDock()
            }
            .onPreferenceChange(LocalFloatingDockHeightKey.self) { height in
                guard height.isFinite, height > 0, abs(height - measuredDockHeight) > 0.5 else { return }
                measuredDockHeight = height
            }
            .background {
                MediaFloatingKeyboardObserver(isVisible: $keyboardVisible)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in
                metadataRevision = TMDBServiceSettings.identity
            }
            .sheet(item: Binding(get: { sourcePicker.presented }, set: { if $0 == nil { sourcePicker.close() } }),
                   onDismiss: completeSourceSelection) { kind in
                RouteStack {
                    WithPerceptionTracking {
                        LocalHomeSourcePanel(initialKind: kind, pickedSites: pickedSites, homeSelected: current == .home,
                                             pick: { sourcePicker.choose(.site($0)) },
                                             home: { sourcePicker.choose(.home) }, close: { sourcePicker.close() })
                    }
                }
                .environment(store)
                .presentationDetents([.large])
            }
            .onDisappear { revealDock() }
            .fullScreenCover(isPresented: Binding(get: { store.music.presentsPlayer }, set: { store.music.presentsPlayer = $0 })) {
                MusicNowPlayingScreen().environment(store)
            }
        }
    }

    private var discoverSection: AppSection {
        discoverSourceGroup == .python ? .python : .sites
    }

    private var discoverSite: Site? {
        pickedSites[discoverSection]
    }

    private func site(for section: AppSection) -> Site? {
        section == .discover ? discoverSite : pickedSites[section]
    }

    private func stackIdentity(_ section: AppSection) -> String {
        guard section == .discover || section == .sites || section == .python, let site = site(for: section) else {
            return section == .home ? section.rawValue + "|" + metadataRevision + "|\(homeRevision)" : section.rawValue
        }
        // Only the live stack uses this process-local hash. Persisted identity stays origin + original key.
        return section.rawValue + "|" + site.key + "|\(site.hashValue)"
    }

    @ViewBuilder private func sourcePage(_ section: AppSection) -> some View {
        if let site = site(for: section), let config = store.subscription {
            SiteView(site: site, origin: config.origin, jarURL: config.spiderURL)
                .id(site.key + "|" + site.origin(or: config.origin).absoluteString)
        } else {
            VStack(spacing: 18) {
                Image(systemName: section.icon).font(.system(size: 44)).foregroundStyle(.secondary)
                Text(section == .python ? "选择 python 来源" : section == .discover ? "选择发现来源" : "选择站点").font(.title2)
                Button("选择来源") { presentSources(sourceKind(for: section), destination: section) }.buttonStyle(.borderedProminent)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).screenBackdrop()
        }
    }

    private var sourceRevision: String {
        let readiness = store.subscriptions.map { entry in
            "\(entry.address)|\(entry.enabled)|\(store.documents[entry.address] != nil)|\(store.subscriptionErrors[entry.address] != nil)"
        }.joined(separator: "\n")
        guard let config = store.subscription else { return "empty|\(store.importing)|" + readiness }
        return config.importedAt.description + "|\(store.importing)|" + readiness + "|" + config.sites.map {
            $0.key + "|" + $0.origin(or: config.origin).absoluteString
        }.joined(separator: "\n")
    }

    private func prepareHomeDestination() {
        guard !preparedHomeSource else { return }
        var home = LocalHTMLHomeStore.load()
        let previous = home
        let preference = LocalHomeDestination(rawValue: YingxiaFilmStorage.defaults.string(forKey: LocalHomeDestination.key) ?? "") ?? .home
        home.restoreStartup(preference)
        if home != previous {
            do { try home.save() }
            catch { Diagnostics.shared.record(.warning, "home", "startup home could not be saved") }
        }
        preparedHomeSource = true
    }

    private func selection(for site: Site, origin: URL) -> LocalHomeSourceSelection {
        LocalHomeSourceSelection(origin: site.origin(or: origin).absoluteString, sourceKey: site.sourceKey, python: store.localSourceGroup(for: site) == .python)
    }

    private func synchronizeSources() {
        // Subscription changes in the picker must not replace a presenting source stack.
        // Reconcile once its native dismissal completion has released the presentation.
        guard !store.importing, !sourcePicker.blocksInput else { return }
        let defaults = YingxiaFilmStorage.defaults
        let sites = store.subscription.map { config in store.orderedSites(config).filter { !$0.isBuiltIn } } ?? []
        let preference = defaults.string(forKey: "local.home.defaultDestination") ?? "home"
        if let savedGroup = LocalSourceGroup(rawValue: defaults.string(forKey: Self.discoverSourceGroupKey) ?? "") {
            discoverSourceGroup = savedGroup
        } else if preference == "lastPython" {
            // Migrate the existing default-destination choice into Discover's active
            // runtime without changing either group's remembered source.
            discoverSourceGroup = .python
        }
        if let config = store.subscription {
            for section in [AppSection.sites, .python] {
                let remembered = pickedSites[section].map { selection(for: $0, origin: config.origin) }
                    ?? LocalHomeSourceSelection.saved(python: section == .python, defaults: defaults)
                pickedSites[section] = sites.first { selection(for: $0, origin: config.origin) == remembered }
            }
        } else { pickedSites = [:] }
        if discoverSite == nil {
            let fallback: LocalSourceGroup? = pickedSites[.sites] != nil ? .subscription : pickedSites[.python] != nil ? .python : nil
            if let fallback {
                discoverSourceGroup = fallback
                defaults.set(fallback.rawValue, forKey: Self.discoverSourceGroupKey)
            }
        }
        guard !restoredDestination else { return }
        guard current == .home, preference == "lastSite" || preference == "lastPython",
              LocalHomeSourceSelection.saved(python: preference == "lastPython", defaults: defaults) != nil else {
            restoredDestination = true
            return
        }
        let desired = store.subscription.flatMap { config in
            LocalHomeSourceSelection.destination(preference, available: sites.map { selection(for: $0, origin: config.origin) }, defaults: defaults)
        }
        // Another category can already have a cached document when the target's restore has not begun.
        // Each category has one enabled owner; failed, disabled and deleted entries settle on home.
        let targetGroup: LocalSourceGroup = preference == "lastPython" ? .python : .subscription
        if desired == nil, store.subscriptions.contains(where: { entry in
            entry.enabled && (store.localSourceGroups[entry.address] ?? .subscription) == targetGroup
                && store.documents[entry.address] == nil && store.subscriptionErrors[entry.address] == nil
        }) { return }
        restoredDestination = true
        guard let config = store.subscription, let desired,
              let site = sites.first(where: { selection(for: $0, origin: config.origin) == desired }) else { return }
        select(site)
    }

    private func select(_ site: Site) {
        store.cancelResume()
        let group = store.localSourceGroup(for: site)
        let section: AppSection = group == .python ? .python : .sites
        pickedSites[section] = site
        if let config = store.subscription { selection(for: site, origin: config.origin).save() }
        let destination = sourcePickerDestination == .home || sourcePickerDestination == .discover ? AppSection.discover : sourcePickerDestination
        if destination == .discover {
            discoverSourceGroup = group
            YingxiaFilmStorage.defaults.set(group.rawValue, forKey: Self.discoverSourceGroupKey)
        }
        store.section = destination
        visited.insert(destination)
    }

    /// The sheet's stable owner, not its content's DismissAction, commits navigation.
    /// Replacing a source-keyed stack while it is presenting can dismiss the host cover.
    private func completeSourceSelection() {
        let choice = sourcePicker.didDismiss()
        synchronizeSources()
        switch choice {
        case .site(let site): select(site)
        case .home: selectHome()
        case nil: break
        }
    }

    private func selectHome() {
        store.cancelResume()
        // HTML selection has already been saved by the selector. Its source.id
        // controls actual source changes; returning to it preserves web history.
        // Explicit native Home still resets a pushed native detail stack.
        if LocalHTMLHomeStore.load().active == nil { homeRevision += 1 }
        homeResetID = UUID()
        store.section = .home
        visited.insert(.home)
    }

    private func sourceKind(for section: AppSection) -> LocalHomeSourceKind {
        switch section {
        case .python: .python
        case .discover: discoverSourceGroup == .python ? .python : .sites
        case .home: htmlHomeSelected ? .html : .sites
        default: .sites
        }
    }

    private func openHomeSources() {
        restoredDestination = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        presentSources(sourceKind(for: current), destination: current)
    }

    private func presentSources(_ kind: LocalHomeSourceKind, destination: AppSection) {
        store.cancelResume()
        sourcePickerDestination = destination
        // The owner retains its pending choice until the actual dismissal completion.
        sourcePicker.present(kind)
    }

    private var dockInset: CGFloat {
        measuredDockHeight > 0 ? measuredDockHeight
            : LocalDockLayout.inset(showsMusic: store.music.showsStrip(videoPlaying: store.playing != nil))
    }

    private func scrolled(id: UUID, active: Bool) {
        if active { activeScrollObservers.insert(id) } else { activeScrollObservers.remove(id) }
        let hidden = !activeScrollObservers.isEmpty
        guard dockHiddenByScroll != hidden else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: hidden ? 0.16 : 0.18)) { dockHiddenByScroll = hidden }
    }

    private func revealDock() {
        activeScrollObservers.removeAll()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { dockHiddenByScroll = false }
    }

    private var hidesFloatingDockLabels: Bool {
        UIDevice.current.userInterfaceIdiom == .phone || horizontalSizeClass == .compact
    }

    private var floatingDockSelection: Binding<String> {
        Binding(get: {
            switch current {
            case .home: "home"
            case .discover, .sites, .python: "discover"
            case .favorites: "favorites"
            case .settings, .more, .history, .push: "settings"
            case .search: "search"
            default: ""
            }
        }, set: { selectDockItem($0) })
    }

    private var floatingDockItems: [MediaFloatingTabBarItem] {
        let menu = categoryMenu.map { AnyView($0) }
        return [
            .init(id: "home", title: AppSection.home.title, symbol: "house.fill", contextMenu: menu,
                  accessibilityIdentifier: "local.dock.home"),
            .init(id: "discover", title: AppSection.discover.title, symbol: AppSection.discover.icon, contextMenu: menu,
                  accessibilityIdentifier: "local.dock.discover"),
            .init(id: "favorites", title: AppSection.favorites.title, symbol: AppSection.favorites.icon, contextMenu: menu,
                  accessibilityIdentifier: "local.dock.favorites"),
            .init(id: "settings", title: AppSection.settings.title, symbol: "gearshape.fill", contextMenu: menu,
                  accessibilityIdentifier: "local.dock.settings"),
            .init(id: "search", title: "搜索", symbol: "magnifyingglass", detached: true, contextMenu: menu,
                  accessibilityIdentifier: "local.search")
        ]
    }

    private func selectDockItem(_ id: String) {
        switch id {
        case "home": selectHome()
        case "discover": selectSection(.discover)
        case "favorites": selectSection(.favorites)
        case "settings": selectSection(.settings)
        case "search": selectSection(.search)
        default: break
        }
    }

    private func reselectDockItem(_ id: String) {
        if id == "home" { selectHome() }
    }

    private func selectSection(_ section: AppSection) {
        restoredDestination = true
        guard current != section else { return }
        store.cancelResume()
        visited.insert(section)
        store.section = section
    }
}

struct LocalContinueWatching: View {
    @Environment(Store.self) private var store
    @AppStorage("local.home.continueWatching") private var enabled = true
    var body: some View {
        WithPerceptionTracking {
            if enabled, !store.visibleHistory.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Button { store.cancelResume(); store.section = .history } label: {
                        HStack {
                            Text("继续观看").font(.title3.weight(.bold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        }.contentShape(Rectangle()).frame(minHeight: 44)
                    }.buttonStyle(.plain).padding(.horizontal, 17)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(store.visibleHistory.prefix(12)) { entry in HistoryCard(entry: entry) }
                        }.padding(.horizontal, 17)
                    }
                }.accessibilityIdentifier("home.continueWatching")
            }
        }
    }
}
#endif
