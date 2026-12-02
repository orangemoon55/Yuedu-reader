import XCTest
import UIKit
import CoreGraphics

/// Readcc-host mirror of the Coda portrait-lyrics swipe UI regressions.
@MainActor
final class CodaNowPlayingLyricsTouchUITests: XCTestCase {
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func playerSurface(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["portraitNowPlaying"].firstMatch
    }

    private func lyricsSurface(_ app: XCUIApplication) -> XCUIElement {
        app.scrollViews[isPad ? "syncedLyricsScroll" : "portraitFullLyrics"].firstMatch
    }

    private func playPauseButton(_ app: XCUIApplication) -> XCUIElement {
        if isPad { return playerSurface(app).buttons["iPadPlayPauseButton"].firstMatch }
        // The main PlayerPlayPauseButton retains its existing playback-data ID
        // and dynamic 播放/暂停 label; lyrics must not own a replacement subtree.
        return playerSurface(app).descendants(matching: .any)["posterTransportControls"]
            .buttons["iPadPlayPauseButton"].firstMatch
    }

    private func lyricsQueueButton(_ app: XCUIApplication) -> XCUIElement {
        if isPad {
            // The iPad lyric footer exposes this exact accessibility label;
            // posterQueueButton belongs to the artwork page, not this footer.
            return playerSurface(app).buttons.matching(
                NSPredicate(format: "label == %@", "待播清单")).firstMatch
        }
        return playerSurface(app).buttons["portraitPlaybackQueueButton"].firstMatch
    }

    private func showIPadLyrics(_ app: XCUIApplication) {
        let toggle = playerSurface(app).buttons["portraitLyricsToggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toggle.isHittable)
        toggle.tap()
    }

    private func normalizeIPadArtworkPreference(_ app: XCUIApplication) {
        let toggle = playerSurface(app).buttons["portraitLyricsToggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(toggle.isHittable)

        let persistedValue = toggle.value as? String
        XCTAssertTrue(persistedValue == "已显示" || persistedValue == "已收起",
                      "Read the real persisted AppStorage state; unexpected value: \(String(describing: persistedValue))")
        func assertValue(_ expected: String, message: String) {
            let predicate = NSPredicate(format: "value == %@", expected)
            let expectation = XCTNSPredicateExpectation(predicate: predicate, object: toggle)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, message)
        }

        // Exercise the actual toggle rather than overriding @AppStorage at launch.
        // End with the persisted artwork-mode preference explicitly false.
        if persistedValue == "已显示" {
            toggle.tap()
        } else {
            toggle.tap()
            assertValue("已显示", message: "The real iPad lyric toggle must persist its enabled state.")
            XCTAssertTrue(toggle.isHittable)
            toggle.tap()
        }
        assertValue("已收起", message: "Normalize the real persisted iPad preference to artwork mode.")
    }

    private func launchPlayer(_ app: XCUIApplication) throws -> XCUIElement {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        // Keep localization only; the AppStorage preference is read and normalized
        // through the real iPad control below, never overridden by launch arguments.
        _ = try StoreKitTestSessions.fresh(StoreKitTestSessions.yueduPro())
        app.launchArguments = ["-onboarding.completed", "YES", "-no-official-modules",
            "-yd_source_disclaimer_accepted", "YES", "-debug-force-pro",
            "-disclaimer.acceptedVersion", "3",
            "-yd_root_tab_visible_ids", "(explore, bookshelf, settings, search)",
            "-coda-now-playing-ui-fixture",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let origin = app.buttons["rootTab.explore"].firstMatch
        XCTAssertTrue(origin.waitForExistence(timeout: 30), app.debugDescription)
        // A home marker alone does not prove that the host entered Coda.
        // Follow the same real media-menu route as CodaBottomBarUITests.
        XCTAssertTrue(origin.isHittable, app.debugDescription)
        origin.tap()
        let menu = app.buttons["rootTabMediaMenu.explore"].firstMatch
        if isPad && menu.waitForExistence(timeout: 5) && menu.isHittable { menu.tap() }
        else { origin.press(forDuration: 1) }
        let music = app.buttons["rootTabMedia.explore.music"].firstMatch
        XCTAssertTrue(music.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(music.isHittable, app.debugDescription)
        music.tap()
        let home = app.buttons["codaTab.home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(home.isHittable, app.debugDescription)
        home.tap()
        XCTAssertFalse(origin.isHittable, "The host reading chrome must yield to Coda.")
        let openerID = isPad ? "iPadOpenNowPlaying" : "iPhoneOpenNowPlaying"
        var open = app.buttons[openerID].firstMatch
        if isPad && !open.waitForExistence(timeout: 5) {
            // MainWindow.compactBottomChrome uses IOSMiniPlayerBar on narrow iPad too.
            open = app.buttons["iPhoneOpenNowPlaying"].firstMatch
        }
        XCTAssertTrue(open.waitForExistence(timeout: 20), app.debugDescription)
        let seededTrack = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "exists == true AND hittable == true AND label CONTAINS %@",
            "CodaOfflineLyricsFixture"), object: open)
        XCTAssertEqual(XCTWaiter.wait(for: [seededTrack], timeout: 20), .completed,
                       "Wait for the real DEBUG WAV import/queue, not an empty or stale player.\n\(app.debugDescription)")
        XCTAssertFalse(open.label.localizedCaseInsensitiveContains("未在播放"),
                       "A real restored Coda track is required; this is not a green skip.")
        XCTAssertTrue(open.isHittable)
        open.tap()
        XCTAssertTrue(playerSurface(app).waitForExistence(timeout: 15), app.debugDescription)
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        let nativeReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let state = self.nativePlayback(native),
                  let item = state["item"] as? String,
                  let duration = state["duration"] as? Double else { return false }
            return !item.isEmpty && duration > 0
                && state["ready"] as? Bool == true
                && state["pending"] as? Bool == false
        }, object: native)
        XCTAssertEqual(XCTWaiter.wait(for: [nativeReady], timeout: 20), .completed,
                       "The imported seed must reach the real native deck.\n\(app.debugDescription)")
        XCTAssertGreaterThan(app.frame.height, app.frame.width, "This suite exercises portrait layouts.")
        if isPad { normalizeIPadArtworkPreference(app) }
        let poster = app.scrollViews["softMistArtworkPoster"].firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), app.debugDescription)
        if isPad {
            // Pausing through the real transport avoids its documented 3s idle
            // auto-hide while checking iPad footer controls and scroll behavior.
            let transport = playerSurface(app).buttons["iPadPlayPauseButton"].firstMatch
            XCTAssertTrue(transport.waitForExistence(timeout: 5), app.debugDescription)
            let ready = NSPredicate(format: "label == %@ OR label == %@", "播放", "暂停")
            let becameReady = XCTNSPredicateExpectation(predicate: ready, object: transport)
            XCTAssertEqual(XCTWaiter.wait(for: [becameReady], timeout: 15), .completed)
            XCTAssertTrue(transport.isHittable)
            if transport.label == "暂停" { transport.tap() }
            let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"),
                                                   object: transport)
            XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 5), .completed)
        }
        return poster
    }

    func testPortraitLyricsSwipeRoundTripAndLiveControls() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad {
            showIPadLyrics(app)
        } else {
            let edge = poster.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.52))
            edge.press(forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: -104, dy: 5)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        let lyrics = lyricsSurface(app)
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(playPauseButton(app).isHittable)
        XCTAssertTrue(lyricsQueueButton(app).isHittable)
        if isPad {
            XCTAssertTrue(playerSurface(app).buttons["iPadAddToPlaylistButton"].isHittable)
        } else {
            XCTAssertTrue(app.buttons["posterDownloadMenu"].isHittable)
        }
        XCTAssertTrue(playerSurface(app).buttons["immersiveFavoriteButton"].isHittable)
        XCTAssertTrue(playerSurface(app).buttons["immersiveMoreMenu"].isHittable)
        add(XCTAttachment(screenshot: app.screenshot()))
        if isPad {
            let toggle = playerSurface(app).buttons["portraitLyricsToggle"].firstMatch
            XCTAssertTrue(toggle.isHittable)
            toggle.tap()
        } else {
            let center = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 108, dy: 4)),
                         withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(poster.waitForExistence(timeout: 5), "Return action restores artwork.")
        // iPad exposes downloads on artwork, not on its lyric-footer layout.
        XCTAssertTrue(playerSurface(app).buttons["posterDownloadMenu"].isHittable)
    }

    func testScrolledLyricsDownwardDragDoesNotDismissOrBlockControls() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad {
            showIPadLyrics(app)
        } else {
            poster.swipeLeft()
        }
        let lyrics = lyricsSurface(app)
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5))
        lyrics.swipeUp()
        let start = lyrics.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 5, dy: 150)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(lyrics.exists, "A downward drag while scrolled is a scroll, not dismissal.")
        XCTAssertTrue(playPauseButton(app).isHittable)
    }

    func testFullLyricsMoreMenuQueueActionOpensRealQueuePanel() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad {
            showIPadLyrics(app)
        } else {
            poster.swipeLeft()
        }
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 5),
                      app.debugDescription)
        let more = playerSurface(app).buttons["immersiveMoreMenu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(more.isHittable)
        more.tap()
        if isPad {
            // iPad uses standardMenuContents, which has no phone-only
            // "播放列表" action. Exercise its real menu, then its lyric footer.
            let copy = app.buttons.matching(NSPredicate(format: "label == %@", "复制链接")).firstMatch
            XCTAssertTrue(copy.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(copy.isHittable)
            copy.tap()
            let queue = lyricsQueueButton(app)
            XCTAssertTrue(queue.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(queue.isHittable)
            queue.tap()
        } else {
            let queueAction = app.buttons.matching(
                NSPredicate(format: "label == %@", "播放列表")).firstMatch
            XCTAssertTrue(queueAction.waitForExistence(timeout: 5), app.debugDescription)
            queueAction.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["inlinePlaybackQueue"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }

    func testReferenceLyricsQueueButtonOpensRealQueuePanel() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad {
            showIPadLyrics(app)
        } else {
            poster.swipeLeft()
        }
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 5),
                      app.debugDescription)
        let queue = lyricsQueueButton(app)
        XCTAssertTrue(queue.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(queue.isHittable)
        queue.tap()
        XCTAssertTrue(app.descendants(matching: .any)["inlinePlaybackQueue"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }

    func testLocalPlaylistToolsStayPinnedAndAcceptCornerTaps() throws {
        let app = XCUIApplication()
        _ = try launchPlayer(app)
        let dismiss = app.descendants(matching: .any)["nowPlayingDismissIndicator"].firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 10))
        dismiss.tap()
        XCTAssertTrue(waitUntilAbsent(playerSurface(app)))
        let library = isPad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let favorites = app.buttons["coda.localLibrary.favorites"].firstMatch
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
        favorites.tap()
        let identifiers = ["coda.localDetail.back", "coda.localDetail.sort",
                           "coda.localDetail.select", "coda.localDetail.codes"]
        let controls = identifiers.map { app.buttons[$0].firstMatch }
        for control in controls {
            XCTAssertTrue(control.waitForExistence(timeout: 10))
            XCTAssertTrue(control.isHittable)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
        let positions = controls.map { $0.frame.minY }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
        start.press(forDuration: 0.08, thenDragTo: end)
        for (control, y) in zip(controls, positions) {
            XCTAssertEqual(control.frame.minY, y, accuracy: 1, "List swipes must not move the pinned tools.")
            XCTAssertTrue(control.isHittable)
        }
        let select = controls[2]
        select.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "完成"), object: select)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        XCTAssertTrue(app.textFields["coda.localDetail.search"].firstMatch.isHittable)
        controls[0].coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        XCTAssertTrue(favorites.waitForExistence(timeout: 10))
    }

    private func visibleLyricRows(_ app: XCUIApplication) -> XCUIElementQuery {
        let prefix = isPad ? "syncedLyricLine-" : "portraitSeekLyric-"
        return app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    private func nativePlayback(_ element: XCUIElement) -> [String: Any]? {
        guard element.exists, let value = element.value as? String,
              let data = value.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return decoded
    }

    func testActualLyricLineTapSeeksTheRenderedTrack() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.5, dy: 0.5))
    }

    func testLyricUpperLeftGutterSeeksTheRenderedTrack() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.02, dy: 0.10))
    }

    func testLyricLowerRightGutterSeeksTheRenderedTrack() throws {
        try verifyLyricTap(normalizedPoint: CGVector(dx: 0.98, dy: 0.90))
    }

    private func verifyLyricTap(normalizedPoint: CGVector) throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad {
            showIPadLyrics(app)
        } else {
            poster.swipeLeft()
        }
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10), app.debugDescription)
        let transport = playPauseButton(app)
        XCTAssertTrue(transport.waitForExistence(timeout: 8), app.debugDescription)
        if transport.label == "暂停" {
            transport.tap()
            let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"), object: transport)
            XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 8), .completed,
                           "Pause the real player before choosing a lyric row so playback cannot advance into the target.")
        }
        let rows = visibleLyricRows(app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15),
                      "The authored local-WAV fixture must render lyric rows before capturing its current request identity.\n\(app.debugDescription)")
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        XCTAssertTrue(native.waitForExistence(timeout: 8), "The explicit DEBUG fixture must expose read-only native deck state.")
        let before = try XCTUnwrap(nativePlayback(native))
        let oldItem = try XCTUnwrap(before["item"] as? String)
        let oldRequest = try XCTUnwrap(before["request"] as? String)
        let oldGeneration = try XCTUnwrap(before["generation"] as? Int)
        let oldTime = try XCTUnwrap(before["time"] as? Double)
        let offset = try XCTUnwrap(before["offset"] as? Double)
        let duration = try XCTUnwrap(before["duration"] as? Double)
        XCTAssertFalse(oldItem.isEmpty)
        XCTAssertEqual(before["ready"] as? Bool, true)
        XCTAssertEqual(before["pending"] as? Bool, false)
        let target = rows.allElementsBoundByIndex.first { row in
            guard row.isHittable,
                  let index = row.identifier.split(separator: "-").last.flatMap({ Int($0) }) else { return false }
            let expected = Double(index * 3) - offset // authored fixture LRC, not a UI-selected time
            guard expected.isFinite, expected >= 0, expected < duration,
                  abs(expected - oldTime) > 1 else { return false }
            return isPad ? !row.isSelected : (row.value as? String) != "当前歌词"
        }
        guard let target else {
            XCTFail("The real lyric fixture must expose a hittable, non-current line to seek.\n\(app.debugDescription)")
            return
        }
        let identifier = target.identifier
        let lineIndex = try XCTUnwrap(identifier.split(separator: "-").last.flatMap { Int($0) })
        let expectedTime = Double(lineIndex * 3) - offset
        XCTAssertGreaterThanOrEqual(target.frame.height, 56)
        XCTAssertGreaterThanOrEqual(target.frame.width, lyricsSurface(app).frame.width - 4,
                                    "Both side gutters must be part of the native lyric button.")
        target.coordinate(withNormalizedOffset: normalizedPoint).tap()

        let soughtRow = app.descendants(matching: .any)[identifier].firstMatch
        let active = XCTNSPredicateExpectation(
            predicate: isPad ? NSPredicate(format: "selected == true")
                             : NSPredicate(format: "value == %@", "当前歌词"),
            object: soughtRow)
        XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 12), .completed,
                       "A real lyric-row tap must seek playback until the tapped row becomes current.\n\(app.debugDescription)")
        let nativeSeek = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let observed = self.nativePlayback(native),
                  let time = observed["time"] as? Double else { return false }
            return observed["item"] as? String == oldItem
                && observed["request"] as? String == oldRequest
                && observed["generation"] as? Int == oldGeneration
                && observed["ready"] as? Bool == true
                && observed["pending"] as? Bool == false
                && abs(time - expectedTime) <= 0.35
        }, object: native)
        XCTAssertEqual(XCTWaiter.wait(for: [nativeSeek], timeout: 12), .completed,
                       "Row highlighting alone is insufficient: the same native item must finish seeking to the authored timestamp.")
    }

    private func pauseNativePlayer(_ app: XCUIApplication) throws -> [String: Any] {
        let transport = playPauseButton(app)
        XCTAssertTrue(transport.waitForExistence(timeout: 8), app.debugDescription)
        if transport.label == "暂停" { transport.tap() }
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "播放"), object: transport)
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 8), .completed)
        let state = try XCTUnwrap(nativePlayback(app.staticTexts["codaUITest.nativePlayback"].firstMatch))
        XCTAssertEqual(state["ready"] as? Bool, true)
        XCTAssertEqual(state["pending"] as? Bool, false)
        XCTAssertFalse(try XCTUnwrap(state["item"] as? String).isEmpty)
        XCTAssertFalse(try XCTUnwrap(state["request"] as? String).isEmpty)
        _ = try XCTUnwrap(state["generation"] as? Int)
        XCTAssertTrue(try XCTUnwrap(state["time"] as? Double).isFinite)
        return state
    }

    private func assertNativeUnchanged(_ app: XCUIApplication, from before: [String: Any]) throws {
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        let time = try XCTUnwrap(before["time"] as? Double)
        let unexpected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let after = self.nativePlayback(native), let current = after["time"] as? Double else { return true }
            return after["item"] as? String != before["item"] as? String
                || after["request"] as? String != before["request"] as? String
                || after["generation"] as? Int != before["generation"] as? Int
                || after["pending"] as? Bool != false || after["ready"] as? Bool != true
                || abs(current - time) > 0.35
        }, object: native)
        XCTAssertEqual(XCTWaiter.wait(for: [unexpected], timeout: 0.8), .timedOut,
                       "Gestures must not seek or replace the paused real native playback instance.")
    }

    private func sharedPhoneControlFrames(_ app: XCUIApplication) throws -> [String: CGRect] {
        let root = playerSurface(app)
        let shared = root.descendants(matching: .any)["portraitSharedPlaybackControls"].firstMatch
        XCTAssertTrue(shared.waitForExistence(timeout: 5), app.debugDescription)
        let transport = shared.descendants(matching: .any)["posterTransportControls"].firstMatch
        XCTAssertTrue(transport.exists)
        let queue = transport.buttons["portraitPlaybackQueueButton"].firstMatch
        let previous = transport.buttons.matching(NSPredicate(format: "label == %@", "上一首")).firstMatch
        let play = playPauseButton(app)
        let next = transport.buttons.matching(NSPredicate(format: "label == %@", "下一首")).firstMatch
        let repeatButton = transport.buttons.matching(NSPredicate(format: "label == %@", "循环模式")).firstMatch
        let ordered = [queue, previous, play, next, repeatButton]
        XCTAssertEqual(transport.buttons.count, 5, "Queue replaces shuffle; it is not an extra row or sixth transport.")
        XCTAssertEqual(root.buttons.matching(identifier: "portraitPlaybackQueueButton").count, 1)
        XCTAssertFalse(root.buttons.matching(NSPredicate(format: "label == %@", "随机播放")).firstMatch.exists)
        XCTAssertFalse(root.descendants(matching: .any)["referenceLyricsPlayPause"].firstMatch.exists)
        XCTAssertFalse(root.descendants(matching: .any)["referenceLyricsControls"].firstMatch.exists)
        for button in ordered {
            XCTAssertTrue(button.isHittable, button.debugDescription)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        for pair in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThan(pair.0.frame.midX, pair.1.frame.midX)
            XCTAssertEqual(pair.0.frame.midY, pair.1.frame.midY, accuracy: 1)
        }
        var result: [String: CGRect] = ["shared": shared.frame, "transport": transport.frame]
        for (name, element) in zip(["queue", "previous", "play", "next", "repeat"], ordered) { result[name] = element.frame }
        let retained: [(String, XCUIElement)] = [
            ("scrubber", shared.descendants(matching: .any)["nowPlayingProgress"].firstMatch),
            ("volume", shared.sliders.matching(NSPredicate(format: "label == %@", "音量")).firstMatch),
            ("quality", shared.descendants(matching: .any)["nowPlayingAudioQuality"].firstMatch),
            ("utility", shared.descendants(matching: .any)["posterUtilityControls"].firstMatch),
            ("download", shared.buttons["posterDownloadMenu"].firstMatch),
            ("favorite", shared.buttons["immersiveFavoriteButton"].firstMatch),
            ("more", shared.buttons["immersiveMoreMenu"].firstMatch)]
        for (name, element) in retained {
            XCTAssertTrue(element.exists, "Retain \(name) on both pages.")
            XCTAssertTrue(element.isHittable, "Retain live \(name) hit target.")
            result[name] = element.frame
        }
        return result
    }

    func testIPhoneEitherSwipeDirectionFromEitherPageKeepsIdenticalControlsAndNativeTime() throws {
        // iPad keeps the existing independent footer/toggle coverage above.
        guard !isPad else { return }
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        let baseline = try sharedPhoneControlFrames(app)
        // Every opening direction paired with every closing direction: all four round trips.
        for opening: CGFloat in [-108, 108] {
            for closing: CGFloat in [-108, 108] {
                for (surface, x, showsLyrics) in [(poster, opening, true), (lyricsSurface(app), closing, false)] {
                    let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: x, dy: 4)),
                                withVelocity: .slow, thenHoldForDuration: 0.1)
                    XCTAssertTrue((showsLyrics ? lyricsSurface(app) : poster).waitForExistence(timeout: 5), app.debugDescription)
                    let actual = try sharedPhoneControlFrames(app)
                    XCTAssertEqual(Set(actual.keys), Set(baseline.keys))
                    for key in baseline.keys {
                        let lhs = try XCTUnwrap(baseline[key]), rhs = try XCTUnwrap(actual[key])
                        XCTAssertEqual(lhs.minX, rhs.minX, accuracy: 1, key)
                        XCTAssertEqual(lhs.minY, rhs.minY, accuracy: 1, key)
                        XCTAssertEqual(lhs.width, rhs.width, accuracy: 1, key)
                        XCTAssertEqual(lhs.height, rhs.height, accuracy: 1, key)
                    }
                    try assertNativeUnchanged(app, from: before)
                }
            }
        }
    }

    func testIPhoneSubthresholdDiagonalAndLyricScrollNeverSeekOrChangePage() throws {
        guard !isPad else { return }
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        let before = try pauseNativePlayer(app)
        for expanded in [false, true] {
            if expanded { poster.swipeLeft() }
            let surface = expanded ? lyricsSurface(app) : poster
            XCTAssertTrue(surface.waitForExistence(timeout: 5))
            for vector in [CGVector(dx: -40, dy: 0), CGVector(dx: 40, dy: 0),
                           CGVector(dx: 70, dy: 60), CGVector(dx: -70, dy: -60),
                           CGVector(dx: 0, dy: -100)] {
                let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.60))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(vector),
                            withVelocity: .slow, thenHoldForDuration: 0.1)
                XCTAssertTrue(surface.exists, "Non-page drags must preserve the current page.")
                XCTAssertEqual(lyricsSurface(app).exists, expanded)
                try assertNativeUnchanged(app, from: before)
            }
        }
    }

    func testDraggingAnActualTimestampedRowNeverSeeks() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad { showIPadLyrics(app) } else { poster.swipeLeft() }
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10))
        let before = try pauseNativePlayer(app)
        for vector in [CGVector(dx: 0, dy: -85), CGVector(dx: 40, dy: 0),
                       CGVector(dx: -40, dy: 0), CGVector(dx: 70, dy: 60)] {
            let row = try XCTUnwrap(visibleLyricRows(app).allElementsBoundByIndex.first { $0.isHittable })
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(vector),
                        withVelocity: .slow, thenHoldForDuration: 0.1)
            XCTAssertTrue(lyricsSurface(app).exists, "A row drag is not a page toggle or a seek tap.")
            try assertNativeUnchanged(app, from: before)
        }
    }

    func testEveryAuthoredTimestampedLyricRowSingleTapSeeksNativeItem() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad { showIPadLyrics(app) } else { poster.swipeLeft() }
        XCTAssertTrue(lyricsSurface(app).waitForExistence(timeout: 10))
        let before = try pauseNativePlayer(app)
        let item = try XCTUnwrap(before["item"] as? String)
        let request = try XCTUnwrap(before["request"] as? String)
        let generation = try XCTUnwrap(before["generation"] as? Int)
        let offset = try XCTUnwrap(before["offset"] as? Double)
        let duration = try XCTUnwrap(before["duration"] as? Double)
        let native = app.staticTexts["codaUITest.nativePlayback"].firstMatch
        // The production DEBUG fixture authors exactly forty LRC rows at i * 3s.
        // Visit row 1 before row 0 so even the first authored timestamp must
        // move native time, rather than passing because playback already starts at zero.
        for index in [1, 0] + Array(2..<40) {
            let identifier = (isPad ? "syncedLyricLine-" : "portraitSeekLyric-") + String(index)
            let row = app.descendants(matching: .any)[identifier].firstMatch
            for _ in 0..<12 {
                if row.exists && row.isHittable { break }
                lyricsSurface(app).swipeUp()
            }
            XCTAssertTrue(row.exists && row.isHittable, "Every authored row must be reachable: \(identifier)")
            let expected = Double(index * 3) - offset
            XCTAssertGreaterThanOrEqual(expected, 0)
            XCTAssertLessThanOrEqual(expected, duration)
            row.tap() // Exactly one native tap; no double-tap or long-press acceptance.
            let completed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let state = self.nativePlayback(native), let time = state["time"] as? Double else { return false }
                return state["item"] as? String == item && state["request"] as? String == request
                    && state["generation"] as? Int == generation && state["ready"] as? Bool == true
                    && state["pending"] as? Bool == false && abs(time - expected) <= 0.35
            }, object: native)
            XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 12), .completed,
                           "\(identifier) must seek the actual native audio item to its authored time.")
            let current = XCTNSPredicateExpectation(predicate: isPad ? NSPredicate(format: "selected == true")
                : NSPredicate(format: "value == %@", "当前歌词"), object: row)
            XCTAssertEqual(XCTWaiter.wait(for: [current], timeout: 5), .completed)
        }
    }

    private func openPlaylistEditor(_ app: XCUIApplication) {
        if isPad {
            let add = playerSurface(app).buttons["iPadAddToPlaylistButton"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertTrue(add.isHittable, app.debugDescription)
            add.tap()
        } else {
            let more = playerSurface(app).buttons["immersiveMoreMenu"].firstMatch
            XCTAssertTrue(more.waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertTrue(more.isHittable, app.debugDescription)
            more.tap()
            let add = app.buttons["posterAddToPlaylist"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertTrue(add.isHittable, app.debugDescription)
            add.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["nowPlayingAddToPlaylist"]
            .waitForExistence(timeout: 10), app.debugDescription)
    }

    private func waitUntilAbsent(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func closePlaylistEditor(_ app: XCUIApplication) {
        let close = app.buttons["关闭添加歌单"].firstMatch
        guard close.waitForExistence(timeout: 5), close.isHittable else { return }
        close.tap()
        let panel = app.descendants(matching: .any)["nowPlayingAddToPlaylist"].firstMatch
        XCTAssertTrue(waitUntilAbsent(panel), "The playlist editor must dismiss before it is reopened.")
    }

    private func cleanupCreatedPlaylist(_ app: XCUIApplication, named name: String) {
        closePlaylistEditor(app)
        let dismiss = app.descendants(matching: .any)["nowPlayingDismissIndicator"].firstMatch
        guard dismiss.waitForExistence(timeout: 8), dismiss.isHittable else {
            XCTFail("The created playlist cannot be cleaned up because the real player was not dismissible.")
            return
        }
        dismiss.tap()
        let player = app.descendants(matching: .any)["portraitNowPlaying"].firstMatch
        XCTAssertTrue(waitUntilAbsent(player), "The real player must close before local-library cleanup.")
        let library = isPad
            ? app.buttons.matching(NSPredicate(format: "label == %@", "我的")).firstMatch
            : app.buttons["codaTab.library"].firstMatch
        guard library.waitForExistence(timeout: 10), library.isHittable else {
            XCTFail("The real local-library route is required for test cleanup.")
            return
        }
        library.tap()
        XCTAssertTrue(app.navigationBars["我的"].waitForExistence(timeout: 10), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "coda.localLibrary.playlist.", name)).firstMatch
        for _ in 0..<6 {
            if row.exists && row.isHittable { break }
            app.swipeUp()
        }
        guard row.waitForExistence(timeout: 10), row.isHittable else {
            XCTFail("The newly created local playlist was not reachable for cleanup: \(name)")
            return
        }
        row.press(forDuration: 1.0)
        let delete = app.buttons["删除本机歌单"].firstMatch
        guard delete.waitForExistence(timeout: 8), delete.isHittable else {
            XCTFail("The local playlist context menu did not expose its delete action.")
            return
        }
        delete.tap()
        XCTAssertTrue(waitUntilAbsent(row), "The created local playlist must be deleted during test cleanup.")
    }

    func testCreateAndAddPlaylistThroughPresentedKeyboard() throws {
        let app = XCUIApplication()
        let poster = try launchPlayer(app)
        if isPad {
            showIPadLyrics(app)
        } else {
            poster.swipeLeft()
        }
        openPlaylistEditor(app)

        let create = app.buttons["新建歌单"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(create.isHittable, app.debugDescription)
        create.tap()
        let nameField = app.textFields["newPlaylistName"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8),
                      "The native software keyboard must actually be presented.")
        XCTAssertTrue(nameField.isHittable, app.debugDescription)
        let playlistName = "NativeAcceptance-\(UUID().uuidString.prefix(8))"
        defer { cleanupCreatedPlaylist(app, named: playlistName) }
        nameField.typeText(playlistName)
        XCTAssertEqual(nameField.value as? String, playlistName,
                       "Text must enter through the presented native keyboard.")

        let save = app.buttons["创建歌单并添加"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(save.isHittable, app.debugDescription)
        save.tap()

        let panel = app.descendants(matching: .any)["nowPlayingAddToPlaylist"].firstMatch
        XCTAssertTrue(waitUntilAbsent(panel),
                      "The create action must dismiss the presented playlist editor before reopening it.")
        openPlaylistEditor(app)
        let search = app.textFields["搜索歌单"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(search.isHittable, app.debugDescription)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8),
                      "Reopen and search using the actual native keyboard.")
        search.typeText(playlistName)
        let added = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", playlistName)).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(added.value as? String, "已包含这首歌",
                       "The newly created local playlist must contain the current track after save.")
    }
}
