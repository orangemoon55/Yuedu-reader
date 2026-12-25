#!/usr/bin/env python3
"""Local-only film picker contracts. Static checks are NOT UIKit/device evidence.

When swiftc is already installed, also compile and execute the REAL picker owner
with tiny Site/kind fixtures (no SwiftUI, package resolution, or network).
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'


def block(text, marker):
    start = text.index(marker)
    opening = text.index('{', start)
    depth = 1
    cursor = opening + 1
    while depth:
        depth += (text[cursor] == '{') - (text[cursor] == '}')
        cursor += 1
    return text[opening + 1:cursor - 1]


class FilmSourceNavigationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.nav = (UI / 'LocalNavigation.swift').read_text()
        cls.panel = (UI / 'LocalHomeSourcePanel.swift').read_text()
        cls.owner = (UI / 'LocalHomeSourcePicker.swift').read_text()

    def test_picker_owner_is_outside_source_keyed_stacks(self):
        self.assertIn('@State private var sourcePicker = LocalHomeSourcePicker()', self.nav)
        self.assertIn('@MainActor @Observable final class LocalHomeSourcePicker', self.owner)
        self.assertNotRegex(self.nav, r'\bsourcePanel(?:BlocksInput)?\b')
        self.assertIn('.sheet(item:', self.nav)
        self.assertIn('onDismiss: completeSourceSelection', self.nav)
        self.assertNotIn('initialKind: sourcePanel ??', self.nav)

    def test_rows_stage_selection_but_never_dismiss_or_navigate(self):
        self.assertIn('pick: { sourcePicker.choose(.site($0)) }', self.nav)
        self.assertIn('home: { sourcePicker.choose(.home) }', self.nav)
        self.assertNotIn('SitesView(', self.panel)
        self.assertNotRegex(self.panel, r'@Environment\(\\\.dismiss\)|\bdismiss\(\)')
        self.assertNotIn('store.section =', self.panel)
        self.assertIn('{ pick(site) }', self.panel)
        choose = block(self.owner, 'func choose(')
        self.assertIn('pendingChoice = choice', choose)
        self.assertIn('presented = nil', choose)
        self.assertNotIn('blocksInput = false', choose)
        self.assertNotIn('store.', choose)

    def test_only_dismissal_completion_commits_pending_navigation(self):
        complete = block(self.nav, 'private func completeSourceSelection()')
        self.assertLess(complete.index('sourcePicker.didDismiss()'), complete.index('select(site)'))
        self.assertIn('case .home: selectHome()', complete)
        self.assertIn('case nil: break', complete)
        self.assertIn('synchronizeSources()', complete)
        dismissed = block(self.owner, 'func didDismiss()')
        self.assertIn('pendingChoice = nil', dismissed)
        self.assertIn('blocksInput = false', dismissed)
        choose = block(self.owner, 'func choose(')
        self.assertIn('guard presented != nil, pendingChoice == nil else { return }', choose)
        self.assertIn('guard !blocksInput else { return }', block(self.owner, 'func present('))

    def test_source_reconciliation_keeps_independent_runtime_picks(self):
        sync = block(self.nav, 'private func synchronizeSources()')
        self.assertIn('guard !store.importing, !sourcePicker.blocksInput else { return }', sync)
        self.assertIn('pickedSites[section]', sync)
        self.assertIn('discoverSourceGroup', sync)
        selected = block(self.nav, 'private func select(_ site: Site)')
        self.assertIn('store.localSourceGroup(for: site)', selected)
        self.assertIn('pickedSites[section] = site', selected)
        self.assertIn('sourcePickerDestination == .home || sourcePickerDestination == .discover', selected)
        self.assertIn('store.section = destination', selected)
        self.assertNotIn('sourcePicker.close()', selected)

    def test_home_tap_is_not_an_implicit_source_picker(self):
        dock = block(self.nav, 'private func selectDockItem(')
        self.assertIn('case "home": selectHome()', dock)
        self.assertIn('case "library": selectSection(.resourceLibrary)', dock)
        self.assertIn('case "profile": selectSection(.profile)', dock)
        self.assertIn('case "add": libraryAddRequest = UUID()', dock)
        self.assertNotIn('openHomeSources()', dock)
        self.assertNotIn('presentSources(', dock)

    def test_discover_is_a_retained_site_stack_and_sites_highlight_it(self):
        self.assertNotIn('case .discover, .live: .home', self.nav)
        self.assertIn('section == .sites || section == .python || section == .discover', self.nav)
        self.assertIn('case .discover, .sites, .python, .resourceLibrary, .files: "library"', self.nav)
        self.assertIn('.init(id: "library"', self.nav)
        board = (UI / 'FilmLibraryBoard.swift').read_text()
        self.assertIn('accessibilityIdentifier("local.dock.discover")', board)
        self.assertIn('store.section = .discover', board)
        self.assertIn('FilmModuleBoard(site: current, origin: config.origin, jarURL: config.spiderURL)', board)

    def test_source_controls_belong_only_to_discover_root_not_home_or_pushed_posters(self):
        sites = (UI / 'SitesView.swift').read_text()
        discover = (UI / 'LocalDiscoverSourcePicker.swift').read_text()
        self.assertNotIn('.modifier(LocalHomeSourceToolbar(', self.nav)
        self.assertNotIn('.overlay(alignment: .topTrailing)', self.nav)
        self.assertNotIn('home.source.list', self.nav)
        self.assertIn('discoveryRoot: true', block(self.nav, 'private func sourcePage('))
        self.assertIn('var discoveryRoot = false', sites)
        header = block(sites, 'private var mobileSiteHeader:')
        self.assertIn('if discoveryRoot {', header)
        self.assertIn('LocalDiscoverSiteButton', header)
        self.assertIn('LocalDiscoverRuntimeButton', header)
        self.assertIn('.anchorPreference(key: LocalDiscoverSourceAnchorKey.self', discover)
        self.assertIn('.overlayPreferenceValue(LocalDiscoverSourceAnchorKey.self)', self.nav)

    def test_discover_top_spacing_is_compact_without_ignoring_safe_area(self):
        sites = (UI / 'SitesView.swift').read_text()
        content = block(sites, 'private var mobileSiteContent:')
        header = block(sites, 'private var mobileSiteHeader:')
        self.assertIn('.safeAreaInset(edge: .top, spacing: 0) { mobileSiteHeader }', content)
        self.assertIn('.padding(.horizontal, Layout.gutter).padding(.bottom, Layout.gutter)', content)
        self.assertNotIn('.pageContainer()', content)
        self.assertIn('.padding(.horizontal, 16).padding(.vertical, 4)', header)
        self.assertIn('.frame(height: 44)', header)

    def test_native_searchable_lists_checkmarks_and_stable_row_identity(self):
        for marker in ('List {', '.searchable(text: $query', '.navigationBarTitleDisplayMode(.inline)',
                       'case sites, python\n', 'siteSources',
                       'ForEach(matches)', 'Image(systemName: "checkmark")', '.isSelected',
                       'sourceKey == remembered.sourceKey', 'LocalHomeSourceSelection.stableOrigin',
                       'store.managedSubscriptions(in: sourceGroup)',
                       'ProgressView(L10n.text("Loading…"))', 'ContentUnavailableView('):
            self.assertIn(marker, self.panel)
        for marker in ('LazyVGrid', 'TextField(', 'htmlQuery', 'keyboardVisible'):
            self.assertNotIn(marker, self.panel)

    def test_picker_never_closes_or_reselects_reading_root(self):
        for text in (self.owner, self.panel, block(self.nav, 'private func completeSourceSelection()')):
            for marker in ('onClose()', 'closeMediaHub', 'selectedRootTab', 'homeMediaSelection = nil', 'Task.sleep', 'asyncAfter'):
                self.assertNotIn(marker, text)
        kind = (ROOT / 'Modules/Features/Music/MediaHubKind.swift').read_text()
        self.assertIn('var id: String { "\\(kind.rawValue).\\(isLibrary ? "library" : "hub")" }', kind)
        host = (ROOT / 'Targets/Yuedu/SharedApp/ContentView.swift').read_text()
        self.assertIn('.fullScreenCover(item: presentedMediaRoute)', host)
        self.assertNotRegex(kind, r'var id: String[^\n]*(?:subscription|sourceKey)')

    @unittest.skipUnless(shutil.which('swiftc'), 'No installed Swift compiler; owner runtime fixture not executed')
    def test_real_owner_lifecycle_fixture(self):
        owner = self.owner.split('@MainActor @Observable final class LocalHomeSourcePicker', 1)[1]
        owner = '@MainActor @Observable final class LocalHomeSourcePicker' + owner.split('/// Applied inside each retained', 1)[0]
        fixture = (ROOT / 'scripts/fixtures/film_source_picker_lifecycle.swift').read_text()
        prelude = 'import Observation\nenum LocalHomeSourceKind { case sites, python, html }\nstruct Site { let key: String }\n'
        prelude += (UI / 'LocalDiscoverSourcePolicy.swift').read_text()
        with tempfile.TemporaryDirectory(prefix='readcc-film-owner-') as tmp:
            swift = Path(tmp) / 'Owner.swift'
            swift.write_text(prelude + owner + fixture)
            executable = Path(tmp) / 'owner-fixture'
            subprocess.run(['swiftc', '-parse-as-library', str(swift), '-o', str(executable)], check=True)
            result = subprocess.run([str(executable)], check=True, text=True, capture_output=True)
            self.assertIn('PASS: picker owner lifecycle', result.stdout)


if __name__ == '__main__':
    unittest.main(verbosity=2)
