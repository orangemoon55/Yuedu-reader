"""66: check the shipped detail/transport, not the unmounted legacy header."""
import shutil, subprocess, tempfile, unittest
from pathlib import Path
SRC = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI/Sources'
UI = SRC / 'YingxiaFilmUI/Upstream'
CORE = SRC / 'YingxiaFilmCore'
def view(n): return (UI / (n + '.swift')).read_text()

class Detail66(unittest.TestCase):
    def test_sources_use_one_detail_and_original_client(self):
        host = view('SitesView').split('struct VideoDetailView: View', 1)[1]
        body = host.split('var body: some View', 1)[1].split('private var resourceContent:', 1)[0]
        self.assertIn('if !embeddedResourcesOnly',body)
        self.assertIn('FilmTitleDestination(video: video, client: client, direct: input)',body)
        self.assertIn('FilmTitleDestination(video: Video(id: item.id',view('DiscoverCalendarView'))
        self.assertIn('work.id > 0',view('DiscoverCalendarView'))
        ctx = view('FilmSourceContext')
        for key in ['client: client, resume: resume, preloaded: preloaded','preferredEpisode: episodeID',
                    'embeddedResourcesOnly: true','catalogChoice: choice, playbackBridge: bridge']:
            self.assertIn(key, ctx)
        self.assertNotIn('CatalogClient(site:',ctx)
        self.assertNotIn('UserDefaults',ctx)
        self.assertNotIn('autoPlayOnOpen: true',ctx)

    def test_catalog_and_unresolved_states(self):
        src = view('FilmTitleDestination')
        for key in ['TMDBMatchStore.shared.choice(for:', 'FilmLookupName(', 'TMDBCatalog.search(',
                    'TMDBMatch.search(', 'DoubanCatalog.catalogMatches(', 'hits.count == 1',
                    'details.id == hit.id', 'service == TMDBServiceSettings.identity',
                    'generation == attempt', 'FilmTitlePicker(initial:', 'direct: direct, rematch:', 'listing: FilmDetailListing(']:
            self.assertIn(key,src)
        detail = view('DiscoverDetailView')
        resources = detail.split('private func resources(width:',1)[1].split('private var mobileFacts:',1)[0]
        self.assertIn('let hint = work.map', resources)
        self.assertIn('direct.resources(width: width, choice: episodeChoice, bridge: bridge, matched: hint)', resources)
        self.assertNotIn('listing.resolving', resources)
        self.assertNotIn('.id(match.key)',src)
        self.assertIn('FilmDetailLookupBar(listing: listing, choose: rematch)',detail)
        self.assertNotIn('id: Int(video.id)',src)
        self.assertNotIn('GlobalSearchView(',src)
        self.assertNotIn('store.searchVideos(',src)
        picker = view('FilmTitlePicker')
        self.assertIn('id == request', picker)
        self.assertIn('candidate.id > 0', picker)
        self.assertNotIn('TMDBMatch.link(', picker + src)

    def test_single_owner_validates_the_playback_intent(self):
        sites = view('SitesView')
        block = sites.split('private var playable:', 1)[1].split('private var resourceContent:', 1)[0]
        for token in ['guard let target = catalogChoice.match(', 'DetailPlaybackSelection(',
                      'history: watchHistories', 'event.target.owner == playbackOwner',
                      'current == event.target', 'activeEpisodes.contains(current.file)',
                      'current.line == activeFlag', 'bridge.command = nil',
                      'startPlayback(current.file, mode: .resume)', 'startPlayback(current.file, mode: .beginning)']:
            self.assertIn(token, block)
        self.assertIn('playbackBridge?.clear(playbackOwner)', sites)
        self.assertNotIn('URL(string:', block)
        self.assertIn('store.acceptsFilmPlayback(token)', sites)

    def test_hero_and_episode_truth(self):
        ui = view('DiscoverDetailView')
        for token in ['FilmDetailCover(', 'FilmDetailWordmark(', 'FilmDetailTransport(',
                      'FilmDetailScores(', 'FilmWatchButton(', 'FilmSeasonRail(',
                      'FilmDetailFormat.facts(', 'bridge.send(.resume)', 'playTrailer: playTrailer',
                      'value.id == item.id, value.mediaType == item.mediaType']:
            self.assertIn(token, ui)
        self.assertIn('FilmDetailChromeKey.self',view('LocalNavigation'))
        rail = view('FilmSeasonRail')
        for token in ['ready?.matches(', 'let position = ready?.time', 'ProgressView(value: fraction)',
                      'episode.still', 'trailerBusy', 'result.id == item.id', 'value.number == input.season']:
            self.assertIn(token, rail)
        for fake in ['嫁金钗','2026年10月16日','看到 1:49']:
            self.assertNotIn(fake, ui + rail + view('FilmDetailHero'))

    def test_landscape_translation_is_paint_only(self):
        bar = view('MobilePlayer').split('private func bar(_ position:',1)[1].split('private func changed(',1)[0]
        self.assertIn('let timelineDrop: CGFloat = emphasizedTime ? 8 : 0',bar)
        self.assertEqual(bar.count('.offset(y: timelineDrop)'),3)
        self.assertIn('.frame(height: 44)',bar)
        self.assertIn('PlayerSeekGestures(changed:',bar)
        self.assertNotIn('timelineDrop',bar.split('PlayerSeekGestures(changed:',1)[1].split('Text(Self.format(duration))',1)[0])

    def test_one_centered_toolbar_including_compact_and_empty_cases(self):
        tools = view('LocalCatalogEpisodes').split('struct LocalCatalogEpisodeToolbar:', 1)[1].split('struct LocalCatalogDetailEpisode:', 1)[0]
        for marker in ['ViewThatFits(in: .horizontal)', 'row(compact: false)', 'row(compact: true)',
                       'HStack(alignment: .center', 'if !compact { Text(title) }', '.lineLimit(1)',
                       '.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())',
                       '.disabled(refreshing)', '.accessibilityIdentifier("detail.episodes.refresh")']:
            self.assertIn(marker, tools)
        order = ['Text("剧集")', r'Text("\(count) 集")', 'Spacer(minLength:', 'count > 1',
                 'reversed.toggle()', 'count > 0', 'list.toggle()', 'Button(action: refresh)', 'tool("刷新"']
        positions = [tools.index(token) for token in order]
        self.assertEqual(positions, sorted(positions))
        self.assertNotIn('VStack', tools)
        self.assertNotIn('ScrollView', tools)
        sites = view('SitesView')
        panel = sites.split('private func mobileEpisodePanel(', 1)[1].split('private func mobileEpisodeButton(', 1)[0]
        self.assertLess(panel.index('mobileEpisodeToolbar(count: items.count)'), panel.index('if count > 1'))
        for token in ['detail.episodeGroup.', 'mobileFlagPicker', 'if mobileEpisodeList', 'LocalCatalogDetailRules.page(']:
            self.assertIn(token, panel)
        self.assertIn('mobileEpisodeToolbar(count: detail.episodes.isEmpty ? 0 : nil)', sites)
        self.assertIn('mobileEpisodeToolbar(count: nil)', sites)
        self.assertIn('reversed: $reversesEpisodes, list: $mobileEpisodeList', sites)

    def test_refresh_is_manual_uncached_and_retries_failures_once(self):
        poster = view('LocalFilmPosterResources')
        action = poster.split('private func refreshResources()', 1)[1].split('private func beginSearch()', 1)[0]
        self.assertIn('guard pageActive, !refreshing', action)
        self.assertLess(action.index('refreshStage = .allSites'), action.index('search.reset()'))
        self.assertLess(action.index('search.reset()'), action.index('beginSearch()'))
        self.assertIn('search.search(title, config: config)', poster)
        publication = poster.split('.task(id: Publication(', 1)[1].split('.onDisappear', 1)[0]
        for token in ['revision: search.publicationRevision, busy: search.busy', 'guard !search.busy',
                      'refreshStage == .allSites', '!search.failures.isEmpty || !search.paused.isEmpty',
                      'revision == search.publicationRevision', 'failed.contains($0.site.id)', 'refreshStage = nil']:
            self.assertIn(token, publication)
        self.assertLess(publication.index('refreshStage = .retryFailures'), publication.index('search.resume(config: config, retryFailures: true)'))
        self.assertEqual(poster.count('search.resume('), 1)
        self.assertIn('autoPlayOnOpen: false', poster)
        detail = view('SitesView').split('private func refreshEpisodes()', 1)[1].split('private func configCenterAddress', 1)[0]
        for token in ['guard localPageActive, !busy, !resourcesRefreshing', 'onRefreshResources?()', 'await loadDetail(forceRefresh: true)']:
            self.assertIn(token, detail)
        for forbidden in ['startPlayback(', 'autoPlayIfRequested(', 'loadDetailAndAutoPlay(']:
            self.assertNotIn(forbidden, detail + poster)
