import SwiftUI
import AVFoundation
import AVKit
import UIKit

struct EpisodePickerSheet: View {
    let episodes: [HGEpisode]
    let ranges: [EpisodeRange]
    let current: Int
    let onPick: (Int) -> Void
    @Environment(\.layoutMetrics) private var layout
    @State private var group = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("选集 · 共\(episodes.count)集").font(.headline).padding(.top, 18).padding(.horizontal, 20)
            if ranges.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ranges.indices, id: \.self) { i in
                            let on = i == group
                            Button { withAnimation(.compatSnappy) { group = i } } label: {
                                Text(EpisodeGroups.label(ranges[i], episodes: episodes))
                                    .font(.subheadline.weight(on ? .semibold : .regular))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(on ? Color.white.opacity(0.18) : Color.white.opacity(0.06), in: Capsule())
                                    .foregroundStyle(.white)
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 20)
                }
            }
            let r = ranges.indices.contains(group) ? ranges[group] : EpisodeRange(0, max(0, episodes.count - 1))
            ScrollView {
                LazyVGrid(columns: layout.episodeGridItems(spacing: 8), spacing: 8) {
                    ForEach(r.start...r.end, id: \.self) { i in
                        Button { onPick(i) } label: {
                            Text("\(episodes[i].ep)").font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(current == i ? STVTheme.accent.opacity(0.17) : STVTheme.glass, in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(current == i ? STVTheme.accent : STVTheme.text)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 20)
            }
        }
        .onAppear {
            if let i = ranges.firstIndex(where: { current >= $0.start && current <= $0.end }) { group = i }
        }
    }
}

struct PosterBackdrop: View {
    let url: String
    var body: some View {
        CoverView(url: url, corner: 0)
            .overlay(LinearGradient(colors: [.black.opacity(0.38), .black.opacity(0.7)],
                                    startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
    }
}

/// Hosts the active core's video surface (AetherPlayerView or an AVPlayerLayer view); swapped when an
/// episode falls back from AetherEngine to AVPlayer.
struct PlayerLayerView: UIViewRepresentable {
    let coordinator: PlaybackCoordinator
    var fill: Bool = false
    var engine: PlayerEngineKind = .mpv

    func makeUIView(context: Context) -> PlayerRenderHost {
        let view = PlayerRenderHost()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        mount(in: view)
        return view
    }

    func updateUIView(_ view: PlayerRenderHost, context: Context) { mount(in: view) }

    static func dismantleUIView(_ view: PlayerRenderHost, coordinator: ()) {
        view.renderSurface = nil
        view.subviews.forEach { $0.removeFromSuperview() }
    }

    private func mount(in container: PlayerRenderHost) {
        coordinator.fill = fill
        let surface = coordinator.engine.surface
        surface.isHidden = false
        surface.alpha = 1
        container.renderSurface = surface
        guard surface.superview !== container else {
            if surface.frame != container.bounds { surface.frame = container.bounds }
            container.setNeedsLayout()
            return
        }
        container.subviews.forEach { $0.removeFromSuperview() }
        surface.frame = container.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(surface)
    }
}

/// Pins the engine's *actual* UIView to the viewport on every native layout, including rotation.
/// The Debug-only accessibility probe reads that render surface and its hosted video layers, not a SwiftUI wrapper.
final class PlayerRenderHost: UIView {
    weak var renderSurface: UIView?
    override init(frame: CGRect) {
        super.init(frame: frame)
        #if DEBUG
        isAccessibilityElement = true
        accessibilityIdentifier = "player.renderSurface"
        #endif
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let surface = renderSurface else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation { surface.frame = bounds; surface.layoutIfNeeded() }
        CATransaction.commit()
    }
    #if DEBUG
    override var accessibilityValue: String? {
        get {
            guard let surface = renderSurface, let window else { return "unmounted" }
            var values = ["surface": NSCoder.string(for: surface.convert(surface.bounds, to: window)),
                          "surfaceBounds": NSCoder.string(for: surface.bounds)]
            func visit(_ layer: CALayer, _ path: String) {
                if layer is AVPlayerLayer || layer is AVSampleBufferDisplayLayer {
                    values[path] = NSCoder.string(for: layer.convert(layer.bounds, to: window.layer))
                    if let av = layer as? AVPlayerLayer { values[path + ".videoRect"] = NSCoder.string(for: av.videoRect) }
                }
                for (i, child) in (layer.sublayers ?? []).enumerated() { visit(child, path + ".\(i)") }
            }
            visit(surface.layer, "renderLayer")
            let d = try? JSONSerialization.data(withJSONObject: values, options: .sortedKeys)
            return d.flatMap { String(data: $0, encoding: .utf8) }
        }
        set { }
    }
    #endif
}

/// iOS 18+ paging episode feed using explicit `ScrollPosition` + exact y-offset synchronization.
/// Avoids SwiftUI's `LazyVStack` initial `.scrollPosition(id:)` stall at page 0 when opening episode N > 0.
@available(iOS 18.0, *)
struct EpisodeFeed18<Stage: View>: View {
    let count: Int
    let current: Int?
    let pageSize: CGSize
    let feed: FeedOffset
    let isScrollDisabled: Bool
    @Binding var feedSettled: Bool
    let onSelect: (Int) -> Void
    let onSettledCheck: () -> Void
    @ViewBuilder let stage: (Int) -> Stage

    @State private var position: ScrollPosition
    @State private var lastOffsetY: CGFloat = 0
    @State private var alignedOnce = false
    @State private var programmaticScrollUntil: Date = .distantPast
    @State private var userScrollActive = false
    @State private var syncedPageHeight: CGFloat = 0

    init(
        count: Int,
        current: Int?,
        pageSize: CGSize,
        feed: FeedOffset,
        isScrollDisabled: Bool,
        feedSettled: Binding<Bool>,
        onSelect: @escaping (Int) -> Void,
        onSettledCheck: @escaping () -> Void,
        @ViewBuilder stage: @escaping (Int) -> Stage
    ) {
        self.count = count
        self.current = current
        self.pageSize = pageSize
        self.feed = feed
        self.isScrollDisabled = isScrollDisabled
        self._feedSettled = feedSettled
        self.onSelect = onSelect
        self.onSettledCheck = onSettledCheck
        self.stage = stage
        self._position = State(initialValue: ScrollPosition(id: current, anchor: .top))
    }

    private var syncKey: String {
        "\(current ?? -1)|\(count)|\(Int(pageSize.height.rounded()))"
    }

    var body: some View {
        let pageW = max(1, pageSize.width)
        let pageH = max(1, pageSize.height)
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { i in
                    stage(i)
                        .frame(width: pageW, height: pageH)
                        .id(i)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition($position, anchor: .top)
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in
            lastOffsetY = y
            if alignedOnce || !feedSettled {
                feed.y = y
            }
        }
        .onScrollPhaseChange { oldPhase, phase in
            let activelyDragging = phase == .interacting || phase == .decelerating
            if oldPhase == .interacting || phase == .interacting || oldPhase == .decelerating || phase == .decelerating {
                userScrollActive = true
            }
            // Only mark unsettled during genuine user drag/deceleration so a cancelled programmatic `scrollTo`
            // animation can never strand `feedSettled = false` and push `videoLayer` off-screen into black.
            let settled = !activelyDragging
            feedSettled = settled
            if phase == .idle {
                if let landed = EpisodeFeedSyncMath.shouldSelectOnSettle(
                    alignedOnce: alignedOnce,
                    userInitiatedScroll: userScrollActive,
                    now: Date(),
                    programmaticScrollUntil: programmaticScrollUntil,
                    pageHeight: pageH,
                    syncedPageHeight: syncedPageHeight,
                    count: count,
                    lastOffsetY: lastOffsetY,
                    current: current
                ) {
                    onSelect(landed)
                }
                userScrollActive = false
                onSettledCheck()
            }
        }
        .onChange(of: isScrollDisabled) { _, disabled in
            if disabled {
                userScrollActive = false
                feedSettled = true
            }
        }
        .onChange(of: position.viewID(type: Int.self)) { _, newID in
            guard alignedOnce, userScrollActive, abs(pageH - syncedPageHeight) <= 1,
                  Date() >= programmaticScrollUntil, !feedSettled, let newID, newID != current else { return }
            onSelect(newID)
        }
        .task(id: syncKey) {
            guard let target = current, count > 0, pageSize.height > 1 else { return }
            userScrollActive = false
            syncedPageHeight = pageH
            let expectedY = CGFloat(target) * pageH
            feed.y = expectedY
            if abs(lastOffsetY - expectedY) > 2 || position.viewID(type: Int.self) != target {
                programmaticScrollUntil = Date().addingTimeInterval(0.45)
                position.scrollTo(y: expectedY)
                for delayMs in [16, 60, 140] {
                    try? await Task.sleep(for: .milliseconds(delayMs))
                    guard !Task.isCancelled else { return }
                    if abs(lastOffsetY - expectedY) > 2 {
                        programmaticScrollUntil = Date().addingTimeInterval(0.35)
                        position.scrollTo(y: expectedY)
                    } else {
                        break
                    }
                }
            }
            if !Task.isCancelled {
                feed.y = expectedY
                syncedPageHeight = pageH
                alignedOnce = true
                feedSettled = true
            }
        }
        .accessibilityIdentifier("player.feed")
        .accessibilityValue(feedSettled ? "idle" : "scrolling")
        .scrollDisabled(isScrollDisabled)
    }
}

/// Pure settle-selection guard for `EpisodeFeed18`, exposed for unit testing.
enum EpisodeFeedSyncMath {
    static func shouldSelectOnSettle(
        alignedOnce: Bool,
        userInitiatedScroll: Bool,
        now: Date,
        programmaticScrollUntil: Date,
        pageHeight: CGFloat,
        syncedPageHeight: CGFloat,
        count: Int,
        lastOffsetY: CGFloat,
        current: Int?
    ) -> Int? {
        guard alignedOnce, userInitiatedScroll, now >= programmaticScrollUntil,
              pageHeight > 1, abs(pageHeight - syncedPageHeight) <= 1, count > 0 else { return nil }
        let landed = max(0, min(count - 1, Int((lastOffsetY / pageHeight).rounded())))
        return landed != current ? landed : nil
    }
}

/// Pure offset math for `FeedDrift`, exposed for unit testing.
enum FeedDriftMath {
    static func offset(feedY: CGFloat, index: Int, page: CGFloat, active: Bool) -> CGFloat {
        guard active, page > 0 else { return 0 }
        return -max(-page, min(page, feedY - CGFloat(index) * page))
    }
}

/// Feed scroll position, shared by reference (see `PlayerScreen.feed`).
@MainActor final class FeedOffset: ObservableObject {
    @Published var y: CGFloat = 0
}

/// Moves its content with the feed while actively scrolling; snaps to 0 when settled so a stale scroll offset
/// can never strand the video layer off-screen.
struct FeedDrift<Content: View>: View {
    @ObservedObject var feed: FeedOffset
    let index: Int
    let page: CGFloat
    let active: Bool
    @ViewBuilder let content: Content
    var body: some View {
        content.offset(y: FeedDriftMath.offset(feedY: feed.y, index: index, page: page, active: active))
    }
}

/// Auto-hiding player chrome: fades out, stops taking touches and (unless asked) leaves the
/// accessibility tree, while keeping its layout so the always-on title / progress bar never jump.
struct ChromeFade: ViewModifier {
    let on: Bool
    var keepAccessible = false
    func body(content: Content) -> some View {
        content.opacity(on ? 1 : 0).allowsHitTesting(on).accessibilityHidden(!on && !keepAccessible)
    }
}
