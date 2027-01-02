import SwiftUI

/// One item in a feature-module floating tab bar.
public struct MediaFloatingTabBarItem: Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    public let detached: Bool
    public let contextMenu: AnyView?
    public let accessibilityIdentifier: String?
    /// Optional pre-rendered artwork supplied by a host (for example a user icon).
    /// The shared bar still owns its size, hit target and selection treatment.
    public let customIcon: AnyView?

    public init(id: String, title: String, symbol: String, detached: Bool = false,
                contextMenu: AnyView? = nil, accessibilityIdentifier: String? = nil,
                customIcon: AnyView? = nil) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.detached = detached
        self.contextMenu = contextMenu
        self.accessibilityIdentifier = accessibilityIdentifier
        self.customIcon = customIcon
    }
}

/// A feature-module counterpart of the reading module's `FloatingRootTabBar`.
/// It uses the same capsule, item widths, hit targets, icon sizing, search bubble,
/// wrapping rules, selection motion and scroll-only reservation geometry.
public struct MediaFloatingTabBar: View {
    public static let clearance: CGFloat = 59 // 55pt measured surface + 4pt top spacing

    /// The reference surface ends 21pt above the display bottom, not at the
    /// 34pt home-indicator safe-area boundary. Never use a screen-global window.
    public static func bottomOverlap(safeAreaBottom: CGFloat) -> CGFloat {
        FloatingMediaMetrics.bottomOverlap(safeAreaBottom: safeAreaBottom)
    }

    public let items: [MediaFloatingTabBarItem]
    @Binding private var selection: String
    public var hidesLabels: Bool
    public var tint: Color
    public var iconSize: CGFloat
    private let reduceTransparencyOverride: Bool?
    public var onReselect: (String) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.readccMediaGlassEnabled) private var glassEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var labelLineHeight: CGFloat = 34.0 / 3.0
    @ScaledMetric(relativeTo: .caption2) private var labelFontSize: CGFloat = 9
    @Namespace private var selectionNamespace

    public init(items: [MediaFloatingTabBarItem], selection: Binding<String>,
                hidesLabels: Bool = false, tint: Color = .accentColor,
                iconSize: CGFloat = 27, reduceTransparencyOverride: Bool? = nil,
                onReselect: @escaping (String) -> Void = { _ in }) {
        self.items = items
        self._selection = selection
        self.reduceTransparencyOverride = reduceTransparencyOverride
        self.hidesLabels = hidesLabels
        self.tint = tint
        self.iconSize = FloatingMediaMetrics.sanitizedIconSize(iconSize)
        self.onReselect = onReselect
    }

    private var mainItems: [MediaFloatingTabBarItem] { items.filter { !$0.detached } }
    private var detachedItem: MediaFloatingTabBarItem? { items.first { $0.detached } }
    private var drawnLabelsHidden: Bool { hidesLabels || mainItems.isEmpty }
    private var drawnIconSize: CGFloat { FloatingMediaMetrics.sanitizedIconSize(iconSize) }
    private var barHeight: CGFloat {
        FloatingMediaMetrics.visibleHeight(iconSize: drawnIconSize, lineHeight: labelLineHeight,
                                          hidesLabels: drawnLabelsHidden,
                                          accessibilityText: dynamicTypeSize.isAccessibilitySize)
    }

    public var body: some View {
        FloatingMediaContentsLayout(mainCount: mainItems.count, hasDetached: detachedItem != nil,
                                    rowHeight: barHeight) {
            if !mainItems.isEmpty {
                FloatingMediaMainItemsLayout(rowHeight: barHeight) {
                    ForEach(mainItems) { item in tabButton(item, height: barHeight - 8) }
                }
                .padding(.horizontal, FloatingMediaMetrics.mainHorizontalPadding)
                .background { MediaFloatingBarSurface(shape: Capsule(style: .continuous)).allowsHitTesting(false) }
            }
            if let detachedItem { detachedButton(detachedItem, diameter: FloatingMediaMetrics.compactHeight) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("mediaTab.floatingBar")
        .environment(\.readccMediaGlassEnabled, glassEnabled && reduceTransparencyOverride != true)
    }

    private func tabButton(_ item: MediaFloatingTabBarItem, height: CGFloat) -> some View {
        let button = Button { select(item.id) } label: {
            VStack(spacing: 0) {
                // 29pt icon slot + 34px caption at 3×. Keep artwork centred in the slot,
                // not baseline-aligned with the caption or stretched to the hit frame.
                icon(for: item)
                    .frame(width: drawnIconSize, height: drawnIconSize)
                    .padding(.vertical, 1)
                if !drawnLabelsHidden {
                    Text(item.title).font(.system(size: labelFontSize, weight: .semibold))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.85)
                        .frame(height: labelLineHeight * (dynamicTypeSize.isAccessibilitySize ? 2 : 1))
                }
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                if selection == item.id {
                    MediaGlassSelectionSurface(
                        shape: Capsule(style: .continuous),
                        tint: tint
                    )
                    .matchedGeometryEffect(id: "media-tab-selection", in: selectionNamespace)
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88), value: selection)
            .padding(.horizontal, 2)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selection == item.id ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier(item.accessibilityIdentifier ?? "tab.\(item.id)")
        if let menu = item.contextMenu { return AnyView(button.contextMenu { menu }) }
        return AnyView(button)
    }

    @ViewBuilder
    private func icon(for item: MediaFloatingTabBarItem) -> some View {
        if let customIcon = item.customIcon {
            customIcon
        } else {
            Image(systemName: item.symbol)
                .font(.system(size: drawnIconSize, weight: .regular))
                .symbolRenderingMode(.monochrome)
                .imageScale(!drawnLabelsHidden && drawnIconSize == FloatingMediaMetrics.iconSize ? .small : .medium)
                .accessibilityHidden(true)
        }
    }

    private func detachedButton(_ item: MediaFloatingTabBarItem, diameter: CGFloat) -> some View {
        let button = Button { select(item.id) } label: {
            ZStack {
                MediaFloatingBarSurface(shape: Circle())
                if selection == item.id {
                    MediaGlassSelectionSurface(shape: Circle(), tint: tint).padding(5)
                        .matchedGeometryEffect(id: "media-tab-selection", in: selectionNamespace)
                }
                icon(for: item)
                    .frame(width: drawnIconSize, height: drawnIconSize)
                    .foregroundStyle(Color.primary)
            }
            .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88), value: selection)
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selection == item.id ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier(item.accessibilityIdentifier ?? "tab.\(item.id)")
        if let menu = item.contextMenu { return AnyView(button.contextMenu { menu }) }
        return AnyView(button)
    }

    private func select(_ id: String) {
        if selection == id { onReselect(id) }
        else { withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.88)) { selection = id } }
    }
}

/// One layout model for media and reading hosts. The detached button's 55pt
/// frame is the visible circle; extra hit padding must never grow the 8pt gap.
public struct FloatingMediaMetrics: Equatable {
    public static let minimumHitSize: CGFloat = 48
    public static let minimumContentHeight: CGFloat = 47
    public static let surfacePadding: CGFloat = 4
    static let mainHorizontalPadding: CGFloat = 2
    static let horizontalMargin: CGFloat = 21
    public static let iconSize: CGFloat = 27
    public static let maximumItemWidth: CGFloat = 80
    public static let threeTabItemWidth: CGFloat = 82
    public static let maximumWidth: CGFloat = 560
    public static let compactHeight: CGFloat = minimumContentHeight + surfacePadding * 2
    public static let topSpacing: CGFloat = 4
    static let rowSpacing: CGFloat = 4

    static func bottomOverlap(safeAreaBottom: CGFloat) -> CGFloat {
        guard safeAreaBottom.isFinite else { return 0 }
        return min(13, max(0, safeAreaBottom - 21))
    }

    static func sanitizedIconSize(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return Self.iconSize }
        return min(max(value, 20), 36)
    }

    public static func visibleHeight(iconSize: CGFloat = Self.iconSize, lineHeight: CGFloat,
                                     hidesLabels: Bool, accessibilityText: Bool) -> CGFloat {
        let line = lineHeight.isFinite ? max(0, lineHeight) : 34.0 / 3.0
        let text = hidesLabels ? 0 : line * (accessibilityText ? 2 : 1) + 2
        return max(minimumContentHeight, sanitizedIconSize(iconSize) + text + 3) + surfacePadding * 2
    }

    public let capsuleWidth: CGFloat
    public let detachedHitWidth: CGFloat
    public let gap: CGFloat
    public let contentWidth: CGFloat
    public let rows: Int
    public let columns: Int
    public let itemWidth: CGFloat
    public let mainHeight: CGFloat
    public let totalHeight: CGFloat
    public let touchHeight: CGFloat

    public init(availableWidth: CGFloat, mainCount: Int, hasDetached: Bool, rowHeight: CGFloat) {
        let usable = max(0, min(max(0, availableWidth.isFinite ? availableWidth : 0) - Self.horizontalMargin * 2, Self.maximumWidth))
        detachedHitWidth = hasDetached ? Self.compactHeight : 0
        gap = mainCount > 0 && hasDetached ? 8 : 0
        let padding = mainCount > 0 ? Self.mainHorizontalPadding * 2 : 0
        let mainSpace = max(0, usable - detachedHitWidth - gap - padding)
        columns = mainCount > 0 ? min(mainCount, max(1, Int(mainSpace / Self.minimumHitSize))) : 0
        rows = columns > 0 ? (mainCount + columns - 1) / columns : 0
        let limit = mainCount == 3 && columns == 3 ? Self.threeTabItemWidth : Self.maximumItemWidth
        itemWidth = columns > 0 ? max(Self.minimumHitSize, min(limit, mainSpace / CGFloat(columns))) : 0
        capsuleWidth = columns > 0 ? CGFloat(columns) * itemWidth + padding : 0
        contentWidth = capsuleWidth + gap + detachedHitWidth
        touchHeight = max(Self.compactHeight, rowHeight.isFinite ? rowHeight : Self.compactHeight)
        mainHeight = CGFloat(rows) * touchHeight + CGFloat(max(0, rows - 1)) * Self.rowSpacing
        totalHeight = max(mainHeight, detachedHitWidth)
    }
}

private struct FloatingMediaContentsLayout: Layout {
    let mainCount: Int
    let hasDetached: Bool
    let rowHeight: CGFloat

    private func metrics(_ width: CGFloat) -> FloatingMediaMetrics {
        FloatingMediaMetrics(availableWidth: width, mainCount: mainCount, hasDetached: hasDetached,
                             rowHeight: rowHeight)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(0, proposal.width ?? FloatingMediaMetrics.maximumWidth)
        return CGSize(width: width, height: metrics(width).totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let m = metrics(bounds.width)
        let x = bounds.minX + (bounds.width - m.contentWidth) / 2
        var index = 0
        if mainCount > 0, subviews.indices.contains(index) {
            subviews[index].place(at: CGPoint(x: x, y: bounds.midY - m.mainHeight / 2), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: m.capsuleWidth, height: m.mainHeight))
            index += 1
        }
        if hasDetached, subviews.indices.contains(index) {
            subviews[index].place(at: CGPoint(x: x + m.capsuleWidth + m.gap,
                                              y: bounds.midY - m.detachedHitWidth / 2), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: m.detachedHitWidth, height: m.detachedHitWidth))
        }
    }
}

private struct FloatingMediaMainItemsLayout: Layout {
    let rowHeight: CGFloat

    private func geometry(_ width: CGFloat, count: Int) -> (columns: Int, itemWidth: CGFloat, height: CGFloat) {
        guard count > 0 else { return (1, 0, 0) }
        let columns = min(count, max(1, Int(max(0, width) / FloatingMediaMetrics.minimumHitSize)))
        let rows = (count + columns - 1) / columns
        return (columns, width / CGFloat(columns), CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * FloatingMediaMetrics.rowSpacing)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(0, proposal.width ?? CGFloat(subviews.count) * FloatingMediaMetrics.maximumItemWidth)
        return CGSize(width: width, height: geometry(width, count: subviews.count).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let g = geometry(bounds.width, count: subviews.count)
        for index in subviews.indices {
            subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(index % g.columns) * g.itemWidth,
                                              y: bounds.minY + CGFloat(index / g.columns) * (rowHeight + FloatingMediaMetrics.rowSpacing)),
                                   anchor: .topLeading,
                                   proposal: ProposedViewSize(width: g.itemWidth, height: rowHeight))
        }
    }
}

/// Only the overlay uses this adjustment. Never extend the navigation stack,
/// the keyboard observer, or the scroll view into the home-indicator region.
public struct MediaFloatingBarPlacement<Bar: View>: View {
    private let bar: () -> Bar

    public init(@ViewBuilder bar: @escaping () -> Bar) { self.bar = bar }

    public var body: some View {
        GeometryReader { viewport in
            bar()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(y: MediaFloatingTabBar.bottomOverlap(safeAreaBottom: viewport.safeAreaInsets.bottom))
        }
    }
}

private struct MediaFloatingBarHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Full-size-page overlay with only scroll-content and scroll-indicator clearance,
/// matching the reading module's FloatingRootTabBarContainer.
public struct MediaFloatingTabBarContainer<Bar: View>: ViewModifier {
    public let isPresented: Bool
    private let bar: () -> Bar
    @State private var barHeight: CGFloat = 0

    public init(isPresented: Bool, @ViewBuilder bar: @escaping () -> Bar) {
        self.isPresented = isPresented
        self.bar = bar
    }

    public func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentMargins(.bottom, isPresented ? barHeight : 0, for: .scrollContent)
            .contentMargins(.bottom, isPresented ? barHeight : 0, for: .scrollIndicators)
            .overlay(alignment: .bottom) {
                if isPresented {
                    MediaFloatingBarPlacement {
                        bar().fixedSize(horizontal: false, vertical: true)
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: MediaFloatingBarHeightKey.self, value: geometry.size.height)
                                }
                            }
                    }
                }
            }
            .onPreferenceChange(MediaFloatingBarHeightKey.self) { height in
                guard height.isFinite, height > 0, abs(height - barHeight) > 0.5 else { return }
                barHeight = height
            }
    }
}

public extension View {
    func mediaFloatingTabBar<Bar: View>(isPresented: Bool,
                                        @ViewBuilder bar: @escaping () -> Bar) -> some View {
        modifier(MediaFloatingTabBarContainer(isPresented: isPresented, bar: bar))
    }
}
