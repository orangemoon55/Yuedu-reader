#!/usr/bin/env python3
"""Search source contracts. No UIKit execution or typecheck is implied.

If an existing swiftc is available, execute the actual Foundation-only policy.
Missing Swift is an explicit skip, never a Python reimplementation of Swift.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
VIEW = (UI / 'DiscoverSearchView.swift').read_text()
HUB = (UI / 'LocalFilmSearchHub.swift').read_text()
MOBILE = VIEW.split('struct DiscoverSearchRow:', 1)[0]


class RexSearchContracts(unittest.TestCase):
    def test_real_search_tab_and_explicit_source_intent(self):
        root = (UI / 'RootView.swift').read_text()
        section_root = root.split('@ViewBuilder private func sectionRoot(', 1)[1]
        route = section_root.split('case .search:', 1)[1].split('case .live:', 1)[0]
        self.assertIn('LocalFilmSearchHub()', route)
        self.assertIn('GlobalSearchView()', HUB)
        self.assertIn('DiscoverSearchView(', HUB)
        self.assertIn('if requestedSources || store.sourceSearchIntent != nil', HUB)
        self.assertNotIn('.fullScreenCover(', HUB)
        self.assertNotIn('.navigationDestination(isPresented:', HUB)
        nav = (UI / 'LocalNavigation.swift').read_text()
        search_section = nav.split('private func sectionStack', 1)[1].split('var body:', 1)[0]
        self.assertRegex(search_section, r'if section == \.search \{[^{}]+page\(section\)[^{}]*\} else \{\s*RouteStack')
        self.assertIn('NavigationStack(path: $path)', MOBILE)
        self.assertIn('current != .search && !keyboardVisible', nav)
        player = root.split('private struct PlayerPresentation:', 1)[1].split('private struct MacSidebar:', 1)[0]
        self.assertEqual(player.count('content.fullScreenCover(item:'), 1)
        self.assertIn('PlaybackView(channel: playing ??', player)
        self.assertIn('PictureInPicture.shared.preservesSessionOnDismiss', player)
        self.assertIn('requestedSources = true', HUB)
        self.assertIn('store.sourceSearchIntent = nil', HUB)
        self.assertIn('store.searchVideos(keyword)', HUB)
        store = (UI / 'Store.swift').read_text()
        search = store.split('func searchVideos(', 1)[1].split('func toggleFavorite', 1)[0]
        self.assertIn('searchModel.search(keyword, config: config)', search)
        self.assertIn('sourceSearchIntent = UUID()', search)
        self.assertIn('section = .search', search)

    def test_idle_people_and_recent_items_are_not_demo_seed_data(self):
        for token in ('if isLanding {', 'recentlyOpened(width:', 'ForEach(model.opened, id: \\.key)',
                      'ForEach(group.people)', 'kinds = [.person]', 'model.clearOpened()',
                      'model.removeOpened(item)', 'model.rememberOpened(item)'):
            self.assertIn(token, VIEW)
        self.assertIn('!isLanding && model.isEmpty', MOBILE)
        for seed in ('嫁金钗', '嫁金釵', '7.163', '2026-10-16', '小罗伯特'):
            self.assertNotIn(seed, VIEW)

    def test_bottom_input_is_a_single_stable_subtree(self):
        self.assertEqual(MOBILE.count('DiscoverSearchInput(text:'), 1)
        self.assertIn('if focused && !model.history.isEmpty { editingHistory }', MOBILE)
        self.assertIn('bottomInputBar', MOBILE)
        self.assertIn('if !focused && filter == nil', MOBILE)
        self.assertIn('returnToTab()', MOBILE)
        self.assertIn('if focused || filter != nil', MOBILE)
        self.assertIn('if focused { focused = false }', MOBILE)
        self.assertIn('chooseSources(keyword)', MOBILE)
        self.assertIn('.safeAreaInset(edge: .bottom', MOBILE)
        self.assertNotIn('.searchable(', MOBILE)

    def test_keyword_history_and_opened_titles_remain_separate(self):
        for key in ('discover.search.keywords', 'discover.search.opened'):
            self.assertIn(key, VIEW)
        clear = VIEW.split('func clearOpened()', 1)[1].split('func removeOpened', 1)[0]
        self.assertNotIn('history', clear)
        self.assertIn('model.removeHistory(text)', MOBILE)
        self.assertIn('LocalCatalogSearchPolicy.remembering(item, in: opened, by: \\.key)', VIEW)
        self.assertIn('LocalCatalogSearchPolicy.remembering(keyword, in: history)', VIEW)

    def test_three_leading_filters_and_real_group_identity(self):
        self.assertIn('[.type, .genres, .years, .sort', MOBILE)
        self.assertIn('Text(kind.title)', MOBILE)
        self.assertIn('ForEach(group.items, id: \\.key)', VIEW)
        self.assertIn('ForEach(group.people)', VIEW)
        self.assertIn('token == generation, !Task.isCancelled', VIEW)
        self.assertIn('result.merge(page)', VIEW)
        self.assertIn('group.merge(page)', VIEW)
        self.assertIn('recentLanding: true', MOBILE)
        self.assertIn('var recentLanding = false', VIEW)

    def test_card_layout_preserves_true_date_rating_and_detail_navigation(self):
        row = VIEW.split('struct DiscoverSearchRow:', 1)[1].split('private struct DiscoverSearchPersonRow', 1)[0]
        for token in ('frame(width: 80, height: 120)', '.frame(height: 136)',
                      'LocalCatalogSearchPolicy.date(item.date, year: item.year)',
                      'LocalCatalogSearchPolicy.rating(item.rating)', '.fractionLength(0...3)',
                      '.fractionLength(1)', '.lineLimit(2)'):
            self.assertIn(token, row)
        self.assertIn('min(280, width - 32)', MOBILE)
        self.assertIn('path.append(item)', MOBILE)
        self.assertNotIn('autoPlayOnOpen: true', VIEW)
        self.assertIn('DiscoverPersonView(', MOBILE)

    def test_ime_submit_cannot_search_unconfirmed_pinyin(self):
        editor = VIEW.split('private struct DiscoverSearchInput: UIViewRepresentable', 1)[1].split('#else', 1)[0]
        on_return = editor.split('func textFieldShouldReturn', 1)[1]
        self.assertIn('guard field.markedTextRange == nil else { return false }', on_return)
        self.assertIn('field.resignFirstResponder()', on_return)
        changed = editor.split('@objc func changed', 1)[1].split('func textFieldDidBeginEditing', 1)[0]
        self.assertIn('guard !applyingModel, field.markedTextRange == nil else { return }', changed)
        self.assertIn('textFieldDidChangeSelection', editor)
        self.assertNotIn('becomeFirstResponder', editor)
        self.assertIn('height: 44', editor)
        self.assertNotIn('query =', changed)

    def test_localized_new_history_actions_are_unique(self):
        resources = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Resources'
        for locale in ('en', 'zh-Hans', 'zh-Hant', 'ja'):
            text = (resources / f'{locale}.lproj/Localizable.strings').read_text()
            for key in ('Recently Opened', 'Remove Search', 'Remove Recently Viewed'):
                self.assertEqual(len(re.findall(rf'(?m)^"{re.escape(key)}"\s*=', text)), 1)

    def test_production_swift_policy_fixture(self):
        compiler = shutil.which('swiftc')
        if not compiler:
            self.skipTest('swiftc unavailable: real Swift search policy fixture NOT compiled or executed')
        with tempfile.TemporaryDirectory(prefix='readcc-rex-search-') as temp:
            executable = Path(temp) / 'search-policy'
            subprocess.run([compiler, '-swift-version', '6', '-parse-as-library',
                            str(UI / 'LocalCatalogSearchPolicy.swift'),
                            str(ROOT / 'scripts/fixtures/rex_search_policy.swift'),
                            '-o', str(executable)], check=True, timeout=120)
            subprocess.run([str(executable)], check=True, timeout=30)


if __name__ == '__main__':
    unittest.main(verbosity=2)
