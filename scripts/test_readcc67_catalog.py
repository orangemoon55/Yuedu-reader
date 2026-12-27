"""ReadCC 67: real Swift identity/filter fixture, plus wiring contracts. Not device evidence."""
from pathlib import Path
import shutil, subprocess, tempfile, unittest
from test_readcc66_search import CORE, UI, VIEW, MOBILE, CARDS, POOL, HOME, TEXT, declaration

RECALL=(UI/'FilmCatalogRecall.swift').read_text()
MATCH=(CORE/'TMDBMatch.swift').read_text()
TITLE=(UI/'FilmTitleDestination.swift').read_text()


def swift_policy():
    catalog = (CORE/'TMDBCatalog.swift').read_text()
    search = (CORE/'TMDBCatalogSearch.swift').read_text()
    return '\n'.join([
        'import Foundation', 'public enum TMDBMatch {', declaration(MATCH, 'public enum MediaType:'), '}',
        'public enum TMDBCatalog {', declaration(catalog, 'public struct Item:'),
        *(declaration(search, 'public ' + name + ':') for name in
          ('enum SearchKind', 'enum SearchFeed', 'struct SearchPerson', 'struct Keyword', 'struct Filter','struct SearchPage')),
        '}', (UI/'LocalCatalogSearchPolicy.swift').read_text(), (UI/'LocalCatalogSearchResults.swift').read_text(),
        (UI/'FilmTitlePolicy.swift').read_text(), declaration(VIEW, 'struct DiscoverSearchRequest:'),
        declaration(VIEW, 'struct DiscoverSearchGroup {'), declaration(CARDS, 'enum FilmSearchRecent:'),
        '@MainActor final class FilmCatalogRecall {', declaration(RECALL,'nonisolated static func match('), '}',
        r'''
func work(_ type: TMDBMatch.MediaType, _ name: String, _ id: Int, _ year: Int) -> TMDBCatalog.Item {
    .init(id:id,mediaType:type,name:name,originalName:name,year:year,overview:"",poster:nil,backdrop:nil,rating:nil,genreIDs:[18])
}
let tv = work(.tv,"嫁金钗",300146,2026)
let movie = work(.movie,"嫁金钗",300146,2002)
let actor = TMDBCatalog.SearchPerson(id:300146,name:"嫁金钗",profile:nil,department:nil,works:[])
func matches(_ title: String, _ filter: TMDBCatalog.Filter? = nil) -> [TMDBCatalog.SearchKind: DiscoverSearchGroup] {
    let query = DiscoverSearchRequest(keyword:title,feed:.popular,filter:filter,revision:1,recentLanding:true)
    return FilmCatalogRecall.match(query, opened:[.title(tv),.title(tv),.person(actor)],
      titles:[work(.tv,"嫁金钗：外传",9,2026),tv,movie,work(.tv,"心诉",279405,2026),work(.tv,"嫁金钗",0,2026)],people:[actor])
}
let all = matches("嫁金钗")
precondition(all[.tv]?.items.map(\.key) == ["tv:300146", "tv:9"])
precondition(all[.person]?.people.map(\.id) == [300146])
precondition(all[.movie]?.items.map(\.key) == ["movie:300146"])
precondition(matches(" 心诉 ")[.tv]?.items.first?.id == 279405)
precondition(matches("新词").isEmpty && matches(" ").isEmpty)
var f = TMDBCatalog.Filter(); f.kind = .movie; f.to = "2010"
let one = matches("嫁", f)
precondition(one.count == 1 && one[.movie]?.count == 1)
f.genres = [28]; precondition(matches("嫁", f).isEmpty)
print("catalog recall passed")
'''])

class Catalog67(unittest.TestCase):
    def test_case_replay_source(self):
        self.assertIn('nonisolated static func match(',swift_policy())
        self.assertNotIn('嫁金钗', RECALL+TITLE+VIEW+TEXT+MATCH)
        self.assertLess(VIEW.index('local = FilmCatalogRecall.shared.local'),VIEW.index('Task.sleep(for: .milliseconds(350))'))
        self.assertIn('if let group = model.visible(kind)',MOBILE)
        self.assertIn('model.pending.contains(kind), model.isEmpty',MOBILE)
        self.assertIn('scope == FilmPeoplePool.scope', RECALL)
        self.assertNotIn('UserDefaults', RECALL)

    def test_single_recovery_and_real_data(self):
        self.assertNotIn('model.failures[kind]', MOBILE)
        self.assertEqual(MOBILE.count('"discover.search.retry"'),1)
        self.assertIn('if !model.loading, let issue = model.issue',MOBILE)
        self.assertIn('pending = retryFailed ? failedKinds : Set(kinds)',VIEW)
        self.assertIn('guard input.active, input.confirmed',TEXT)
        self.assertIn('case .timedOut:',TEXT)
        self.assertIn('case "HTTP 401", "HTTP 403":',TEXT)
        self.assertIn('case "HTTP 429":',TEXT)

    def test_secondary_is_scoped_bounded_and_does_not_replace_verified_hits(self):
        self.assertNotIn('min(timeoutInterval, 8)',MATCH)
        self.assertNotIn('config.timeoutIntervalForResource = 8',TITLE)
        self.assertIn('service.hasPrefix("builtin|")',VIEW)
        self.assertIn('!attemptedSupplement, blocked.isEmpty',VIEW)
        self.assertEqual(VIEW.count('TMDBCatalog.alternateTitles('),1)
        self.assertIn('for kind in missing where (groups[kind]?.count ?? 0) == 0',VIEW)
        self.assertIn('request.accepts($0, in: kind)',VIEW)
        self.assertIn('defer { early.cancel() }',VIEW)
        self.assertLess(TITLE.index('try await TMDBMatch.search('),TITLE.index('try await TMDBCatalog.search('))
        self.assertIn('return (nil, hits)', TITLE)

    def test_real_people_only_and_cache_boundaries(self):
        self.assertNotIn('page: 2,',POOL)
        for token in ['scope.hasPrefix("builtin|")','snapshot.scope == scope','604_800.0', '384 * 1024',
                      'url.query == nil', 'url.password == nil', 'scope == Self.scope','TMDBCatalog.suggestedPage']:
            self.assertIn(token,POOL)
        self.assertIn('TMDBCatalog.castSuggestions',RECALL)
        self.assertIn('TMDBCatalog.collectionSuggestions',HOME)
        self.assertIn('model.isLocal(kind)',MOBILE)
        self.assertIn('TMDBCatalog.canRecoverTitleSearch(error)',POOL)

    def test_details_are_verified_before_cache_and_do_not_cross_seasons(self):
        details=declaration(MATCH,'public static func details(')
        self.assertLess(details.index('if let custom'),details.index('let cache = MediaCache.shared'))
        self.assertLess(details.index('if season != nil'),details.index('cache.data('))
        for token in ['hit.id == id, hit.mediaType == type', 'ticket: ticket', '512 * 1024', 'tmdb.detail.v4|builtin|']:
            self.assertIn(token,details)
        self.assertLess(details.index('value.id == id'),details.index('cache.store('))

    @unittest.skipUnless(shutil.which('swiftc'),'no Swift compiler; no native execution')
    def test_production_swift(self):
        with tempfile.TemporaryDirectory() as d:
            src=Path(d)/'main.swift'; exe=Path(d)/'catalog'
            src.write_text(swift_policy())
            subprocess.run(['swiftc','-swift-version','5',str(src),'-o',str(exe)],check=True,timeout=90)
            self.assertIn('catalog recall passed',subprocess.check_output([str(exe)],text=True,timeout=8))

if __name__=='__main__': unittest.main()
