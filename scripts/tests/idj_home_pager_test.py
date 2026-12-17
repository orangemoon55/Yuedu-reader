#!/usr/bin/env python3
"""Local-only IDJNativeUI home pager regression.

Python fixtures are an algorithm SIMULATION, not Swift/SwiftUI runtime evidence.
When swiftc exists, also compile the exact production helper plus the standalone
Swift harness and run the SAME independent expected-value fixtures. No packages,
network, cloud builds, schedulers, git writes, or app/build identity changes.
"""
import itertools
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
VIEWS = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
FIXTURES = Path(__file__).parent / 'fixtures/idj_home_pager'
HOME = (VIEWS / 'HomeView.swift').read_text()
HELPER = VIEWS / 'HomePagerState.swift'


class PagerSimulation:
    """Explicit mirror for Linux fixtures; production Swift is tested separately, if available."""
    def __init__(self, pages, selected):
        self.pages = list(pages)
        self.index = {page: i for i, page in enumerate(pages)}
        assert len(self.index) == len(pages), 'Fixture IDs must be unique'
        self.selected = selected if selected in self.index else next(iter(pages), None)
        self.position = self.pending = self.selected
        self.revision = self.serial = 0
        self.visited = {self.selected} if self.selected is not None else set()

    def neighbor(self, page):
        return (self.selected in self.index and page in self.index
                and abs(self.index[self.selected] - self.index[page]) <= 1)

    def event(self, step):
        kind = step['event']
        page = step.get('page')
        if kind == 'observe':
            if (step.get('revision', self.revision) == self.revision
                    and page in self.index and (self.pending is None or self.pending == page)):
                self.selected = self.position = page
                self.pending = None
        elif kind == 'select':
            if page in self.index and page != self.selected:
                self.selected = self.position = self.pending = page
                self.serial += 1
        elif kind == 'drag':
            self.pending = None
            self.serial += 1
        elif kind == 'finish':
            if step.get('serial', self.serial) == self.serial:
                self.pending = None
        elif kind == 'layout':
            self.serial += 1
            self.position = self.pending = self.selected
        elif kind == 'replace':
            pages = step.get('pages', [])
            if pages != self.pages:
                old_index = self.index.get(self.selected, 0)
                index = {page: i for i, page in enumerate(pages)}
                self.selected = (self.selected if self.selected in index else
                                 pages[min(old_index, len(pages) - 1)] if pages else None)
                self.pages, self.index = list(pages), index
                self.revision += 1
                self.serial += 1
                self.position = self.pending = self.selected
            self.visited.intersection_update(pages)
        else:
            raise AssertionError(f'Unknown fixture event: {kind}')
        if self.selected is not None:
            self.visited.add(self.selected)


class AlgorithmFixtureTests(unittest.TestCase):
    def test_explicit_expected_value_fixtures_simulation(self):
        cases = json.loads((FIXTURES / 'cases.json').read_text())
        events = 0
        for case in cases:
            pages = case.get('pages', [f'site:{i}' for i in range(case.get('count', 0))])
            state = PagerSimulation(pages, case.get('selected'))
            for i, step in enumerate(case['steps']):
                with self.subTest(case=case['name'], step=i, event=step['event']):
                    state.event(step)
                    expected = step['expect']
                    self.assertEqual(state.selected, expected['selected'])
                    self.assertEqual(state.position, expected['position'])
                    self.assertEqual(state.pending, expected['pending'])
                    self.assertEqual(state.revision, expected['revision'])
                    if 'neighbors' in expected:
                        self.assertEqual([p for p in state.pages if state.neighbor(p)], expected['neighbors'])
                    if 'mounted' in expected:
                        self.assertEqual([p for p in state.pages if p in state.visited or state.neighbor(p)], expected['mounted'])
                    events += 1
        print(f'PASS SIMULATION: {len(cases)} explicit fixtures / {events} events')

    def test_all_small_reorders_and_removals_simulation(self):
        checks = 0
        for order in itertools.permutations('abcd'):
            for selected in 'abcd':
                state = PagerSimulation(list('abcd'), selected)
                state.event({'event': 'replace', 'pages': list(order)})
                self.assertEqual(state.selected, selected)
                old_index = list(order).index(selected)
                remaining = [p for p in order if p != selected]
                state.event({'event': 'replace', 'pages': remaining})
                self.assertEqual(state.selected, remaining[min(old_index, len(remaining) - 1)])
                checks += 1
        print(f'PASS SIMULATION: {checks} reorder/removal combinations')

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: production Swift compilation/execution NOT RUN')
    def test_production_swift_helper_with_same_fixtures(self):
        with tempfile.TemporaryDirectory(prefix='idj-home-pager-') as tmp:
            binary = str(Path(tmp) / 'pager-tests')
            compiled = subprocess.run([shutil.which('swiftc'), '-swift-version', '5', str(HELPER), str(FIXTURES / 'main.swift'), '-o', binary], capture_output=True, text=True)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            executed = subprocess.run([binary, str(FIXTURES / 'cases.json')], capture_output=True, text=True)
            self.assertEqual(executed.returncode, 0, executed.stdout + executed.stderr)
            print(executed.stdout.strip())


class SourceContractTests(unittest.TestCase):
    def test_namespaced_ids_and_nested_target_fence(self):
        pager = HOME.split('private var pagerContent: some View {', 1)[1].split('    var body: some View {', 1)[0]
        native = pager.split('        } else {', 1)[0]
        self.assertIn('ForEach(pager.pageIDs)', native)
        self.assertRegex(native, r'pageCell\(pageID.page\)\s*//[^\n]*\n\s*\.scrollTargetLayout\(isEnabled: false\)')
        self.assertRegex(native, r'\.frame\(width: geo.size.width, height: geo.size.height\)\s*\.clipped\(\)\s*\.id\(pageID\)')
        self.assertIn('struct HomePagerPageID<Page: Hashable>: Hashable, Identifiable', HELPER.read_text())
        self.assertIn('private static func stableUnique(_ input: [Page])', HELPER.read_text())
        self.assertIn('let pages = Self.stableUnique(proposedPages)', HELPER.read_text())
        self.assertIn('let next = Self.stableUnique(proposedNext)', HELPER.read_text())
        self.assertNotIn('ForEach(sources, id: \\.key)', native)

    def test_fixed_page_and_viewport_frames_are_clipped(self):
        self.assertEqual(HOME.count('.frame(width: geo.size.width, height: geo.size.height)'), 2)
        self.assertEqual(len(re.findall(r'\.frame\(width: geo.size.width, height: geo.size.height\)\s*\.clipped\(\)', HOME)), 2)
        self.assertIn('.contentMargins(.horizontal, 0, for: .scrollContent)', HOME)
        self.assertIn('LazyHStack(spacing: 0)', HOME)

    def test_one_selected_value_and_no_feedback_scroll_command(self):
        self.assertIn('private var source: HomeSource { pager.selection ?? .discoverEmpty }', HOME)
        self.assertIn('activeSource: source', HOME)
        self.assertNotIn('@State private var source:', HOME)
        self.assertNotIn('scrollSourceKey', HOME)
        self.assertNotRegex(HOME, r'(?m)^\s*source\s*=')
        observed = HOME.split('private func receivePagePosition(', 1)[1].split('private func rememberSelection(', 1)[0]
        for forbidden in ('selectSource(', 'proxy.scrollTo', 'withAnimation', 'pager.select('):
            self.assertNotIn(forbidden, observed)
        self.assertIn('pager.accepts(id, revision: revision)', observed)
        self.assertIn('set: { receivePagePosition($0, revision: revision) }', HOME)

    def test_layout_reanchor_covers_catalog_and_both_dimensions(self):
        self.assertIn('HomePagerLayoutID(revision: revision, width: geo.size.width, height: geo.size.height)', HOME)
        self.assertIn('guard geo.size.width > 0, geo.size.height > 0', HOME)
        self.assertIn('proxy.scrollTo(target, anchor: .leading)', HOME)
        self.assertNotIn('Int(geo.size.width)', HOME)
        self.assertIn('pager.replacePages(now)', HOME)
        self.assertIn('visited.formIntersection(Set(now))', HOME)

    def test_mounting_and_membership_use_catalog_index(self):
        mounting = HOME.split('private func shouldMount(', 1)[1].split('private func pageCell(', 1)[0]
        self.assertIn('visited.contains(s) || pager.isNeighbor(s)', mounting)
        self.assertNotIn('firstIndex', mounting)
        helper = HELPER.read_text()
        self.assertIn('private var indices: [Page: Int]', helper)
        self.assertIn('expectedRevision == revision', helper)
        self.assertNotIn('firstIndex', helper)
        self.assertIn('pendingSelection == nil || pendingSelection == id.page', helper)

    def test_commands_finish_without_timer_and_can_be_interrupted(self):
        self.assertEqual(HOME.count('transaction.addAnimationCompletion(criteria: .removed)'), 2)
        self.assertIn('transaction.disablesAnimations = !adjacent || reduceMotion', HOME)
        self.assertIn('.simultaneousGesture(DragGesture().onChanged', HOME)
        self.assertIn('pager.pendingSelection != nil', HOME)
        helper = HELPER.read_text()
        self.assertIn('guard serial == commandSerial', helper)
        self.assertNotRegex(helper, r'Task.sleep|asyncAfter|Timer|DispatchQueue')


if __name__ == '__main__':
    unittest.main(verbosity=2)
