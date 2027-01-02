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
private struct LocalDockVisibleKey: EnvironmentKey { static let defaultValue = true }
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
    /// Discover keeps independent remembered sites and never routes Python through Home.
    @State private var discoverSourceGroup: LocalDiscoverRuntime = .subscription
    @State private var showsDiscoverSitePicker = false
    @State private var discoverPickerOwnsPresentation = false
    @State private var discoverManager: LocalDiscoverRuntime?
    @State private var discoverFailure = ""
    @State private var sourcePickerDestination: AppSection = .home
    @State private var metadataRevision = TMDBServiceSettings.identity
    @State private var keyboardVisible = false
    @State private var measuredDockHeight: CGFloat = 0
    @State private var dockHiddenByScroll = false
    @State private var activeScrollObservers: Set<UUID> = []
    @State private var restoredDestination = false
    @State private var homeRevision = 0
    @State private var homeResetID: UUID?
    @State private var libraryAddRequest = UUID()
    @State private var libraryRootVisible = false
    @State private var moduleChrome = false
    @State private var detailChrome = false
    @State private var searchOrigin: AppSection = .home
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let page: (AppSection) -> AnyView
    @Environment(\.filmCategoryMenu) private var categoryMenu
    private static let discoverSourceGroupKey = LocalDiscoverRuntime.storageKey
    private var isDiscoverSection: Bool { current == .discover || current == .sites || current == .python }
    private var discoverRuntime: LocalDiscoverRuntime { current == .python ? .python : current == .sites ? .subscription : discoverSourceGroup }
    private var current: AppSection {
        switch store.section {
        case .live: .home
        case .more: .settings
        default: store.section
        }
    }
    private var moduleOwnsDock: Bool { current == .resourceLibrary && moduleChrome }
    private var dockVisible: Bool { current != .search && !keyboardVisible && !moduleOwnsDock && !detailChrome && !dockHiddenByScroll }

    @ViewBuilder private func sectionStack(_ section: AppSection) -> some View {
        if section == .search {
            // DiscoverSearchView owns the only search stack.
            page(section).environment(\.usesLocalDock, false)
        } else {
            RouteStack(reset: section == .home ? homeResetID : nil) {
                WithPerceptionTracking {
                    if section == .sites || section == .python || section == .discover {
                        sourcePage(section)
                    } else if section == .profile {
                        page(section).environment(\.filmShowDiscoverRoot, selectHome)
                    } else { page(section) }
                }
            }
        }
    }

    var body: some View {
        WithPerceptionTracking {
            GeometryReader { viewport in
                WithPerceptionTracking {
                    ZStack {
                        ForEach(Array(visited).sorted { $0.rawValue < $1.rawValue }) { section in
                            WithPerceptionTracking {
                                sectionStack(section)
                                .environment(\.filmLibraryAddRequest, libraryAddRequest)
                                .environment(\.filmSearchOrigin, searchOrigin)
                                .frame(width: viewport.size.width, height: viewport.size.height)
                                .environment(\.localDiscoverRuntime, section == .discover ? discoverSourceGroup : section == .python ? .python : section == .sites ? .subscription : nil)
                                .environment(\.localDiscoverAnchorActive, current == section)
                                .environment(\.chooseLocalDiscoverRuntime, { chooseDiscoverRuntime($0) })
                                .environment(\.isLocalPageActive, current == section && !sourcePicker.blocksInput)
                                .environment(\.localDockInset, (keyboardVisible || moduleOwnsDock || detailChrome) ? 0 : dockInset)
                                .id(stackIdentity(section))
                                .opacity(current == section ? 1 : 0)
                                .disabled(current != section || sourcePicker.blocksInput)
                                .allowsHitTesting(current == section && !sourcePicker.blocksInput)
                                .accessibilityHidden(current != section || sourcePicker.blocksInput)
                                .zIndex(current == section ? 1 : 0)
                            }
                        }
                    }
                    .environment(\.localDockTop, (keyboardVisible || moduleOwnsDock || detailChrome) ? nil : viewport.frame(in: .global).maxY - dockInset)
                    .frame(width: viewport.size.width, height: viewport.size.height)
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
                                .offset(y: MediaFloatingTabBar.bottomOverlap(safeAreaBottom: viewport.safeAreaInsets.bottom))
                                .disabled(sourcePicker.blocksInput)
                                .allowsHitTesting(!sourcePicker.blocksInput)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                    }
                }
            }
            .overlayPreferenceValue(LocalDiscoverSourceAnchorKey.self) { anchor in
                GeometryReader { viewport in
                    if showsDiscoverSitePicker {
                        discoverSourceOverlay(anchor: anchor.map { viewport[$0] }, viewport: viewport)
                    }
                }
            }
            .environment(\.usesLocalDock, true)
            .environment(\.localDockVisible, dockVisible)
            .environment(\.localDockScrollEnabled, !keyboardVisible && !sourcePicker.blocksInput)
            .environment(\.localDockActivity, { id, active in scrolled(id: id, active: active) })
            .environment(\.openLocalHomeSources, { openHomeSources() })
            .onAppear { visited.insert(current); revealDock() }
            .task(id: sourceRevision) { synchronizeSources() }
            .appOnChange(of: store.section) { previous, destination in
                // Catalog links keep their original return stack.
                if destination == .search, previous != .search {
                    searchOrigin = previous == .live ? .home : (previous == .more ? .settings : previous)
                }
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                visited.insert(current)
                revealDock()
            }
            .onPreferenceChange(FilmDetailChromeKey.self) { detailChrome = $0 }
            .onPreferenceChange(FilmModuleChromeKey.self) { moduleChrome = $0 }
            .onPreferenceChange(FilmLibraryRootKey.self) { libraryRootVisible = $0 }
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
            .sheet(item: Binding(get: { discoverPickerOwnsPresentation ? nil : sourcePicker.presented }, set: { if $0 == nil && !discoverPickerOwnsPresentation { sourcePicker.close() } }),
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
            .appOnChange(of: showsDiscoverSitePicker) { _, shown in
                guard !shown, discoverPickerOwnsPresentation else { return }
                // The old overlay is removed before any source-keyed stack changes.
                discoverPickerOwnsPresentation = false
                completeSourceSelection()
            }
            .sheet(item: $discoverManager, onDismiss: { synchronizeSources() }) { runtime in
                RouteStack {
                    LocalSourceSettingsView(kind: runtime == .python ? .python : .subscription)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("完成") { discoverManager = nil } }
                    }
                }
                .environment(store)
            }
            .alert("站点切换失败", isPresented: Binding(get: { !discoverFailure.isEmpty }, set: { if !$0 { discoverFailure = "" } })) {
                Button("好", role: .cancel) { discoverFailure = "" }
            } message: { Text(discoverFailure) }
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
            SiteView(site: site, origin: config.origin, jarURL: config.spiderURL, discoveryRoot: true)
                .id(site.key + "|" + site.origin(or: config.origin).absoluteString)
        } else {
            VStack(spacing: 18) {
                Image(systemName: section.icon).font(.system(size: 44)).foregroundStyle(.secondary)
                Text(section == .python ? "选择 python 来源" : section == .discover ? "选择发现来源" : "选择站点").font(.title2)
                Button("选择来源") { presentSources(sourceKind(for: section), destination: section) }.buttonStyle(.borderedProminent)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).screenBackdrop()
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack(spacing: 8) {
                        LocalDiscoverSiteButton(title: "选择站点")
                        Spacer(minLength: 0)
                        LocalDiscoverRuntimeButton(runtime: discoverRuntime) { chooseDiscoverRuntime($0) }
                    }.padding(.horizontal, 16).padding(.vertical, 6).background(.regularMaterial)
                }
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
        let savedRuntime = defaults.string(forKey: Self.discoverSourceGroupKey)
        discoverSourceGroup = LocalDiscoverSourcePolicy.restoredRuntime(saved: savedRuntime, preference: preference)
        if let config = store.subscription {
            for section in [AppSection.sites, .python] {
                let remembered = pickedSites[section].map { selection(for: $0, origin: config.origin) }
                    ?? LocalHomeSourceSelection.saved(python: section == .python, defaults: defaults)
                pickedSites[section] = sites.first { selection(for: $0, origin: config.origin) == remembered }
            }
        } else { pickedSites = [:] }
        discoverSourceGroup = LocalDiscoverSourcePolicy.fallbackRuntime(
            current: discoverSourceGroup, hasSavedRuntime: savedRuntime.flatMap(LocalDiscoverRuntime.init(rawValue:)) != nil,
            hasSubscription: pickedSites[.sites] != nil, hasPython: pickedSites[.python] != nil)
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
            discoverSourceGroup = group == .python ? .python : .subscription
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
        case .discoverRuntime(let runtime): chooseDiscoverRuntime(runtime)
        case .manageDiscover(let runtime): discoverManager = runtime
        case nil: break
        }
    }

    private func selectHome() {
        store.cancelResume()
        // Home is always native, including for a retired saved HTML preference.
        homeRevision += 1
        homeResetID = UUID()
        store.section = .home
        visited.insert(.home)
    }

    private func sourceKind(for section: AppSection) -> LocalHomeSourceKind {
        switch section {
        case .python: .python
        case .discover: discoverSourceGroup == .python ? .python : .sites
        case .home: .sites
        default: .sites
        }
    }

    private func openHomeSources() {
        restoredDestination = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if isDiscoverSection {
            guard !sourcePicker.blocksInput else { return }
            sourcePickerDestination = .discover
            discoverPickerOwnsPresentation = true
            sourcePicker.present(sourceKind(for: current))
            showsDiscoverSitePicker = true
        } else { presentSources(sourceKind(for: current), destination: current) }
    }

    private func chooseDiscoverRuntime(_ runtime: LocalDiscoverRuntime) {
        guard !sourcePicker.blocksInput else { return }
        restoredDestination = true
        store.cancelResume()
        discoverSourceGroup = runtime
        YingxiaFilmStorage.defaults.set(runtime.rawValue, forKey: Self.discoverSourceGroupKey)
        visited.insert(.discover)
        store.section = .discover
    }

    private func closeDiscoverPicker(_ choice: LocalHomeSourcePicker.Choice? = nil) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if let choice { sourcePicker.choose(choice) } else { sourcePicker.close() }
        showsDiscoverSitePicker = false
    }

    private func presentSources(_ kind: LocalHomeSourceKind, destination: AppSection) {
        store.cancelResume()
        sourcePickerDestination = destination
        // The owner retains its pending choice until the actual dismissal completion.
        sourcePicker.present(kind)
    }

    @ViewBuilder private func discoverSourceOverlay(anchor: CGRect?, viewport: GeometryProxy) -> some View {
        let width = min(320, max(1, viewport.size.width - 28))
        let x = min(max(14, anchor?.minX ?? 16), max(14, viewport.size.width - width - 14))
        let y = max(8, anchor?.maxY ?? viewport.safeAreaInsets.top + 50) + 6
        let height = max(120, min(500, viewport.size.height - y - 14))
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.035).ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { closeDiscoverPicker() }.accessibilityHidden(true)
            LocalDiscoverSourcePanel(runtime: discoverRuntime, selected: site(for: current)) { closeDiscoverPicker($0) }
                .frame(width: width, height: height)
                .localGlassSurface(cornerRadius: 25)
                .environment(store)
                .environment(\.localGlassSharedBackdrop, false)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { closeDiscoverPicker() }
                .offset(x: x, y: y)
        }
        // Keyboard notifications may resize this overlay, but never key/recreate its input or the retained stack.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        // Regular phone sizes show the four small labels like the library rail.
        dynamicType.isAccessibilitySize
    }
    @Environment(\.dynamicTypeSize) private var dynamicType

    private var floatingDockSelection: Binding<String> {
        Binding(get: {
            switch current {
            case .home: "home"
            case .discover, .sites, .python, .resourceLibrary, .files: "library"
            case .favorites, .history, .profile, .downloads: "profile"
            case .settings, .more, .push: "settings"
            case .search: "search"
            default: ""
            }
        }, set: { selectDockItem($0) })
    }

    /// Only the avatar and the four isolated 3× ink masks are artwork. Labels,
    /// live glass, selection and button semantics remain native. Missing assets
    /// return nil so the original symbol still works in reduced resource builds.
    private func dockArtwork(_ name: String, original: Bool = false) -> AnyView? {
        guard let image = UIImage(named: "FilmDock" + name, in: .module, compatibleWith: nil),
              let pixels = image.cgImage else { return nil }
        return AnyView(Image(uiImage: image)
            .renderingMode(original ? .original : .template)
            .resizable().interpolation(.high)
            .frame(width: CGFloat(pixels.width) / 3, height: CGFloat(pixels.height) / 3)
            .accessibilityHidden(true))
    }

    private var floatingDockItems: [MediaFloatingTabBarItem] {
        let menu = categoryMenu.map { AnyView($0) }
        let adding = current == .resourceLibrary && libraryRootVisible
        return [
            .init(id: "home", title: "发现", symbol: "safari.fill", contextMenu: menu,
                  accessibilityIdentifier: "local.dock.home", customIcon: dockArtwork("Discover", original: true)),
            .init(id: "profile", title: "我的", symbol: AppSection.profile.icon, contextMenu: menu,
                  accessibilityIdentifier: "local.dock.profile", customIcon: dockArtwork("Profile")),
            .init(id: "library", title: "资源库", symbol: AppSection.resourceLibrary.icon, contextMenu: menu,
                  accessibilityIdentifier: "local.dock.library", customIcon: dockArtwork("Drive")),
            .init(id: "settings", title: AppSection.settings.title, symbol: "gearshape.fill", contextMenu: menu,
                  accessibilityIdentifier: "local.dock.settings", customIcon: dockArtwork("Gear")),
            adding ? .init(id: "add", title: "添加资源库", symbol: "externaldrive.badge.plus", detached: true,
                           accessibilityIdentifier: "local.library.add") :
                .init(id: "search", title: "搜索", symbol: "magnifyingglass", detached: true, contextMenu: menu,
                      accessibilityIdentifier: "local.search", customIcon: dockArtwork("Search"))
        ]
    }

    private func selectDockItem(_ id: String) {
        switch id {
        case "home": selectHome()
        case "library": selectSection(.resourceLibrary)
        case "profile": selectSection(.profile)
        case "settings": selectSection(.settings)
        case "add": libraryAddRequest = UUID()
        case "search":
            store.catalogSearchText = ""
            selectSection(.search)
        default: break
        }
    }

    private func reselectDockItem(_ id: String) {
        if id == "home" { selectHome() }
        else if id == "library" { selectSection(.resourceLibrary) }
        else if id == "profile" { selectSection(.profile) }
        else if id == "settings" { selectSection(.settings) }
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
