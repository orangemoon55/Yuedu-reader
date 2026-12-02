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
    @ScaledMetric(relativeTo: .title3) private var lineSize: CGFloat = 18
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var browsing = false
    @State private var dragging = false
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
                        .padding(.vertical, expanded ? max(24, viewport.size.height * 0.62) : 24)
                        .frame(minHeight: max(0, viewport.size.height))
                    }
                    .simultaneousGesture(DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            guard abs(value.translation.height) > abs(value.translation.width) else { return }
                            if !dragging { browseGeneration &+= 1 }
                            dragging = true
                            browsing = true
                        }
                        .onEnded { _ in
                            dragging = false
                            browseGeneration &+= 1
                        })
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
            proxy.scrollTo(lyrics.lines[index].id, anchor: UnitPoint(x: 0.5, y: 0.62))
        }
    }

    private func lyricText(_ line: LyricLine, index: Int) -> some View {
        let active = cursor.activeIndices.contains(index)
        return Group {
            if expanded, onSeek != nil {
                // A primitive tap-only style cancels movement before trigger;
                // a long-touch drag must not use Button's release activation.
                Button {
                    guard expanded, !dragging else { return }
                    // A deliberate tap ends browsing; scrolling alone never seeks.
                    browsing = false
                    browseGeneration &+= 1
                    onSeek?(line)
                } label: {
                    lyricLabel(line, active: active)
                }
                .buttonStyle(LyricSingleTapButtonStyle())
            } else {
                lyricLabel(line, active: active)
            }
        }
        .accessibilityValue(active ? "当前歌词" : "")
        .accessibilityHint(expanded && onSeek != nil ? "从这句开始播放" : "")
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
