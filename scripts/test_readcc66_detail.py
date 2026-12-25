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
                    'TMDBMatch.search(', 'DoubanCatalog.verifiedMatch(', 'hits.count == 1',
                    'details.id == hit.id', 'service == TMDBServiceSettings.identity',
                    'generation == attempt', 'FilmTitlePicker(initial:', 'direct.resources(']:
            self.assertIn(key,src)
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
