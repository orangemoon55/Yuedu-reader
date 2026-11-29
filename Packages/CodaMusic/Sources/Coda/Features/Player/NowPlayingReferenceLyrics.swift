import SwiftUI
#if os(iOS)
/// Reference-only portrait layer; never replaces the artwork player elsewhere.
/// Use the real cover, heavily defocused under a warm brown/red veil and a dark
/// lower falloff. No screenshot/third-party lyric text is bundled as UI artwork.
struct NowPlayingReferenceLyricsBackground: View {
    let artwork: PlatformImage?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.31, green: 0.23, blue: 0.21)
                if let artwork, !reduceTransparency {
                    Image(platformImage: artwork).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(1.25).blur(radius: 70, opaque: true).opacity(0.55)
                }
                LinearGradient(colors: [Color(red: 0.48, green: 0.43, blue: 0.40).opacity(0.65),
                                        Color(red: 0.37, green: 0.10, blue: 0.08).opacity(0.65),
                                        Color(red: 0.05, green: 0.015, blue: 0.01)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Repeat / previous / play / next / queue as in screenshot1. Every button uses
/// the existing engine action. Shuffle, volume and quality remain on the artwork
/// page and repeat/shuffle remain available in the existing More menu.
struct NowPlayingReferenceLyricsTransport: View {
    @EnvironmentObject private var player: PlayerService
    let width: CGFloat
    let onQueue: () -> Void
    private var playSide: CGFloat { min(82, width * 0.26) }
    private var side: CGFloat { max(0, (width - playSide) / 4) }
    var body: some View {
        HStack(spacing: 0) {
            PlayerTransportButton(icon: player.repeatMode == .one ? "repeat.1" : "repeat",
                                  label: "循环模式", size: 22, width: side, height: playSide,
                                  active: player.repeatMode != .off, disabled: player.isFMMode,
                                  action: player.cycleRepeatMode)
                .background(NowPlayingPosterControlDisc())
            PlayerTransportButton(icon: "backward.fill", label: "上一首", size: 28,
                                  width: side, height: playSide, disabled: player.isFMMode,
                                  action: player.previous)
                .background(NowPlayingPosterControlDisc())
            PlayerPlayPauseButton(isPlaying: player.isPlaying, isLoading: player.showsPlaybackLoading,
                                  size: 32, width: playSide, tint: Color(red: 0.12, green: 0.04, blue: 0.03),
                                  height: playSide, action: player.togglePlayPause)
                .background {
                    Circle().fill(Color(red: 0.88, green: 0.39, blue: 0.33))
                        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
                        .shadow(color: .white.opacity(0.12), radius: 12)
                }
                .accessibilityIdentifier("referenceLyricsPlayPause")
            PlayerTransportButton(icon: "forward.fill", label: "下一首", size: 28,
                                  width: side, height: playSide, action: player.next)
                .background(NowPlayingPosterControlDisc())
            PlayerTransportButton(icon: "list.bullet", label: "待播清单", size: 24,
                                  width: side, height: playSide, action: onQueue)
                .background(NowPlayingPosterControlDisc())
                .accessibilityIdentifier("referenceLyricsQueue")
        }
        .frame(width: width, height: max(64, playSide))
        .accessibilityIdentifier("referenceLyricsTransport")
    }
}
#endif
