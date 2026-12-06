// SPDX-License-Identifier: GPL-3.0-only
// Adapted from youshen2/MeloX NowPlayingPortraitArtwork.swift at
// 09713edb847a0f0a3515a34f779cc630d4fe5985. See ThirdPartyNotices/MeloX.md.
import SwiftUI

/// Pure policy shared with the offline/host tests. Require an intentional
/// horizontal trip; a vertical or diagonal scroll never changes lyric pages.
enum NowPlayingPortraitLyricsSwipe {
    static let minimumTravel: CGFloat = 56
    static let horizontalDominance: CGFloat = 1.8

    static func isHorizontal(_ translation: CGSize) -> Bool {
        translation.width.isFinite && translation.height.isFinite
            && abs(translation.width) > abs(translation.height) * horizontalDominance
    }

    static func targetVisibility(translation: CGSize, expanded: Bool) -> Bool? {
        guard isHorizontal(translation), abs(translation.width) >= minimumTravel else { return nil }
        // Either horizontal direction toggles the current page exactly once.
        return !expanded
    }
}

enum NowPlayingPortraitLyricWindow {
    static func indices(count: Int, focus: Int?, expanded: Bool) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        if expanded { return 0..<count }
        let focus = min(count - 1, max(0, focus ?? 0))
        let start = max(0, min(focus - 1, count - min(4, count)))
        return start..<min(count, start + 4)
    }
}

#if os(iOS)
import UIKit
/// Independently implemented, steady circular artwork for the mist poster.
/// The compact lyric header keeps its rounded-square shape. The opt-in
/// reference replica rotates only the circular artwork, never its shadow.
struct NowPlayingPortraitArtwork: View {
    let image: PlatformImage?
    let isArtworkPage: Bool
    let isPlaying: Bool
    var referenceReplica: Bool = false

    var body: some View {
        Group {
            if referenceReplica && isArtworkPage {
                ReferenceReplicaRotatingArtwork(isPlaying: isPlaying, content: artworkContent)
            } else {
                artworkContent
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: isArtworkPage ? 1000 : 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: isArtworkPage ? 1000 : 12, style: .continuous)
                .strokeBorder(.white.opacity(isArtworkPage ? 0.14 : 0), lineWidth: 1)
        }
        .shadow(color: .black.opacity(isArtworkPage ? 0.24 : 0),
                radius: isArtworkPage ? 24 : 0, y: isArtworkPage ? 12 : 0)
    }

    private var artworkContent: some View {
        ZStack {
            Color(white: 0.15)
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: isArtworkPage ? 48 : 24, weight: .light))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Monotonic elapsed playback time, not a restarted repeatForever animation.
/// Pausing, disappearing or enabling Reduce Motion stores the current phase;
/// resuming continues from it. The caller retains ownership of view identity.
private struct ReferenceReplicaRotatingArtwork<Content: View>: View {
    let isPlaying: Bool
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var accumulatedTime: TimeInterval = 0
    @State private var startedAt: TimeInterval? = nil
    private let period: TimeInterval = 20

    private var isRotating: Bool { isPlaying && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isRotating)) { _ in
            content.rotationEffect(.degrees(phase(at: ProcessInfo.processInfo.systemUptime)))
        }
        .transaction { $0.animation = nil }
        .onAppear { updateRotation() }
        .onChange(of: isRotating) { _ in updateRotation() }
        .onDisappear { freeze(at: ProcessInfo.processInfo.systemUptime) }
    }

    private func phase(at time: TimeInterval) -> Double {
        let elapsed = accumulatedTime + (startedAt.map { max(0, time - $0) } ?? 0)
        return elapsed.truncatingRemainder(dividingBy: period) / period * 360
    }

    private func updateRotation() {
        let now = ProcessInfo.processInfo.systemUptime
        if isRotating {
            if startedAt == nil { startedAt = now }
        } else {
            freeze(at: now)
        }
    }

    private func freeze(at time: TimeInterval) {
        guard let start = startedAt else { return }
        accumulatedTime = (accumulatedTime + max(0, time - start))
            .truncatingRemainder(dividingBy: period)
        startedAt = nil
    }
}

/// Reference-only styling. Defaults are measured approximations in points;
/// Dynamic Type scales both fonts and row heights. Legacy rendering ignores it.
struct NowPlayingPortraitReferenceLyricsStyle {
    var inactiveColor: Color = .black
    var activeColor: Color = Color(red: 1, green: 0.83, blue: 0)
    var previewInactiveColor: Color = .white.opacity(0.30)
    var previewActiveColor: Color = .white
    var inactiveFontSize: CGFloat = 21
    var activeFontSize: CGFloat = 23
    var translationFontSize: CGFloat = 15
    var fontWeight: Font.Weight = .medium
    var expandedRowHeight: CGFloat = 46
    var previewRowHeight: CGFloat = 32
}

struct PortraitLyricsEntranceID: Equatable {
    let expanded: Bool
    let trackID: Int?
    let prepared: Bool
}

/// Flowing lyrics follow the playback cursor unless the user is browsing.
/// The portrait full page exposes a guarded tap-to-seek callback; its caller
/// owns the rendered/current audio-instance check, never this scroll view.
struct NowPlayingPortraitLyrics: View {
    let lyrics: ParsedLyrics?
    @ObservedObject var cursor: LyricsCursor
    let expanded: Bool
    let loadFailed: Bool
    var onSeek: ((LyricLine) -> Void)? = nil
    // Confirmed reference boundary: a trimmed String, not an inferred poster action.
    var onLyricLongPress: ((String) -> Void)? = nil
    // Keep these opt-in parameters after the existing callback arguments.
    var referenceReplica: Bool = false
    var referenceStyle: NowPlayingPortraitReferenceLyricsStyle = .init()
    @ScaledMetric(relativeTo: .title3) private var referenceScale: CGFloat = 1
    @ScaledMetric(relativeTo: .title3) private var lineSize: CGFloat = 18
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var browsing = false

    var body: some View {
        GeometryReader { viewport in
            if let lyrics, !lyrics.isEmpty {
                if referenceReplica && !expanded {
                    referencePreview(lyrics: lyrics)
                } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(Array(NowPlayingPortraitLyricWindow.indices(
                                count: lyrics.lines.count, focus: cursor.activeIndex, expanded: expanded)), id: \.self) { index in
                                lyricText(lyrics.lines[index], index: index)
                                    .id(lyrics.lines[index].id)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, expanded ? max(24, viewport.size.height * 0.5) : 24)
                        .frame(minHeight: max(0, viewport.size.height))
                        .background {
                            GeometryReader { content in
                                Color.clear.preference(key: LyricsScrollOffset.self,
                                    value: content.frame(in: .named("portraitLyricsScroll")).minY)
                            }
                        }
                    }
                    .coordinateSpace(name: "portraitLyricsScroll")
                    .lyricsScrollTracking(isUserScrolling: $browsing) {
                        if expanded && !voiceOver { focus(lyrics: lyrics, proxy: proxy, animated: true) }
                    }
                    .task(id: expanded) {
                        guard expanded, !lyrics.lines.isEmpty else { return }
                        focus(lyrics: lyrics, proxy: proxy, animated: false)
                    }
                    .onChange(of: cursor.activeIndex) { _ in
                        guard expanded, !browsing, !voiceOver else { return }
                        focus(lyrics: lyrics, proxy: proxy, animated: true)
                    }
                    // The white/clear gradient primitive is observed. These 6%
                    // edge stops are Readcc defaults, not recovered layout values.
                    .mask {
                        LinearGradient(stops: [
                            .init(color: Color.clear, location: 0),
                            .init(color: Color.white, location: 0.06),
                            .init(color: Color.white, location: 0.94),
                            .init(color: Color.clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .accessibilityIdentifier(expanded ? "portraitFullLyrics" : "portraitLyricsPreview")
                }
                }
            } else {
                VStack(spacing: 12) {
                    if lyrics == nil && !loadFailed {
                        ProgressView().tint(.white)
                    }
                    Text(lyrics?.isInstrumental == true ? "纯音乐，请欣赏"
                         : loadFailed ? "歌词加载失败" : lyrics == nil ? "歌词加载中…" : "暂无歌词")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .contentShape(Rectangle())
        .clipped()
        .accessibilityElement(children: .contain)
    }

    /// Exactly three fixed slots, with empty boundary slots instead of shifting
    /// the active row. No nested scrolling or delayed cursor state is involved.
    private func referencePreview(lyrics: ParsedLyrics) -> some View {
        let focus = min(lyrics.lines.count - 1, max(0, cursor.activeIndex ?? 0))
        let rowHeight = referenceStyle.previewRowHeight * referenceScale
        return VStack(spacing: 0) {
            ForEach(-1...1, id: \.self) { offset in
                let index = focus + offset
                if lyrics.lines.indices.contains(index) {
                    lyricText(lyrics.lines[index], index: index, referencePreviewActive: offset == 0)
                        .frame(height: rowHeight)
                } else {
                    Color.clear
                        .frame(height: rowHeight)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: rowHeight * 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .accessibilityIdentifier("portraitLyricsPreview")
    }

    private func focus(lyrics: ParsedLyrics, proxy: ScrollViewProxy, animated: Bool) {
        guard !lyrics.lines.isEmpty else { return }
        let index = min(lyrics.lines.count - 1, max(0, cursor.activeIndex ?? 0))
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.45) : nil) {
            proxy.scrollTo(lyrics.lines[index].id, anchor: .center)
        }
    }

    private func longPress(_ line: LyricLine) {
        guard expanded else { return }
        NowPlayingLyricLongPressPolicy.perform(content: line.text, onLyricLongPress: onLyricLongPress)
    }

    private func lyricText(_ line: LyricLine, index: Int, referencePreviewActive: Bool? = nil) -> some View {
        let active = referencePreviewActive ?? cursor.activeIndices.contains(index)
        return Group {
            if expanded, onSeek != nil || onLyricLongPress != nil {
                // Tap and long press are mutually exclusive. Moving/cancelling
                // the gesture never commits a delayed Button release seek.
                Button {
                    guard expanded, let onSeek else { return }
                    browsing = false
                    onSeek(line)
                } label: {
                    lyricLabel(line, active: active)
                }
                .buttonStyle(NowPlayingReferenceLyricTapStyle(onLongPress:
                    onLyricLongPress == nil ? nil : { longPress(line) }))
            } else {
                lyricLabel(line, active: active)
            }
        }
        .accessibilityValue(active ? "当前歌词" : "")
        .accessibilityHint(expanded && onSeek != nil ? "轻点从这句播放，长按打开歌词操作" : "")
        .accessibilityIdentifier("portraitSeekLyric-\(index)")
    }

    @ViewBuilder
    private func lyricLabel(_ line: LyricLine, active: Bool) -> some View {
        if referenceReplica {
            referenceLyricLabel(line, active: active)
        } else {
            legacyLyricLabel(line, active: active)
        }
    }

    private func referenceLyricLabel(_ line: LyricLine, active: Bool) -> some View {
        let color = expanded
            ? (active ? referenceStyle.activeColor : referenceStyle.inactiveColor)
            : (active ? referenceStyle.previewActiveColor : referenceStyle.previewInactiveColor)
        let fontSize = active ? referenceStyle.activeFontSize : referenceStyle.inactiveFontSize
        return VStack(spacing: 4) {
            Text(line.text)
                .font(.system(size: fontSize * referenceScale, weight: referenceStyle.fontWeight))
                .foregroundStyle(color)
                .lineLimit(expanded ? nil : 1)
            // The compact replica has three lyric rows, not translation rows.
            if expanded, let translation = line.translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: referenceStyle.translationFontSize * referenceScale))
                    .foregroundStyle(color)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24)
        .padding(.vertical, expanded ? 8 : 0)
        .frame(minHeight: (expanded ? referenceStyle.expandedRowHeight : referenceStyle.previewRowHeight) * referenceScale)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func legacyLyricLabel(_ line: LyricLine, active: Bool) -> some View {
        VStack(spacing: 8) {
            Text(line.text)
                .font(.system(size: lineSize + (active ? 2 : 0), weight: .semibold))
                .foregroundStyle(active ? Color(red: 1, green: 0.83, blue: 0)
                                 : Color.white.opacity(contrast == .increased ? 1 : 0.92))
            if let translation = line.translation, !translation.isEmpty {
                Text(translation)
                    .font(.body)
                    .foregroundStyle(.white.opacity(contrast == .increased ? 1 : active ? 0.96 : 0.92))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Independent interaction composition: the observed 0.5s/10pt long press
/// sends text through the optional host boundary; only a single tap seeks.
private struct NowPlayingReferenceLyricTapStyle: PrimitiveButtonStyle {
    let onLongPress: (() -> Void)?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // The hit surface lives INSIDE the native UIScrollView. Its pan
            // remains the ancestor recognizer; there is no SwiftUI row gesture
            // that can reserve the drag while waiting for a long press.
            .overlay {
                NowPlayingLyricRowTouchSurface(onTap: configuration.trigger,
                                               onLongPress: onLongPress)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
            .accessibilityActions {
                if let onLongPress { Button("歌词操作", action: onLongPress) }
            }
    }
}

/// UIKit owns row touch arbitration under UIScrollView's existing pan.
/// The overlay is a real hit view, not a window observer or SwiftUI drag.
private struct NowPlayingLyricRowTouchSurface: UIViewRepresentable {
    let onTap: () -> Void
    let onLongPress: (() -> Void)?

    final class TouchView: UIView, UIGestureRecognizerDelegate {
        var onTap: (() -> Void)?
        var onLongPress: (() -> Void)?
        private lazy var tap: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            recognizer.numberOfTapsRequired = 1
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()
        private lazy var longPress: UILongPressGestureRecognizer = {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            recognizer.minimumPressDuration = 0.5
            recognizer.allowableMovement = 10
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = true
            isAccessibilityElement = false
            accessibilityElementsHidden = true
            addGestureRecognizer(longPress)
            addGestureRecognizer(tap)
            tap.require(toFail: longPress)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func configure(onTap: @escaping () -> Void, onLongPress: (() -> Void)?) {
            self.onTap = onTap
            self.onLongPress = onLongPress
            longPress.isEnabled = onLongPress != nil
        }
        func detach() {
            onTap = nil
            onLongPress = nil
            tap.isEnabled = false
            longPress.isEnabled = false
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // A drag, even one returning to its starting row, must never seek.
            gestureRecognizer === tap && otherGestureRecognizer is UIPanGestureRecognizer
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Never make the scroll view wait for a row's long-press decision.
            otherGestureRecognizer is UIPanGestureRecognizer
        }
        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            onTap?()
        }
        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            onLongPress?()
        }
    }
    func makeUIView(context: Context) -> TouchView {
        let view = TouchView(frame: .zero)
        view.configure(onTap: onTap, onLongPress: onLongPress)
        return view
    }
    func updateUIView(_ view: TouchView, context: Context) {
        view.configure(onTap: onTap, onLongPress: onLongPress)
    }
    static func dismantleUIView(_ view: TouchView, coordinator: ()) { view.detach() }
}

/// Readcc-owned adapter for the recovered String callback. The reference's
/// actual host closure is unresolved; this is NOT a recovered poster sheet.
struct NowPlayingLyricActionsSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.title3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                    .accessibilityIdentifier("portraitSelectedLyricText")
            }
            .navigationTitle("歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 24) {
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制歌词", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .accessibilityIdentifier("portraitCopyLyric")
                    ShareLink(item: text) { Label("分享歌词", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("portraitShareLyric")
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
                .padding()
                .background(.bar)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("portraitLyricActions")
    }
}

/// Passive native observation follows the existing controls observer pattern.
/// The window hosts the recognizer, but only touches STARTING inside this
/// bounded lyric viewport are eligible. Controls/header are never observed.
struct PortraitLyricsSwipeObserver: UIViewRepresentable {
    let expanded: Bool
    let onChange: (Bool) -> Void

    final class ObserverView: UIView, UIGestureRecognizerDelegate {
        var expanded = false
        var onChange: ((Bool) -> Void)?
        private weak var observedWindow: UIWindow?
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            return pan
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            if let window {
                window.addGestureRecognizer(pan)
                observedWindow = window
            }
        }

        func detach() {
            observedWindow?.removeGestureRecognizer(pan)
            observedWindow = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard !isHidden, window != nil, bounds.width > 0, bounds.height > 0 else { return false }
            return bounds.contains(touch.location(in: self))
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let translation = pan.translation(in: self)
            let velocity = pan.velocity(in: self)
            // Reject vertical intent before recognition, not merely at release.
            guard NowPlayingPortraitLyricsSwipe.isHorizontal(CGSize(width: translation.x, height: translation.y)),
                  NowPlayingPortraitLyricsSwipe.isHorizontal(CGSize(width: velocity.x, height: velocity.y)) else { return false }
            return translation.x * velocity.x > 0
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Native scrolling and the parent downward dismissal retain ownership.
            true
        }

        @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            let translation = recognizer.translation(in: self)
            if let target = NowPlayingPortraitLyricsSwipe.targetVisibility(
                translation: CGSize(width: translation.x, height: translation.y), expanded: expanded) {
                onChange?(target)
            }
        }
    }

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        view.expanded = expanded
        view.onChange = onChange
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.expanded = expanded
        view.onChange = onChange
    }

    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        view.onChange = nil
        view.detach()
    }
}
#endif
