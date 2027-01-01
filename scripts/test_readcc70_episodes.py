"""ReadCC 70: source checks plus a standalone Swift replay (no live network)."""
import shutil, subprocess, tempfile, unittest
from pathlib import Path
from test_film_metadata_safety import CORE, UI, declaration
from test_tmdb_recovery import fixture


def read(name): return (UI / (name + '.swift')).read_text()


recovery = read('FilmTitleDestination')
picker = read('FilmTitlePicker')
rail = read('FilmSeasonRail')
queue = read('CompactPlayerQueuePanel')
bridge = read('FilmPlaybackBridge')
sites = read('SitesView')
fill = (CORE / 'TMDBEpisodeFill.swift').read_text()


def swift_replay():
    return '\n'.join([fixture().split('\nlet decoder = JSONDecoder()', 1)[0],
        (CORE / 'LocalDetailEpisodeNumbers.swift').read_text(), read('LocalCatalogDetailRules'),
        declaration((CORE / 'TMDBMatch.swift').read_text(), 'public extension TMDBMatch.Details {'),
        'extension TMDBMatch { static let language = "zh-CN"', declaration(fill, 'static func mergeEpisodeGaps('), '}',
        'extension TMDBCatalog {', declaration((CORE / 'TMDBCatalog.swift').read_text(), 'public enum Feed:'), '}',
        'enum FilmSearchRecovery {', declaration(recovery, 'static func feed('), declaration(recovery, 'static func reference('), '}',
        'enum TMDBServiceSettings { static let identity = "builtin" }',
        'struct MediaMetadataHint { let id:Int; let mediaType: TMDBMatch.MediaType; let season:Int? }',
        'struct Episode { typealias ID = String; let id:String; let name:String; let flag:String }',
        declaration(bridge, 'struct FilmSeasonPreview {'), r'''
let ref = FilmSearchRecovery.reference("TV:123")!
precondition(ref.0 == .tv && ref.1 == 123)
precondition(FilmSearchRecovery.feed("示例", kind: .tv) == .chinese)
precondition(FilmSearchRecovery.feed("Series", kind: .tv) == .television)
precondition(FilmSearchRecovery.feed("电影", kind: .movie) == .movies)
for s in ["tv:0", "tv:1:2", "tv:-1", "123", "tv:", "file:1", "tv:999999999999999999999999", "https://example.com"] {
    precondition(FilmSearchRecovery.reference(s) == nil)
}
let primary = #"{"mediaType":"tv","id":87,"name":"示例","seasons":[{"number":1,"name":"一","episodeCount":3}],"season":{"number":1,"episodes":[{"number":1,"name":"A","airDate":"2026-12-01"},{"number":2,"name":"B","overview":"原文","still":"https://image.tmdb.org/t/p/w300/a.jpg"},{"number":3,"name":"C"}]}}"#
let other = #"{"mediaType":"tv","id":87,"name":"另译","season":{"number":1,"episodes":[{"number":3,"still":"https://example.com/t/p/w300/i.jpg"},{"number":2,"overview":"不应用"},{"number":1,"name":"其他","overview":"劇情","still":"https://images.tmdb.org/t/p/w300/b.jpg","airDate":"2026-12-01"}]}}"#
func data(_ text: String) -> TMDBMatch.Details { try! JSONDecoder().decode(TMDBMatch.Details.self, from: Data(text.utf8)) }
let work = data(primary)
let patches = TMDBMatch.mergeEpisodeGaps(work, data(other))
precondition(patches.count == 1 && patches[1]?.overview == "剧情" && patches[1]?.name == "A" && patches[1]?.still != nil)
for (needle, sub) in [("87", "88"), ("tv", "movie"), ("2026-12-01", "2026-12-02"), (#""number":1,"episodes""#, #""number":2,"episodes""#), (#""number":3"#, #""number":1"#)] {
    let mismatch = data(other.replacingOccurrences(of: needle, with: sub))
    precondition(TMDBMatch.mergeEpisodeGaps(work, mismatch).isEmpty)
}
let p = FilmSeasonPreview(scope: "builtin|zh-CN", work: work, revision: 2, patches: patches)
precondition(p.matches(MediaMetadataHint(id:87,mediaType:.tv,season:1)))
precondition(!p.matches(MediaMetadataHint(id:87,mediaType:.tv,season:2)))
let files = ["第2集", "S02E01", "第1集", "预告第1集", "未编号"].enumerated().map { Episode(id:String($0.offset),name:$0.element,flag:"A") }
let mapped = p.entries(files,flag:"A",title:"示例")
precondition(mapped.count == 2 && mapped["0"]?.overview == "原文" && mapped["2"]?.overview == "剧情")
precondition(p.entries(files,flag:"A",title:"示例 第2季").isEmpty)
precondition(p.entries(files,flag:"B",title:"示例").isEmpty)
'''])


class Episodes70(unittest.TestCase):
    def test_chart_missing_endpoints_do_not_become_fuzzy_matches(self):
        fallback = recovery.split('guard let chart = douban',1)[1].split('rows = try await',1)[0]
        for token in ['"HTTP 404", "HTTP 405"','service == "builtin"','title == term',
                      'TMDBCatalog.page(chartFeed, page: 1','try check()', 'page.page == 1',
                      'DoubanCatalog.catalogMatches(chart, in: page.items + shelf)', 'return (nil, options)']:
            self.assertIn(token, fallback)
        self.assertNotIn('286160', recovery + fill + picker)
        self.assertIn('if !fallback.complete { return (nil, fallback.rows) }', recovery)
        self.assertIn('if let (kind, number) = FilmSearchRecovery.reference(name)', picker)
        self.assertIn('work.id == number, work.mediaType == kind', picker)
        self.assertNotIn('choose(rows', picker)
        self.assertIn('service == "builtin", TMDBCatalog.canRecoverTitleSearch(error)', picker)
        self.assertNotIn('目录接口暂不可用', read('FilmTextResults'))

    def test_preview_only_after_validated_publish(self):
        self.assertLess(rail.index('result.id == item.id'), rail.index('install(value, from: result)'))
        self.assertLess(rail.index('install(value, from: result)'),rail.index('await supplement(result,'))
        self.assertIn('!Task.isCancelled, request == input',rail)
        self.assertIn('preview.revision == filmEpisodeRevision, preview.matches(metadataHint)',sites)
        self.assertEqual(sites.count('store.playbackCatalog?.preview = verifiedPreview'),2)
        self.assertIn('kept.scope == context.id, kept.preview?.current == true',read('Store'))
        self.assertIn('let source = PosterPresentation.matchSourceIdentity(origin: catalog.client.origin',queue)
        self.assertIn('preview.entries(episodes, flag: flag, title: catalog.video.name)',queue)
        self.assertIn('let metadata = preview?.entries(items, flag: activeFlag',sites)
        self.assertNotIn('TMDBMatchStore.shared.choose', bridge)

    def test_supplement_scope_and_number_guards(self):
        for token in ['original.id == alternative.id', 'left.number == right.number', 'rows.count == 1',
                      'other.count == 1', 'first != second', 'url.scheme == "https"','url.query == nil',
                      'name: a.name', 'if still == nil', 'retry: false', 'timeoutInterval: 7']:
            self.assertIn(token, fill)
        self.assertEqual(fill.count('TMDBServiceSettings.load().custom == nil'),2)
        self.assertNotIn('original.overview', fill)
        self.assertNotIn('headers:',fill)
        self.assertIn('preview.work.season?.number == input.season',rail)
        self.assertIn('identity == lookupIdentity, lookup.details == work',queue)

    def test_card_presentation_does_not_change_source(self):
        self.assertIn('let strip = panel == .episodes && geometry.size.width > geometry.size.height',read('MobilePlayer'))
        self.assertIn('LazyHStack(alignment: .top',queue)
        self.assertIn('player.queue.rail',queue)
        self.assertIn('store.selectEpisode(episode, from: playing)',queue)
        for file in (queue, read('LocalCatalogEpisodes'),rail):
            self.assertIn('FilmEpisodeSummary(info:',file)
            self.assertIn('16.0 / 9.0',file)
        self.assertIn('if loadedURL == primary, let loaded',read('LocalCatalogEpisodes'))
        self.assertIn('if !overview.isEmpty',read('LocalCatalogEpisodes'))
        self.assertIn('播出日期',read('LocalCatalogEpisodes'))
        self.assertIn('guard evidence.isEmpty ? single',bridge)

    def test_native_fixture_composition(self):
        source = swift_replay()
        self.assertIn('let patches = TMDBMatch.mergeEpisodeGaps',source)
        self.assertIn('func entries(_ items:',source)
        self.assertIn('static func reference(_ input:',source)

    @unittest.skipUnless(shutil.which('swiftc'), 'native Swift unavailable; merge and mapping not executed')
    def test_native(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'main.swift'; path.write_text(swift_replay())
            exe = Path(tmp) / 'fixture'
            subprocess.run(['swiftc',str(path),'-o',str(exe)],check=True)
            subprocess.run([str(exe)],check=True)
