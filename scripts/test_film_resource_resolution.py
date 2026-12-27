#!/usr/bin/env python3
"""Source/PCRE parity checks; real Swift fixture only when swiftc is available.

The portable label tests execute the regex patterns extracted from production,
not Swift/Foundation. They are explicitly not native algorithm acceptance.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unicodedata
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
SOURCE = (CORE / 'FilmResourceResolution.swift').read_text()
VIEW = (UI / 'LocalFilmResourcesView.swift').read_text()
RULES = [(name, re.compile(pattern)) for name, pattern in re.findall(r'\(\.(\w+), #"([^"\n]+)"#\)', SOURCE)]
ORDER = ['uhd4K', 'fullHD', 'hd720', 'other', 'unconfirmed']


def labels(text):
    # Portable evaluation of the actual patterns, not a claim of executing Swift.
    value = unicodedata.normalize('NFKC', text[:512]).lower()
    return [name for name, rule in RULES if rule.search(value)]


class ResolutionPolicyTests(unittest.TestCase):
    def test_classifier_keeps_exact_six_categories(self):
        self.assertIn('case all, uhd4K, fullHD, hd720, other, unconfirmed', SOURCE)
        self.assertEqual([name for name, _ in RULES], ORDER[:4])
        for title in ['全部', '4K', '1080P', '720P', '其他画质', '待确认']:
            self.assertIn('return "' + title + '"', SOURCE)

    def test_common_declared_resolutions(self):
        for value, expected in [('2160p.WEB-DL', ['uhd4K']), ('作品【4K】', ['uhd4K']),
                                ('3840 × 2160', ['uhd4K']), ('4096x2160', ['uhd4K']),
                                ('1080P', ['fullHD']), ('１０８０Ｐ', ['fullHD']),
                                ('1920x1080', ['fullHD']), ('720p', ['hd720']),
                                ('1280×720', ['hd720']), ('8K', ['other']),
                                ('1440p', ['other']), ('480p', ['other'])]:
            with self.subTest(value=value):
                self.assertEqual(labels(value), expected)

    def test_generic_quality_words_are_not_measured_resolution(self):
        for text in ['蓝光', 'BluRay', '原画', '超高清', '高清', 'HDR', 'HDR10', 'Dolby Vision', '杜比', 'HEVC']:
            with self.subTest(text=text):
                self.assertEqual(labels(text), [])

    def test_token_boundaries_do_not_match_random_ids_or_dates(self):
        for text in ['id1080p9', 'foo4kbar', '1720p', '20262160', '2160people', '4kids', '1080', '720', '2160']:
            with self.subTest(text=text):
                self.assertEqual(labels(text), [])

    def test_multiple_variants_are_kept_without_promoting_all(self):
        self.assertEqual(labels('2160p / 1080p / 720p'), ['uhd4K', 'fullHD', 'hd720'])
        self.assertIn('let line = file.isEmpty ? labels(episode.flag) : file', SOURCE)
        self.assertIn('if unknownVariant || video.episodes.count > 256', SOURCE)
        self.assertIn('if declared.isEmpty { return [.unconfirmed] }', SOURCE)

    def test_never_classifies_by_site_or_signed_media_address(self):
        classifier = SOURCE.split('public struct FilmResolutionIndex:', 1)[0]
        code = re.sub(r'//[^\n]*', '', classifier)
        for forbidden in ['site.name', 'episode.address', 'video.id', 'video.synopsis', 'URLSession', 'fetch(']:
            self.assertNotIn(forbidden, code)
        self.assertIn('video.episodes.prefix(256)', code)
        self.assertIn('value.utf16.prefix(512)', code)

    def test_index_keeps_source_scoped_ids_and_stable_order(self):
        self.assertIn('guard seen.insert(item.id).inserted else { continue }', SOURCE)
        self.assertIn('result.resourceIDs[category, default: []].append(item.id)', SOURCE)
        self.assertIn('result.sources[category, default: []].insert(item.sourceID)', SOURCE)
        self.assertIn('[FilmResourceResolution.all] + categories', SOURCE)
        self.assertNotIn('sorted', SOURCE)

    def test_pills_show_every_distinct_hit_and_no_filter_or_summary(self):
        self.assertIn('ForEach(visibleOptions)', VIEW)
        self.assertIn('return options.filter { seen.insert($0.id).inserted }', VIEW)
        for noise in ['index.available', 'quality =', 'index.visibleIDs', 'index.count(',
                      'index.sourceCount(', 'detail.resourceQuality', '待确认', '筛选不会切换播放来源']:
            self.assertNotIn(noise, VIEW)
        self.assertNotIn('option.site.id ==', VIEW)
        self.assertEqual(VIEW.count('ScrollView(.horizontal'), 1)
        self.assertIn('LazyVStack(alignment:', VIEW)
        self.assertIn('if let text = selected.resourceDetail', VIEW)

    def test_only_declared_quality_is_annotation_not_a_filter(self):
        self.assertIn('FilmResolutionIndex.build(requested)', VIEW)
        self.assertIn('.filter { $0 != .unconfirmed && $0 != .all }', VIEW)
        self.assertIn('if indexIsCurrent, !categories.isEmpty', VIEW)
        self.assertIn('categories.map(\\.title)', VIEW)
        self.assertEqual(VIEW.count('selectResource(option.id)'), 1)
        task = VIEW.split('.task(id: snapshot)', 1)[1]
        for forbidden in ['selectResource(', 'selectSite(', '.play(', 'preferredEpisode', 'preferredFlag']:
            self.assertNotIn(forbidden, task)
        self.assertIn('guard !Task.isCancelled, requested == inputs else { return }', task)
        self.assertIn('onCancel: { work.cancel() }', task)
        self.assertIn('Task.detached(priority: .utility)', task)
        self.assertIn('未实测视频尺寸', VIEW)

    def test_high_contrast_selection_and_single_poster_heading(self):
        self.assertIn('Image(systemName: "checkmark")', VIEW)
        self.assertIn('.accessibilityAddTraits(active ? [.isSelected] : [])', VIEW)
        self.assertIn('if showsHeading', VIEW)
        self.assertIn('showsHeading: false', (UI / 'LocalFilmPosterResources.swift').read_text())

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: production Swift resolution/index fixture NOT executed')
    def test_production_swift_resolution_index_fixture(self):
        fixture = (ROOT / 'scripts/fixtures/film_resource_resolution.swift').read_text()
        before, after = fixture.split('// PRODUCTION_DECLARATIONS')
        with tempfile.TemporaryDirectory(prefix='readcc-resolution-') as tmp:
            path = Path(tmp) / 'main.swift'
            path.write_text(before + '\n' + SOURCE + '\n' + after)
            binary = Path(tmp) / 'fixture'
            subprocess.run([shutil.which('swiftc'), '-swift-version', '6', str(path), '-o', str(binary)], check=True, timeout=120)
            result = subprocess.run([str(binary)], check=True, capture_output=True, text=True, timeout=30)
            self.assertIn('production resolution/index checks', result.stdout)


if __name__ == '__main__':
    unittest.main(verbosity=2)
