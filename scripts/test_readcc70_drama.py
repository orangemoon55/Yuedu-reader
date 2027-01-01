#!/usr/bin/env python3
"""ReadCC70 drama integration contracts. No Swift build, media downloads or device simulation."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1] / 'Packages'
STV = ROOT / 'IDJNativeUI/Sources/IDJNativeUI/Upstream/STV'
SHARED = ROOT / 'ReadccMediaChrome/Sources/ReadccMediaChrome'


def read(name):
    return (STV / 'Views' / (name + '.swift')).read_text()


SCREEN = read('VerticalPlayerView')
TOUCH = read('PlayerTouchCatcher')
POLICY = read('PlayerTransportPolicy')
V3 = read('PlayerV3')
CHROME = read('PlayerChrome')
CINEMA = (SHARED / 'MediaCinema.swift').read_text()
SEEK = (SHARED / 'MediaSeekPolicy.swift').read_text()


def block(start, end):
    return SCREEN.split(start, 1)[1].split(end, 1)[0]


class Drama70(unittest.TestCase):
    def test_shared_tokens_in_rendered_layout(self):
        for name in ('titleFont', 'transportFont', 'edge', 'section', 'spacing', 'target'):
            self.assertIn('MediaCinema.' + name, SCREEN)
        for name in ('qualityFont', 'actionFont', 'iconFont', 'target'):
            self.assertIn('MediaCinema.' + name, V3)
        self.assertIn('.font(MediaCinema.timeFont)', CHROME)
        self.assertRegex(CINEMA, r'target: CGFloat = 44\b')
        top = block('private func cinemaTopRow', 'private func displayEp(')
        for token in ('player.close', 'player.title', 'player.episodeInfo', '第\\(displayEp(i))集',
                      'if danmakuAvailable', 'toggle(.danmaku)', 'setFill(!fillScreen)', 'toggle(.more)'):
            self.assertIn(token, top)
        row = block('private func transportRow', 'private func selectEpisode')
        for tokens in [('player.playPause', 'player.next', 'Spacer(minLength: 0)', 'primaryActions(compact:', 'player.fullscreen'),
                       ('player.quality', 'player.episodes', 'player.rate')]:
            positions = [row.index(t) for t in tokens]
            self.assertEqual(positions, sorted(positions))

    def test_hold_uses_shared_steps_and_never_resumes_or_persists(self):
        for token in ('[0.5, 1, 1.5, 2, 2.5, 3, 4]', 'step = 50', 'lockDistance = 80', 'init(rate: Double = 2)'):
            self.assertIn(token, CINEMA)
        self.assertIn('longPress.minimumPressDuration = 0.35', TOUCH)
        self.assertIn('onSpeedEnded(g.state == .ended)', TOUCH)
        self.assertIn('!co.paused && !co.isLive', block('private var canBoost', 'private var keepScreenAwake'))
        speed = block('private func enterSpeedMode', 'private func flashChrome')
        for token in ('guard canBoost', 'MediaHoldSpeed()', 'moved.moved(x:', 'min(moved.rate, co.engine.maxRate)',
                      'co.applyRate(rate)', 'completed, boost?.locked == true', 'Button { restoreSpeed() }',
                      'if co.paused || co.isLive', 'co.restoreLockedOrNormal()', 'co.lockedRate ?? 1'):
            self.assertIn(token, speed)
        for token in ('togglePause', 'setPaused', 'co.play()', 'co.lockRate(', 'co.unlockRate(', 'rateSteps', 'pendingLock'):
            self.assertNotIn(token, speed)
        self.assertIn('co.lockRate(r)', block('private func popoverContent', 'private static func date'))
        self.assertIn('if paused { restoreSpeed() }', SCREEN)
        self.assertIn('restoreSpeed()', block('private func resetMediaInteraction', 'private func showOSD'))

    def test_piP_live_and_auto_next_are_still_owned_by_coordinator(self):
        for token in ('PlayerLayerView(coordinator: co', 'co.togglePiP()', 'co.didEnterBackground()',
                      'co.teardown()', 'co.autoNext = on', 'co.autoNextDrama = on', 'co.lastAdvanceWasAuto',
                      'co.selectLine(idx)', 'co.choose(s, for: i)', 'co.backToLive()', 'onSwitchSeries(s)'):
            self.assertIn(token, SCREEN)
        failover = (STV / 'Playback/PlaybackCoordinator+Failover.swift').read_text()
        self.assertIn('self.wantsPlayback, i + 1 < self.episodes.count, self.autoNext', failover)
        self.assertIn('self.select(i + 1, autoAdvance: true)', failover)

    def test_lock_and_edge_do_not_contend_with_seek_hold_or_scroll(self):
        gate = re.findall(r'InteractivePopEnabler\(blocked: (.*?)\)', SCREEN)
        self.assertEqual(len(gate), 1)
        for expr in ('locked', 'speedMode', 'scrubbing', 'panel != nil', 'adjuster.hud != nil', '!feedSettled'):
            self.assertIn(expr, gate[0])
        self.assertIn('if point.x < edgeBackWidth { return nil }', TOUCH)
        self.assertIn('otherGestureRecognizer === scroll.panGestureRecognizer', TOUCH)
        self.assertIn('c.tap.isEnabled = !speedMode', TOUCH)
        self.assertIn('c.adjustPan.isEnabled = !locked', TOUCH)
        locked = block('private func handlePictureTap', 'let zone = MediaPictureTaps.zone')
        self.assertIn('if locked {', locked)
        self.assertIn('flashChrome()', locked)
        self.assertNotIn('co.togglePause()', locked)

    def test_shared_picture_policy_and_direction(self):
        for token in ('pictureSpan = 180', 'seconds = 10', 'width / 3', 'width * 2 / 3'):
            self.assertIn(token, SEEK)
        self.assertIn('abs(g.scale - 1) > 0.1', TOUCH)
        self.assertIn('view.bounds.height * 0.75', TOUCH)
        for token in ('startY >= 44', 'startY <= height - 44', 'width * 0.20', 'width * 0.80',
                      'return adjustmentZone ? .adjust : .page'):
            self.assertIn(token, POLICY)
        self.assertIn('seconds > 0 ? Int(total) : -Int(total)', SCREEN)
        self.assertIn('MediaSeekPolicy.pictureTarget', SCREEN)

    def test_wide_strip_is_selectable_and_keeps_season_and_line_switching(self):
        for token in ('full.width > full.height && full.width >= 600', 'horizontal: strip', 'onPick: selectEpisode',
                      'seasons: seasonChips', 'lines: co.lines', 'co.select(index)'):
            self.assertIn(token, SCREEN)
        for token in ('if horizontal {', 'episodeStrip', 'ScrollView(.horizontal', 'LazyHStack',
                      'Button { onPick(i) }', 'proxy.scrollTo(current', 'player.eporder'):
            self.assertIn(token, V3.split('struct EpisodesPopover:', 1)[1])


if __name__ == '__main__':
    unittest.main(verbosity=2)
