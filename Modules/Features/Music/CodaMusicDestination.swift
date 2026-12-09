import SwiftUI
import IDJShortDrama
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

    var body: some View {
        IOSMainWindow(initialDestination: isLibrary ? .library : .home,
                      onDeclineDisclaimer: onClose,
                      onReturnToReading: onClose,
                      onReturnToBookshelf: onReturnToBookshelf,
                      embeddedTabBarMetrics: ReadccTabBarMetrics(iconSize: tabBarIconSize,
                          labelLineHeight: labelLineHeight, showsLabels: !tabBarHidesLabels,
                          accessibilityText: dynamicTypeSize.isAccessibilitySize))
    }
}

/// Installed once by the existing app delegate, not by a view appearance.
@MainActor
enum ReadccCodaAudioHost {
    static func install() {
        ReadccHostBridge.configureEmbeddedHost()
        IDJShortDramaAudioHost.configure { ReadccCodaAudioHost.claimShortDrama() }
        ReadccHostBridge.audio.installReadccStop {
            FilmAudioHost.revoke()
            IDJShortDramaAudioHost.yieldToMusic()
            TTSCoordinator.yieldSystemMediaToMusic() // Includes settings voice previews.
            NowPlayingHub.shared.yieldToCoda()
            AudioSessionActivator.finishPendingOperationsForTakeover()
        }
    }

    static func claimReadcc() {
        FilmAudioHost.revoke()
        // Reading/TTS is distinct from video even though Coda's public host has one .readcc owner.
        IDJShortDramaAudioHost.yieldToMusic()
        ReadccHostBridge.audio.claim(.readcc)
    }
    static func claimShortDrama() {
        FilmAudioHost.revoke()
        // Do not call claimReadcc here: that would synchronously revoke this video claimant.
        ReadccHostBridge.audio.claim(.readcc)
        TTSCoordinator.yieldSystemMediaToMusic()
        NowPlayingHub.shared.yieldToCoda()
        AudioSessionActivator.finishPendingOperationsForTakeover()
    }
    static var codaOwnsAudio: Bool { ReadccHostBridge.audio.owner == .coda }
}
