"""ReadCC 70 UI regression: wiring and production policy fixtures, never a device test."""
from pathlib import Path
import shutil, subprocess, tempfile, unittest

ROOT = Path(__file__).resolve().parents[1]
F = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
board = (F/'FilmModuleBoard.swift').read_text()
hero = (F/'DiscoverView.swift').read_text()
chrome = ROOT/'Packages/ReadccMediaChrome/Sources/ReadccMediaChrome'

class Feedback70(unittest.TestCase):
    def test_empty_platforms_have_no_row_or_retry(self):
        self.assertIn('brands.isEmpty ? [] : [ModuleRow(id: "networks"', board)
        self.assertIn('row.id == "networks" && !brands.isEmpty', board)
        self.assertNotIn('重新加载平台', board)
        self.assertNotIn('platformFailed', board)
        self.assertIn('editing || (!layout.removed.contains("networks") && !layout.hidden.contains("networks"))', board)
        self.assertLess(board.index('await loadNetworks('), board.index('private func board('))

    def test_verified_network_pages_not_logo_only(self):
        logic=board.split('private static func preview(',1)[1].split('private func reload()',1)[0]
        for token in ['TMDBCatalog.search(page: 1, filter: filter)', 'page.page == 1', 'item.id > 0', 'item.mediaType == .tv', 'item.mediaType == .movie', 'guard !entries.isEmpty', 'seen.insert($0.feed).inserted', 'by: 2', 'revision == brandRevision', 'owner == TMDBServiceSettings.identity', 'brands = verified']:
            self.assertIn(token,logic)
        self.assertIn('filter: brand.feed.brandFilter',board)
        self.assertIn('artworks: preview.artworks',board)
        self.assertNotIn('TMDBCatalog.page(brand.feed)', (F/'FilmModuleCards.swift').read_text())

    def test_single_station_controls(self):
        for name in ['edit','source','search']:
            self.assertEqual(board.count('accessibilityIdentifier("film.module.'+name+'")'),1)
        self.assertNotIn('.topBarTrailing',board)
        self.assertNotIn('.ignoresSafeArea(edges:',board)
        self.assertIn('.toolbarBackground(.visible, for: .navigationBar)',board)
        self.assertIn('active && visible',board)
        self.assertIn('ownsControls && !editing && (!usesRootDock || !rootDockVisible)',board)
        self.assertEqual(board.count('floatingControls'),2)
        self.assertIn('badge(29).frame(width: 29, height: 29).clipShape(Circle())',board)
        self.assertIn('.clipShape(Capsule())',board)
        self.assertIn('!moduleOwnsDock', (F/'LocalNavigation.swift').read_text())

    def test_captioned_neutral_tabs_preserve_routes(self):
        bar=(chrome/'MediaFloatingTabBar.swift').read_text()
        for token in ['.symbolRenderingMode(.monochrome)', 'Text(item.title)', 'weight: .regular', 'item.customIcon', 'button.contextMenu', 'hidesLabels: Bool = false']:
            self.assertIn(token,bar)
        lens=(chrome/'MediaGlassSelection.swift').read_text().split('public struct MediaGlassSelectionSurface',1)[1]
        self.assertIn('shape.fill(Color.primary.opacity(scheme == .dark ? 0.15 : 0.08))', lens)
        self.assertIn('if contrast == .increased || differentiate {', lens)
        self.assertNotIn('shape.fill(tint', lens)
        self.assertIn('shape.stroke(Color.primary',lens)
        music=(ROOT/'Modules/Features/Music/CodaMusicDestination.swift').read_text()
        self.assertIn('showsLabels: !tabBarHidesLabels', music)
        self.assertIn('hidesLabels: !metrics.showsLabels',music)
        self.assertIn('detached: true',music)
        for token in ['local.dock.home','local.dock.profile','local.dock.library','local.dock.settings','local.search','local.library.add']:
            self.assertIn(token,(F/'LocalNavigation.swift').read_text())

    def test_hero_only_falls_back_on_current_title(self):
        warm=hero.split('private func warmItem(',1)[1].split('func receive(',1)[0]
        self.assertIn('item.poster ?? item.backdrop',warm)
        self.assertIn('item.key == request.selection, paint == nil, paints[item.key] == nil',warm)
        retry=warm.split('let alternatives = DiscoverHeroFallback.candidates',1)[1]
        self.assertIn('excluding: [fallback, preferred]',retry)
        self.assertIn('info?.poster, item.backdrop, info?.backdrop',retry)
        self.assertNotIn('neighbour',retry)
        self.assertGreaterEqual(retry.count('!Task.isCancelled, window == request, owner == FilmPeoplePool.scope'),2)
        self.assertIn('if result.count == 2 { break }',hero)
