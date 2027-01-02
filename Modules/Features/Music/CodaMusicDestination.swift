import SwiftUI
import UIKit
import IDJShortDrama
import IDJNativeUI
import YingxiaFilmUI
import ReadccMediaChrome
@preconcurrency import CodaCore

/// Coda owns all music UI and settings. No legacy Readcc music toolbar or JS sheet.
struct CodaMusicDestination: View {
    let isLibrary: Bool
    let onClose: () -> Void
    let onReturnToBookshelf: (() -> Void)?
    let tabBarIconSize: CGFloat
    let tabBarHidesLabels: Bool
    @ScaledMetric(relativeTo: .caption2) private var labelLineHeight: CGFloat = 34.0 / 3.0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        IOSMainWindow(initialDestination: isLibrary ? .library : .home,
                      onDeclineDisclaimer: onClose,
                      onReturnToReading: onClose,
                      onReturnToBookshelf: onReturnToBookshelf,
                      embeddedTabBarMetrics: ReadccTabBarMetrics(iconSize: FloatingRootTabBarLayout.defaultIconSize,
                          labelLineHeight: labelLineHeight, showsLabels: !tabBarHidesLabels,
                          accessibilityText: dynamicTypeSize.isAccessibilitySize, reservesSharedDock: true))
            .environment(\.readccMusicDock, ReadccMusicDockRenderer { selected, menu, metrics, accent in
                let tabs: [MediaFloatingTabBarItem] = [
                    .init(id: "home", title: localized("排行"), symbol: "chart.bar.fill",
                          contextMenu: menu, accessibilityIdentifier: "codaTab.home"),
                    .init(id: "library", title: localized("我的"), symbol: "person.crop.circle.fill",
                          contextMenu: menu, accessibilityIdentifier: "codaTab.library"),
                    .init(id: "search", title: localized("发现"), symbol: "magnifyingglass", detached: true,
                          contextMenu: menu, accessibilityIdentifier: "codaTab.search")
                ]
                return AnyView(MediaFloatingTabBar(items: tabs, selection: selected,
                    hidesLabels: !metrics.showsLabels, tint: accent, iconSize: metrics.iconSize,
                    onReselect: { selected.wrappedValue = $0 }))
            })
            .environment(\.readccMediaGlassEnabled, GlobalSettings.shared.interfaceFrostedGlass)
    }
}

/// Installed once by the existing app delegate, not by a view appearance.
@MainActor
enum ReadccCodaAudioHost {
    private static var installed = false
    private static var readingLease: MediaPlaybackLease?
    private static var codaLease: MediaPlaybackLease?

    static func install() {
        guard !installed else { return }
        installed = true
        ReadccHostBridge.configureEmbeddedHost()
        ReadccHostBridge.audio.installCodaAuthorization {
            if codaLease?.isCurrent == true { return true }
            codaLease = MediaPlaybackBroker.shared.claim(.coda) {
                ReadccHostBridge.audio.claim(.readcc)
            }
            return codaLease?.isCurrent == true
        }
        IDJNativeAudioHost.configure { onRevoke in
            MediaPlaybackBroker.shared.claim(.shortDrama, onRevoke: onRevoke)
        }
        YingxiaFilmAudioHost.configure { onRevoke in
            MediaPlaybackBroker.shared.claim(.film, onRevoke: onRevoke)
        }
        IDJShortDramaAudioHost.configure { ReadccCodaAudioHost.claimShortDrama() }
        ReadccHostBridge.audio.installReadccStop {
            FilmAudioHost.revoke()
            IDJShortDramaAudioHost.yieldToMusic()
            TTSCoordinator.yieldSystemMediaToMusic()
            NowPlayingHub.shared.yieldToCoda()
            AudioSessionActivator.finishPendingOperationsForTakeover()
        }
    }

    private static func stopReading() {
        FilmAudioHost.revoke()
        IDJShortDramaAudioHost.yieldToMusic()
        TTSCoordinator.yieldSystemMediaToMusic()
        NowPlayingHub.shared.yieldToCoda()
        AudioSessionActivator.finishPendingOperationsForTakeover()
    }

    static func claimReadcc() {
        if readingLease?.isCurrent != true {
            readingLease = MediaPlaybackBroker.shared.claim(.reading, onRevoke: stopReading)
        }
        guard readingLease?.isCurrent == true else { return }
        FilmAudioHost.revoke()
        IDJShortDramaAudioHost.yieldToMusic()
        ReadccHostBridge.audio.claim(.readcc)
    }
    static func claimShortDrama() {
        // Retained old package can only enter through this broker too. Native
        // short-drama uses its own generation/token and does not call this shim.
        guard MediaPlaybackBroker.shared.claim(.shortDrama, onRevoke: {
            IDJShortDramaAudioHost.yieldToMusic()
        }) != nil else { return }
        FilmAudioHost.revoke()
        ReadccHostBridge.audio.claim(.readcc)
        TTSCoordinator.yieldSystemMediaToMusic()
        NowPlayingHub.shared.yieldToCoda()
        AudioSessionActivator.finishPendingOperationsForTakeover()
    }
    static var codaOwnsAudio: Bool { MediaPlaybackBroker.shared.owner == .coda }
    static var readingOwnsAudio: Bool { readingLease?.isCurrent == true }
}

/// Reuses the sole app delegate. Mounted native video screens expose their real
/// orientation policy; reading and Coda keep ReaderOrientationController's policy.
/// This is visibility, not audio ownership: PiP/background leases stay independent.
@MainActor
enum ReadccMediaLifecycleHost {
    private static var visibleKind: MediaHubKind?
    private static var installed = false

    static func show(_ kind: MediaHubKind) {
        if !installed {
            installed = true
            IDJNativeLifecycle.onOrientationMaskChanged = { _ in
                guard visibleKind == .shortDrama else { return }
                refreshOrientation()
            }
        }
        visibleKind = kind
        refreshOrientation()
    }

    static func hide(_ kind: MediaHubKind) {
        // An outgoing screen must not reset a newly mounted category's policy.
        guard visibleKind == kind else { return }
        visibleKind = nil
        refreshOrientation()
    }

    static var supportedOrientations: UIInterfaceOrientationMask? {
        switch visibleKind {
        case .shortDrama: return IDJNativeLifecycle.requestedOrientationMask
        case .film: return YingxiaFilmLifecycle.supportedOrientations
        default: return nil
        }
    }

    private static func refreshOrientation() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
        }
    }
}
