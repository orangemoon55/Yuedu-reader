"""ReadCC 66 mobile search. Local source checks + actual Swift 5 policies when available."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SRC = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI/Sources'
UI = SRC / 'YingxiaFilmUI/Upstream'
CORE = SRC / 'YingxiaFilmCore'
VIEW = (UI / 'DiscoverSearchView.swift').read_text()
MOBILE = VIEW.split('struct DiscoverSearchRow:', 1)[0]
POOL = (UI / 'FilmPeoplePool.swift').read_text()
CARDS = (UI / 'FilmSearchCards.swift').read_text()
HOME = (UI / 'DiscoverView.swift').read_text()
TEXT = (UI / 'FilmTextResults.swift').read_text()


def declaration(source, marker):
    start = source.index(marker)
    pos = source.index('{', start) + 1
    depth = 1
    while depth:
        depth += (source[pos] == '{') - (source[pos] == '}')
        pos += 1
    return source[start:pos]


def fixture():
    catalog = (CORE / 'TMDBCatalog.swift').read_text()
    search = (CORE / 'TMDBCatalogSearch.swift').read_text()
    match = (CORE / 'TMDBMatch.swift').read_text()
    return '\n'.join([
        'import Foundation', 'public enum TMDBMatch {', declaration(match, 'public enum MediaType:'), '}',
        'public enum TMDBCatalog {', declaration(catalog, 'public struct Item:'),
        *(declaration(search, 'public ' + name + ':') for name in
          ('enum SearchKind', 'enum SearchFeed', 'struct SearchPerson', 'struct Keyword', 'struct Filter')),
        '}', (UI / 'LocalCatalogSearchPolicy.swift').read_text(), declaration(VIEW, 'struct DiscoverSearchRequest:'),
        declaration(POOL, 'struct FilmPeopleRotation {'), declaration(CARDS, 'enum FilmSearchRecent:'),
        r'''
let photo = URL(string: "https://example.invalid/avatar")
func profile(_ n: Int) -> TMDBCatalog.SearchPerson {
    TMDBCatalog.SearchPerson(id: n, name: String(n), profile: photo, department: nil, works: [])
}
let pages = [[profile(-1)] + (1...10).map(profile), (10...20).map(profile)]
var draw = FilmPeopleRotation()
var previous = Set<Int>()
for _ in 1...100 {
    let row = draw.draw(pages, profile: \.profile)
    let ids = row.map(\.id)
    precondition(ids.count == 20 && Set(ids) == Set(1...20))
    precondition(previous.isDisjoint(with: ids.prefix(5)))
    previous = Set(ids.prefix(5))
}
let item = TMDBCatalog.Item(id: 7, mediaType: .tv, name: "Series", originalName: "Series", year: 2024,
                            overview: "", poster: nil, backdrop: nil, rating: 7.18, genreIDs: [18])
let encoder = JSONEncoder()
let old = FilmSearchRecent.restore(try encoder.encode([item, item]))
let mixed = LocalCatalogSearchPolicy.remembering(FilmSearchRecent.person(profile(7)), in: old, by: \.key)
let restored = FilmSearchRecent.restore(try encoder.encode(mixed))
precondition(restored.map(\.key) == ["person:7", "tv:7"])
var filter = TMDBCatalog.Filter(); filter.kind = .tv; filter.genres = [18]; filter.from = "2024"
func keyword(_ f: TMDBCatalog.Filter) -> DiscoverSearchRequest {
    DiscoverSearchRequest(keyword: "Series", feed: .week, filter: f, revision: 1, recentLanding: true)
}
precondition(keyword(filter).serverFilter == nil)
precondition(keyword(filter).accepts(item, in: .tv))
precondition(!keyword(filter).accepts(item, in: .movie))
filter.from = "2025"; precondition(!keyword(filter).accepts(item, in: .tv))
filter.from = ""; filter.genres = [12]; precondition(!keyword(filter).accepts(item, in: .tv))
print("PASS: 66 search")
'''])


class Search66(unittest.TestCase):
    def test_pending_is_per_group_not_global(self):
        self.assertIn('[.type, .genres, .years]', MOBILE)
        self.assertNotIn('Text(L10n.text("Search"))', MOBILE)
        self.assertIn('if model.pending.contains(kind)', MOBILE)
        self.assertEqual(MOBILE.count('FilmSearchSkeleton('), 1)
        self.assertIn('pending.remove(kind)', VIEW)
        self.assertIn('pending.subtract(extra)', VIEW)
        self.assertEqual(MOBILE.count('recovery(issue, empty:'), 1)
        self.assertNotIn('model.failures[kind]', MOBILE)
        self.assertIn('failures[kind] = FilmQueryStatus.message(error)', VIEW)
        self.assertIn('guard page.page == group.page + 1', VIEW)
        self.assertNotIn('fractionLength(0...', VIEW)
        self.assertIn('Int(value.prefix(4))', VIEW)
        self.assertIn('!item.overview.isEmpty', VIEW)
        self.assertIn('accessibilityHidden(true)', CARDS)

    def test_explicit_site_consent_and_no_automatic_fallback(self):
        self.assertEqual(MOBILE.count('allowLibrary = true'), 1)
        self.assertIn('confirm: { submitted = keyword; allowLibrary = true }', MOBILE)
        self.assertIn('model.titlesEmpty, !model.loading', MOBILE)
        self.assertNotIn('allowLibrary = true', declaration(VIEW, 'private func submitText('))
        self.assertNotIn('Text("资源库")', TEXT)
        self.assertIn('approved == choice', TEXT)
        self.assertIn('title == FilmTitlePolicy.normalized(owner.title)', TEXT)
        self.assertNotIn('Task.sleep(', TEXT)
        self.assertLess(TEXT.index('guard input.active, input.confirmed'), TEXT.index('search.search(input.title'))
        self.assertIn('service == FilmPeoplePool.scope', declaration(VIEW, 'func more(_ kind:'))
        self.assertIn('service == FilmPeoplePool.scope', declaration(VIEW, 'private func first(_ kind:'))

    def test_entry_rotation_but_never_for_text(self):
        self.assertNotIn('resolveMainlandPeople', HOME + POOL + VIEW)
        self.assertIn('.task(id: catalogActive)', HOME)
        self.assertIn('onScreen && localPageActive && scenePhase == .active', HOME)
        self.assertIn('model.load(enteringPeople: visible(.people))', HOME)
        self.assertIn('localPageActive ? request : nil', MOBILE)
        self.assertIn('.task(id: activeRequest)', MOBILE)
        self.assertIn('rail: .search(request.feed)', VIEW)
        self.assertNotIn('page: 2, feed: feed', POOL)
        self.assertIn('page: group.page + 1', VIEW)
        self.assertIn('if group.hasMore { moreButton(group, kind: kind)', MOBILE)
        self.assertIn('requests[feed]', POOL)
        self.assertIn('scope == Self.scope', POOL)
        self.assertIn('seen.insert($0.id).inserted', POOL)
        self.assertNotIn('shuffled', VIEW + MOBILE)
        self.assertNotIn('.draw(', declaration(VIEW, 'private func first(_ kind:'))
        self.assertIn('model.rememberOpened(.person(person))', MOBILE)
        self.assertIn('case .person(let person): path.append(person)', MOBILE)
        self.assertIn('FilmSearchPersonCard(person: person)', MOBILE)
        self.assertIn('person:', CARDS)
        self.assertIn('struct FilmPeopleRotation', fixture())

    @unittest.skipUnless(shutil.which('swiftc'), 'Swift unavailable; no simulated execution')
    def test_swift_production_policies(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / 'main.swift'
            source.write_text(fixture())
            binary = Path(directory) / 'search'
            subprocess.run(['swiftc', '-swift-version', '5', str(source), '-o', str(binary)], check=True, timeout=90)
            self.assertIn('PASS: 66 search', subprocess.check_output([str(binary)], text=True, timeout=10))


if __name__ == '__main__':
    unittest.main()
