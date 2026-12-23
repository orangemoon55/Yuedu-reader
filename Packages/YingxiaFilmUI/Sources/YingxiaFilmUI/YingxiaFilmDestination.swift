import SwiftUI
import Perception
import UIKit
import YingxiaFilmCore
import ReadccMediaChrome

private struct FilmCategoryMenuKey: EnvironmentKey { static let defaultValue: AnyView? = nil }
extension EnvironmentValues {
    var filmCategoryMenu: AnyView? {
        get { self[FilmCategoryMenuKey.self] }
        set { self[FilmCategoryMenuKey.self] = newValue }
    }
}

/// The original RootView/LocalAppNavigation/Discover/Search/Settings, not a proxy list.
/// Source/runtime/native dependencies are compiled as real SwiftPM targets.
@MainActor public struct YingxiaFilmDestination: View {
    private let isLibrary: Bool
    private let onClose: () -> Void
    private let categoryMenu: AnyView?
    @State private var store = Store.shared
    @State private var updates = Updates()
    @State private var announcements = Announcements()
    @State private var started = false
    @State private var subscriptionLink: SubscriptionImportLink?
    @Environment(\.scenePhase) private var scenePhase

    public init(isLibrary: Bool, onClose: @escaping () -> Void, categoryMenu: AnyView? = nil) {
        YingxiaCanonicalNode.install()
        self.isLibrary = isLibrary
        self.onClose = onClose
        self.categoryMenu = categoryMenu
    }

    public var body: some View {
        WithPerceptionTracking {
            ZStack {
                // Store survives the presentation. Select the destination before
                // constructing its first NavigationStack or starting site tasks.
                if started { RootView() }
                else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .environment(store).environment(updates).environment(announcements)
                .defaultAppStorage(YingxiaFilmStorage.defaults)
                .environment(\.filmCategoryMenu, categoryMenu)
                .tint(Brand.accent)
                .task {
                    if !started {
                        FilmHomeTrace.event("destination.prepare")
                        #if os(iOS)
                        store.section = isLibrary ? .resourceLibrary : .home
                        #else
                        store.section = .home
                        #endif
                        DownloadsLifecycle.install()
                        SubtitleTranslationSetup.install()
                        started = true
                    }
                    guard !Task.isCancelled, await LocalBackupCoordinator.recover(store), !Task.isCancelled else { return }
                    await store.restoreSubscription()
                    guard !Task.isCancelled else { return }
                    FilmHomeTrace.event("destination.ready")
                    store.subscriptionUpdateForegroundChanged(scenePhase == .active)
                    store.startSubscriptionUpdates()
                    store.cloudSync?.start()
                    // No host app-update installer, announcements auto-fetch, telemetry upload,
                    // MusicRemoteControl or Douyin account handoff is installed by this module.
                }
                .appOnChange(of: scenePhase) { _, phase in
                    store.subscriptionUpdateForegroundChanged(phase == .active)
                    if phase == .background {
                        PlaybackHistoryLifecycle.enterBackground(history: store.playbackHistory)
                        store.cloudSync?.flushPending()
                        DownloadsLifecycle.enteredBackground()
                    } else if phase == .active {
                        store.cloudSync?.refresh()
                        DownloadsLifecycle.becameActive()
                    }
                }
                .onOpenURL { url in
                    if let link = SubscriptionImportLink(url) { subscriptionLink = link }
                }
                .sheet(item: $subscriptionLink) { link in
                    WithPerceptionTracking { SubscriptionImportView(link: link).environment(store) }
                }
                .overlay(alignment: .topLeading) {
                    // Home/search/settings retain their ordinary tap actions. Classification
                    // is injected into the dock, never a simultaneous/high-priority gesture.
                    if categoryMenu == nil {
                        Button(action: close) {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                                .readccMediaGlass(cornerRadius: 22)
                        }
                        .buttonStyle(MediaGlassPressStyle(cornerRadius: 22))
                        .accessibilityLabel("退出影视")
                        .padding(.leading, 8).padding(.top, 2)
                    }
                }
                .onDisappear {
                    FilmHomeTrace.event("destination.leave")
                    store.subscriptionUpdateForegroundChanged(false)
                    store.cancelResume()
                }
        }
    }
    private func close() {
        store.cancelResume()
        store.playing = nil
        store.music.stop()
        PlaybackSession.sharedLocal.stop()
        onClose()
    }
}

/// Host lifecycle bridges. The module must NOT install another UIApplicationDelegate.
@MainActor public enum YingxiaFilmLifecycle {
    public static var supportedOrientations: UIInterfaceOrientationMask { PlayerOrientation.mask }
    public static func stopPlayback() {
        Store.shared.playing = nil
        Store.shared.music.stop()
        PictureInPicture.shared.stop()
        PlaybackSession.sharedLocal.stop()
    }
    /// Runs synchronously before Film configures AVAudioSession or remote commands.
    public static func installMediaTakeover(_ callback: @escaping @MainActor () -> Void) {
        FilmMediaTakeover.willStart = callback
    }
    /// Host must deny if its old CatVod node_start has already run. A module name
    /// change alone cannot create a second Node VM in the same process.
    public static func installNodeOwnership(_ claim: @escaping @Sendable () -> Bool) {
        YingxiaFilmRuntimeOwnership.installNodeClaim(claim)
    }
    /// Same runtime owner, separate source protocol. Default is fail-closed until
    /// the process's CPython broker has granted Film's initialization/adapter.
    public static func installPythonOwnership(_ claim: @escaping @Sendable () -> Bool) {
        YingxiaFilmRuntimeOwnership.installPythonClaim(claim)
    }
}

@MainActor enum FilmMediaTakeover {
    static var willStart: @MainActor () -> Void = {}
}
