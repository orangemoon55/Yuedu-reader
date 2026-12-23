#!/usr/bin/env python3
"""Discover production wiring contracts; NOT Swift typechecking or device UI tests."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'


class DiscoverPageUITests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.nav = (UI / 'LocalNavigation.swift').read_text()
        cls.sites = (UI / 'SitesView.swift').read_text()
        cls.picker = (UI / 'LocalDiscoverSourcePicker.swift').read_text()
        cls.policy = (UI / 'LocalDiscoverSourcePolicy.swift').read_text()
        cls.source_picker = (ROOT / 'Modules/Features/Search/DiscoverySourcePickerList.swift').read_text()
        cls.hero = (UI / 'DiscoverView.swift').read_text()
        cls.pager = (UI / 'DiscoverHeroPager.swift').read_text()
        cls.douban = (ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/DoubanCatalog.swift').read_text()

    def test_root_header_is_site_search_runtime_more_without_grid(self):
        header = self.sites.split('private var mobileSiteHeader:', 1)[1].split('#endif', 1)[0]
        order = [header.index(s) for s in ('LocalDiscoverSiteButton', 'LocalDiscoverSearchField', 'LocalDiscoverRuntimeButton', 'Button { showsSiteActions = true }')]
        self.assertEqual(order, sorted(order))
        for forbidden in ('site.layout', 'landscapePosters.toggle()', 'square.grid.2x2'):
            self.assertNotIn(forbidden, header)
        self.assertIn('identifier: "site.search", submit: { startRequest { await search() } }', header)
        self.assertIn('.sheet(isPresented: $showsSiteActions)', self.sites)
        self.assertIn('var discoveryRoot = false', self.sites)
        self.assertIn('discoveryRoot: true', self.nav)
        self.assertNotIn('.modifier(LocalHomeSourceToolbar(', self.nav)
        self.assertNotIn('home.source.list', self.nav)

    def test_runtime_menu_has_only_native_catalog_and_python_not_sites(self):
        menu = self.picker.split('struct LocalDiscoverRuntimeButton:', 1)[1].split('/// Native text storage', 1)[0]
        self.assertIn('ForEach(LocalDiscoverRuntime.allCases)', menu)
        self.assertNotIn('ForEach(matches)', menu)
        self.assertIn('case subscription, python', self.policy)
        for title in ('"猫源"', '"Py"'):
            self.assertIn(title, self.policy)
        self.assertNotIn('"HTML"', self.policy)
        self.assertIn('saved.flatMap(LocalDiscoverRuntime.init(rawValue:)) ?? (preference == "lastPython" ? .python : .subscription)', self.policy)

    def test_real_picker_selection_and_management_paths(self):
        for marker in ('store.homeSourceSites(config)', 'store.localSourceGroup(for: $0) == group',
                       'Text("选择站点")', 'placeholder: "筛选站点"', 'Button("管理")',
                       'choose(.site(site))', 'Image(systemName: "checkmark")', 'LocalHomeSourceSelection.stableOrigin'):
            self.assertIn(marker, self.picker)
        self.assertNotIn('discoverHTML', self.picker)
        self.assertNotIn('LocalHTMLHomeContent', self.picker)
        self.assertIn('case .manageDiscover(let runtime): discoverManager = runtime', self.nav)
        self.assertIn('LocalSourceSettingsView(kind: runtime == .python ? .python : .subscription)', self.nav)
        self.assertNotIn('discoverHTML', self.nav)
        self.assertIn('store.section = .discover', self.nav)
        self.assertNotIn('closeMediaHub', self.nav)

    def test_hero_keeps_native_paging_and_falls_back_one_page_on_swipe(self):
        hero = self.hero.split('private struct DiscoverHeroCarousel:', 1)[1].split('struct DiscoverCanvas:', 1)[0]
        pager = self.pager.split('#if os(iOS)', 1)[1]
        self.assertIn('DiscoverHeroPager(width: width, count: items.count', hero)
        ios_hero = hero.split('#elseif os(iOS)', 1)[1].split('#endif', 1)[0]
        self.assertIn('DiscoverHeroStrip(items: items, state: state, width: width', ios_hero)
        self.assertNotIn('RouteLink', ios_hero)
        self.assertIn('UITapGestureRecognizer', pager)
        self.assertIn('tap.require(toFail: view.panGestureRecognizer)', pager)
        self.assertIn('model.onTap(Int(page.rounded()))', pager)
        self.assertIn('view.panGestureRecognizer', pager)
        self.assertIn('scrollViewWillEndDragging', pager)
        self.assertIn('targetContentOffset.pointee', pager)
        self.assertIn('state.pageProgress = progress', hero)
        self.assertIn('state.id = items[page].key', hero)
        self.assertIn('items.indices.contains(page)', hero)

    def test_source_picker_selected_state_and_count_are_visible(self):
        self.assertIn('Image(systemName: selected ? "checkmark.circle.fill" : "circle")', self.source_picker)
        self.assertIn('selected ? DSColor.accent.opacity(0.11) : .clear', self.source_picker)
        self.assertIn('.strokeBorder(selected ? DSColor.accent.opacity(0.45) : .clear', self.source_picker)
        self.assertIn('Text("\\(availableSiteCount)")', self.picker)
        self.assertIn('availableSiteCount)', self.picker)
        self.assertIn('let width = min(320, max(1, viewport.size.width - 28))', self.nav)
        self.assertIn('.accessibilityAddTraits(selected ? [.isSelected] : [])', self.source_picker)

    def test_ime_and_stable_anchor_do_not_key_on_keyboard(self):
        self.assertIn('coordinator.lastPublished != text, field.markedTextRange == nil', self.picker)
        self.assertIn('guard !applyingModel, field.markedTextRange == nil else { return }', self.picker)
        self.assertIn('func sizeThatFits(', self.picker)
        self.assertIn('height: 44', self.picker)
        self.assertIn('textFieldDidChangeSelection', self.picker)
        self.assertIn('guard field.markedTextRange == nil else { return false }', self.picker)
        self.assertIn('anchorActive ? $0 : nil', self.picker)
        self.assertIn('.overlayPreferenceValue(LocalDiscoverSourceAnchorKey.self)', self.nav)
        identity = self.nav.split('private func stackIdentity(', 1)[1].split('@ViewBuilder private func sourcePage', 1)[0]
        self.assertNotIn('keyboardVisible', identity)
        self.assertNotIn('.id(', self.picker)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable; production pure policy runtime NOT executed')
    def test_production_policy_executable(self):
        fixture = '''
@main struct Fixture {
    static func main() {
        precondition(LocalDiscoverRuntime.allCases.map(\\.title) == ["猫源", "Py"])
        precondition(LocalDiscoverSourcePolicy.restoredRuntime(saved: "python", preference: "home") == .python)
        precondition(LocalDiscoverSourcePolicy.restoredRuntime(saved: "html", preference: "lastPython") == .python)
        precondition(LocalDiscoverSourcePolicy.restoredRuntime(saved: "html", preference: "lastHTML") == .subscription)
        precondition(LocalDiscoverSourcePolicy.restoredRuntime(saved: nil, preference: "lastPython") == .python)
        precondition(LocalDiscoverSourcePolicy.fallbackRuntime(current: .python, hasSavedRuntime: true, hasSubscription: true, hasPython: false) == .python)
        precondition(LocalDiscoverSourcePolicy.fallbackRuntime(current: .subscription, hasSavedRuntime: false, hasSubscription: true, hasPython: true) == .subscription)
        precondition(LocalDiscoverSourcePolicy.matches(query: " 玩偶 ", name: "盘 玩偶", key: "real"))
        precondition(!LocalDiscoverSourcePolicy.matches(query: "不存在", name: "盘 玩偶", key: "real"))
        print("PASS: discover production policy")
    }
}
'''
        with tempfile.TemporaryDirectory(prefix='readcc-discover-policy-') as directory:
            path = Path(directory)
            source = path / 'Fixture.swift'
            source.write_text(self.policy + fixture)
            binary = path / 'fixture'
            subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True, timeout=90)
            result = subprocess.run([str(binary)], capture_output=True, text=True, check=True, timeout=10)
            self.assertIn('PASS: discover production policy', result.stdout)


if __name__ == '__main__':
    unittest.main(verbosity=2)
