#!/usr/bin/env python3
"""Feedback contracts, not SwiftUI/device execution. No network or manifest writes."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
READER = ROOT / 'Modules/Features/Reader/Video'


def read(name):
    return (ROOT / name).read_text()


class FeedbackContracts(unittest.TestCase):
    def test_login_has_one_stable_owner_and_defers_refresh_until_dismissal(self):
        page = read('Modules/Features/Explore/Home/DiscoveryFiveCategoryPage.swift')
        controls = read('Modules/Features/Explore/Home/DiscoverySourceControls.swift')
        form = read('Modules/Features/BookSource/BookSourceFormLoginView.swift')
        self.assertIn('.sheet(item: $loginSource, onDismiss:', page)
        self.assertIn('guard !loginPresentationActive, loginSource == nil else { return }', page)
        self.assertLess(page.index('.id(activation)'), page.index('.sheet(item: $loginSource'))
        self.assertNotIn('$showsLogin', controls)
        self.assertIn('if wasPresented && !presented { completeLogin() }', controls)
        self.assertIn('guard !isLoginPresented else { pendingLoginReload = true; return }', controls)
        self.assertRegex(form, r'guard !hasLoadedForm else \{ return \}\s*hasLoadedForm = true\s*loadUI\(\)')

    def test_reading_discovery_reuses_feed_without_added_action_strip(self):
        page = read('Modules/Features/Explore/Home/DiscoveryFiveCategoryPage.swift')
        showcase = read('Modules/Features/Explore/DiscoverShowcaseView.swift')
        controls = read('Modules/Features/Explore/Home/DiscoverySourceControls.swift')
        self.assertIn('onModelReady: { feed = $0 }', page)
        self.assertIn('SearchDiscoveryShowcasePage(discover: feed', page)
        self.assertIn('showsSourceControls: false', page)
        self.assertNotIn('StateObject', page)
        self.assertIn('DiscoverShowcaseView(', page)
        self.assertIn('DiscoverRankedSectionsCarousel(', showcase)
        self.assertIn('DiscoverSectionView(', showcase)
        self.assertNotIn('DiscoverSourceQuickActions(', showcase + controls)

    def test_shortdrama_ime_and_mixed_search_keep_stable_cells(self):
        prefix = 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/'
        home, search = read(prefix + 'HomeView.swift'), read(prefix + 'SearchView.swift')
        self.assertIn('ChannelPanelSearchField(text: $query)', home)
        field = read(prefix + 'ChannelPanelSearchField.swift')
        self.assertIn('lastPublishedText != parent.text, field.markedTextRange == nil', field)
        self.assertIn('guard !applyingModel, field.markedTextRange == nil', field)
        self.assertIn('channelPanelContent(query: query, allItems: allItems', home)
        self.assertIn('groups.allSatisfy { $0.primary.isLandscapeCover }', search)
        self.assertIn('.aspectRatio(landscape ? 16/10 : 3/4', search)
        self.assertIn('.lineLimit(2, reservesSpace: true)', search)

    def test_music_uses_shared_embedded_metrics_without_changing_standalone(self):
        host = read('Modules/Features/Music/CodaMusicDestination.swift')
        bar = read('Packages/CodaMusic/Sources/Coda/Features/GlassTabBar.swift')
        self.assertIn('iconSize: FloatingRootTabBarLayout.defaultIconSize', host)
        self.assertIn('guard hostMetrics != nil else { return item.icon }', bar)
        for glyph in ('chart.bar.fill', 'magnifyingglass', 'person.crop.circle.fill'):
            self.assertIn('"' + glyph + '"', bar)

    def test_identity_only_refines_known_evidence(self):
        text = (CORE / 'FilmSearchAggregation.swift').read_text()
        self.assertIn('identities[index].isRefined(by: identities[root])', text)
        self.assertIn('let root = roots[candidate]', text)
        for field in ('year', 'mediaType', 'season'):
            self.assertIn(f'({field} == nil || {field} == other.{field})', text)
        self.assertIn('if candidates.count == 1', text)

    def test_poster_selection_survives_late_results_and_full_scope_changes(self):
        text = (UI / 'LocalFilmPosterResources.swift').read_text()
        self.assertNotIn('?? options.first', text)
        self.assertIn('if selectedID == nil || !ids.contains(selectedID ?? "") { selectedID = ids.first }', text)
        self.assertIn('let sites: [Site]', text)
        self.assertIn('let jarURL: URL?', text)
        self.assertIn('loadedScope == scope', text)
        self.assertIn('guard let currentSite = currentSites[$0.site.id], currentSite == $0.site,', text)
        self.assertIn('currentSite.provenance == $0.site.provenance', text)
        self.assertIn('hiddenRevision: store.hiddenSources.revision', text)
        self.assertIn('let provenance: [String]', text)
        self.assertIn('search.currentCatalog = { [weak owner] in owner?.subscription }', text)
        self.assertIn('requestedScope == scope, loadedScope == requestedScope', text)

    def test_reader_really_mounts_danmaku_below_controls_and_passes_actual_clock(self):
        text = (READER / 'VideoPlayerView.swift').read_text()
        self.assertIn('import YingxiaFilmUI', text)
        self.assertIn('FilmEmbeddedDanmaku(', text)
        self.assertLess(text.index('FilmEmbeddedDanmaku('), text.index('FilmSubtitleOverlay('))
        for value in ('position: controller.currentTime', 'controller.phase == .playing',
                      'isEnabled: $readingDanmakuEnabled', 'showsSettings: $showsReadingDanmakuSettings',
                      'VideoPlaybackController.longPressRate', 'showsReadingDanmakuSettings = true'):
            self.assertIn(value, text)
        self.assertIn('!showsReadingDanmakuSettings && !voiceOverEnabled', text)
        for locale in ('en', 'ja', 'ko', 'zh-Hans', 'zh-Hant'):
            self.assertIn('"彈幕" = ', read(f'Resources/{locale}.lproj/Localizable.strings'))

    def test_reader_and_shared_seek_area_match_film_contract(self):
        gestures = (READER / 'VideoGestures.swift').read_text()
        view = (READER / 'VideoPlayerView.swift').read_text()
        policy = read('Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaSeekPolicy.swift')
        track = read('Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaSeekTrack.swift')
        catcher = read('Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaSeekTrackGestures.swift')
        self.assertIn('public static let pictureSpan = 180.0', policy)
        self.assertIn('public static let trackHitHeight = 44.0', policy)
        self.assertIn('public static let handleHitSlop = 30.0', policy)
        self.assertIn('public struct MediaPictureTaps', policy)
        self.assertIn('public struct MediaSeekTrack: View', track)
        self.assertIn('MediaSeekTrackGestures', track)
        self.assertIn('shouldRecognizeSimultaneouslyWith', catcher)
        self.assertIn('MediaSeekPolicy.pictureTarget', gestures)
        self.assertIn('MediaSeekTrack(', view)
        self.assertIn('resetID: "\\(controller.chapterIndex)|\\(gestureReset)"', view)
        self.assertIn('isInteractive: scenePhase == .active', view)
        self.assertNotIn('ScrubSlider(', view)

    def test_actual_aggregation_declaration_with_identity_fixtures(self):
        if not shutil.which('swiftc'):
            self.skipTest('swiftc unavailable; aggregation Swift fixture NOT executed')
        source = (CORE / 'FilmSearchAggregation.swift').read_text().split('/// Provider-declared hints,')[0]
        fixture = (ROOT / 'scripts/fixtures/film_search_identity.swift').read_text()
        with tempfile.TemporaryDirectory(prefix='readcc-identity-') as directory:
            directory = Path(directory)
            # Model/artwork/checksum adapters are mocks; the grouping algorithm
            # above is copied byte-for-byte from production, not reimplemented.
            main = directory / 'main.swift'
            main.write_text(fixture.split('// PRODUCTION_DECLARATIONS')[0] + '\n' + source + '\n' + fixture.split('// PRODUCTION_DECLARATIONS')[1])
            binary = directory / 'identity'
            subprocess.run([shutil.which('swiftc'), '-swift-version', '6', str(main), '-o', str(binary)], check=True, timeout=120)
            subprocess.run([str(binary)], check=True, timeout=30)


if __name__ == '__main__':
    unittest.main(verbosity=2)
