import SwiftUI
@preconcurrency import CodaCore

/// Coda owns all music UI and settings. No legacy Readcc music toolbar or JS sheet.
struct CodaMusicDestination: View {
    let isLibrary: Bool
    let onClose: () -> Void
    let onReturnToBookshelf: (() -> Void)?
    let tabBarIconSize: CGFloat
    let tabBarHidesLabels: Bool
    @ScaledMetric(relativeTo: .caption) private var labelLineHeight: CGFloat = 15
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appThemes) private var appThemes
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let tintColor = appThemes.theme(for: colorScheme)?.accentColor ?? .accentColor
        let metrics = ReadccTabBarMetrics(iconSize: tabBarIconSize,
            labelLineHeight: labelLineHeight, showsLabels: !tabBarHidesLabels,
            accessibilityText: dynamicTypeSize.isAccessibilitySize)
        IOSMainWindow(initialDestination: isLibrary ? .library : .home,
                      onDeclineDisclaimer: onClose,
                      onReturnToReading: onClose,
                      onReturnToBookshelf: onReturnToBookshelf,
                      embeddedTabBarMetrics: metrics,
                      embeddedTabBarStyle: ReadccTabBarStyle(background: {
                          AnyView(NavigationGlassCapsule(tint: tintColor,
                              reduceTransparencyOverride: reduceTransparency))
                      }, selection: {
                          AnyView(ReadccGlassSelection(shape: RoundedRectangle(
                              cornerRadius: min(24, metrics.contentHeight / 2), style: .continuous), tint: tintColor,
                              reduceTransparencyOverride: reduceTransparency,
                              samplesBackdrop: false))
                      }))
    }
}

/// Installed once by the existing app delegate, not by a view appearance.
@MainActor
enum ReadccCodaAudioHost {
    static func install() {
        ReadccHostBridge.configureEmbeddedHost()
        ReadccHostBridge.audio.installReadccStop {
            TTSCoordinator.yieldSystemMediaToMusic() // Includes settings voice previews.
            NowPlayingHub.shared.yieldToCoda()
            AudioSessionActivator.finishPendingOperationsForTakeover()
        }
    }

    static func claimReadcc() { ReadccHostBridge.audio.claim(.readcc) }
    static var codaOwnsAudio: Bool { ReadccHostBridge.audio.owner == .coda }
}
