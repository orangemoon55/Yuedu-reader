#!/usr/bin/env python3
"""Reading-only wiring contracts and real production Swift value/member fixture.
Swift fixture SKIPs without swiftc; source assertions are not iOS execution.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
VIDEO = ROOT / 'Modules/Features/Reader/Video'
VIEW = (VIDEO / 'VideoPlayerView.swift').read_text()
CONTROLLER = (VIDEO / 'VideoPlaybackController.swift').read_text()
GESTURES = (VIDEO / 'VideoGestures.swift').read_text()
POLICY = (VIDEO / 'VideoGesturePolicy.swift').read_text()
MEDIA = ROOT / 'Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaCinema.swift'


def declaration(text, marker):
    start = text.index(marker)
    cursor = text.index('{', start) + 1
    depth = 1
    while depth:
        depth += (text[cursor] == '{') - (text[cursor] == '}')
        cursor += 1
    return text[start:cursor]


class Reading70Contracts(unittest.TestCase):
    def test_embedded_danmaku_consumes_real_identity_number_and_rate(self):
        overlay = VIEW[VIEW.index('FilmEmbeddedDanmaku('):VIEW.index('FilmSubtitleOverlay(')]
        for token in ('episodeID: controller.danmakuEpisodeID', 'episodeNumber: controller.episodeNumber',
                      'position: controller.currentTime', 'rate: Double(controller.playbackRate)'):
            self.assertIn(token, overlay)
        self.assertIn('guide.episodeNumber(of: chapterIndex)', CONTROLLER)
        self.assertIn('VideoDanmakuIdentity.key(bookID: book.id, chapterIndex: chapterIndex)', CONTROLLER)
        identity = declaration(POLICY, 'enum VideoDanmakuIdentity')
        for forbidden in ('episodeTitle', 'stream', 'url', 'title:'):
            self.assertNotIn(forbidden, identity)

    def test_temporary_rate_is_shared_and_reaches_both_engines(self):
        self.assertIn('Float(MediaHoldSpeed.standard)', CONTROLLER)
        self.assertIn('var playbackRate: Float { boostRate ?? rate }', CONTROLLER)
        boost = declaration(CONTROLLER, 'func setBoost(')
        self.assertIn('!value.isFinite || value <= 0', boost)
        self.assertIn('ksKernel.setRate(playbackRate)', boost)
        self.assertIn('player.rate = playbackRate', boost)
        self.assertNotIn('self.rate =', boost)
        self.assertNotIn('defaultRate =', boost)
        self.assertNotIn('isLongPressing ? Self.longPressRate', CONTROLLER)
        self.assertIn('self.ksKernel.play(rate: self.playbackRate)', CONTROLLER)
        self.assertIn('player.playImmediately(atRate: playbackRate)', CONTROLLER)
        for marker in ('private func load(at', 'func close()'):
            self.assertIn('setBoost(nil)', declaration(CONTROLLER, marker))

    def test_hold_release_cancel_and_lifecycle_do_not_alias(self):
        held = declaration(VIEW, 'private func held(')
        for token in ('controller.canSkip', 'MediaHoldSpeed(rate:', 'moved.moved(x:',
                      'if boost?.locked != true { endBoost() }', 'case .cancelled:'):
            self.assertIn(token, held)
        self.assertIn('surface?.onLongPress(.cancelled)', GESTURES)
        self.assertIn('surface?.onLongPress(.moved(', GESTURES)
        self.assertIn('longPress.minimumPressDuration = 0.35', GESTURES)
        self.assertIn('endBoost()', declaration(VIEW, 'private func resetPictureInteraction('))
        self.assertIn('.allowsHitTesting(boost?.locked == true)', VIEW)
        self.assertIn('Button(action: endBoost)', VIEW)

    def test_loading_failure_have_no_duplicate_bottom_transport(self):
        controls = declaration(VIEW, 'private func controls(')
        self.assertIn('if controller.phase != .loading && !isFailure(controller.phase) {\n                    bottomBar(controller)', controls)
        self.assertIn('if controller.phase == .loading || isFailure(controller.phase)', controls)
        self.assertEqual(controls.count('playPauseButton(controller)'), 1)
        self.assertNotIn('centerControls', VIEW)
        self.assertIn('transportButtons(controller)', declaration(VIEW, 'private func bottomBar('))

    def test_real_film_toolbar_and_navigation_actions(self):
        for token in ('MediaCinema.titleFont', 'MediaCinema.iconFont', 'MediaCinema.transportFont',
                      'MediaCinema.actionFont', 'MediaCinema.target', 'MediaCinema.edge'):
            self.assertIn(token, VIEW)
        self.assertIn('controller.playNext()', declaration(VIEW, 'private func transportButtons('))
        self.assertIn('controller.playPrevious()', declaration(VIEW, 'private func topBar('))
        self.assertNotIn('case .episodes:', GESTURES + VIEW)
        self.assertIn('threshold: 0.1', VIEW)


class Reading70ProductionSwift(unittest.TestCase):
    def test_identity_hold_and_controller_rate_members(self):
        compiler = shutil.which('swiftc')
        if not compiler:
            self.skipTest('swiftc unavailable: production Swift fixture NOT compiled/executed; no iOS result')
        # Extract actual method bodies instead of maintaining a second implementation.
        members = '\n'.join(declaration(CONTROLLER, marker) for marker in (
            'var isLongPressing:', 'var playbackRate:', 'func setRate(', 'func setLongPressing(', 'func setBoost('))
        harness = '''
final class RateEndpoint {
    var rate: Float = 1
    var defaultRate: Float = 1
    func setRate(_ value: Float) { rate = value }
}
final class ReadingRateHarness {
    enum Phase { case playing, paused }
    static let longPressRate = Float(MediaHoldSpeed.standard)
    var rate: Float = 1
    var boostRate: Float?
    var phase = Phase.playing
    var usesKSPlayer = true
    let ksKernel = RateEndpoint()
    let player = RateEndpoint()
    var engineRate: Float { usesKSPlayer ? ksKernel.rate : player.rate }
MEMBERS
}
'''.replace('MEMBERS', members)
        shared = declaration(MEDIA.read_text(), 'public struct MediaHoldSpeed:')
        fixture = (ROOT / 'scripts/fixtures/reading70_integration.swift').read_text()
        with tempfile.TemporaryDirectory(prefix='reading70-production-') as temp:
            temp = Path(temp)
            source = temp / 'ProductionValues.swift'
            source.write_text(POLICY + '\n' + shared + '\n' + harness)
            main = temp / 'Fixture.swift'
            main.write_text(fixture)
            output = temp / 'reading70-tests'
            subprocess.run([compiler, str(source), str(main), '-o', str(output)], check=True)
            subprocess.run([str(output)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
