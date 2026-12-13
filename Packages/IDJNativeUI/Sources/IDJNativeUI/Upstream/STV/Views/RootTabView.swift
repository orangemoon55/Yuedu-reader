import SwiftUI

private struct DramaCategoryMenuKey: EnvironmentKey { static let defaultValue: AnyView? = nil }
extension EnvironmentValues {
    var dramaCategoryMenu: AnyView? {
        get { self[DramaCategoryMenuKey.self] }
        set { self[DramaCategoryMenuKey.self] = newValue }
    }
}

private struct RootTabActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var rootTabActive: Bool {
        get { self[RootTabActiveKey.self] }
        set { self[RootTabActiveKey.self] = newValue }
    }
}
// Native root orchestration adapted from RootTabView; excluded role tabs never instantiate.
struct RootTabView: View {
    struct TabItem: Identifiable, Equatable {
        let id: Int
        let title: String
        let symbol: String
    }
    static let searchTabId = 5
    @ObservedObject private var gate = SourceGate.shared
    @State private var tab: Int
    @State private var mountedTabs: Set<Int>
    @State private var paths = Array(repeating: NavigationPath(), count: 7)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(isLibrary: Bool = false) {
        let initial = isLibrary ? 4 : 0
        _tab = State(initialValue: initial)
        _mountedTabs = State(initialValue: [initial])
    }
    private var items: [TabItem] { [
        .init(id: 0, title: "首页", symbol: "house.fill"),
        .init(id: 2, title: "找剧", symbol: "square.grid.2x2.fill"),
        .init(id: 4, title: "我的", symbol: "person.crop.circle.fill")
    ] + (gate.showTVBoxTab ? [.init(id: 6, title: "TVBox", symbol: "tv.fill")] : []) }
    var body: some View {
        GeometryReader { geo in
            let metrics = LayoutMetrics(width: geo.size.width, height: geo.size.height)
            let showNav = paths[tab].isEmpty
            ZStack(alignment: .leading) {
                ZStack {
                    tabSlot(0, metrics: metrics) { HomeView() }
                    tabSlot(2, metrics: metrics) { CategoryView() }
                    tabSlot(4, metrics: metrics) { ProfileView() }
                    tabSlot(5, metrics: metrics) { SearchView() }
                    if gate.showTVBoxTab { tabSlot(6, metrics: metrics) { TVBoxHubView() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(STVTheme.bg.ignoresSafeArea())
                .tint(STVTheme.accent)
                .overlay(alignment: .bottom) {
                    if showNav && !metrics.useRail {
                        GlassTabBar(selection: $tab, items: items, searchTag: Self.searchTabId) { i in paths[i] = NavigationPath() }
                    }
                }
                if showNav && metrics.useRail {
                    GlassNavigationRail(selection: $tab, items: items, searchTag: Self.searchTabId) { i in paths[i] = NavigationPath() }
                }
            }
            .environment(\.layoutMetrics, metrics)
        }
        .compatOnChange(of: tab) { next in mountedTabs.insert(next) }
        .compatOnChange(of: gate.showTVBoxTab) { show in if !show && tab == 6 { tab = 0 } }
        .onAppear { Router.handler = { route in paths[tab].append(route) } }
        .onDisappear { Router.handler = nil }
    }
    @ViewBuilder private func tabSlot<V: View>(_ idx: Int, metrics: LayoutMetrics, @ViewBuilder content: () -> V) -> some View {
        if mountedTabs.contains(idx) || tab == idx {
            Stack(path: $paths[idx], reserveBottomBar: !metrics.useRail,
                  leadingRail: metrics.useRail ? metrics.railWidth : 0, content: content)
                .environment(\.rootTabActive, tab == idx)
                .opacity(tab == idx ? 1 : 0)
                .zIndex(tab == idx ? 1 : 0)
                .allowsHitTesting(tab == idx)
                .accessibilityHidden(tab != idx)
        }
    }
}

private struct Stack<V: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var path: NavigationPath
    var reserveBottomBar: Bool = true
    var leadingRail: CGFloat = 0
    @ViewBuilder var content: V
    @Namespace private var ns
    var body: some View {
        NavigationStack(path: $path) {
            content
                .environment(\.railLeadingInset, leadingRail)
                .padding(.leading, leadingRail)
                .toolbar(.hidden, for: .tabBar)
                .toolbarColorScheme(colorScheme, for: .navigationBar)
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: reserveBottomBar ? GlassTabBar.clearance : 0) }
                .routes()
        }.environment(\.zoomNS, ns)
    }
}

struct GlassTabBar: View {
    static let clearance: CGFloat = 72
    @Binding var selection: Int
    let items: [RootTabView.TabItem]
    var searchTag: Int? = nil
    var onReselect: (Int) -> Void = { _ in }
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appVisualTheme) private var visualTheme
    @State private var capsuleStretching = false
    @State private var stretchToken = 0

    private var barContent: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(items) { item in
                    NavBarItem(
                        id: item.id,
                        title: item.title,
                        symbol: item.symbol,
                        on: item.id == selection,
                        height: 50,
                        ns: ns,
                        stretching: capsuleStretching,
                        vertical: false
                    ) { pick(item.id) }
                        .accessibilityIdentifier("tab.\(item.id)")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .ymDockSurface(Capsule(style: .continuous))
            .animation(DS.geometryMotion(DS.continuityCapsule, reduce: reduceMotion), value: selection)

            if let searchTag {
                NavSearchButton(on: selection == searchTag, size: 60) { pick(searchTag) }
            }
        }
    }

    var body: some View {
        Group {
            if visualTheme == .liquidGlass {
                LiquidGlassGroup(spacing: 10) { barContent }
            } else {
                barContent
            }
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, 16)
        .padding(.bottom, -6)
    }

    private func pick(_ i: Int) {
        if i == selection {
            onReselect(i)
        } else {
            withAnimation(DS.motion(DS.continuityCapsule, reduce: reduceMotion)) {
                selection = i
            }
            triggerCapsuleStretch()
        }
    }

    private func triggerCapsuleStretch() {
        guard !reduceMotion else { return }
        stretchToken &+= 1
        let token = stretchToken
        withAnimation(.easeOut(duration: 0.14)) { capsuleStretching = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            guard stretchToken == token else { return }
            withAnimation(DS.continuityCapsule) { capsuleStretching = false }
        }
    }
}

/// One destination of the Yimeng-faithful tab bar / rail: hand-drawn double-pass crayon glyph + sliding obsidian/cream pill.
private struct NavBarItem: View {
    let id: Int
    let title: String
    let symbol: String
    let on: Bool
    let height: CGFloat
    let ns: Namespace.ID
    var stretching: Bool = false
    var vertical: Bool = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appVisualTheme) private var visualTheme

    @Environment(\.dramaCategoryMenu) private var categoryMenu
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                if let glyph = YMTabGlyph(rawValue: id) {
                    YMTabIcon(glyph: glyph, size: 21, active: on)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: on ? .semibold : .regular))
                        .frame(height: 21)
                }
                Text(title).font(.system(size: 10, weight: on ? .bold : .medium))
            }
            .foregroundStyle(on ? YMTheme.accent(scheme) : YMTheme.fg(scheme).opacity(0.72))
            .frame(maxWidth: .infinity).frame(height: height)
            .background {
                if on {
                    let stretchX: CGFloat = (stretching && !reduceMotion) ? (vertical ? 0.85 : 1.15) : 1.0
                    let stretchY: CGFloat = (stretching && !reduceMotion) ? (vertical ? 1.15 : 0.85) : 1.0
                    let pill = Capsule(style: .continuous)
                        .fill(
                            visualTheme == .liquidGlass
                                ? (scheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.18))
                                : (scheme == .dark ? Color.white.opacity(0.24) : Color.black.opacity(0.18))
                        )
                    if reduceMotion {
                        pill.transaction { $0.animation = nil }
                    } else {
                        pill
                            .scaleEffect(x: stretchX, y: stretchY)
                            .matchedGeometryEffect(id: "pill", in: ns)
                    }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.94))
        .contextMenu { if let categoryMenu { categoryMenu } }
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct NavSearchButton: View {
    let on: Bool
    let size: CGFloat
    var accessibilityID: String = "tab.search"
    let action: () -> Void
    @Environment(\.dramaCategoryMenu) private var categoryMenu
    var body: some View {
        Button(action: action) {
            YMTabIcon(glyph: .search, size: 20, active: on)
                .frame(width: size, height: size)
                .ymDockSurface(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.94))
        .contextMenu { if let categoryMenu { categoryMenu } }
        .accessibilityLabel("搜索")
        .accessibilityIdentifier(accessibilityID)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Vertical floating 72pt Yimeng-styled navigation rail for Expanded iPad / Stage Manager widths (>= 840pt).
struct GlassNavigationRail: View {
    @Binding var selection: Int
    let items: [RootTabView.TabItem]
    var searchTag: Int? = nil
    var onReselect: (Int) -> Void = { _ in }
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appVisualTheme) private var visualTheme
    @State private var capsuleStretching = false
    @State private var stretchToken = 0

    private var railContent: some View {
        VStack(spacing: 12) {
            if let searchTag {
                NavSearchButton(on: selection == searchTag, size: 48, accessibilityID: "home.search") { pick(searchTag) }
            }
            Spacer(minLength: 8)
            VStack(spacing: 6) {
                ForEach(items) { item in
                    NavBarItem(
                        id: item.id,
                        title: item.title,
                        symbol: item.symbol,
                        on: item.id == selection,
                        height: 52,
                        ns: ns,
                        stretching: capsuleStretching,
                        vertical: true
                    ) { pick(item.id) }
                        .accessibilityIdentifier("tab.\(item.id)")
                }
            }
            .frame(width: 56)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .ymDockSurface(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .animation(DS.geometryMotion(DS.continuityCapsule, reduce: reduceMotion), value: selection)
            Spacer(minLength: 8)
            if searchTag != nil {
                Color.clear.frame(height: 48)
            }
        }
    }

    var body: some View {
        Group {
            if visualTheme == .liquidGlass {
                LiquidGlassGroup(spacing: 12) { railContent }
            } else {
                railContent
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(width: 72, alignment: .leading)
        .padding(.vertical, 14)
    }

    private func pick(_ i: Int) {
        if i == selection {
            onReselect(i)
        } else {
            withAnimation(DS.motion(DS.continuityCapsule, reduce: reduceMotion)) {
                selection = i
            }
            triggerCapsuleStretch()
        }
    }

    private func triggerCapsuleStretch() {
        guard !reduceMotion else { return }
        stretchToken &+= 1
        let token = stretchToken
        withAnimation(.easeOut(duration: 0.14)) { capsuleStretching = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            guard stretchToken == token else { return }
            withAnimation(DS.continuityCapsule) { capsuleStretching = false }
        }
    }
}
