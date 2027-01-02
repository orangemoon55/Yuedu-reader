import SwiftUI
import UIKit
import ReadccMediaChrome

/// Geometry shared by the real controls and the layout tests. The bar never owns a
/// horizontal scroll view: on narrow widths it wraps into a second row instead of moving
/// under the user's finger. Artwork stays compact; each control keeps a 48pt hit frame.
struct FloatingRootTabBarLayout: Equatable {
    static let minimumHitSize = FloatingMediaMetrics.minimumHitSize
    static let minimumContentHeight = FloatingMediaMetrics.minimumContentHeight
    static let surfacePadding = FloatingMediaMetrics.surfacePadding
    static let topSpacing = FloatingMediaMetrics.topSpacing
    static let bottomSpacing: CGFloat = 0
    static let defaultIconSize: CGFloat = 27
    static let compactHeight = FloatingMediaMetrics.compactHeight
    static func visibleHeight(iconSize: CGFloat, lineHeight: CGFloat,
                              hidesLabels: Bool, accessibilityText: Bool) -> CGFloat {
        FloatingMediaMetrics.visibleHeight(iconSize: iconSize, lineHeight: lineHeight,
                                           hidesLabels: hidesLabels, accessibilityText: accessibilityText)
    }
    static let maximumItemWidth = FloatingMediaMetrics.maximumItemWidth
    static let threeTabItemWidth = FloatingMediaMetrics.threeTabItemWidth
    static let maximumWidth = FloatingMediaMetrics.maximumWidth

    let itemWidth: CGFloat
    let capsuleWidth: CGFloat
    let searchDiameter: CGFloat
    let searchHitWidth: CGFloat
    let gap: CGFloat
    let contentWidth: CGFloat
    let viewportWidth: CGFloat
    let height: CGFloat
    let columns: Int
    let rows: Int
    let touchHeight: CGFloat
    let mainHeight: CGFloat
    let totalHeight: CGFloat

    init(availableWidth: CGFloat, mainTabCount: Int, hasSearch: Bool, height: CGFloat) {
        let layout = FloatingMediaMetrics(availableWidth: availableWidth, mainCount: max(0, mainTabCount),
                                          hasDetached: hasSearch, rowHeight: height)
        self.height = layout.touchHeight
        searchDiameter = layout.detachedHitWidth
        searchHitWidth = layout.detachedHitWidth
        gap = layout.gap
        columns = layout.columns
        rows = layout.rows
        itemWidth = layout.itemWidth
        capsuleWidth = layout.capsuleWidth
        contentWidth = layout.contentWidth
        viewportWidth = layout.contentWidth
        touchHeight = layout.touchHeight
        mainHeight = layout.mainHeight
        totalHeight = layout.totalHeight
    }
}

/// A presentation of the existing TabView selection, never another navigation owner.
/// Search retains its own icon and route, but occupies the detached trailing circle.
struct FloatingRootTabBar: View {
    let tabs: [RootTabItem]
    @Binding var selection: RootTabItem
    var hidesLabels = false
    var iconSize: CGFloat = FloatingRootTabBarLayout.defaultIconSize
    var tint: Color = .accentColor
    var customIcon: (RootTabItem) -> RootTabRenderedIcon? = { _ in nil }
    /// Media destinations revealed by a native long-press menu on Explore / Bookshelf.
    var mediaQuickAction: (MediaHubKind, Bool) -> Void = { _, _ in }
    var mediaDefaultAction: ((Bool) -> Void)? = nil
    /// Deterministic preview/testing input; nil follows the read-only system environment.
    var reduceTransparencyOverride: Bool? = nil

    var mainTabs: [RootTabItem] { tabs.filter { $0 != .search } }
    var hasSearch: Bool { tabs.contains(.search) }

    private func item(_ tab: RootTabItem) -> MediaFloatingTabBarItem {
        let artwork = customIcon(tab).map { rendered in
            AnyView(Image(uiImage: rendered.image)
                .renderingMode(rendered.isTemplate ? .template : .original)
                .resizable().scaledToFit())
        }
        let menu: AnyView? = (tab == .explore || tab == .bookshelf)
            ? AnyView(RootTabMediaMenuItems(tab: tab, onSelect: mediaQuickAction, onDefault: mediaDefaultAction)) : nil
        return MediaFloatingTabBarItem(id: tab.rawValue, title: localized(tab.titleKey),
            symbol: tab.defaultSystemImage, detached: tab == .search, contextMenu: menu,
            accessibilityIdentifier: "rootTab.\(tab.rawValue)", customIcon: artwork)
    }

    private func route(_ id: String) {
        guard let destination = RootTabItem(rawValue: id), tabs.contains(destination) else { return }
        selection = destination
    }

    var body: some View {
        MediaFloatingTabBar(items: tabs.map { item($0) },
            selection: Binding(get: { selection.rawValue }, set: { route($0) }),
            hidesLabels: hidesLabels, tint: tint, iconSize: RootTabIconRenderer.sanitizedIconSize(iconSize),
            reduceTransparencyOverride: reduceTransparencyOverride, onReselect: { route($0) })
            .accessibilityIdentifier("rootTab.floatingBar")
    }
}
