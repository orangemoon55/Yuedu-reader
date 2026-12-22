#!/usr/bin/env python3
"""Reader-only source/mock regression. Swift fixture is explicitly SKIP without swiftc."""
from pathlib import Path
import math
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
VIDEO = ROOT / 'Modules/Features/Reader/Video'
VIEW = (VIDEO / 'VideoPlayerView.swift').read_text()
GESTURES = (VIDEO / 'VideoGestures.swift').read_text()
POLICY = (VIDEO / 'VideoGesturePolicy.swift').read_text()
FILM = (ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/PictureTaps.swift').read_text()


def normalized_tap(source):
    start = source.index('mutating func tap(')
    body = source[start:source.index('\n    }\n}', start)]
    return re.sub(r'\s+', '', re.sub(r'//[^\n]*', '', body))


def level(origin, translation, height):
    clamp = lambda x: min(1, max(0, x)) if math.isfinite(x) else 0
    if not math.isfinite(height) or height <= 0 or not math.isfinite(translation):
        return clamp(origin)
    return clamp(clamp(origin) - translation / height)


class MockPlayer:
    """Independent contract model, NOT execution of UIKit or Swift."""
    def __init__(self):
        self.rate = 1.25
        self.actual = self.rate
        self.original_brightness = 0.4
        self.brightness = self.original_brightness
        self.pan = None
        self.episodes = False
        self.seeks = []

    def hold(self, active):
        self.actual = 3 if active else self.rate

    def finish(self, translation):
        if self.pan == 'seek':
            self.seeks.append(translation[0])
        elif self.pan == 'episodes' and translation[1] < -40:
            self.episodes = True
        self.pan = None

    def cancel(self):
        self.hold(False)
        self.brightness = self.original_brightness
        self.pan = None


class ReadingPlayerUIRegression(unittest.TestCase):
    def test_production_picture_taps_algorithm_is_identical(self):
        self.assertEqual(normalized_tap(POLICY), normalized_tap(FILM))
        for name in ('interval', 'streak', 'seconds'):
            pattern = rf'static let {name} = ([0-9.]+)'
            self.assertEqual(re.search(pattern, POLICY)[1], re.search(pattern, FILM)[1])

    def test_level_clamps_and_rejects_nonfinite(self):
        for start in (-1, 0, 0.5, 1, 2, float('nan')):
            for moved in (-1000, 0, 1000, float('inf')):
                for height in (0, 1, 400, float('nan')):
                    self.assertTrue(0 <= level(start, moved, height) <= 1)
        self.assertEqual(level(0.5, -200, 400), 1)
        self.assertEqual(level(0.5, 300, 400), 0)
        self.assertIn('VideoGestureMath.level(origin: origin', GESTURES)
        self.assertIn('VideoGestureMath.clampLevel(level)', GESTURES)

    def test_edge_pans_never_open_episodes(self):
        for edge in ('brightness', 'volume'):
            player = MockPlayer()
            player.pan = edge
            player.finish((0, -200))
            self.assertFalse(player.episodes)
            self.assertEqual(player.seeks, [])
        middle = MockPlayer()
        middle.pan = 'episodes'
        middle.finish((0, -200))
        self.assertTrue(middle.episodes)
        self.assertIn('case .brightness, .volume:\n                break', VIEW)
        self.assertIn('case .episodes:\n                if hasEpisodes(controller)', VIEW)

    def test_cancel_background_exit_restore_temporary_state(self):
        for reason in ('cancel', 'background', 'close', 'sheet', 'episode'):
            player = MockPlayer()
            player.hold(True)
            player.brightness = 1
            player.pan = 'brightness'
            player.cancel()
            self.assertEqual(player.actual, 1.25, reason)
            self.assertEqual(player.brightness, 0.4, reason)
            self.assertIsNone(player.pan, reason)
        self.assertGreaterEqual(VIEW.count('resetPictureInteraction(restoreBrightness: true)'), 6)
        self.assertIn('controller?.setLongPressing(false)', VIEW)
        self.assertIn('systemControls.restoreBrightness()', VIEW)
        self.assertIn('static func dismantleUIView', GESTURES)

    def test_no_gesture_on_controls_or_high_priority_overlay(self):
        self.assertLess(VIEW.index('gestureSurface(controller)'), VIEW.index('controls(controller)'))
        self.assertNotIn('highPriorityGesture', VIEW)
        self.assertNotIn('simultaneousGesture', VIEW)
        self.assertIn('if view is UIControl { return false }', GESTURES)
        self.assertIn('shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }', GESTURES)
        self.assertIn('tap.require(toFail: pan)', GESTURES)
        self.assertIn('tap.require(toFail: longPress)', GESTURES)
        self.assertNotIn('pan.require(toFail: pinch)', GESTURES)
        self.assertIn('VideoGestureMath.acceptsStart', GESTURES)

    def test_real_system_controls_and_pinch_are_connected(self):
        for token in ('VideoVolumeHost(controls: systemControls)', 'systemControls.setBrightness(current.value)',
                      'systemControls.setVolume(current.value)', 'VideoGestureMath.fill(scale:'):
            self.assertIn(token, VIEW)
        self.assertIn('slider.sendActions(for: .valueChanged)', GESTURES)
        self.assertIn('brightnessScreen?.brightness = originalBrightness', GESTURES)

    def test_chrome_keeps_only_real_capabilities(self):
        top = VIEW[VIEW.index('private func topBar'):VIEW.index('/// Turns an iPhone')]
        self.assertNotIn('kernelName', top)
        self.assertNotIn('speedMenu(controller)', top)
        self.assertIn('Menu {', top)
        self.assertIn('AirPlayButton()', top)
        self.assertIn('.scaleEffect(0.78)', top)
        self.assertIn('.frame(width: DSLayout.minimumTapTarget, height: DSLayout.minimumTapTarget)', top)
        self.assertIn('FilmEmbeddedDanmaku(', VIEW)
        self.assertIn('video.danmaku.settings', VIEW)
        self.assertIn('ViewThatFits(in: .horizontal)', VIEW)
        self.assertIn('if hasEpisodes(controller)', VIEW)
        self.assertIn('VideoSeek.transportSeconds', VIEW)
        self.assertIn('video.seekBackward15', VIEW)
        self.assertIn('video.seekForward15', VIEW)
        self.assertNotIn('decoder', top.lower())
        self.assertNotIn('Toggle(', top)

    def test_accessibility_and_adaptive_state(self):
        self.assertIn('!voiceOverEnabled', VIEW)
        self.assertIn('accessibilityShowsLargeContentViewer()', VIEW)
        self.assertIn('accessibilityValue(VideoPlayerFormat.position(shown, of: end))', VIEW)
        self.assertIn('reduceMotion ? nil : DSAnimation.fast', VIEW)
        self.assertIn('dynamicTypeSize.isAccessibilitySize', VIEW)
        self.assertIn('video.more', VIEW)
        self.assertIn('video.episodes', VIEW)

    def test_swift_fixture(self):
        compiler = shutil.which('swiftc')
        if not compiler:
            self.skipTest('swiftc unavailable: Swift fixture NOT compiled or executed')
        with tempfile.TemporaryDirectory(prefix='reading-player-fixture-') as temp:
            output = Path(temp) / 'fixture'
            subprocess.run([compiler, str(VIDEO / 'VideoGesturePolicy.swift'),
                            str(ROOT / 'scripts/fixtures/reading_player_gestures.swift'), '-o', str(output)], check=True)
            subprocess.run([str(output)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
