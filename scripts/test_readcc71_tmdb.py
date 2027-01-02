#!/usr/bin/env python3
"""ReadCC 71 TMDB-only offline contracts; native replay SKIPS without swiftc.
No Python clone is presented as execution of the Swift implementation.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from test_film_metadata_safety import CORE, UI, declaration as basic_declaration
from test_tmdb_recovery import fixture


def declaration(text, marker):
    """Use the real body, skipping default-closure braces in a function signature."""
    if marker != 'static func first<':
        return basic_declaration(text, marker)
    start = text.index(marker)
    body = text.index('async throws -> Value {', start)
    opening = text.index('{', body)
    depth, cursor = 1, opening + 1
    while depth:
        depth += (text[cursor] == '{') - (text[cursor] == '}')
        cursor += 1
    return text[start:cursor]


def core(name):
    return (CORE / (name + '.swift')).read_text()


def ui(name):
    return (UI / (name + '.swift')).read_text()


TITLE = ui('FilmTitleDestination')
RACE = ui('FilmPeoplePool')
MATCH = core('TMDBMatch')
SETTINGS = core('TMDBServiceSettings')
CHART = declaration(TITLE, 'static func chart(')


def swift_replay():
    """Extract production matching, recovery, race and service gate, no URLSession."""
    return '\n'.join([
        fixture().split('\nlet decoder = JSONDecoder()', 1)[0],
        ui('FilmTitlePolicy'),
        'extension TMDBCatalog {', declaration(core('TMDBCatalog'), 'public struct Page:'),
        declaration(core('TMDBPeopleLanding'), 'public static func canRecoverTitleSearch('), '}',
        'extension TMDBMatch {', declaration(MATCH, 'public struct Failure:'),
        declaration(MATCH, 'static func transient('), declaration(MATCH, 'static func canUseAlternateRequest('), '}',
        'struct TMDBServiceSettings { let serviceIdentity: String',
        'nonisolated(unsafe) static var selected = "builtin"',
        'static func load() -> Self { Self(serviceIdentity: selected) }',
        declaration(SETTINGS, 'static func load(expectedService:'), '}',
        'enum FilmSearchRecovery {', declaration(TITLE, 'static func missingRoute('), CHART, '}',
        'enum FilmCatalogRace {', declaration(RACE, 'private enum Reply<'),
        declaration(RACE, 'static func first<'), '}',
        r'''
func row(_ id: Int, _ name: String = "美顺与长生", _ year: Int? = 2026,
         _ kind: TMDBMatch.MediaType = .tv) -> TMDBCatalog.Item {
    TMDBCatalog.Item(id:id,mediaType:kind,name:name,originalName:"",year:year,
        overview:"",poster:nil,backdrop:nil,rating:nil,genreIDs:[])
}
func page(_ rows: [TMDBCatalog.Item], _ number: Int = 1) -> TMDBCatalog.Page {
    TMDBCatalog.Page(items:rows,page:number,totalPages:99)
}
func chart(_ year: Int? = 2026) -> DoubanCatalog.Item {
    DoubanCatalog.Item(id:"chart-source-not-tmdb",title:"美顺与长生",year:year,
        rating:nil,cover:nil,mediaType:.tv)
}
func http(_ code: Int) -> TMDBMatch.Failure { .init(code:"http",message:"HTTP \(code)") }
// An independent actor proves recovery inherits its caller, not just MainActor.
actor RecoveryProbe {
    private var calls = [String]()
    func run() async throws {
        let result = try await FilmSearchRecovery.chart(chart(), error:http(404), shelf:[], check:{
            self.assertIsolated()
        }, firstPage:{
            self.assertIsolated(); self.calls.append("page"); return page([])
        }, localized:{
            self.assertIsolated(); self.calls.append("localized"); return [row(76)]
        })
        precondition(result.0?.id == 76 && calls == ["page", "localized"])
    }
}
@main struct Replay {
    static func main() async throws {
        var calls = [String]()
        let a = try await FilmSearchRecovery.chart(chart(), error:http(404), shelf:[], check:{
            MainActor.assertIsolated()
        }, firstPage:{
            MainActor.assertIsolated(); calls.append("page"); return page([row(71)])
        }, localized:{ calls.append("localized"); return [] })
        precondition(a.0?.id == 71 && calls == ["page"])
        calls = []
        let b = try await FilmSearchRecovery.chart(chart(), error:http(405), shelf:[], check:{}, firstPage:{
            calls.append("page"); return page([])
        }, localized:{ calls.append("localized"); return [row(72)] })
        precondition(b.0?.id == 72 && calls == ["page","localized"])
        let tie = try await FilmSearchRecovery.chart(chart(),error:http(404),shelf:[],check:{},
            firstPage:{ page([row(1),row(2)]) },localized:{ preconditionFailure("tie must stay manual") })
        precondition(tie.0 == nil && tie.1.count == 2)
        let duplicate = try await FilmSearchRecovery.chart(chart(),error:http(404),shelf:[],check:{},
            firstPage:{ page([row(1),row(1)]) },localized:{ [] })
        precondition(duplicate.0?.id == 1)
        let missingYear = try await FilmSearchRecovery.chart(chart(nil),error:http(404),shelf:[],check:{},
            firstPage:{ page([row(1)]) },localized:{ [] })
        precondition(missingYear.0 == nil && missingYear.1.count == 1)
        let wrongYear = try await FilmSearchRecovery.chart(chart(),error:http(404),shelf:[],check:{},
            firstPage:{ page([row(1,"美顺与长生",2025)]) },localized:{ throw http(404) })
        precondition(wrongYear.0 == nil && wrongYear.1.count == 1)
        let afterPageFailure = try await FilmSearchRecovery.chart(chart(),error:http(404),shelf:[],check:{},
            firstPage:{ throw http(405) },localized:{ [row(73)] })
        precondition(afterPageFailure.0?.id == 73)
        let wrongPage = try await FilmSearchRecovery.chart(chart(),error:http(404),shelf:[],check:{},
            firstPage:{ page([row(74)],2) },localized:{ [row(75)] })
        precondition(wrongPage.0?.id == 75)
        for code in [401,403,429] {
            do {
                _ = try await FilmSearchRecovery.chart(chart(),error:http(code),shelf:[],check:{},
                    firstPage:{ preconditionFailure("must not call public page") },localized:{ [] })
                preconditionFailure("must reject non-recoverable status")
            } catch { precondition((error as? TMDBMatch.Failure) == http(code)) }
        }
        do {
            _ = try await FilmSearchRecovery.chart(chart(),error:http(404),shelf:[],check:{},
                firstPage:{ page([row(1,"美顺与长生",2025)]) },localized:{ throw CancellationError() })
            preconditionFailure("must not swallow cancellation")
        } catch { precondition(error is CancellationError) }
''', REPLAY_TAIL])

REPLAY_TAIL = r'''
        try await RecoveryProbe().run()
        // A genuinely nonisolated caller must also retain the nil isolation path.
        try await Task.detached {
            let value = try await FilmSearchRecovery.chart(chart(), error:http(404), shelf:[],
                check:{ precondition(#isolation == nil) }, firstPage:{ page([row(77)]) }, localized:{ [] })
            precondition(value.0?.id == 77)
        }.value
        for reversed in [false,true] {
            do {
                let _: [TMDBCatalog.Item] = try await FilmCatalogRace.first(delay:0,primary:{
                    if reversed { return [row(80,"unrelated")] }; throw http(404)
                },alternate:{
                    if reversed { throw http(404) }; return [row(80,"unrelated")]
                },hasRows:{ !$0.isEmpty },preferFailure:FilmSearchRecovery.missingRoute,
                    useful:{ $0.contains { $0.name == "美顺与长生" } },combine:{ $0 + $1 })
                preconditionFailure("unrelated partial must not mask missing route")
            } catch { precondition(FilmSearchRecovery.missingRoute(error)) }
        }
        let exact = try await FilmCatalogRace.first(delay:0,primary:{ [row(81)] },
            alternate:{ throw http(404) },hasRows:{ !$0.isEmpty },preferFailure:FilmSearchRecovery.missingRoute,
            useful:{ !$0.isEmpty },combine:{ $0 + $1 })
        precondition(exact.first?.id == 81)
        let defaultPartial = try await FilmCatalogRace.first(delay:0,primary:{ [row(82,"other")] },
            alternate:{ throw http(404) },hasRows:{ !$0.isEmpty },useful:{ _ in false },combine:{ $0 + $1 })
        precondition(defaultPartial.first?.id == 82)
        _ = try TMDBServiceSettings.load(expectedService:"builtin")
        TMDBServiceSettings.selected = "custom-A"
        do {
            _ = try TMDBServiceSettings.load(expectedService:"builtin")
            preconditionFailure("old built-in request must not dispatch to custom")
        } catch { precondition(error is CancellationError) }
        _ = try TMDBServiceSettings.load(expectedService:"custom-A")
        TMDBServiceSettings.selected = "custom-B"
        do {
            _ = try TMDBServiceSettings.load(expectedService:"custom-A")
            preconditionFailure("old custom request must not dispatch to another custom")
        } catch { precondition(error is CancellationError) }
        _ = try TMDBServiceSettings.load(expectedService:nil)
        print("TMDB71 real Swift recovery/race/service-gate replay passed")
    }
}
'''


class TMDB71(unittest.TestCase):
    def test_single_snapshot_dispatch_contract(self):
        gate = declaration(SETTINGS, 'static func load(expectedService:')
        self.assertEqual(gate.count('let settings = load()'), 1)
        self.assertIn('expectedService != settings.serviceIdentity', gate)
        self.assertIn('throw CancellationError()', gate)
        for source, marker in [(MATCH, 'public static func details('),
                               (MATCH, 'public static func search('),
                               (core('TMDBCatalog'), 'public static func page('),
                               (core('TMDBCatalogSearch'), 'public static func search(')]:
            method = declaration(source, marker)
            self.assertIn('expectedService: String? = nil', method)
            self.assertLess(method.index('load(expectedService: expectedService)'), method.index('settings.custom'))
            # A later live-settings read may guard cache publication, never choose
            # the request provider a second time. Dispatch uses one snapshot.
            dispatch = method.split('// The hero and detail screen', 1)[0]
            self.assertNotIn('if let custom = TMDBServiceSettings.load().custom', method)
            self.assertEqual(dispatch.count('if let custom = settings.custom'), 1)

    def test_chart_is_builtin_original_title_and_missing_route_only(self):
        catch = TITLE.split('guard let chart = douban', 1)[1].split('} else {', 1)[0]
        for token in ['FilmSearchRecovery.missingRoute(error)', 'service == "builtin"', 'title == term',
                      'refresh: true, expectedService: service', 'alternateChartTitles(title, service: service']:
            self.assertIn(token, catch)
        missing = declaration(TITLE, 'static func missingRoute(')
        self.assertIn('["HTTP 404", "HTTP 405"]', missing)
        self.assertNotIn('HTTP 429', missing)

    def test_recovery_bounded_first_page_then_localized(self):
        # Swift 6 must not send caller-isolated, non-Sendable closures to the
        # generic executor; nor should recovery force every caller to MainActor.
        signature = CHART.split('async throws\n        ->', 1)[0]
        self.assertIn('isolation: isolated (any Actor)? = #isolation,', signature)
        for forbidden in ['@MainActor', '@Sendable', '@unchecked', 'nonisolated(unsafe)']:
            self.assertNotIn(forbidden, CHART)
        replay = swift_replay()
        for token in ['MainActor.assertIsolated()', 'actor RecoveryProbe', 'self.assertIsolated()',
                      'try await RecoveryProbe().run()', 'try await Task.detached', '#isolation == nil']:
            self.assertIn(token, replay)
        self.assertEqual(CHART.count('try await firstPage()'), 1)
        self.assertEqual(CHART.count('try await localized()'), 1)
        self.assertLess(CHART.index('try await firstPage()'), CHART.index('try await localized()'))
        self.assertIn('guard page.page == 1', CHART)
        self.assertNotIn('totalPages', CHART)
        self.assertNotIn('Task {', CHART)
        self.assertGreaterEqual(CHART.count('try check()'), 5)

    def test_localized_request_never_escapes_service(self):
        code = declaration(MATCH, 'public static func alternateChartTitles(')
        self.assertEqual(code.count('service == TMDBServiceSettings.identity'), 2)
        for token in ['service == "builtin"', 'title.count <= 200', 'language: "zh-TW"', 'retry: false']:
            self.assertIn(token, code)
        self.assertNotIn('CustomTMDBService', code)

    def test_race_preferred_failure_not_masked_by_irrelevant_partial(self):
        code = declaration(RACE, 'static func first<')
        self.assertIn('if fault == nil || preferFailure(error)', code)
        self.assertLess(code.index('if let fault, preferFailure(fault) { throw fault }'),
                        code.index('if let partial, fault == nil || hasRows(partial)'))
        self.assertLess(code.index('if useful(value)'), code.index('if let fault, preferFailure(fault)'))
        self.assertIn('preferFailure: @escaping @Sendable (Error) -> Bool = { _ in false }', code)
        self.assertIn('defer { group.cancelAll() }', code)

    def test_candidates_preserved_without_promoting_or_swallowing_cancel(self):
        localized = CHART.split('others = try await localized()', 1)[1]
        self.assertIn('try check()', localized)
        self.assertIn('guard TMDBCatalog.canRecoverTitleSearch(error), !options.isEmpty else { throw error }', localized)
        self.assertIn('return (nil, options)', localized)
        self.assertIn('hits.count == 1 ? hits.first : nil', CHART)
        self.assertIn('DoubanCatalog.catalogMatches(chart, in: page.items + shelf)', CHART)
        self.assertIn('DoubanCatalog.catalogMatches(chart, in: others + shelf)', CHART)

    def test_douban_proof_still_exact_year_kind_title_unique(self):
        matching = declaration(core('DoubanCatalog'), 'private static func matching<')
        for token in ['guard let year = item.year', 'type == item.mediaType', 'candidateYear == year',
                      'normalized(name) == key || original.map(normalized) == key', 'seen.insert(id).inserted']:
            self.assertIn(token, matching)
        self.assertIn('douban.map { DoubanCatalog.catalogMatches($0, in: rows) }', TITLE)
        self.assertIn('if let item = douban {', TITLE)
        self.assertNotIn('美顺与长生', TITLE + MATCH + core('DoubanCatalog'))

    def test_stale_shelf_and_auto_identity_scope(self):
        self.assertIn('(knownScope == scope ? known : [])', TITLE)
        self.assertIn('titleSnapshot(scope: scope)', TITLE)
        self.assertIn('knownScope: model.serviceIdentity', ui('DiscoverView'))
        identity = ui('FilmDetailIdentity')
        for token in ['service, language, source, title, year.map', 'kind?.rawValue', 'season.map',
                      'revision == MediaCache.shared.revision', 'service == TMDBServiceSettings.identity',
                      'ttl: 7 * 86400, ticket: ticket']:
            self.assertIn(token, identity)
        self.assertIn('identity == "builtin" ? key : identity + "|" + key', MATCH)

    def test_refresh_bypasses_only_automatic_mapping(self):
        resolve = declaration(TITLE, 'private func resolve()')
        self.assertIn('let mayMatch = !denied && preferred == nil', resolve)
        self.assertIn('if mayMatch, !refresh, douban == nil || year != nil, let lookupKey', resolve)
        self.assertLess(resolve.index('TMDBMatchStore.shared.choice(for:'), resolve.index('if mayMatch, !refresh'))
        self.assertIn('refresh = force; automatic = false; pendingSave = nil', TITLE)
        detail = ui('DiscoverDetailView')
        self.assertIn('refresh: loadKey.retry > 0 || listing?.refresh == true', detail)
        self.assertIn('if model.missingWork, let listing, listing.automatic', detail)
        self.assertIn('Button("重新匹配 TMDB", action: listing.retry)', detail)
        self.assertIn('refresh: refresh, expectedService: service', detail)
        self.assertNotIn('TMDBMatchStore.shared.choose', declaration(TITLE, 'private func restart('))

    def test_write_waits_for_verified_detail_of_same_generation(self):
        detail = declaration(ui('DiscoverDetailView'), 'func load(_ item: TMDBCatalog.Item')
        self.assertLess(detail.index('guard value.id == item.id, value.mediaType == item.mediaType'),
                        detail.index('await validated?(item)'))
        save = declaration(TITLE, 'private func saveValidated(')
        for token in ['generation == attempt', 'automatic', 'match?.key == item.key',
                      'pendingSave.identity.key == identity?.key', 'ticket: pendingSave.ticket']:
            self.assertIn(token, save)
        self.assertNotIn('lookupKey.save(', declaration(TITLE, 'private func resolve()'))
        self.assertIn('validated: ((TMDBCatalog.Item) async -> Void)? = nil', detail)
        self.assertEqual(TITLE.count('FilmDetailListing('), 1)

    def test_refresh_transport_is_uncached_and_bounded(self):
        get = declaration(MATCH, 'static func get<T: Decodable>')
        for token in ['if searching || detailing', '.reloadIgnoringLocalCacheData',
                      '"no-cache"', 'removeCachedResponse(for: request)', 'attempt == 0, transient(error)',
                      'if attempt > 0, TMDBServiceSettings.load().custom != nil', '12 * 1024 * 1024']:
            self.assertIn(token, get)
        details = declaration(MATCH, 'public static func details(')
        self.assertIn('if !refresh, let data = cache.data(', details)
        page = declaration(core('TMDBCatalog'), 'static func builtinPage(')
        self.assertIn('refresh ? .reloadIgnoringLocalCacheData', page)
        self.assertIn('removeCachedResponse(for: request)', page)

    def test_picker_guards_service_on_lookup_and_explicit_choice(self):
        picker = ui('FilmTitlePicker')
        self.assertIn('!busy, service == TMDBServiceSettings.identity, candidate.id > 0', picker)
        self.assertIn('refresh: true, expectedService: service', picker)
        self.assertIn('TMDBMatch.search(name, expectedService: service)', picker)
        self.assertIn('work.id == number, work.mediaType == kind', picker)

    def test_native_fixture_extracts_actual_changed_declarations(self):
        source = swift_replay()
        for token in [CHART, declaration(RACE, 'static func first<'),
                      declaration(SETTINGS, 'static func load(expectedService:'),
                      'unrelated partial must not mask missing route', 'must not swallow cancellation',
                      'old custom request must not dispatch to another custom']:
            self.assertIn(token, source)
        self.assertNotIn('URLSession', source)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: real Swift recovery/race/service gate NOT executed')
    def test_native_replay(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / 'main.swift'
            src.write_text(swift_replay())
            binary = Path(tmp) / 'tmdb71'
            subprocess.run(['swiftc', '-swift-version', '6', '-parse-as-library', str(src), '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True, timeout=30)


if __name__ == '__main__':
    unittest.main(verbosity=2)
