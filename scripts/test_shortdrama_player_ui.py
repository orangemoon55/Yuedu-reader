#!/usr/bin/env python3
"""Source contracts + independent Python policy examples; NOT Swift/UIKit runtime evidence."""
from pathlib import Path
import math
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
    def test_real_transport_not_duplicated_in_the_picture(self):
        screen = read('VerticalPlayerView.swift')
        self.assertNotIn('PlayerCenterControls', screen + read('PlayerV3.swift'))
        mount = screen.split('private func controls(', 1)[1].split('private func exitPlayer', 1)[0]
        self.assertLess(mount.index('cinemaTopRow'), mount.index('PlayerTimelineV3'))
        self.assertLess(mount.index('PlayerTimelineV3'), mount.index('transportRow(i,'))
        self.assertIn('.disabled(!canSeek)', mount)
        self.assertIn('if co.isLive', mount)
        self.assertIn('.disabled(scrubbing || finaleVisible)', mount)
        self.assertIn('co.finaleEnded && nextDramaPick != nil && !locked', screen)
        row = screen.split('private func transportRow', 1)[1].split('private var lineName', 1)[0]
        for marker in ('guard playbackOperable', 'co.togglePause()', '.disabled(!playbackOperable)',
                       'player.playPause', 'player.next', 'selectEpisode(i + 1)',
                       '.disabled(!co.episodes.indices.contains(i + 1))', 'co.select(index)'):
            self.assertIn(marker, row)
        self.assertEqual(screen.count('"player.playPause"'), 1)
        self.assertIn('!pictureSettling && panel == nil && feedSettled', screen)

    def test_transport_symbols_hits_and_live_exclusion(self):
        screen = read('VerticalPlayerView.swift')
        extra = screen.split('private var extraControls:', 1)[1].split('private var moreSettingsContent', 1)[0]
        for marker in ('gobackward.15', 'goforward.15', 'player.seekBackward15', 'player.seekForward15',
                       'if !co.isLive', 'guard canSeek', 'PlayerTransportPolicy.seekFraction', 'co.seek(fraction:'):
            self.assertIn(marker, extra)
        self.assertEqual(extra.count('.disabled(!canSeek)'), 2)
        icon = read('PlayerV3.swift').split('struct PlayerCinemaIconButton:', 1)[1].split('private struct PlayerBufferRing', 1)[0]
        self.assertIn('width: MediaCinema.target, height: MediaCinema.target', icon)
        self.assertIn('minHeight: MediaCinema.target', icon)
        self.assertNotIn('liquidGlass', icon)

    def test_cinema_hierarchy_and_real_primary_actions(self):
        screen = read('VerticalPlayerView.swift')
        primary = screen.split('private func primaryActions', 1)[1].split('private func selectEpisode', 1)[0]
        for key in ('player.quality', 'player.episodes', 'player.rate', 'player.guide'):
            self.assertIn(key, primary)
        for action in ('toggle(.quality)', 'toggle(.episodes)', 'toggle(.rates)', 'toggle(.guide)', 'co.backToLive()'):
            self.assertIn(action, primary)
        self.assertIn('if co.isLive', primary)

    def test_taps_holds_and_directional_pan_are_mutually_exclusive(self):
        touch = read('PlayerTouchCatcher.swift')
        for statement in ('tap.require(toFail: longPress)',
                          'tap.require(toFail: adjustPan)',
                          'return panIntent != .page || onPage != nil'):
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

    def test_ios17_and_native_paging_have_one_zone_decision(self):
        screen = read('VerticalPlayerView.swift')
        feed = screen.split('private func episodeFeed(', 1)[1].split('private var padSplitDrawer', 1)[0]
        self.assertNotIn('DragGesture(', feed)
        for token in ('if #available(iOS 18.0, *)', 'EpisodeFeed18(', 'onSelect: { co.select($0) }',
                      'stage(cur, onPage: pageDrag)', 'finished == true && enabled',
                      'PlayerTransportPolicy.pageStep', 'if next != cur { co.select(next) }'):
            self.assertIn(token, feed)
        touch = read('PlayerTouchCatcher.swift')
        for token in ('panStart = touch.location(in: view)', 'side(in: view)', 'panIntent == .page',
                      'panIntent != .page || onPage != nil', 'view.bounds.height, g.state == .ended'):
            self.assertIn(token, touch)
        native = read('VerticalPlayerComponents.swift')
        self.assertIn('.scrollTargetBehavior(.paging)', native)
        self.assertIn('.scrollDisabled(isScrollDisabled)', native)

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
        self.assertGreaterEqual(screen.count('.allowsHitTesting(!pictureSettling'), 2)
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
