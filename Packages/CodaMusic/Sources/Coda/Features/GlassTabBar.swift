import SwiftUI

enum IOSTab: String, Hashable {
    case home, search, library
}

extension IOSTab {
    /// Bottom navigation order shared by iPhone and compact windows.
    static let barItems: [GlassTabBar.Item] = [
        .init(tab: .home, title: "排行", icon: "chart.bar"),
        .init(tab: .search, title: "发现", icon: "magnifyingglass"),
        .init(tab: .library, title: "我的", icon: "person.crop.circle"),
    ]
}

private struct CompactWindowLayoutKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactWindowLayout: Bool {
        get { self[CompactWindowLayoutKey.self] }
        set { self[CompactWindowLayoutKey.self] = newValue }
    }
    /// Host-supplied menu content keeps cross-category routing outside the music package.
    public var readccCategoryMenu: AnyView? {
        get { self[ReadccCategoryMenuKey.self] }
        set { self[ReadccCategoryMenuKey.self] = newValue }
    }
}

/// A rendering slot, not a second tab controller. No dependency on the host UI package.
public struct ReadccMusicDockRenderer {
    let render: @MainActor (Binding<String>, AnyView, ReadccTabBarMetrics, Color) -> AnyView
    public init(_ render: @escaping @MainActor (Binding<String>, AnyView, ReadccTabBarMetrics, Color) -> AnyView) {
        self.render = render
    }
}
private struct ReadccMusicDockKey: EnvironmentKey {
    static let defaultValue: ReadccMusicDockRenderer? = nil
}
extension EnvironmentValues {
    public var readccMusicDock: ReadccMusicDockRenderer? {
        get { self[ReadccMusicDockKey.self] }
        set { self[ReadccMusicDockKey.self] = newValue }
    }
}

private struct ReadccCategoryMenuKey: EnvironmentKey {
    static var defaultValue: AnyView? { nil }
}

/// Item rectangles partition the allocated bar, including its visual padding.
/// The leading/trailing items own the outer inset; adjacent cells never overlap.
struct GlassTabBarHitCellLayout: Equatable {
    let frame: CGRect

    init(cellWidth: CGFloat, contentHeight: CGFloat, index: Int, count: Int, inset: CGFloat) {
        let leadingInset = index == 0 ? inset : 0
        let trailingInset = index == count - 1 ? inset : 0
        frame = CGRect(x: CGFloat(index) * cellWidth - leadingInset,
                       y: -inset,
                       width: cellWidth + leadingInset + trailingInset,
                       height: contentHeight + inset * 2)
    }
}

/// The phone presentation is shared by iPhone and every compact app window.
struct PhonePageLayout: DynamicProperty {
    var contentInset: CGFloat { isEnabled ? Theme.Spacing.phonePage : Theme.Layout.contentInset }
    @Environment(\.compactWindowLayout) private var compactWindowLayout
    var isEnabled: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone || compactWindowLayout
        #else
        compactWindowLayout
        #endif
    }
}

enum WindowLayout {
    static let compactWidth: CGFloat = 760
    #if os(macOS)
    // Playback needs more room for two columns than browsing with a sidebar.
    static let singleColumnPlayerWidth: CGFloat = 1180
    #endif
    static let minimumWidth: CGFloat = 360
}


/// The navigation capsule stays fully expanded; every tab, search included,
/// is a regular item in it.
struct GlassTabBar: View {
    struct Item: Identifiable {
        let tab: IOSTab
        let title: LocalizedStringKey
        let icon: String
        var id: IOSTab { tab }
    }

    let items: [Item]
    @Binding var selection: IOSTab
    var onReselect: (IOSTab) -> Void = { _ in }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.returnToBookshelf) private var returnToBookshelf
    @Environment(\.readccCategoryMenu) private var categoryMenu
    @Environment(\.readccTabBarMetrics) private var embeddedMetrics

    private var hostMetrics: ReadccTabBarMetrics? {
        ReadccHostBridge.isEmbedded ? (embeddedMetrics ?? ReadccTabBarMetrics()) : nil
    }

    /// Finger x (in content space) while actively dragging the pill; nil at rest.
    @State private var dragX: CGFloat?
    @State private var isDragging = false

    private let innerInset: CGFloat = 4
    private var contentHeight: CGFloat { hostMetrics?.contentHeight ?? 56 }
    private var settle: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.30, dampingFraction: 0.88)
    }

    @Environment(\.readccMusicDock) private var sharedDock

    var body: some View {
        if let renderer = sharedDock, let metrics = hostMetrics, let menu = categoryMenu {
            // Both compact iPad and iPhone arrive here. Keep the same path binding,
            // tab-reset callback and native context menu. No overlay on legacy controls.
            renderer.render(Binding(get: { selection.rawValue }, set: { id in
                guard let tab = IOSTab(rawValue: id), items.contains(where: { $0.tab == tab }) else { return }
                activate(tab)
            }), menu, metrics, Theme.accent)
        } else {
            originalBar
        }
    }

    private var originalBar: some View {
        GeometryReader { geo in
            let count = max(items.count, 1)
            let cellW = max(geo.size.width, 1) / CGFloat(count)
            let selectedIndex = items.firstIndex { $0.tab == selection } ?? 0
            let restX = cellW * (CGFloat(selectedIndex) + 0.5)
            let pillX = isDragging
                ? min(max(dragX ?? restX, cellW / 2), geo.size.width - cellW / 2)
                : restX

            let controls = ZStack(alignment: .leading) {
                selectionPill
                    .frame(width: max(1, cellW - 2), height: contentHeight)
                    .position(x: pillX, y: geo.size.height / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let hitFrame = GlassTabBarHitCellLayout(
                        cellWidth: cellW, contentHeight: contentHeight,
                        index: index, count: items.count, inset: innerInset
                    ).frame
                    tabControl(item, hitSize: hitFrame.size)
                        .position(x: hitFrame.midX, y: hitFrame.midY)
                }
            }
            .contentShape(Rectangle())

            if ReadccHostBridge.isEmbedded {
                // No parent contact recognizer: Button and contextMenu own their touches.
                controls
            } else {
                controls.simultaneousGesture(standaloneDragGesture(cellW: cellW, count: count))
            }
        }
        .onDisappear { dragX = nil; isDragging = false }
        .frame(height: contentHeight)
        .padding(innerInset)
        .blocksTouchPassThrough(in: Capsule())
        .modifier(LegacyTabSurface())
        .frame(maxWidth: hostMetrics == nil ? .infinity : 3 * 82 + 2 * innerInset)
    }

    @ViewBuilder
    private func tabControl(_ item: Item, hitSize: CGSize) -> some View {
        if ReadccHostBridge.isEmbedded, let categoryMenu {
            tabButton(item, hitSize: hitSize)
                .contextMenu { categoryMenu }
                .accessibilityHint("长按切换阅读、短剧或影视")
        } else if CodaEmbeddedUIPolicy.showsReadingContextMenu(embedded: ReadccHostBridge.isEmbedded,
                                                       recommendation: item.tab == .home,
                                                       hasAction: returnToBookshelf != nil) {
            tabButton(item, hitSize: hitSize)
                .contextMenu {
                    Button {
                        returnToBookshelf?()
                    } label: {
                        Label("阅读", systemImage: "book")
                    }
                    .accessibilityIdentifier("codaTab.reading")
                }
                .accessibilityHint("长按显示阅读操作")
        } else {
            tabButton(item, hitSize: hitSize)
        }
    }

    private func tabButton(_ item: Item, hitSize: CGSize) -> some View {
        Button { activate(item.tab) } label: {
            itemLabel(item)
                .frame(width: hitSize.width, height: hitSize.height)
                .contentShape(Rectangle())
        }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(item.title))
            .accessibilityIdentifier("codaTab.\(item.tab)")
            .accessibilityAddTraits(selection == item.tab ? .isSelected : [])
    }

    private func standaloneDragGesture(cellW: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height), !items.isEmpty else { return }
                if !isDragging && abs(value.translation.width) < 8 { return }
                isDragging = true
                dragX = value.location.x
                let tab = items[index(for: value.location.x, cellW: cellW, count: count)].tab
                if tab != selection { selection = tab }
            }
            .onEnded { value in
                guard isDragging, !items.isEmpty else { return }
                let tab = items[index(for: value.location.x, cellW: cellW, count: count)].tab
                withAnimation(settle) { selection = tab; dragX = nil; isDragging = false }
            }
    }

    /// Embedded music uses the same solid navigation glyph vocabulary as Reading,
    /// Short Drama and Film. Standalone Coda retains its original outline symbols.
    private func navigationSymbol(_ item: GlassTabBar.Item) -> String {
        guard hostMetrics != nil else { return item.icon }
        switch item.tab {
        case .home: return "chart.bar.fill"
        case .search: return "magnifyingglass"
        case .library: return "person.crop.circle.fill"
        }
    }

    private func itemLabel(_ item: GlassTabBar.Item) -> some View {
        let iconSize = hostMetrics?.iconSize ?? 23
        return VStack(spacing: hostMetrics == nil ? 3 : 2) {
            Image(systemName: navigationSymbol(item))
                .font(.system(size: iconSize, weight: .regular))
                .frame(width: iconSize, height: iconSize)
                .accessibilityHidden(true)
            if hostMetrics?.showsLabels != false {
                Text(item.title)
                    .font(hostMetrics == nil ? .system(size: 10, weight: .semibold) : .caption.weight(.semibold))
                    .lineLimit(hostMetrics?.accessibilityText == true ? 2 : 1)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private var selectionPill: some View {
        RoundedRectangle(cornerRadius: min(24, contentHeight / 2), style: .continuous)
            .fill(Theme.accent.opacity(contrast == .increased ? 0.27 : (colorScheme == .dark ? 0.20 : 0.12)))
    }

    private func index(for x: CGFloat, cellW: CGFloat, count: Int) -> Int {
        min(max(Int(x / cellW), 0), count - 1)
    }

    private func activate(_ tab: IOSTab) {
        if selection == tab { onReselect(tab) }
        else { withAnimation(settle) { selection = tab } }
    }

}

/// Shared floating glass material for the tab capsule.
struct LegacyTabSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.modifier(FloatingGlassSurface(shape: Capsule()))
    }
}

/// Renders mini-player content inside either a system-owned tab accessory or
/// the material-backed compatibility overlay used before iOS 26.
///
/// Do not add a background for `bottomAccessory` or `inlineAccessory`: the
/// tab view owns their Liquid Glass surface and adding another material creates
/// a visibly nested card.
struct IOSMiniPlayerBar: View {
    enum Presentation {
        case bottomAccessory
        case inlineAccessory
        case legacyOverlay
        case compactOverlay

        var isInline: Bool { self == .inlineAccessory || self == .compactOverlay }
        var drawsBackground: Bool { self == .legacyOverlay || self == .compactOverlay }
    }

    @EnvironmentObject private var player: PlayerService
    let presentation: Presentation

    var body: some View {
        playerBarSurface
            .simultaneousGesture(expandGesture)
    }

    @ViewBuilder
    private var playerBarSurface: some View {
        if presentation.drawsBackground {
            content
                .blocksTouchPassThrough(in: Capsule())
                .modifier(FloatingGlassSurface(shape: Capsule()))
        } else {
            content
        }
    }

    // Cover, type, control sizes and spacing follow MeloX's iOS mini player.
    private var content: some View {
        HStack(spacing: presentation.isInline ? 8 : 10) {
            Button(action: showNowPlaying) {
                trackSummary
            }
            .buttonStyle(.plain)
            .accessibilityLabel(nowPlayingAccessibilityLabel)
            .accessibilityHint("打开正在播放")
            .accessibilityIdentifier("iPhoneOpenNowPlaying")

            if !presentation.isInline {
                PlayerTransportButton(icon: "backward.fill", label: "上一首", size: controlIconSize,
                                      width: controlSize, tint: PlayerControlAppearance.barTint, height: controlSize, disabled: player.isFMMode,
                                      action: player.previous)
                    .transition(presentation.drawsBackground ? .identity : .opacity)
            }

            PlayerPlayPauseButton(isPlaying: player.isPlaying, isLoading: player.showsPlaybackLoading,
                                  size: controlIconSize, width: controlSize, tint: PlayerControlAppearance.barTint,
                                  height: controlSize, action: player.togglePlayPause)

            if !presentation.isInline {
                PlayerTransportButton(icon: "forward.fill", label: "下一首", size: controlIconSize,
                                      width: controlSize, tint: PlayerControlAppearance.barTint, height: controlSize, action: player.next)
                    .transition(presentation.drawsBackground ? .identity : .opacity)
            }
        }
        .padding(.horizontal, presentation.isInline ? 8 : 12)
        .padding(.vertical, presentation.isInline ? 3 : 6)
        .frame(maxWidth: .infinity)
    }

    private var trackSummary: some View {
        HStack(spacing: presentation.isInline ? 8 : 10) {
            CachedAsyncImage(url: player.currentTrack?.album.picUrl?.resizedImageURL(128))
                .frame(
                    width: artworkSize,
                    height: artworkSize
                )
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)

            VStack(alignment: .leading, spacing: 1) {
                Text(player.currentTrack?.name ?? String(localized: "未在播放"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                // The compact inline accessory has room for the title only.
                if !presentation.isInline {
                    Text(player.currentTrack?.artistNames ?? "Coda")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var artworkSize: CGFloat {
        presentation.isInline ? 30 : 40
    }

    /// 36pt hit area with a `.title3`-sized (20pt) symbol.
    private let controlSize: CGFloat = 36
    private let controlIconSize: CGFloat = 20

    private var nowPlayingAccessibilityLabel: String {
        let title = player.currentTrack?.name ?? String(localized: "正在播放")
        guard let artist = player.currentTrack?.artistNames, !artist.isEmpty else {
            return title
        }
        return "\(title)，\(artist)"
    }

    private var expandGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onEnded { value in
                #if os(iOS)
                guard NowPlayingPresentationMetrics.shouldExpandFromMiniPlayer(
                    translation: value.translation.height,
                    predictedTranslation: value.predictedEndTranslation.height
                ) else { return }
                #else
                guard value.translation.height < -24 || value.predictedEndTranslation.height < -60 else { return }
                #endif
                showNowPlaying()
            }
    }

    private func showNowPlaying() {
        // The bar stays visible while idle; there is no player page to open yet.
        guard player.hasCurrentTrack else { return }
        #if os(iOS)
        if #available(iOS 18.0, *) {
            player.showNowPlaying = true
        } else {
            withAnimation(NowPlayingPresentationMetrics.presentationAnimation) {
                player.showNowPlaying = true
            }
        }
        #else
        withAnimation(AppAnimation.smooth) { player.showNowPlaying = true }
        #endif
    }
}
