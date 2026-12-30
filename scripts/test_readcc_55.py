"""Offline Readcc 55 regressions. No fixture accesses a provider or a user library."""
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
DRAMA = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
FILM = ROOT / 'Packages/YingxiaFilmUI/Sources'
CORE = FILM / 'YingxiaFilmCore'
UI = FILM / 'YingxiaFilmUI/Upstream'


class Presentation(unittest.TestCase):
    def test_full_screen_margins_and_two_horizontal_strips(self):
        host = (ROOT / 'Modules/Features/Music/MediaHubRootView.swift').read_text()
        self.assertEqual(host.count('.contentMargins(.bottom, 0, for: .scrollContent)'), 2)
        home = (DRAMA / 'HomeComponents.swift').read_text().split('struct HomeTopChannelBar')[1].split('struct HomeFolderEditorSheet')[0]
        scope = (DRAMA / 'SearchView.swift').read_text().split('private func smartSourceStrip')[1].split('private func scopePill')[0]
        for strip, height in [(home, 44), (scope, 31)]:
            self.assertIn(f'.contentMargins(.vertical, 0, for: .scrollContent)\n            .frame(height: {height})', strip)
        self.assertIn('YMScribbleCircle()', home)
        self.assertIn('LazyHStack', home)
        self.assertIn('search.scope.picker', scope)
        self.assertIn('showSourcePicker = true', scope)

    def test_channel_field_owns_query_and_focus_outside_lazy_rows(self):
        panel = (DRAMA / 'HomeView.swift').read_text().split('private struct ChannelPanelScrollView')[1].split('private var onboardingSheet')[0]
        self.assertEqual(panel.count('home.channelPanel.search'), 1)
        self.assertLess(panel.index('home.channelPanel.search'), panel.index('ScrollView { content($query) }'))
        for token in ['@State private var query = ""', '@FocusState private var searchFocused: Bool', '.focused($searchFocused)', 'ChannelPanelScrollView(isDragging: draggingSourceRow) { query in', '.scrollDismissesKeyboard(.never)', 'content($query)', 'query.wrappedValue = ""', '.interactiveDismissDisabled()', 'ChannelPanelSearchField(text: $query)']:
            self.assertIn(token, panel)
        self.assertNotIn('DSTextField("搜索频道、片源或分组…", text: $query', panel)
        self.assertNotIn('query: $channelQuery', panel)
        self.assertNotIn('@State private var channelQuery', (DRAMA / 'HomeView.swift').read_text())

    def test_channel_filtering_is_outside_result_builder(self):
        home = (DRAMA / 'HomeView.swift').read_text()
        panel = home.split('private var channelPanel: some View {', 1)[1].split('private func channelPanelContent(', 1)[0]
        builder = panel.split('ChannelPanelScrollView(isDragging: draggingSourceRow) { query in', 1)[1].split('.onAppear {', 1)[0]
        self.assertIn('channelPanelContent(query: query, allItems: allItems, visibleItems: visibleItems)', builder)
        self.assertNotIn('func matches(', builder)
        helper = home.split('private func channelPanelContent(', 1)[1].split('private var onboardingSheet:', 1)[0]
        self.assertIn('query: Binding<String>', helper)
        self.assertIn('func matches(_ item: HomeSource) -> Bool', helper)
        self.assertIn('return LazyVStack(alignment: .leading, spacing: 14)', helper)
        self.assertLess(helper.index('func matches('), helper.index('return LazyVStack('))
        self.assertNotIn('@ViewBuilder', home.split('private func channelPanelContent(', 1)[0].split('    }')[-1])
        self.assertIn('query.wrappedValue = ""', helper)
        self.assertIn('.fullScreenCover(isPresented: $showChannels, onDismiss: channelPanelDismissed)', home)
        self.assertNotIn('.dsSheetChrome(', panel)
        self.assertNotIn('.presentationDetents(', panel)

    def test_initial_section_before_mount_and_cancel_during_restore(self):
        presenter = (FILM / 'YingxiaFilmUI/YingxiaFilmDestination.swift').read_text()
        self.assertIn('if started { RootView() }', presenter)
        self.assertLess(presenter.index('store.section ='), presenter.index('started = true'))
        self.assertIn('store.subscriptionUpdateForegroundChanged(false)', presenter)
        self.assertIn('guard !Task.isCancelled else { return }', presenter.split('await store.restoreSubscription()')[1])

    def test_home_work_and_cancellation(self):
        home = (UI / 'DiscoverView.swift').read_text()
        for expr in ['catalogActive && doubanShown', 'doubanGeneration == generation', 'window == request', 'state.warm(request)', 'model.cancelCatalog()']:
            self.assertIn(expr, home)
        trailer = (UI / 'DiscoverTrailer.swift').read_text()
        self.assertLess(trailer.index('duration.seconds > 0'), trailer.index('looper = AVPlayerLooper('))
        node = (CORE / 'EmbeddedNodeHost.swift').read_text()
        self.assertLess(node.index('try LocalSourceLibrary.localFile'), node.index('try await PluginDownloads.shared.data'))
        self.assertIn('(browsing || params["wd"] != nil)', node)
        self.assertIn('catPawOpen: site.isCatPawOpen', (UI / 'SitesView.swift').read_text())
        self.assertIn('openingFilters(for: first, catPawOpen: catPawOpen)', (CORE / 'CatalogBrowser.swift').read_text())
        self.assertNotIn('.percentEncodedQuery =', (CORE / 'Catalog.swift').read_text())

    def test_all_hero_windows(self):
        for n in range(1, 11):
            for current in range(n):
                indices = [i for i in [current, current + 1, current - 1] if i in range(n)]
                self.assertEqual(indices[0], current)
                self.assertEqual(set(indices), set(range(max(0, current - 1), min(n, current + 2))))
                self.assertLessEqual(len(indices), 3)


class FilmReentry(unittest.TestCase):
    def test_film_ui_isolated_from_producer(self):
        home = (UI / 'DiscoverView.swift').read_text()
        producer, page = home.split('/// Catalog browsing is independent', 1)
        # Feed observation must still use the detached producer. Only the separate
        # iOS carousel warmer may start its own bounded group for adjacent covers.
        observer, views = page.split('struct DiscoverView: View', 1)
        self.assertIn('private final class DiscoverModel {', observer)
        before_hero, hero = views.split('private final class DiscoverHeroState {', 1)
        before_warm, warm = hero.split('func warm(_ request: Window) async {', 1)
        warm, after_warm = warm.split('private func metadata(for item:', 1)
        self.assertNotIn('withTaskGroup(', before_hero + before_warm + after_warm)
        self.assertEqual(warm.count('withTaskGroup('), 1)
        self.assertIn('await withTaskGroup(of: Void.self)', warm)
        self.assertIn('await self.warmItem(selected, request: request)', warm)
        self.assertIn('await self.warmItem(neighbour, request: request)', warm)
        self.assertIn('let producer = Task.detached', producer)
        self.assertIn('continuation.onTermination', producer)
        self.assertIn('producer.cancel()', producer)
        self.assertNotIn('withTaskGroup(', observer)
        self.assertEqual(observer.count('FilmHomeResults.stream('), 2)
        self.assertIn('loadGeneration == generation else { break }', observer)
        self.assertIn('doubanGeneration == generation else { break }', observer)
        bridge = (UI / 'PlatformCompatibility.swift').read_text().split('// Explicit names')[0]
        self.assertIn('struct WithPerceptionTracking<Content>', bridge)
        self.assertIn('var body: Content { content }', bridge)
        self.assertNotIn('.withValue(', bridge)
        self.assertNotIn('Perception.WithPerceptionTracking', bridge)

    def test_diagnostics_lifetime(self):
        screen = (UI / 'SettingsView.swift').read_text().split('struct DiagnosticsView: View')[1].split('private extension LogLevel')[0]
        self.assertIn('.task(id: refreshID)', screen)
        self.assertIn('Button { refreshID = UUID() }', screen)
        self.assertNotIn('Task { await refresh() }', screen)
        self.assertIn('guard !Task.isCancelled', screen.split('await Diagnostics.shared.snapshot()')[1])
        about = (UI / 'LocalSettingsView.swift').read_text()
        # The 55 R2 diagnostics/export behavior remains a regression in later builds;
        # the current build's exact revision is asserted by test_readcc_56.py.
        self.assertRegex(about, r'\.accessibilityIdentifier\("film\.about\.revision\.[^"\s]+"\)')
        self.assertIn('LocalLogExportRow()', about)
        export = about.split('private struct LocalLogExportRow: View')[1].split('private struct LocalDataSettingsView')[0]
        self.assertIn('await Diagnostics.shared.export()', export)
        self.assertIn('ShareLink(item: file)', export)
        self.assertNotIn('DiagnosticsView()', export)

    @unittest.skipUnless(shutil.which('swiftc'), 'native Swift toolchain required')
    def test_production_stream_with_tasklocal_and_cancellation(self):
        home = (UI / 'DiscoverView.swift').read_text()
        stream = home[home.index('private enum FilmHomeResults'):home.index('/// Catalog browsing is independent')]
        harness = r'''
import Foundation
PRODUCTION_STREAM

actor Counter {
    var running = 0
    var peak = 0
    var cancelled = 0
    var gate = false
    func start() { running += 1; peak = max(peak, running) }
    func end(_ stopped: Bool) { running -= 1; if stopped { cancelled += 1 } }
    func unlock() { gate = true }
}
@main struct Check {
    @TaskLocal static var tracking: Bool = false
    @MainActor static func main() async {
        let probe = Counter()
        let results = FilmHomeResults.stream(Array(0..<19), limit: 6) { index in
            await probe.start()
            if index == 0 {
                while !(await probe.gate) && !Task.isCancelled { await Task.yield() }
            }
            await probe.end(Task.isCancelled)
            return index
        }
        var received: [Int] = []
        for await value in results {
            $tracking.withValue(true) {
                precondition(tracking)
                received.append(value)
            }
            precondition(!tracking)
            if received.count == 1 { precondition(value != 0); await probe.unlock() }
        }
        let peak = await probe.peak
        precondition(peak <= 6 && received.sorted() == Array(0..<19))
        let old = Task { @MainActor in
            let pages = FilmHomeResults.stream([1, 2, 3], limit: 1) { index in
                await probe.start()
                do { try await Task.sleep(for: .seconds(30)) } catch { }
                await probe.end(Task.isCancelled)
                return index
            }
            for await _ in pages { preconditionFailure("late result") }
        }
        while await probe.running == 0 { await Task.yield() }
        old.cancel()
        await old.value
        let fresh = FilmHomeResults.stream([42], limit: 3) { value in value }
        var next = [Int]()
        for await value in fresh { next.append(value) }
        precondition(next == [42])
        while await probe.cancelled == 0 { await Task.yield() }
        print("FILM_REENTRY_STREAM_PASS")
    }
}
'''.replace('PRODUCTION_STREAM', stream)
        with tempfile.TemporaryDirectory() as tmp:
            source = pathlib.Path(tmp) / 'check.swift'
            source.write_text(harness)
            binary = source.with_suffix('')
            subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library', source, '-o', binary], check=True, timeout=120)
            subprocess.run([binary], check=True, timeout=15)


class FoundationFixtures(unittest.TestCase):
    @unittest.skipUnless(shutil.which('swiftc'), 'native Swift toolchain required')
    def test_poster_and_year_boundary(self):
        # Compile slices of production code using only Foundation and local data.
        text = (CORE / 'Catalog.swift').read_text()
        poster = text[text.index('        var transportHeaders'):text.index('        let artwork = endpoint')]
        clean = text[text.index('        posterHeaders = headers.filter'):text.index('        remarks = HTMLText.plain')]
        text = (CORE / 'DoubanCatalog.swift').read_text()
        year = text[text.index('    static func nearbyYears'):text.index('    public static func match(')]
        source = r'''
import Foundation
enum Catalog {
YEAR
    static func parse(_ address: String?) -> (String?, [String:String]) {
POSTER
        let posterHeaders: [String: String]
        let headers = transportHeaders
CLEAN
        return (endpoint, posterHeaders)
    }
}
let base = "https://example.invalid/poster"
for suffix in ["bad%ZZ", "a%", "%00", "%0A", "%0d%0a", "%FF"] {
    let result = Catalog.parse(base + "|Broken=" + suffix + "&X-Valid=ok")
    precondition(result.0 == base && result.1 == ["X-Valid":"ok"])
}
let mixed = Catalog.parse(base + "|User-Agent=Mobile (phone)&X-Test=a%20b=c&Bad Key=1&X-Other=中文")
precondition(mixed.0 == base && mixed.1 == ["User-Agent":"Mobile (phone)", "X-Test":"a b=c", "X-Other":"中文"])
precondition(Catalog.parse(nil).0 == nil && Catalog.parse(base).1.isEmpty)
precondition(Catalog.nearbyYears(2025, 2026) && Catalog.nearbyYears(2026, 2026))
precondition(!Catalog.nearbyYears(2023, 2026) && !Catalog.nearbyYears(Int.min, Int.max))
precondition(!Catalog.nearbyYears(Int.min, 0) && !Catalog.nearbyYears(Int.max, -1))
'''.replace('POSTER', poster).replace('CLEAN', clean).replace('YEAR', year)
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / 'main.swift'
            path.write_text(source)
            binary = path.with_suffix('')
            subprocess.run(['swiftc', path, '-o', binary], check=True, timeout=90)
            subprocess.run([binary], check=True, timeout=10)


if __name__ == '__main__':
    unittest.main()
