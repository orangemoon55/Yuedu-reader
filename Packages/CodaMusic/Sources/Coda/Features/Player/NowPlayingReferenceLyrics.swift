import SwiftUI
#if os(iOS)
import UIKit

/// The background's dark scrim supports light text for every artwork hue.
/// Lift the matched cover palette for controls rather than imposing warm red.
struct NowPlayingReferenceLyricsTheme {
    let accent: Color
    let foreground = Color.white

    init(colors: ArtworkColors) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(colors.primary).getRed(&red, green: &green, blue: &blue, alpha: &alpha),
              [red, green, blue, alpha].allSatisfy({ $0.isFinite }) else {
            accent = .white
            return
        }
        // All channels >= 0.56: black play/pause has >= 6:1 contrast even
        // for the darkest blue cover. Hue remains derived from actual pixels.
        func lifted(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) * 0.44 + 0.56 }
        accent = Color(red: Double(lifted(red)), green: Double(lifted(green)), blue: Double(lifted(blue)))
    }
}

/// Cover-derived reference portrait layer. Reuse the same palette and identity
/// as the artwork page: warm covers stay warm, other covers are not tinted red.
struct NowPlayingReferenceLyricsBackground: View {
    let artwork: PlatformImage?
    let artworkKey: String?
    let colors: ArtworkColors
    var body: some View {
        NowPlayingSoftMistBackground(artwork: artwork, artworkKey: artworkKey, colors: colors)
            // Extra lyric-only scrim keeps inactive white lines readable even
            // over white artwork highlights; hue still comes from the cover.
            .overlay(Color.black.opacity(0.24))
            .allowsHitTesting(false)
    }
}

/// Repeat / previous / play / next / queue as in screenshot1. Every button uses
/// the existing engine action. Shuffle, volume and quality remain on the artwork
/// page and repeat/shuffle remain available in the existing More menu.
struct NowPlayingReferenceLyricsTransport: View {
    @EnvironmentObject private var player: PlayerService
    let width: CGFloat
    let theme: NowPlayingReferenceLyricsTheme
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
                                  size: 32, width: playSide, tint: .black,
                                  height: playSide, action: player.togglePlayPause)
                .background {
                    Circle().fill(theme.accent)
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
