#!/usr/bin/env python3
"""Source contracts + independent Python policy examples; NOT Swift/UIKit runtime evidence."""
from pathlib import Path
import math
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
VIEWS = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'


def read(name):
    return (VIEWS / name).read_text()


def target(time, delta, duration):
    # Independent expected-value model, not execution/translation of Swift.
    if not all(math.isfinite(x) for x in (time, delta, duration)) or duration <= 0:
        return None
    if not math.isfinite(time + delta):
        return None
    return min(max(0, duration - .5), max(0, time + delta))


class ShortDramaPlayerUIContracts(unittest.TestCase):
    def test_real_vod_mount_not_live_only_or_suppressed(self):
        screen = read('VerticalPlayerView.swift')
        mount = screen.split('if locked {', 1)[1].split('// Full controls', 1)[0]
        self.assertIn('PlayerCenterControls(co: co', mount)
        self.assertNotIn('else if co.isLive', mount)
        self.assertNotIn('centerSuppressed', screen)
        self.assertIn('feedSettled', mount)
        self.assertIn('!scrubbing', mount)
        self.assertIn('panel == nil', mount)
        self.assertIn('co.errors[$0]', mount)

    def test_transport_symbols_hits_and_live_exclusion(self):
        center = read('PlayerV3.swift').split('struct PlayerCenterControls:', 1)[1].split('private struct PlayerBufferRing', 1)[0]
        for text in ('gobackward.15', 'goforward.15', 'player.seekBackward15', 'player.seekForward15', 'player.playPause'):
            self.assertIn(text, center)
        self.assertEqual(center.count('if !co.isLive { skip('), 2)
        self.assertNotIn('liquidGlass', center)
        self.assertIn('.disabled(!operable)', center)
        self.assertIn('.disabled(!operable || co.isLive || fraction == nil)', center)
        helper = read('PlayerTransportPolicy.swift')
        reader = (ROOT / 'Modules/Features/Reader/Video/VideoPlayerView.swift').read_text()
        for key in ('skipVisibleSide', 'skipHitSide', 'primaryVisibleSide', 'primaryHitSide', 'skipGlyphSize', 'primaryGlyphSize'):
            value = lambda s: re.search(rf'static let {key}: CGFloat = (\d+)', s).group(1)
            self.assertEqual(value(helper), value(reader), key)

    def test_cinema_hierarchy_and_real_primary_actions(self):
        screen = read('VerticalPlayerView.swift')
        for name in ('portraitControls', 'landscapeControls'):
            block = screen.split('private func ' + name + '(', 1)[1].split('\n    private ', 1)[0]
            self.assertLess(block.index('cinemaTopRow'), block.index('PlayerTimelineV3'))
            self.assertIn('primaryActions(i)', block)
            self.assertNotIn('LiquidGlassGroup', block)
            self.assertIn('.disabled(!canSeek)', block)
        for key in ('player.quality', 'player.episodes', 'player.rate', 'player.guide'):
            self.assertIn(key, screen.split('private func primaryActions', 1)[1].split('private func displayEp', 1)[0])
        for action in ('toggle(.quality)', 'toggle(.episodes)', 'toggle(.rates)'):
            self.assertIn(action, screen)

    def test_taps_holds_and_directional_pan_are_mutually_exclusive(self):
        touch = read('PlayerTouchCatcher.swift')
        for statement in ('tap.require(toFail: longPress)',
                          'tap.require(toFail: adjustPan)',
                          'panIntent == .seek || panIntent == .adjust'):
            self.assertIn(statement, touch)
        self.assertIn('onPictureTap', touch)
        self.assertNotIn('doubleTap', touch)
        self.assertNotIn('onDoubleTap', touch)
        simultaneous = touch.split('shouldRecognizeSimultaneouslyWith', 1)[1].split('/// The feed', 1)[0]
        self.assertIn('return false', simultaneous)
        self.assertIn('onSeekEnded(g.state == .ended)', touch)
        self.assertNotIn('private var lastTap', touch)

    def test_control_regions_and_window_pinch_do_not_claim_feed(self):
        self.assertIn('func playerControlShield()', read('PlayerV3.swift'))
        touch = read('PlayerTouchCatcher.swift')
        self.assertIn('touched.isDescendant(of: view)', touch)
        self.assertIn('if point.x < edgeBackWidth { return nil }', touch)
        self.assertIn('guard gestureRecognizer === pinch', touch)

    def test_ios17_release_rechecks_direction_and_zone(self):
        ended = read('VerticalPlayerView.swift').split('.onEnded { val in', 1)[1].split('.onAppear {', 1)[0]
        for marker in ('val.startLocation.x >= edgeBackWidth', 'PlayerAdjuster.zone', ') == .page', 'PlayerTransportPolicy.pageStep'):
            self.assertIn(marker, ended)

    def test_seek_safety_source_and_python_boundary_examples(self):
        helper = read('PlayerTransportPolicy.swift')
        for text in ('time.isFinite', 'delta.isFinite', 'duration.isFinite', 'duration > 0', 'duration - 0.5', 'target.isFinite'):
            self.assertIn(text, helper)
        cases = [(3, -15, 60, 0), (58, 15, 60, 59.5), (10, 15, .2, 0),
                 (4, 15, 60, 19), (4, 15, 0, None), (math.nan, 15, 60, None),
                 (4, math.inf, 60, None), (4, 15, math.inf, None)]
        for time, delta, duration, expected in cases:
            with self.subTest(time=time, delta=delta, duration=duration):
                self.assertEqual(target(time, delta, duration), expected)

    def test_engine_and_resolution_files_unchanged_from_head(self):
        paths = ['Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Playback',
                 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Providers',
                 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Plugins',
                 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/TVBox']
        for path in paths:
            self.assertEqual(subprocess.run(['git', 'diff', '--quiet', 'HEAD', '--', path], cwd=ROOT).returncode, 0, path)

    def test_native_fixture_is_separate_and_not_claimed_executed(self):
        fixture = ROOT / 'scripts/fixtures/ShortDramaPlayerUIFixtures.swift'
        self.assertIn('@main', fixture.read_text())
        self.assertIn('PlayerTransportPolicy.panIntent', fixture.read_text())
        self.assertIn('doubleTapSeconds: Double = 10', read('PlayerTransportPolicy.swift'))
        self.assertIn('transportSeconds: Double = 15', read('PlayerTransportPolicy.swift'))
    def test_shared_seek_track_and_picture_policy_are_wired(self):
        chrome = read('PlayerChrome.swift')
        screen = read('VerticalPlayerView.swift')
        self.assertIn('MediaSeekTrack(', chrome)
        self.assertIn('MediaSeekPolicy.trackHitHeight', chrome)
        self.assertIn('MediaSeekPolicy.pictureTarget', screen)
        self.assertIn('MediaPictureTaps.zone', screen)
        self.assertIn('MediaPictureTaps.interval', screen)
        self.assertIn('pictureSettling', screen)
        self.assertIn('.allowsHitTesting(!pictureSettling)', screen)
        self.assertGreaterEqual(screen.count('.allowsHitTesting(!pictureSettling)'), 2)
        self.assertIn('duration - 0.5', screen)
        self.assertNotIn('min(co.duration, 120)', screen)

    def test_preview_reset_paths_and_single_commit(self):
        chrome = read('PlayerChrome.swift')
        screen = read('VerticalPlayerView.swift')
        self.assertEqual(chrome.count('co.seek(fraction:'), 1)
        for marker in ('resetMediaInteraction()', 'co.clock.scrubPreview = nil',
                       'panSeekIdentity = nil', 'gestureReset += 1'):
            self.assertIn(marker, screen)
        for marker in ('onDisappear { cancelInterruptedScrub() }',
                       'onCommit: { target in commit(target, identity: identity) }',
                       'onScrub: { next in'):
            self.assertIn(marker, chrome)


if __name__ == '__main__':
    unittest.main(verbosity=2)
