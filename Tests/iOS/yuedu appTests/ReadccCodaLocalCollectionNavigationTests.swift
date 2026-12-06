import XCTest
#if os(iOS)
import UIKit
import SwiftUI
#endif
@testable import CodaCore

/// Offline tests of the actual local detail route and queue planner, not text matches.
final class ReadccCodaLocalCollectionNavigationTests: XCTestCase {
    private func makeTrack(_ source: ProviderSongSource, id: Int, mid: String? = nil) -> Track {
        let song = ProviderSong(id: id, name: "song-\(id)", artists: "artist", album: "album",
                                coverURL: nil, duration: 60, source: source, qqMid: mid)
        return Track(id: id, song: song, artists: [], album: AlbumRef(id: 0, name: "album", picUrl: nil))
    }
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("coda-local-navigation-\(UUID().uuidString).json")
    }

    @MainActor func testStablePresentationIdentityDoesNotFollowCollectionWrites() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let presentation = CodaLibraryPresentation.createLocal
        let originalID = presentation.id
        _ = try library.createPlaylist(named: "new")
        _ = try library.toggleFavorite(makeTrack(.netease, id: 41))
        XCTAssertEqual(originalID, CodaLibraryPresentation.createLocal.id)
        XCTAssertEqual(presentation.id, originalID)
        XCTAssertNotEqual(CodaLibraryPresentation.codes(.favorites).id, originalID)
    }

    @MainActor func testLocalRouteResolvesLiveSongsAndReloadInsteadOfFrozenSnapshot() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let playlist = try library.createPlaylist(named: "  本机歌单\n")
        let route = CodaLocalCollection.playlist(playlist.id)
        XCTAssertEqual(route.title(in: library), "本机歌单")
        XCTAssertTrue(route.songs(in: library).isEmpty)
        let track = makeTrack(.netease, id: 42)
        XCTAssertTrue(try library.add(track, to: playlist.id))
        XCTAssertEqual(route.songs(in: library).map(\.identity), [track.musicIdentity])
        let reloaded = LocalMusicLibrary(fileURL: url)
        XCTAssertEqual(route.songs(in: reloaded).map(\.identity), [track.musicIdentity])
        try reloaded.remove(XCTUnwrap(route.songs(in: reloaded).first), from: playlist.id)
        XCTAssertTrue(route.songs(in: reloaded).isEmpty)
        XCTAssertEqual(LocalMusicLibrary(fileURL: url).playlist(playlist.id)?.songs.count, 0)
        try reloaded.deletePlaylist(playlist.id)
        XCTAssertEqual(route.title(in: reloaded), "歌单已删除")
        XCTAssertTrue(route.songs(in: reloaded).isEmpty)
    }

    @MainActor func testFavoriteRouteReflectsRemovalAndDurableReload() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let route = CodaLocalCollection.favorites
        let track = makeTrack(.netease, id: 43)
        XCTAssertTrue(try library.toggleFavorite(track))
        XCTAssertEqual(route.songs(in: library).count, 1)
        XCTAssertTrue(try library.removeFavorite(track))
        XCTAssertTrue(route.songs(in: LocalMusicLibrary(fileURL: url)).isEmpty)
    }

    @MainActor func testTappedForeignRowPlansItsOwnProviderWithoutActivatingBrowseProvider() throws {
        let netease = try LocalLibrarySong(track: makeTrack(.netease, id: 44))
        let qq = try LocalLibrarySong(track: makeTrack(.qq, id: 44, mid: "qq-local-44"))
        let qqSecond = try LocalLibrarySong(track: makeTrack(.qq, id: 45, mid: "qq-local-45"))
        let context = MusicProviderContext.shared
        let original = context.current
        defer { context.activate(original) }
        context.activate(.netease)
        let plan = try CodaLocalPlaybackPlan.make(songs: [netease, qq, qqSecond], startAt: qq.identity)
        XCTAssertEqual(plan.start.musicIdentity, qq.identity)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [qq.identity, qqSecond.identity])
        XCTAssertEqual(plan.omittedCount, 1)
        XCTAssertEqual(context.current, .netease)
        XCTAssertEqual(try MusicPlaybackRouting.validateQueue(plan.tracks, startAt: plan.start), .qq)
        // Public providers resolve from each track; the currently browsed provider is unchanged.
        XCTAssertNoThrow(try MusicPlaybackRouting.validateQueue([netease.makeTrack(), qq.makeTrack()]))
    }

    @MainActor func testFavoritesQueueIncludesEveryPublicProviderInFavoriteOrder() throws {
        let first = try LocalLibrarySong(track: makeTrack(.netease, id: 470))
        let qq = try LocalLibrarySong(track: makeTrack(.qq, id: 471, mid: "qq-favorite-471"))
        let last = try LocalLibrarySong(track: makeTrack(.netease, id: 472))
        let context = MusicProviderContext.shared
        let original = context.current
        defer { context.activate(original) }
        context.activate(.netease)
        let plan = try CodaLocalPlaybackPlan.make(songs: [first, qq, last], startAt: qq.identity,
            allowsMixedPublicProviders: true)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [first.identity, qq.identity, last.identity])
        XCTAssertEqual(plan.start.musicIdentity, qq.identity)
        XCTAssertEqual(plan.omittedCount, 0)
        XCTAssertEqual(try MusicPlaybackRouting.validateQueue(plan.tracks, startAt: plan.start), .netease)
        XCTAssertEqual(context.current, .netease)
    }

    @MainActor func testPlayAllUsesFirstVisibleProviderAndPreservesOrder() throws {
        let first = try LocalLibrarySong(track: makeTrack(.netease, id: 47))
        let second = try LocalLibrarySong(track: makeTrack(.netease, id: 48))
        let foreign = try LocalLibrarySong(track: makeTrack(.qq, id: 49, mid: "qq-local-49"))
        let plan = try CodaLocalPlaybackPlan.make(songs: [first, foreign, second])
        XCTAssertEqual(plan.start.musicIdentity, first.identity)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [first.identity, second.identity])
        XCTAssertEqual(plan.omittedCount, 1)
    }

    @MainActor func testMissingTappedIdentityNeverFallsBackToFirstSong() throws {
        let item = try LocalLibrarySong(track: makeTrack(.netease, id: 50))
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: []))
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: [item], startAt: .init(provider: .qq, songID: "absent")))
    }

    @MainActor func testCreateFailureRetainsOriginalStoreAndDoesNotPublishPhantomPlaylist() throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("unreadable fixture".utf8)
        try original.write(to: url)
        let library = LocalMusicLibrary(fileURL: url)
        XCTAssertThrowsError(try library.createPlaylist(named: "must not appear"))
        XCTAssertTrue(library.playlists.isEmpty)
        XCTAssertNotNil(library.loadError)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    @MainActor func testUnavailablePeerDoesNotBlockExplicitValidStart() throws {
        let bad = try LocalLibrarySong(track: makeTrack(.netease, id: 71))
        let start = try LocalLibrarySong(track: makeTrack(.netease, id: 72))
        let tail = try LocalLibrarySong(track: makeTrack(.netease, id: 73))
        let foreign = try LocalLibrarySong(track: makeTrack(.qq, id: 74, mid: "queue-other"))
        var attempts: [MusicTrackIdentity] = []
        let plan = try CodaLocalPlaybackPlan.make(songs: [bad, start, foreign, tail], startAt: start.identity) { row in
            attempts.append(row.identity)
            if row.identity == bad.identity { throw LocalMusicLibrary.StoreError.missingAudio }
            return try row.makeTrack()
        }
        XCTAssertEqual(plan.start.musicIdentity, start.identity)
        XCTAssertEqual(plan.tracks.map(\.musicIdentity), [start.identity, tail.identity])
        XCTAssertEqual(plan.omittedCount, 2)
        XCTAssertEqual(attempts, [start.identity, bad.identity, tail.identity])
        XCTAssertEqual(try MusicPlaybackRouting.validateQueue(plan.tracks, startAt: plan.start), .netease)
    }

    @MainActor func testUnavailableRequestedRowNeverFallsBackToPlayablePeer() throws {
        let bad = try LocalLibrarySong(track: makeTrack(.netease, id: 75))
        let peer = try LocalLibrarySong(track: makeTrack(.netease, id: 76))
        var attempts: [MusicTrackIdentity] = []
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: [bad, peer], startAt: bad.identity) { row in
            attempts.append(row.identity)
            if row.identity == bad.identity { throw LocalMusicLibrary.StoreError.missingAudio }
            return try row.makeTrack()
        })
        XCTAssertEqual(attempts, [bad.identity])
    }

    @MainActor func testRequestedIdentityCannotBeReplacedByResolverResult() throws {
        let requested = try LocalLibrarySong(track: makeTrack(.netease, id: 77))
        let other = makeTrack(.netease, id: 78)
        XCTAssertThrowsError(try CodaLocalPlaybackPlan.make(songs: [requested], startAt: requested.identity) { _ in other })
    }

    @MainActor func testNativeFavoriteArtistCreditsSurviveDurableRoundTrip() throws {
        let song = ProviderSong(id: 991, name: "saved", artists: "one / two", album: "album", coverURL: nil, duration: 60)
        let credits = [ArtistRef(id: 31, name: "one"), ArtistRef(id: 32, name: "two")]
        let track = Track(id: 991, song: song, artists: credits, album: .init(id: 0, name: "album", picUrl: nil))
        let saved = try LocalLibrarySong(track: track)
        let decoded = try JSONDecoder().decode(LocalLibrarySong.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(decoded.neteaseArtists, credits)
        XCTAssertEqual(try decoded.makeTrack().artists, credits)
        XCTAssertEqual(try decoded.makeTrack().musicIdentity, track.musicIdentity)
    }

    @MainActor func testLegacyFavoriteWithoutArtistCreditsRemainsReadable() throws {
        let saved = try LocalLibrarySong(track: makeTrack(.netease, id: 992))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        object.removeValue(forKey: "neteaseArtists")
        let decoded = try JSONDecoder().decode(LocalLibrarySong.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.neteaseArtists)
        XCTAssertEqual(try decoded.makeTrack().musicIdentity, saved.identity)
        XCTAssertTrue(try decoded.makeTrack().artists.allSatisfy { $0.id == 0 })
    }

    @MainActor func testArtistRecoveryAcceptsOnlyExactNativeSongAndValidCredits() throws {
        let song = ProviderSong(id: 993, name: "saved", artists: "artist", album: "album", coverURL: nil, duration: 60)
        let track = Track(id: 993, song: song, artists: [.init(id: 33, name: "artist"), .init(id: 33, name: "artist"), .init(id: 0, name: "unknown")], album: .init(id: 0, name: "album", picUrl: nil))
        XCTAssertEqual(NowPlayingArtistCredits.resolve(in: [track], for: track.musicIdentity), [.init(id: 33, name: "artist")])
        XCTAssertTrue(NowPlayingArtistCredits.resolve(in: [track], for: makeTrack(.netease, id: 994).musicIdentity).isEmpty)
        XCTAssertTrue(NowPlayingArtistCredits.resolve(in: [track], for: makeTrack(.qq, id: 993, mid: "foreign").musicIdentity).isEmpty)
    }

    func testNativeBackPolicyRequiresPushedDestination() {
        for depth in [-1, 0, 1] {
            XCTAssertFalse(CodaLocalCollectionNativeBackGesturePolicy.shouldEnable(isEnabled: true, navigationStackDepth: depth))
        }
        for depth in [2, 3, 10] {
            XCTAssertTrue(CodaLocalCollectionNativeBackGesturePolicy.shouldEnable(isEnabled: true, navigationStackDepth: depth))
        }
    }

    func testNativeBackPolicyRejectsDisabledNonTopAndPresentedSheet() {
        XCTAssertFalse(CodaLocalCollectionNativeBackGesturePolicy.shouldEnable(isEnabled: false, navigationStackDepth: 2))
        XCTAssertFalse(CodaLocalCollectionNativeBackGesturePolicy.shouldEnable(isEnabled: true, navigationStackDepth: 2, destinationIsTop: false))
        XCTAssertFalse(CodaLocalCollectionNativeBackGesturePolicy.shouldEnable(isEnabled: true, navigationStackDepth: 2, hasPresentedController: true))
    }

    func testNativeBackLifecycleDefersAllChangesDuringInteractiveTransition() {
        for enabled in [false, true] {
            for depth in [0, 1, 2, 3] {
                for top in [false, true] {
                    for covered in [false, true] {
                        for visible in [false, true] {
                            XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(
                                isEnabled: enabled, navigationStackDepth: depth, destinationIsTop: top,
                                hasPresentedController: covered, isVisible: visible, isTransitioning: true), .waitForTransition)
                        }
                    }
                }
            }
        }
    }

    func testNativeBackLifecycleRestoresAfterDisappearanceOrDisable() {
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 2,
            destinationIsTop: true, hasPresentedController: false, isVisible: false, isTransitioning: false), .restore)
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: false, navigationStackDepth: 2,
            destinationIsTop: true, hasPresentedController: false, isVisible: true, isTransitioning: false), .restore)
    }

    // Production policy models only: these do not synthesize a UIKit interactive transition.
    func testNativeBackLifecycleReevaluatesCancelledPush() {
        let departing = CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 3,
            destinationIsTop: false, hasPresentedController: false, isVisible: true, isTransitioning: true)
        let incoming = CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 3,
            destinationIsTop: true, hasPresentedController: false, isVisible: false, isTransitioning: true)
        XCTAssertEqual(departing, .waitForTransition)
        XCTAssertEqual(incoming, .waitForTransition)
        // Cancelled A -> B push: A is visible/top again; B must not retain an override.
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 2,
            destinationIsTop: true, hasPresentedController: false, isVisible: true, isTransitioning: false), .acquire)
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 2,
            destinationIsTop: false, hasPresentedController: false, isVisible: false, isTransitioning: false), .restore)
    }

    func testNativeBackLifecycleReevaluatesCancelledPopAndRoot() {
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 1,
            destinationIsTop: false, hasPresentedController: false, isVisible: true, isTransitioning: true), .waitForTransition)
        // Cancelled B -> root pop: B remains pushed/top, so re-acquire; root still cannot enable pop.
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 2,
            destinationIsTop: true, hasPresentedController: false, isVisible: true, isTransitioning: false), .acquire)
        XCTAssertEqual(CodaLocalCollectionNativeBackGesturePolicy.action(isEnabled: true, navigationStackDepth: 1,
            destinationIsTop: true, hasPresentedController: false, isVisible: true, isTransitioning: false), .restore)
    }

    #if os(iOS)
    @MainActor private final class NativeBackDelegate: NSObject, UIGestureRecognizerDelegate {}

    @MainActor func testNativeBackOverrideHandoffKeepsOriginalSnapshotAndIgnoresStaleRelease() throws {
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.loadViewIfNeeded()
        let pop = try XCTUnwrap(nav.interactivePopGestureRecognizer)
        XCTAssertTrue(pop is UIScreenEdgePanGestureRecognizer, "Use UIKit's edge recognizer, not a custom full-page pan")
        let original = NativeBackDelegate()
        pop.delegate = original
        pop.isEnabled = false
        let outgoing = NSObject(), incoming = NSObject()
        defer { CodaLocalCollectionPopOverride.release(nav, owner: incoming) }
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: outgoing)
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: incoming)
        CodaLocalCollectionPopOverride.release(nav, owner: outgoing)
        XCTAssertNotNil(pop.delegate)
        XCTAssertTrue(pop.isEnabled)
        // Model the returning owner after cancellation, followed by a late temporary-owner release.
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: outgoing)
        CodaLocalCollectionPopOverride.release(nav, owner: incoming)
        XCTAssertNotNil(pop.delegate)
        XCTAssertTrue(pop.isEnabled)
        CodaLocalCollectionPopOverride.release(nav, owner: outgoing)
        XCTAssertTrue(pop.delegate === original)
        XCTAssertFalse(pop.isEnabled)
        CodaLocalCollectionPopOverride.release(nav, owner: outgoing)
        XCTAssertTrue(pop.delegate === original)
        XCTAssertFalse(pop.isEnabled)
    }

    @MainActor func testNativeBackReacquirePreservesNewExternalDelegateSnapshot() {
        let root = UIViewController(), page = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.setViewControllers([root, page], animated: false)
        let pop = UIGestureRecognizer(), firstOwner = NSObject(), nextOwner = NSObject()
        let original = NativeBackDelegate(), external = NativeBackDelegate()
        pop.delegate = original
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: firstOwner)
        pop.delegate = external
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: nextOwner)
        CodaLocalCollectionPopOverride.release(nav, owner: firstOwner)
        CodaLocalCollectionPopOverride.release(nav, owner: nextOwner)
        XCTAssertTrue(pop.delegate === external)
    }

    @MainActor func testNativeBackOverrideDoesNotClobberExternalDelegate() {
        let nav = UINavigationController(), pop = UIGestureRecognizer()
        let owner = NSObject(), external = NativeBackDelegate()
        pop.isEnabled = false
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: owner)
        pop.delegate = external
        CodaLocalCollectionPopOverride.release(nav, owner: owner)
        XCTAssertTrue(pop.delegate === external)
        XCTAssertTrue(pop.isEnabled)
    }

    @MainActor func testNativeBackOverrideRestoresReplacedRecognizerAndScopesNavigationControllers() {
        let nav = UINavigationController(), otherNav = UINavigationController()
        let first = UIGestureRecognizer(), replacement = UIGestureRecognizer(), other = UIGestureRecognizer()
        let original = NativeBackDelegate(), owner = NSObject(), otherOwner = NSObject()
        first.delegate = original
        first.isEnabled = false
        replacement.isEnabled = false
        other.isEnabled = false
        CodaLocalCollectionPopOverride.acquire(first, navigationController: nav, owner: owner)
        CodaLocalCollectionPopOverride.acquire(other, navigationController: otherNav, owner: otherOwner)
        CodaLocalCollectionPopOverride.acquire(replacement, navigationController: nav, owner: owner)
        XCTAssertTrue(first.delegate === original)
        XCTAssertFalse(first.isEnabled)
        CodaLocalCollectionPopOverride.release(nav, owner: owner)
        XCTAssertFalse(replacement.isEnabled)
        XCTAssertTrue(other.isEnabled)
        CodaLocalCollectionPopOverride.release(otherNav, owner: otherOwner)
        XCTAssertFalse(other.isEnabled)
    }

    @MainActor func testNativeBackGateRechecksRootBeforeLifecycleRelease() throws {
        let root = UIViewController(), page = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let pop = UIGestureRecognizer(), owner = NSObject()
        nav.setViewControllers([root, page], animated: false)
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: owner)
        defer { CodaLocalCollectionPopOverride.release(nav, owner: owner) }
        XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(pop), true)
        // No refresh/release callback between pop-to-root and the next finger down.
        nav.setViewControllers([root], animated: false)
        XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(pop), false)
        XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(UIGestureRecognizer()), false)
    }

    @MainActor func testNativeBackGateRechecksEnabledVisibleOwnerAndRepeatedReentry() throws {
        let root = UIViewController(), page = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let pop = UIGestureRecognizer(), owner = NSObject()
        var visibleAndEnabled = true
        for _ in 0..<5 {
            nav.setViewControllers([root, page], animated: false)
            CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: owner,
                                                   shouldBegin: { visibleAndEnabled })
            XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(pop), true)
            visibleAndEnabled = false
            XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(pop), false)
            visibleAndEnabled = true
            nav.setViewControllers([root], animated: false)
            XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(pop), false)
            CodaLocalCollectionPopOverride.release(nav, owner: owner)
            XCTAssertFalse(pop.isEnabled, "Root must stay disabled even if the saved snapshot was enabled")
        }
    }

    @MainActor private final class SimulatedNativePopRecognizer: UIGestureRecognizer {
        var simulatedState: UIGestureRecognizer.State = .possible
        override var state: UIGestureRecognizer.State {
            get { simulatedState }
            set { simulatedState = newValue }
        }
    }

    // This exercises production release code with a controlled recognizer state;
    // it does not claim to synthesize a real UIKit interactive transition.
    @MainActor func testNativeBackReleaseDoesNotDisableAnActiveRecognizer() async throws {
        let root = UIViewController(), page = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.setViewControllers([root, page], animated: false)
        let pop = SimulatedNativePopRecognizer(), owner = NSObject()
        let original = NativeBackDelegate()
        pop.delegate = original
        pop.isEnabled = false
        CodaLocalCollectionPopOverride.acquire(pop, navigationController: nav, owner: owner)
        let gate = try XCTUnwrap(pop.delegate as? NSObject)
        pop.simulatedState = .changed
        CodaLocalCollectionPopOverride.release(nav, owner: owner)
        XCTAssertTrue(pop.delegate === gate)
        XCTAssertTrue(pop.isEnabled)
        XCTAssertEqual(pop.delegate?.gestureRecognizerShouldBegin?(pop), false)
        pop.simulatedState = .ended
        _ = gate.perform(NSSelectorFromString("gestureDidChange:"), with: pop)
        let restored = expectation(description: "Deferred restore runs after gesture end")
        DispatchQueue.main.async {
            XCTAssertTrue(pop.delegate === original)
            XCTAssertFalse(pop.isEnabled)
            restored.fulfill()
        }
        await fulfillment(of: [restored], timeout: 2)
    }

    @MainActor func testNativeBackProbeTracksFinalVisibilityAndDismantleIsTerminal() throws {
        let root = UIViewController(), destination = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.setViewControllers([root, destination], animated: false)
        let probe = CodaLocalCollectionNativeBackGesture.ProbeController()
        destination.addChild(probe)
        destination.view.addSubview(probe.view)
        probe.didMove(toParent: destination)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        probe.viewDidDisappear(false)
        XCTAssertFalse(probe.isVisible)
        probe.viewDidAppear(false)
        XCTAssertTrue(probe.isVisible)
        XCTAssertNotNil(probe.view.window)
        let pop = try XCTUnwrap(nav.interactivePopGestureRecognizer)
        let original = NativeBackDelegate()
        pop.delegate = original
        pop.isEnabled = false
        let coordinator = CodaLocalCollectionNativeBackGesture.Coordinator()
        coordinator.enabled = true
        coordinator.refresh(from: probe, transitionCompleted: true)
        XCTAssertNotNil(pop.delegate)
        XCTAssertTrue(pop.isEnabled)
        coordinator.dismantle()
        XCTAssertTrue(pop.delegate === original)
        XCTAssertFalse(pop.isEnabled)
        // A delayed completion/appearance refresh must not re-acquire after dismantle.
        coordinator.refresh(from: probe, transitionCompleted: true)
        coordinator.dismantle()
        XCTAssertTrue(pop.delegate === original)
        XCTAssertFalse(pop.isEnabled)
    }
    @MainActor func testActualLocalDetailNeverInstallsCustomPopProbeAcrossFivePushes() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let library = LocalMusicLibrary(fileURL: url)
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        func hasCustomProbe(_ controller: UIViewController) -> Bool {
            controller is CodaLocalCollectionNativeBackGesture.ProbeController
                || controller.children.contains(where: hasCustomProbe)
        }
        for _ in 0..<5 {
            let page = UIHostingController(rootView:
                CodaLocalPlaylistDetailView(collection: .favorites, library: library))
            nav.pushViewController(page, animated: false)
            page.view.layoutIfNeeded()
            let settled = expectation(description: "Actual page appearance has settled")
            DispatchQueue.main.async { settled.fulfill() }
            await fulfillment(of: [settled], timeout: 2)
            XCTAssertFalse(hasCustomProbe(page), "The real page must not attach a custom pop owner")
            let edge = try XCTUnwrap(nav.interactivePopGestureRecognizer)
            XCTAssertFalse(String(reflecting: type(of: try XCTUnwrap(edge.delegate)))
                .contains("CodaLocalCollectionPopOverride"))
            if #available(iOS 26.0, *), let content = nav.interactiveContentPopGestureRecognizer {
                if let delegate = content.delegate {
                    XCTAssertFalse(String(reflecting: type(of: delegate)).contains("CodaLocalCollectionPopOverride"))
                }
            }
            nav.popViewController(animated: false)
            XCTAssertTrue(nav.topViewController === root)
            XCTAssertEqual(nav.viewControllers.count, 1)
        }
    }
    #endif

    func testLocalValueRouteSharesBoundPathAndCanReturnToRealRoot() {
        let playlistID = UUID()
        let favorites = Destination.localCollection(.favorites)
        let playlist = Destination.localCollection(.playlist(playlistID))
        var path: [Destination] = []
        path.appendIfNotCurrent(favorites)
        path.appendIfNotCurrent(favorites)
        XCTAssertEqual(path, [favorites])
        path.removeAll() // Same bound path cleared by reselecting 我的.
        XCTAssertTrue(path.isEmpty)
        path.appendIfNotCurrent(playlist)
        XCTAssertEqual(path, [.localCollection(.playlist(playlistID))])
        XCTAssertNotEqual(favorites, playlist)
        XCTAssertNil(favorites.sidebarRoot)
        XCTAssertNil(playlist.sidebarRoot)
        path.removeAll()
        path.appendIfNotCurrent(favorites)
        XCTAssertEqual(path, [favorites])
    }

}
