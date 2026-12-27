from pathlib import Path
import unittest

SRC = Path(__file__).resolve().parents[1]/'Packages/YingxiaFilmUI/Sources'
UI = SRC/'YingxiaFilmUI/Upstream'
CORE = SRC/'YingxiaFilmCore'

class DeviceFeedbackContracts(unittest.TestCase):
    def test_recommendations_are_real_and_service_scoped(self):
        s = (UI/'DiscoverSearchView.swift').read_text()
        self.assertIn('FilmPeoplePool.shared.pages(feed: request.feed, scope: service)', s)
        self.assertIn('TMDBCatalog.search(kind: .person, feed: feed)', (UI/'FilmPeoplePool.swift').read_text())
        self.assertIn('private var feed: TMDBCatalog.SearchFeed = .popular', s)
        self.assertNotIn('cachedPeopleLanding',s)
        self.assertNotIn('peopleLanding()',s)
        self.assertNotIn('feed == .popular || mediaKind == .person',(CORE/'CustomTMDBService.swift').read_text())

    def test_keyword_is_not_a_recommendation(self):
        s = (UI/'DiscoverSearchView.swift').read_text().split('func load(_ request:',1)[1].split('func more(',1)[0]
        for marker in ('if landing {', 'FilmPeoplePool.shared.pages(feed: request.feed, scope: service)',
                       'if request.filter == nil, !request.keyword.isEmpty, recoverable',
                       'TMDBCatalog.alternateTitles(request.keyword)', 'token == generation, !Task.isCancelled',
                       'failures[kind] = nil', 'titlesEmpty || titleFailed', 'service == FilmPeoplePool.scope', 'TMDBCatalog.canRecoverTitleSearch(error)'):
            self.assertIn(marker,s)
        self.assertEqual(s.count('alternateTitles('),1)
        self.assertNotIn('嫁金钗',s)

    def test_image_does_not_wait_for_details(self):
        s = (UI/'DiscoverDetailView.swift').read_text().split('private final class DiscoverDetailModel',1)[1]
        self.assertLess(s.index('async let initial: Void = loadArtwork([item.poster, item.backdrop]'),s.index('try await TMDBMatch.details('))
        self.assertIn('value.heroPoster, value.poster, item.poster',s)
        self.assertIn('guard generation == token, !Task.isCancelled, upgrade || paint == nil',s)

    def test_no_duplicate_embedded_card(self):
        s=(UI/'SitesView.swift').read_text().split('if embeddedResourcesOnly {',1)[1].split('mobileDetailPage',1)[0]
        for token in ('videoFavoriteButton','playControl','DetailPlaybackControls(', 'match.name.prefix'):
            self.assertNotIn(token,s)
        for token in ('catalogChoice.match(', 'startPlayback(match, mode: .resume)', 'episodePanel'):
            self.assertIn(token,s)
        block=(UI/'LocalFilmPosterResources.swift').read_text()
        self.assertNotIn('search.completed',block)
        for label in ('重新搜索', '重试失败站点', '停止搜索'):
            self.assertNotIn(label,block)
        self.assertIn('onRefreshResources: refreshResources',block)
        self.assertIn('LocalCatalogEpisodeToolbar(count: nil',block)
        self.assertIn('refreshing: refreshing, refresh: refreshResources',block)
        self.assertIn('VideoDetailView(video: selected.video, client: selected.client',block)
        pills=(UI/'LocalFilmResourcesView.swift').read_text().split('selectResource(option.id)',1)[1]
        self.assertNotIn('minHeight: 92', pills)
        self.assertIn('minHeight: 32',pills)
        self.assertLess(pills.index('in: Capsule()'),pills.index('minHeight: 44'))

if __name__=='__main__': unittest.main()
