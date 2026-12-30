import SwiftUI
import UIKit
import ReadccMediaChrome

/// Geometry shared by the real controls and the layout tests. The bar never owns a
/// horizontal scroll view: on narrow widths it wraps into a second row instead of moving
/// under the user's finger. Artwork stays compact; each control keeps a 48pt hit frame.
struct FloatingRootTabBarLayout: Equatable {
    static let minimumHitSize: CGFloat = 48
    static let minimumContentHeight: CGFloat = 52
    static let surfacePadding = DSSpacing.xs
    static let topSpacing = DSSpacing.xs
    static let bottomSpacing: CGFloat = 0
    static let defaultIconSize: CGFloat = 27
    static let compactHeight = DSLayout.minimumTapTarget + surfacePadding * 2
    static func visibleHeight(iconSize: CGFloat, lineHeight: CGFloat,
                              hidesLabels: Bool, accessibilityText: Bool) -> CGFloat {
        let icon = RootTabIconRenderer.sanitizedIconSize(iconSize)
        let text = hidesLabels ? 0 : lineHeight * (accessibilityText ? 2 : 1) + DSSpacing.xxs
        return max(minimumContentHeight, icon + text + DSSpacing.xs) + surfacePadding * 2
    }
    static let maximumItemWidth: CGFloat = 80
    static let threeTabItemWidth: CGFloat = 82
    static let maximumWidth: CGFloat = 560
    static let hitExpansion: CGFloat = 6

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
        let count = max(0, mainTabCount)
        self.height = max(Self.compactHeight, height)
        searchDiameter = hasSearch ? Self.compactHeight : 0
        searchHitWidth = hasSearch ? searchDiameter + Self.hitExpansion * 2 : 0
        gap = count > 0 && hasSearch ? DSSpacing.sm : 0
        let padding = count > 0 ? Self.surfacePadding * 2 : 0
        let available = max(0, availableWidth.isFinite ? availableWidth : 0)
        let usable = max(0, min(available - DSSpacing.lg * 2, Self.maximumWidth))
        let mainSpace = max(0, usable - searchHitWidth - gap - padding)
        columns = count > 0 ? min(count, max(1, Int(mainSpace / Self.minimumHitSize))) : 0
        rows = columns > 0 ? (count + columns - 1) / columns : 0
        let itemLimit = count == 3 && columns == 3 ? Self.threeTabItemWidth : Self.maximumItemWidth
        itemWidth = columns > 0 ? max(Self.minimumHitSize, min(itemLimit, mainSpace / CGFloat(columns))) : 0
        capsuleWidth = columns > 0 ? CGFloat(columns) * itemWidth + padding : 0
        contentWidth = capsuleWidth + gap + searchHitWidth
        viewportWidth = contentWidth
        touchHeight = self.height + Self.hitExpansion * 2
        mainHeight = CGFloat(rows) * touchHeight + CGFloat(max(0, rows - 1)) * DSSpacing.xs
        totalHeight = max(mainHeight, searchHitWidth)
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
