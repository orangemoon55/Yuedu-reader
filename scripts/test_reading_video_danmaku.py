#!/usr/bin/env python3
"""Text-only contracts. Swift runtime execution is a separate, explicit SKIP.
No network, package resolution, visual tools, or Python timing simulation.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI'
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'


def declaration(text, marker):
    start = text.index(marker)
    cursor = text.index('{', start) + 1
    depth = 1
    while depth:
        depth += (text[cursor] == '{') - (text[cursor] == '}')
        cursor += 1
    return text[start:cursor]


class SourceContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bridge = (UI / 'FilmEmbeddedDanmaku.swift').read_text()
        cls.model = (UI / 'FilmEmbeddedDanmakuModel.swift').read_text()
        cls.clock = (UI / 'FilmEmbeddedDanmakuClock.swift').read_text()
        cls.catalog = (CORE / 'NativeDanmakuCatalog.swift').read_text()
        cls.loader = (CORE / 'EmbeddedDanmakuCatalog.swift').read_text()
        cls.renderer = (UI / 'Upstream/DanmakuView.swift').read_text()

    def test_public_values_only_api_and_real_renderer(self):
        for value in ('public struct FilmEmbeddedDanmaku: View', 'episodeNumber: Int?', 'position: Double',
                      'isPlaying: Bool', 'isEnabled: Binding<Bool>', 'showsSettings: Binding<Bool>', 'rate: Double = 1'):
            self.assertIn(value, self.bridge)
        self.assertIn('DanmakuOverlay(external: clock', self.bridge)
        self.assertIn('init(external: FilmEmbeddedDanmakuClock', self.renderer)

    def test_no_shadow_player_audio_store_or_new_endpoints(self):
        text = self.bridge + self.model + self.clock + self.loader
        for forbidden in ('AVPlayer(', 'KSPlaybackEngine(', 'Store.shared', 'PlayerSession(', 'AudioSession',
                          'session.set', 'beginPlayback(', 'DanmakuResolver(', 'Rex', 'https://'):
            self.assertNotIn(forbidden, text)
        self.assertIn('"subscriptions"', self.loader)
        self.assertIn('$0.enabled && groups[$0.address] != .python', self.loader)

    def test_generation_guards_manual_auto_and_lifecycle(self):
        self.assertIn('generation = UUID(); work?.cancel()', self.model)
        self.assertIn('active && enabled && generation == ticket && !Task.isCancelled', self.model)
        self.assertGreaterEqual(self.model.count('accepts(ticket)'), 9)
        self.assertIn('model.stop()', self.bridge)
        self.assertIn('guard !Task.isCancelled else { return }', self.bridge)
        self.assertIn('model.load(episode, result: chosen)', self.bridge)
        self.assertIn('model.choose(result)', self.bridge)
        self.assertIn('NativeDanmakuCatalogResult.automaticCandidates', self.model)
        self.assertIn('CatalogDanmakuMatcher.episode(name:', self.model)

    def test_empty_and_errors_never_claim_matching_success(self):
        self.assertIn('values.isEmpty ? L10n.text("Embedded danmaku episode has no comments.")', self.model)
        self.assertIn('if !values.isEmpty { install', self.model)
        self.assertIn('Embedded danmaku request failed: %@', self.model)
        self.assertIn('Embedded danmaku found no results.', self.model)
        self.assertIn('CatalogDanmakuParser.parse(data)', self.model)
        self.assertIn('service.prepareParameters(episode, result: result)', self.model)

    def test_preferences_and_external_catalog_do_not_adopt_playback(self):
        for key in ('danmakuEnabled', 'danmakuAutoMatch', 'danmakuDelay'):
            self.assertIn(key, self.bridge)
        self.assertIn('LocalDanmakuPreferences.changed', self.bridge)
        self.assertIn('.onAppear { isEnabled = sharedEnabled }', self.bridge)
        self.assertIn('NativeDanmakuCatalog.isEnabled(source)', self.model)
        external = declaration(self.catalog, 'public init(embeddedTitle')
        self.assertIn('binding = nil', external)
        request = declaration(self.catalog, 'private func catalogRequest(')
        for forbidden in ('catDanmakuOwner', 'catDanmakuGeneration', 'beginPlayback', 'Store'):
            self.assertNotIn(forbidden, request)
        self.assertIn('externalClient.catPawRequest(params)', request)

    def test_clock_pause_seek_episode_and_stale_publisher_contract(self):
        self.assertIn('min(1.25, now - wall)', self.clock)
        self.assertIn('self.identity != identity', self.clock)
        self.assertIn('position < self.position - 0.05', self.clock)
        self.assertIn('revision += 1', self.clock)
        self.assertIn('isPlaying ? ', self.clock)
        self.assertNotIn('Task.sleep', self.clock + self.model)

    def test_new_localizations_exist_in_every_existing_package_language(self):
        keys = set(re.findall(r'L10n.text\("(Embedded danmaku[^"\\]*)"', self.model + self.bridge))
        self.assertGreaterEqual(len(keys), 7)
        for file in (CORE / 'Resources').glob('*.lproj/Localizable.strings'):
            text = file.read_text()
            for key in keys:
                self.assertIn('"' + key + '" = ', text, str(file))


class RealSwiftRuntime(unittest.TestCase):
    def test_production_value_clock(self):
        swift = shutil.which('swiftc')
        if not swift:
            self.skipTest('swiftc unavailable; no Swift compilation/runtime or iOS result claimed')
        source = declaration((UI / 'FilmEmbeddedDanmakuClock.swift').read_text(), 'struct FilmEmbeddedDanmakuTime:')
        fixture = (ROOT / 'scripts/fixtures/reading_video_danmaku_clock.swift').read_text()
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            main = directory / 'main.swift'
            main.write_text('import Foundation\n' + source + '\n' + fixture)
            binary = directory / 'clock-tests'
            subprocess.run([swift, str(main), '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
