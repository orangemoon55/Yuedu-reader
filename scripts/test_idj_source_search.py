"""Offline IDJ search regression. Runtime test compiles the REAL coordinator.
Run: python3 scripts/test_idj_source_search.py -v
Swift runtime tests are honestly skipped when swiftc is not installed.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV'

class SourceSearch(unittest.TestCase):
    def test_all_enabled_repositories_and_search_capabilities(self):
        gate = (BASE / 'Library/SourceGate.swift').read_text().split('var allSearchSources:')[1].split('var showAdultChannels')[0]
        self.assertIn('supportsCapability(id, "search")', gate)
        self.assertIn('for repo in tvbox.repos', gate)
        self.assertIn('visibleSites(repo, adult: unlocked)', gate)
        self.assertIn('ref.site.searchable && repo.block(ref.site.kind) == nil', gate)
        self.assertNotIn('activeRepo', gate)
        self.assertNotIn('.prefix(', gate)

    def test_both_paths_use_same_pager_and_do_not_clip_sources(self):
        view = (BASE / 'Views/SearchView.swift').read_text()
        switch = (BASE / 'Views/DramaDetailView.swift').read_text().split('private struct DetailSourceSwitchSheet:')[1].split('/// Borderless')[0]
        for source in [view, switch]:
            self.assertIn('SearchSourcePager()', source)
            self.assertIn('DramaSourceSearchProvider.fetch', source)
            self.assertNotIn('AppLogger', source)
        self.assertNotIn('prefix(12)', switch)
        self.assertNotIn('prefix(24)', switch)
        self.assertIn('search.loadMore()', switch)
        self.assertIn('search.cancel()', switch)
        self.assertIn('search.failureCount', switch)
        targets = view.split('private func searchTargets(')[1].split('private func stopSearches')[0]
        self.assertNotIn('.prefix(', targets)
        self.assertIn('all.contains(source) ? [source] : []', targets)
        self.assertIn('gate.isFolderUnlocked', targets)
        self.assertIn('multiPager.clear()', view)

    def test_statistics_and_cancellation_have_one_owner(self):
        pager = (BASE / 'Views/SearchSourcePager.swift').read_text()
        self.assertIn('let queryState = state', pager)
        self.assertIn('self.token == active', pager)
        self.assertIn('worker?.cancel()', pager)
        self.assertNotIn('maximumItems', pager)
        self.assertNotIn('failureCount +=', pager)
        self.assertNotIn('self.results.count', pager)

    def test_compile_risks_and_call_local_cancellation(self):
        coordinator = (BASE / 'Views/DramaSourceSearchCoordinator.swift').read_text()
        fixture = (ROOT / 'scripts/fixtures/idj_search_coordinator_harness.swift').read_text()
        runtime = (BASE / 'Plugins/PluginRuntime.swift').read_text().split('func call(_ fn:')[1].split('/// Tests:')[0]
        self.assertNotIn('func launch(', coordinator)
        self.assertIn('run(state: looping, fetch:', fixture)
        self.assertIn('withTaskCancellationHandler', runtime)
        self.assertIn('guard !call.isCancelled else { return }', runtime)
        self.assertIn('onCancel: { call.cancel() }', runtime)
        self.assertNotIn('idj_interrupt(', runtime)
        self.assertNotIn('net.cancel()', runtime)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: Swift syntax parse NOT RUN locally')
    def test_swift_parse(self):
        files = ['Library/SourceGate.swift', 'Views/SearchView.swift', 'Views/DramaDetailView.swift',
                 'Views/Pager.swift', 'Views/DramaSourceSearchCoordinator.swift', 'Views/SearchSourcePager.swift',
                 'Views/DramaSourceSearchProvider.swift', 'Plugins/PluginRuntime.swift', 'Plugins/PluginCallContinuation.swift']
        parsed = subprocess.run(['swiftc', '-frontend', '-parse'] + [str(BASE / f) for f in files], capture_output=True, text=True, timeout=90)
        self.assertEqual(parsed.returncode, 0, parsed.stderr)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: production Swift runtime NOT RUN locally; required on Swift CI')
    def test_production_coordinator_runtime(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / 'check'
            command = ['swiftc', '-swift-version', '5', '-parse-as-library', str(BASE / 'Views/DramaSourceSearchCoordinator.swift'), str(ROOT / 'scripts/fixtures/idj_search_coordinator_harness.swift'), '-o', str(output)]
            compiled = subprocess.run(command, capture_output=True, text=True, timeout=120)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            run = subprocess.run([str(output)], capture_output=True, text=True, timeout=20)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertIn('Production coordinator:', run.stdout)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: plugin call cancellation runtime NOT RUN locally')
    def test_production_call_cancellation_runtime(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / 'check'
            command = ['swiftc', '-swift-version', '5', '-parse-as-library', str(BASE / 'Plugins/PluginCallContinuation.swift'), str(ROOT / 'scripts/fixtures/idj_plugin_call_cancellation.swift'), '-o', str(output)]
            compiled = subprocess.run(command, capture_output=True, text=True, timeout=120)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            run = subprocess.run([str(output)], capture_output=True, text=True, timeout=20)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertIn('shared playback isolation passed', run.stdout)

if __name__ == '__main__':
    unittest.main()
