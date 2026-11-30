import Foundation
import CoreGraphics
import Testing
@testable import CodaCore

@Suite("Readcc requested player directions and exact-instance lyric seeking")
struct ReadccRequestedPlayerPolicyTests {
    @Test func leftEntersRightReturnsAndVelocityMustAgree() {
        for expanded in [false, true] {
            let x: CGFloat = expanded ? 80 : -80
            #expect(NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: x, height: 3), velocity: CGSize(width: x * 10, height: 10), expanded: expanded, scrollAtTop: false))
            #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: -x, height: 3), velocity: CGSize(width: -x * 10, height: 10), expanded: expanded, scrollAtTop: false))
            #expect(!NowPlayingPlayerGesturePolicy.canBegin(translation: CGSize(width: x, height: 3), velocity: CGSize(width: -x * 10, height: 10), expanded: expanded, scrollAtTop: false))
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: x, height: 3), expanded: expanded, scrollAtTop: false, contextUnchanged: true) == .lyrics(!expanded))
            #expect(NowPlayingPlayerGesturePolicy.finish(translation: CGSize(width: x, height: 3), expanded: expanded, scrollAtTop: false, contextUnchanged: false) == nil)
        }
    }
    @Test func seekRejectsChangedTrackItemGenerationRequestAndMissingIdentity() {
        let item = UUID(), request = UUID()
        let identity = NowPlayingLyricSeekIdentity(track: AnyHashable("qq:1"), playbackItemID: item, generation: 4, lyricsRequestID: request)
        func target(_ current: NowPlayingLyricSeekIdentity?, unchanged: Bool = true, present: Bool = true) -> TimeInterval? {
            NowPlayingLyricSeekPolicy.target(lyricTime: 12, offset: 0.25, duration: 180, rendered: identity, current: current, lyricsUnchanged: unchanged, lineStillPresent: present)
        }
        #expect(target(identity) == 11.75)
        #expect(target(nil) == nil)
        #expect(target(identity, unchanged: false) == nil)
        #expect(target(identity, present: false) == nil)
        for changed in [
            NowPlayingLyricSeekIdentity(track: AnyHashable("qq:2"), playbackItemID: item, generation: 4, lyricsRequestID: request),
            NowPlayingLyricSeekIdentity(track: identity.track, playbackItemID: UUID(), generation: 4, lyricsRequestID: request),
            NowPlayingLyricSeekIdentity(track: identity.track, playbackItemID: item, generation: 5, lyricsRequestID: request),
            NowPlayingLyricSeekIdentity(track: identity.track, playbackItemID: item, generation: 4, lyricsRequestID: UUID())
        ] { #expect(target(changed) == nil) }
    }
    @Test func seekOnlyAcceptsFiniteBoundedAuthoredAndAdjustedTimes() {
        let identity = NowPlayingLyricSeekIdentity(track: AnyHashable("local:1"), playbackItemID: UUID(), generation: 1, lyricsRequestID: UUID())
        for (time, offset, duration) in [(Double.nan,0.0,180.0),(.infinity,0,180),(-1,0,180),(181,0,180),(12,.nan,180),(12,.infinity,180),(12,0,.nan),(12,0,.infinity),(12,0,0),(12,0,-1),(12,13,180),(179,-2,180)] {
            #expect(NowPlayingLyricSeekPolicy.target(lyricTime: time, offset: offset, duration: duration, rendered: identity, current: identity, lyricsUnchanged: true, lineStillPresent: true) == nil)
        }
        for time in [0.0,180] { #expect(NowPlayingLyricSeekPolicy.target(lyricTime: time, offset: 0, duration: 180, rendered: identity, current: identity, lyricsUnchanged: true, lineStillPresent: true) == time) }
    }
}

#if os(iOS)
import UIKit
import XCTest
@MainActor
final class ReadccRequestedPlayerNativeTests: XCTestCase {
    // Real local PCM/deck fixtures: no network, no synthetic readiness, no UI token.
    private func localLyricsWave() throws -> URL {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("coda-lyrics-deck-" + UUID().uuidString + ".wav")
        let sampleRate: UInt32 = 16_000, samples: UInt32 = sampleRate * 12
        let payloadBytes = samples * 2
        var data = Data()
        func tag(_ text: String) { data.append(contentsOf: text.utf8) }
        func u16(_ value: UInt16) {
            data.append(UInt8(value & 255)); data.append(UInt8((value >> 8) & 255))
        }
        func u32(_ value: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> shift) & 255)) }
        }
        tag("RIFF"); u32(36 + payloadBytes); tag("WAVEfmt "); u32(16)
        u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        tag("data"); u32(payloadBytes); data.append(Data(repeating: 0, count: Int(payloadBytes)))
        try data.write(to: file, options: [.atomic])
        return file
    }

    private func loadLyricsDeck(_ deck: AudioPlaybackDeck, file: URL, identifier: Int) async -> Bool {
        // clear() settles loadContinuation on a real loading timeout; no green skip.
        let deadline = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            deck.clear()
        }
        defer { deadline.cancel() }
        return await deck.load(file, identifier: identifier, autoplay: false)
    }

    func testRealDeckReadyIdentityAndClearInvalidateRenderedLyrics() async throws {
        let file = try localLyricsWave(), deck = AudioPlaybackDeck()
        deck.volume = 0
        defer { deck.onStateChanged = nil; deck.clear(); try? FileManager.default.removeItem(at: file) }
        let track = Track(deviceName: "Offline lyric fixture", artist: "", album: "", duration: 12,
                          localID: UUID().uuidString.lowercased(), custom: nil)
        let request = UUID()
        func identity(_ candidate: Track?, session: Bool = true) -> NowPlayingLyricSeekIdentity? {
            PlayerService.lyricSeekIdentity(track: candidate, engine: deck, generation: 31,
                                           lyricsRequestID: request, sessionValid: session)
        }
        XCTAssertNil(identity(track), "An empty real deck cannot authorize a line tap.")
        var loadingSeen = false
        deck.onStateChanged = {
            guard deck.state == .loading else { return }
            loadingSeen = true
            XCTAssertNotNil(deck.itemID)
            XCTAssertFalse(deck.isReady)
            XCTAssertNil(identity(track), "Installed UUID alone must not bypass readiness.")
        }
        let loaded = await loadLyricsDeck(deck, file: file, identifier: track.id)
        XCTAssertTrue(loaded, "Local PCM deck failed or exceeded its bounded readiness deadline.")
        XCTAssertTrue(loadingSeen)
        XCTAssertTrue(deck.isReady)
        let rendered = try XCTUnwrap(identity(track))
        XCTAssertEqual(rendered.playbackItemID, deck.itemID)
        XCTAssertEqual(rendered.track, AnyHashable(track))
        XCTAssertNil(identity(nil))
        XCTAssertNil(identity(track, session: false), "The production session guard must remain authoritative.")
        let other = Track(deviceName: "Other", artist: "", album: "", duration: 12,
                          localID: UUID().uuidString.lowercased(), custom: nil)
        XCTAssertNil(identity(other), "An installed different track cannot authorize this row.")
        deck.onStateChanged = nil
        deck.clear()
        XCTAssertNil(deck.itemID)
        XCTAssertNil(identity(track))
        XCTAssertNil(NowPlayingLyricSeekPolicy.target(lyricTime: 3, offset: 0, duration: 12,
            rendered: rendered, current: identity(track), lyricsUnchanged: true, lineStillPresent: true))
    }

    func testRealDeckSameTrackReloadRejectsOldRowsAndSeekCompletes() async throws {
        let file = try localLyricsWave(), deck = AudioPlaybackDeck()
        deck.volume = 0
        defer { deck.onSeekCompleted = nil; deck.clear(); try? FileManager.default.removeItem(at: file) }
        let track = Track(deviceName: "Same track reload", artist: "", album: "", duration: 12,
                          localID: UUID().uuidString.lowercased(), custom: nil)
        let request = UUID()
        func identity(generation: Int = 42, lyricsRequest: UUID? = nil) -> NowPlayingLyricSeekIdentity? {
            PlayerService.lyricSeekIdentity(track: track, engine: deck, generation: generation,
                lyricsRequestID: lyricsRequest ?? request, sessionValid: true)
        }
        let firstLoaded = await loadLyricsDeck(deck, file: file, identifier: track.id)
        XCTAssertTrue(firstLoaded)
        let old = try XCTUnwrap(identity())
        let reloaded = await loadLyricsDeck(deck, file: file, identifier: track.id)
        XCTAssertTrue(reloaded)
        let current = try XCTUnwrap(identity())
        XCTAssertNotEqual(old.playbackItemID, current.playbackItemID,
                          "A same-track reload must use the actual new installed UUID.")
        func target(_ rendered: NowPlayingLyricSeekIdentity?, _ live: NowPlayingLyricSeekIdentity?,
                    unchanged: Bool = true, present: Bool = true) -> TimeInterval? {
            NowPlayingLyricSeekPolicy.target(lyricTime: 3, offset: 0, duration: 12,
                rendered: rendered, current: live, lyricsUnchanged: unchanged, lineStillPresent: present)
        }
        XCTAssertNil(target(old, current))
        XCTAssertNil(target(current, identity(generation: 43)))
        XCTAssertNil(target(current, identity(lyricsRequest: UUID())))
        XCTAssertNil(target(current, current, unchanged: false))
        XCTAssertNil(target(current, current, present: false))
        let accepted = try XCTUnwrap(target(current, current))
        var completed = false
        deck.onSeekCompleted = { completed = true }
        deck.seek(to: accepted)
        for _ in 0..<120 {
            if completed { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(completed, "Actual native seek must complete within the bounded local fixture.")
        let time = try XCTUnwrap(deck.currentPlaybackTime)
        XCTAssertEqual(time, accepted, accuracy: 0.35)
        XCTAssertEqual(deck.itemID, current.playbackItemID)
    }

    func testKeyboardDockedInsetUsesSharedCoordinatesAndClampsToViewport() {
        let viewport = CGRect(x: 0, y: 100, width: 400, height: 600)
        XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(viewport: viewport,
            keyboard: CGRect(x: 0, y: 500, width: 400, height: 300)), 200)
        XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(
            viewport: CGRect(x: 230, y: 140, width: 400, height: 600),
            keyboard: CGRect(x: 230, y: 540, width: 400, height: 300)), 200)
        XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(viewport: viewport,
            keyboard: CGRect(x: 0, y: 0, width: 400, height: 900)), 600)
    }

    func testKeyboardOffscreenAndAlreadyResizedViewportHaveNoInset() {
        let viewport = CGRect(x: 0, y: 100, width: 400, height: 600)
        for keyboard in [CGRect(x: 0, y: 800, width: 400, height: 300),
                         CGRect(x: 500, y: 500, width: 100, height: 300), .zero] {
            XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(viewport: viewport, keyboard: keyboard), 0)
        }
        XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(
            viewport: CGRect(x: 0, y: 100, width: 400, height: 400),
            keyboard: CGRect(x: 0, y: 500, width: 400, height: 300)), 0,
            "A viewport already ending at the keyboard must not be inset twice.")
    }

    func testFloatingKeyboardDoesNotCollapseEntireEditor() {
        let viewport = CGRect(x: 0, y: 100, width: 400, height: 600)
        XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(viewport: viewport,
            keyboard: CGRect(x: 300, y: 150, width: 100, height: 200)), 0,
            "The reported floating-keyboard sample must not produce a 550pt bottom inset.")
        XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(viewport: viewport,
            keyboard: CGRect(x: 80, y: 350, width: 240, height: 200)), 0)
    }

    func testKeyboardGeometryRejectsNaNAndInfinityInEveryInputComponent() {
        let finite: [CGFloat] = [0, 100, 400, 600, 0, 500, 400, 300]
        for index in finite.indices {
            for invalid in [CGFloat.nan, .infinity, -.infinity] {
                var values = finite
                values[index] = invalid
                let viewport = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
                let keyboard = CGRect(x: values[4], y: values[5], width: values[6], height: values[7])
                XCTAssertEqual(NowPlayingKeyboardGeometry.bottomInset(viewport: viewport, keyboard: keyboard), 0,
                    "Nonfinite component \(index) must not reach layout padding.")
            }
        }
    }

    func testAggregatedHostingButtonTraitDoesNotBlanketDisableUpperSurface() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let root = UIViewController(); window.rootViewController = root; window.makeKeyAndVisible()
        defer { window.isHidden = true }
        root.view.accessibilityTraits.insert(.button)
        let surface = NowPlayingPlayerGestureObserver.Surface(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
        root.view.addSubview(surface)
        for x: CGFloat in [1,24,196,369,392] { XCTAssertTrue(surface.acceptsStart(at: CGPoint(x: x, y: 100), hitView: root.view)) }
        for control in [UIButton(), UISlider()] as [UIControl] { root.view.addSubview(control); XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 100, y: 100), hitView: control)) }
        let marker = NowPlayingPlayerGestureExclusion.Marker(frame: CGRect(x: 150, y: 200, width: 44, height: 44)); root.view.addSubview(marker)
        XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 160, y: 210), hitView: root.view))
        XCTAssertTrue(surface.acceptsStart(at: CGPoint(x: 10, y: 210), hitView: root.view))
        XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 100, y: 600), hitView: root.view))
        XCTAssertFalse(surface.pan.cancelsTouchesInView); XCTAssertFalse(surface.pan.delaysTouchesBegan)
        surface.removeFromSuperview()
        XCTAssertFalse(surface.acceptsStart(at: CGPoint(x: 100, y: 100), hitView: root.view))
        XCTAssertFalse(window.gestureRecognizers?.contains(surface.pan) == true)
    }
    func testActualUIKitRouteViewAndAnchorShareCenteredBounds() {
        let picker = AnchoredAirPlayPicker.PickerView(frame: CGRect(x: 0, y: 0, width: 88, height: 60))
        picker.centersIcon = true; picker.layoutIfNeeded()
        XCTAssertEqual(picker.fallback.frame, CGRect(x: 22, y: 8, width: 44, height: 44))
        XCTAssertEqual(picker.anchor.frame, picker.fallback.frame)
        XCTAssertEqual(picker.button.frame, picker.bounds)
        picker.centersIcon = false; picker.layoutIfNeeded()
        XCTAssertEqual(picker.fallback.frame.minX, 0)
    }
}
#endif
