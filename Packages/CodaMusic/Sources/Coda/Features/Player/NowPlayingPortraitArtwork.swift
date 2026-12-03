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
/// The compact lyric header keeps its rounded-square shape. No fabricated
/// rotation or playback-driven bounce is used; pausing never hides the cover.
struct NowPlayingPortraitArtwork: View {
    let image: PlatformImage?
    let isArtworkPage: Bool
    let isPlaying: Bool

    var body: some View {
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
        .clipShape(RoundedRectangle(cornerRadius: isArtworkPage ? 1000 : 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: isArtworkPage ? 1000 : 12, style: .continuous)
                .strokeBorder(.white.opacity(isArtworkPage ? 0.14 : 0), lineWidth: 1)
        }
        .shadow(color: .black.opacity(isArtworkPage ? 0.24 : 0),
                radius: isArtworkPage ? 24 : 0, y: isArtworkPage ? 12 : 0)
    }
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
    @ScaledMetric(relativeTo: .title3) private var lineSize: CGFloat = 18
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var browsing = false
    // SwiftUI resets GestureState on BOTH completion and cancellation. A plain
    // State can stay true when UIScrollView wins and no onEnded is delivered.
    @GestureState private var dragging = false
    @State private var browseGeneration = 0

    var body: some View {
        GeometryReader { viewport in
            if let lyrics, !lyrics.isEmpty {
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
                    }
                    .simultaneousGesture(DragGesture(minimumDistance: 12)
                        .updating($dragging) { value, active, _ in
                            active = abs(value.translation.height) > abs(value.translation.width)
                        }
                        .onChanged { value in
                            guard abs(value.translation.height) > abs(value.translation.width) else { return }
                            browsing = true
                            browseGeneration &+= 1
                        })
                    .onChange(of: dragging) { active in
                        // Includes a native scroll cancelling the SwiftUI drag.
                        if !active { browseGeneration &+= 1 }
                    }
                    .task(id: expanded) {
                        guard expanded, !lyrics.lines.isEmpty else { return }
                        focus(lyrics: lyrics, proxy: proxy, animated: false)
                    }
                    .onChange(of: cursor.activeIndex) { _ in
                        guard expanded, !browsing, !voiceOver else { return }
                        focus(lyrics: lyrics, proxy: proxy, animated: true)
                    }
                    .task(id: browseGeneration) {
                        guard browsing, !dragging else { return }
                        do { try await Task.sleep(for: .seconds(4)) } catch { return }
                        guard !Task.isCancelled, !dragging else { return }
                        browsing = false
                        if expanded && !voiceOver { focus(lyrics: lyrics, proxy: proxy, animated: true) }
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

    private func focus(lyrics: ParsedLyrics, proxy: ScrollViewProxy, animated: Bool) {
        guard !lyrics.lines.isEmpty else { return }
        let index = min(lyrics.lines.count - 1, max(0, cursor.activeIndex ?? 0))
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.45) : nil) {
            proxy.scrollTo(lyrics.lines[index].id, anchor: .center)
        }
    }

    private func longPress(_ line: LyricLine) {
        guard expanded, !dragging else { return }
        NowPlayingLyricLongPressPolicy.perform(content: line.text, onLyricLongPress: onLyricLongPress)
    }

    private func lyricText(_ line: LyricLine, index: Int) -> some View {
        let active = cursor.activeIndices.contains(index)
        return Group {
            if expanded, onSeek != nil || onLyricLongPress != nil {
                // Tap and long press are mutually exclusive. Moving/cancelling
                // the gesture never commits a delayed Button release seek.
                Button {
                    guard expanded, !dragging, let onSeek else { return }
                    browsing = false
                    browseGeneration &+= 1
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

    private func lyricLabel(_ line: LyricLine, active: Bool) -> some View {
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
            .gesture(
                LongPressGesture(minimumDuration: 0.5, maximumDistance: 10)
                    .exclusively(before: TapGesture(count: 1))
                    .onEnded { value in
                        switch value {
                        case .first(true): onLongPress?()
                        case .second: configuration.trigger()
                        default: break
                        }
                    }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { configuration.trigger() }
            .accessibilityActions {
                if let onLongPress { Button("歌词操作", action: onLongPress) }
            }
    }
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
