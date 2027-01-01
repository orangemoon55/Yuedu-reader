#!/usr/bin/env python3
"""Local Rex-film replica contracts. Static checks only; no Swift/iOS claim."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream"
CORE = ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmCore"
REX = Path("/var/minis/workspace/rex-spec/Rex-source")
LIB = (UI / "FilmLibraryBoard.swift").read_text()
VIEW = (UI / "FilmViewingBoard.swift").read_text()
RAIL = (UI / "FilmSeasonRail.swift").read_text()
DETAIL = (UI / "DiscoverDetailView.swift").read_text()
SEARCH = (UI / "LocalFilmSearchHub.swift").read_text()
NAV = (UI / "LocalNavigation.swift").read_text()
ROOT_VIEW = (UI / "RootView.swift").read_text()
PLAYER = (UI / "PlayerView.swift").read_text()
ENGINE = (UI / "KSPlaybackEngine.swift").read_text()
SURFACE = (UI / "MobilePlayer.swift").read_text()


class LocalReferenceContracts(unittest.TestCase):
    """Local reference notes are outside the repository and never sent to CI."""
    def test_overview_uses_current_corrected_rex_constraints_not_old_fmov_values(self):
        spec = (REX / "docs/10-replica-spec.md").read_text()
        self.assertIn("24  275次", spec)
        self.assertIn("主设计节奏是 **24pt 网格**", spec)
        self.assertIn("右侧内边距", spec)
        self.assertIn("**是 fmov 立即数解码错误**", spec)
        self.assertIn("BoardBannerCell", spec)
        self.assertIn("MediaDetailsEpisodeItemView", (REX / "Classes/RexDetails.swift").read_text())


class RexFilmReplicaContracts(unittest.TestCase):
    def test_shared_favorite_ticket_is_visible_to_profile(self):
        self.assertRegex((UI / 'LiveView.swift').read_text(), r'(?m)^struct FavoriteFilmTicket: View \{')
        self.assertIn('FavoriteFilmTicket(video: video)', VIEW)

    def test_resource_library_is_an_independent_root_with_real_owned_data(self):
        for marker in ("CloudFiles.drives()", "store.homeSourceSites(config)",
                       "store.pinnedSources.arrange", "store.localSourceGroup(for: site)",
                       "FilmModuleBoard(site: current, origin: config.origin, jarURL: config.spiderURL)",
                       "CloudFolderView(drive: drive", "CloudDriveView()", "AListServerForm"):
            self.assertIn(marker, LIB)
        self.assertIn("case .resourceLibrary: FilmLibraryBoard()", ROOT_VIEW)
        self.assertIn("case .profile: FilmViewingBoard()", ROOT_VIEW)
        self.assertIn("store.section = isLibrary ? .resourceLibrary : .home", (ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/YingxiaFilmDestination.swift").read_text())
        self.assertIn("case .resourceLibrary: \"externaldrive.fill\"", ROOT_VIEW)
        self.assertIn("current == .resourceLibrary && libraryRootVisible", NAV)
        self.assertIn("case \"add\": libraryAddRequest = UUID()", NAV)
        # Start a second presentation only after the picker is dismissed.
        self.assertIn(".sheet(isPresented: $showingAdd, onDismiss: finishAdding)", LIB)
        self.assertIn("defer { next = nil }", LIB)
        self.assertIn("case .device: openRoute?(Route { AnyView(LocalPushView(localFileMode: true)) })", LIB)
        self.assertNotIn("https://", LIB)

    def test_current_local_file_import_remains_the_existing_verified_path(self):
        source = (UI / "LocalPushView.swift").read_text()
        self.assertIn('mode == "file"', source)
        self.assertIn(".localDocumentImporter(isPresented: $filePicker", source)
        self.assertIn("LocalMediaLibrary.shared.register(value, mode:", source)
        self.assertIn('State(initialValue: localFileMode ? "file" : "push")', source)
        self.assertIn("public static func drives()", (CORE / "CloudFiles.swift").read_text())

    def test_profile_uses_timestamped_progress_without_fabricated_hours_or_wattage(self):
        self.assertIn("FilmActivitySnapshot(entries: store.visibleHistory", VIEW)
        self.assertIn("calendar.startOfDay(for: $0.updatedAt)", VIEW)
        self.assertIn("-69...0", VIEW)
        self.assertIn("HistoryCardLabel(entry: entry)", VIEW)
        self.assertIn("store.resume(entry, owner: resumeOwner)", VIEW)
        for invented in ("0.0 小时", "0.0 kWh", "观影统计小时", "累计观影时长"):
            self.assertNotIn(invented, VIEW)
        self.assertIn("store.section == .profile", (UI / "PlaybackHistoryView.swift").read_text())
        self.assertIn("FavoriteFilmTicket(video: video)", VIEW)
        self.assertIn("RouteLink { FavoritesView() }", VIEW)

    def test_user_can_return_to_source_browsing_from_library(self):
        self.assertIn('Button { store.cancelResume(); store.section = .discover }', LIB)
        self.assertIn('RouteLink { LocalSourceSettingsView(kind: .subscription) }', LIB)
        self.assertIn('RouteLink { LocalSourceSettingsView(kind: .python) }', LIB)
        self.assertIn("case .discover, .sites, .python, .resourceLibrary, .files: \"library\"", NAV)
        self.assertIn("case .favorites, .history, .profile, .downloads: \"profile\"", NAV)

    def test_catalog_search_is_the_only_mobile_stack(self):
        block = NAV.split("private func sectionStack", 1)[1].split("private var hidesFloatingDockLabels", 1)[0]
        self.assertRegex(block, r'if section == \.search \{[\s\S]+?page\(section\)[\s\S]+?else \{\s*RouteStack')
        self.assertNotIn("GlobalSearchView", SEARCH)
        self.assertIn("DiscoverSearchView(returnToTab:", SEARCH)
        self.assertNotIn(".navigationDestination(isPresented:", SEARCH)
        self.assertNotIn(".fullScreenCover(", SEARCH)
        self.assertIn("current != .search && !keyboardVisible", NAV)
        self.assertIn("case .search:\n            #if os(iOS)\n            LocalFilmSearchHub()", ROOT_VIEW)
        self.assertEqual(ROOT_VIEW.count("content.fullScreenCover(item:"), 1)

    def test_existing_source_detail_and_episode_files_are_not_replaced_by_tmdb(self):
        poster = (UI / "LocalFilmPosterResources.swift").read_text()
        sites = (UI / "SitesView.swift").read_text()
        self.assertIn("search.search(title, config: config)", poster)
        self.assertIn("LocalFilmSourceOption", poster)
        self.assertIn("video: selected.video, client: selected.client", poster)
        self.assertIn("embeddedResourcesOnly: true", poster)
        self.assertIn("client.detail(video.id", sites)
        self.assertIn("client.preparePlayback(episode)", sites)
        self.assertIn("playback.resolvePlayback(plan, choice: choice)", sites)
        self.assertIn("sourceOptions: [LocalFilmSourceOption]", sites)
        self.assertIn("FilmResolutionIndex.build(requested)", (UI / "LocalFilmResourcesView.swift").read_text())

    def test_seasons_are_metadata_and_match_only_one_real_file(self):
        self.assertIn("TMDBMatch.details(item.mediaType, id: item.id, season: input.season, refresh: input.retry > 0)", RAIL)
        self.assertIn('if input.retry == 0, let cached = details.season', RAIL)
        self.assertIn('guard generation == token, !Task.isCancelled, request == input', RAIL)
        self.assertIn("value.number == input.season", RAIL)
        self.assertIn("let match = catalogChoice.match(in: detail.episodes, flag: activeFlag", (UI / "SitesView.swift").read_text())
        self.assertIn("let line = episodes.filter { $0.flag == activeFlag }", (CORE / "DetailPlaybackSelection.swift").read_text())
        self.assertIn("guard found == nil else { return nil }", RAIL)
        self.assertIn("LocalCatalogDetailRules.numbers(file.name)", RAIL)
        self.assertIn("selected = choice", RAIL)
        self.assertIn("guard localPageActive, !busy", (UI / "SitesView.swift").read_text())
        self.assertIn("LocalCatalogDetailRules.groupSize", RAIL)
        self.assertIn("onCancel: { work.cancel() }", (UI / "LocalFilmPosterResources.swift").read_text())

    def test_player_engine_core_and_one_fullscreen_surface_are_preserved(self):
        self.assertIn("PlaybackView(channel: playing ?? perceptionArgument0.channel", ROOT_VIEW)
        self.assertIn("PlaybackSession.sharedLocal", PLAYER)
        self.assertIn("engine: session.engine", SURFACE)
        self.assertIn("let revision: UUID", SURFACE)
        self.assertIn("KSPlayerSurface(engine: session.engine", SURFACE)
        self.assertIn("renderView: UIView?", ENGINE)
        self.assertIn("PlayerSurfaceLayout.apply(frame: frame, to: picture)", SURFACE)
        self.assertIn("pictureInPictureActive", SURFACE)
        # Compare committed builds too. Pin the approved seek update below;
        # retain exact surface comparisons and the approved chrome transforms.
        import hashlib, subprocess
        baseline = '4673c149c6c22eda0e4a08c06f603611a516e00e'
        for filename in ('KSPlaybackEngine.swift', 'PlayerView.swift', 'PlaybackView.swift', 'MobilePlayer.swift'):
            path = UI / filename
            before = subprocess.check_output(['git', 'show', baseline + ':' + path.relative_to(ROOT).as_posix()], cwd=ROOT)
            if filename == 'KSPlaybackEngine.swift':
                # Identical 63–68 source; 69 changes only seek/failure ownership,
                # cancellation and reentrancy. Pin both whole files independently
                # of the candidate manifest. See also test_readcc69_seek.py.
                self.assertEqual(hashlib.sha256(before).hexdigest(),
                                 '3391b07521d5f747c3b04b08400fdefb195ee0bb3f2f9f4fb7ecb78c7ed60d01')
                self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(),
                                 '669d87986a90f489c251a2d16984b7f4c4774c64f137e358b74c32d8ac0dff0c')
                continue
            if filename == 'MobilePlayer.swift':
                old = b'                        bottomRow\n                        localBottomControls'
                self.assertEqual(before.count(old), 1)
                before = before.replace(old, b'                        // Landscape VOD used 4pt stack spacing + 4pt control inset.\n                        // Remove both, not any part of the two 44pt hit targets.\n                        if seekable {\n                            VStack(spacing: 0) {\n                                bottomRow\n                                localBottomControls\n                            }\n                        } else {\n                            bottomRow\n                            localBottomControls\n                        }')
                before = before.replace(b'.padding(.top, DSPlayerChrome.landscapeTimelineSpacing)', b'.padding(.top, seekable ? 0 : DSPlayerChrome.landscapeTimelineSpacing)')
                before = before.replace(b'.frame(height: 44)\n            .padding(.top, 2)', b'.frame(height: 44)\n            .padding(.top, seekable ? 0 : 2)')
                # Build 66: these are paint-only translations, not a gesture/layout change.
                marker = b'        let held = drag != nil\n        return HStack(spacing: 8) {'
                self.assertEqual(before.count(marker), 1)
                before = before.replace(marker, b'        let held = drag != nil\n        // Move only the landscape timeline artwork, inside the original 44pt seek target.\n        let timelineDrop: CGFloat = emphasizedTime ? 8 : 0\n        return HStack(spacing: 8) {')
                for anchor in [b'Text(Self.format(value))', b'.frame(width: trackWidth, height: viewport.size.height)', b'Text(Self.format(duration))']:
                    self.assertEqual(before.count(anchor), 1)
                    before = before.replace(anchor, anchor + b'\n                .offset(y: timelineDrop)')
                # Build 67: only the lock, structured title, queue header and queue close action.
                original = b'            Image(systemName: locked ? "lock.fill" : "lock.open.fill")\n                .appSymbolReplaceTransition().playerControlTarget()\n'
                self.assertEqual(before.count(original), 1)
                before = before.replace(original, b'            if isLandscapePlayer {\n                PlayerToolbarGlyph(symbol: locked ? "lock.fill" : "lock.open.fill")\n                    .appSymbolReplaceTransition()\n            } else {\n                Image(systemName: locked ? "lock.fill" : "lock.open.fill")\n                    .appSymbolReplaceTransition().playerControlTarget()\n            }\n')
                original = b'        let title = channel.historyContext?.videoName ?? channel.name\n        guard let episode = channel.historyContext?.episodeName, !episode.isEmpty,\n              episode != channel.historyContext?.videoName else { return title }\n        return title + "  " + episode\n'
                self.assertEqual(before.count(original), 1)
                before = before.replace(original, b'        // File information belongs to the queue, never to the landscape work title.\n        guard !session.isLive else { return channel.name }\n        if let title = channel.historyContext?.videoName, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }\n        if let title = store.catalog(for: channel)?.video.name, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }\n        return channel.name\n')
                original = b'                        CompactPlayerPopup(title: panel.title, scrolls: ![.episodes, .danmakuList, .danmakuConfiguration].contains(panel), close: { localPanel = nil; poke() }) {\n'
                self.assertEqual(before.count(original), 1)
                before = before.replace(original, b'                        CompactPlayerPopup(title: panel == .episodes ? nil : panel.title, scrolls: ![.episodes, .danmakuList, .danmakuConfiguration].contains(panel), close: { localPanel = nil; poke() }) {\n')
                original = b'        case .episodes: CompactPlayerQueuePanel(channel: channel)\n'
                self.assertEqual(before.count(original), 1)
                before = before.replace(original, b'        case .episodes: CompactPlayerQueuePanel(channel: channel) { localPanel = nil; poke() }\n')
                # 69: the only additional edits allowed in the playback surface are popup sizes.
                old = b'preferred: CGSize(width: panel == .speed || panel == .volume || panel == .aspect ? 300 : panel == .information ? 560 : 420,'
                self.assertEqual(before.count(old), 1)
                before = before.replace(old, b'preferred: CGSize(width: popupWidth(panel, in: geometry.size),')
                anchor = b'    private func popupHeight(_ panel: LocalPlayerPanel) -> CGFloat {'
                self.assertEqual(before.count(anchor), 1)
                before = before.replace(anchor, b'''    private func popupWidth(_ panel: LocalPlayerPanel, in viewport: CGSize) -> CGFloat {
        switch panel {
        case .danmaku, .danmakuList, .danmakuConfiguration: PlayerPopupLayout.commentsWidth(in: viewport)
        case .episodes: 368
        case .speed, .volume, .aspect: 300
        case .information: 560
        default: 420
        }
    }

''' + anchor)
                self.assertEqual(before.count(b'case .speed: 260\n'), 1)
                before = before.replace(b'case .speed: 260\n', b'case .speed: 336\n')
                # 70: the episode strip changes only the preferred size and alignment.
                anchor = b'                    let panelSize = PlayerPopupLayout.size'
                end = b'                    }.frame(maxWidth: .infinity, maxHeight: .infinity)'
                start = b'                    let strip = panel == .episodes'
                surface = path.read_bytes()
                strip = surface[surface.index(start):surface.index(end, surface.index(start))]
                self.assertEqual(hashlib.sha256(strip).hexdigest(), '630256238e27a6d46ec810c2237485fb2e1ce8feab6e70ec4b4a74043a1d91f3')
                before = before[:before.index(anchor)] + strip + before[before.index(end, before.index(anchor)):]
                # 70: pin just the two title slots. Keep exact comparison of every other byte.
                surface = path.read_bytes()
                for start, end, digest in (
                    (b'    private var landscapeTitleLabel:', b'    private var landscapeQuickTools:',
                     'a1f59230b02ce5f825a5445c80c73e5f776e74e8f6232537ad6bc3064792d3f6'),
                    (b'    private var topRow:', b'                if playerSize.width > 600 {',
                     'd1c103e2ae3d10d4e859f7c52d777110b5107f3a87423c3800b6745f4db07bfd'),
                ):
                    updated = surface[surface.index(start):surface.index(end, surface.index(start))]
                    self.assertEqual(hashlib.sha256(updated).hexdigest(), digest)
                    before = before[:before.index(start)] + updated + before[before.index(end, before.index(start)):]
            self.assertEqual(path.read_bytes(), before, filename + ' changed outside the approved chrome changes')


    def test_catalog_watchlist_is_local_and_does_not_forge_provider_identity(self):
        state = (UI / "FilmShelfState.swift").read_text()
        shelf = (UI / "FilmShelf.swift").read_text()
        self.assertIn('local.film.catalogShelf.v1', shelf)
        self.assertIn('private static let limit = 512 * 1024', shelf)
        self.assertIn('url.scheme?.lowercased() == "https"', state)
        self.assertIn('url.query == nil, url.fragment == nil', state)
        self.assertNotIn('PlaybackHistoryContext', shelf)
        self.assertNotIn('sourceKey', state + shelf)
        self.assertIn('FilmWatchButton(item: item, receipt: $receipt)', DETAIL)
        self.assertIn('discover.detail.watchlist', shelf)

    def test_episode_progress_is_explicit_real_metadata_and_delta_saved(self):
        progress = (UI / "FilmProgressSheet.swift").read_text()
        state = (UI / "FilmShelfState.swift").read_text()
        rail = RAIL
        for marker in ('FilmSeasonDraft', '只更新本季手动标记', 'film.progress.save',
                       'PosterImage(url: episode.still ?? fallback)', 'episodes.map(\\.number)'):
            self.assertIn(marker, progress)
        self.assertIn('private(set) var selected: Set<Int>', state)
        self.assertIn('current.subtracting(original.subtracting(selected)).union(selected.subtracting(original))', state)
        self.assertIn('progressShown: $progressShown', DETAIL)
        self.assertIn('store.filmShelf.archive.record(item.key)?.watched[current]', rail)
        self.assertIn('discover.detail.progress', rail)

    def test_stale_resume_and_trailer_results_cannot_publish(self):
        store = (UI / "Store.swift").read_text()
        sites = (UI / "SitesView.swift").read_text()
        sections = (UI / "CatalogDetailSections.swift").read_text()
        detail = DETAIL
        self.assertIn('func beginFilmPlayback() -> UUID', store)
        self.assertIn('func acceptsFilmPlayback(_ token: UUID) -> Bool', store)
        self.assertIn('acceptsFilmPlayback(token), playing == previousPlayback', store)
        self.assertIn('let token = store.beginFilmPlayback()', sites)
        self.assertIn('guard store.acceptsFilmPlayback(token) else { return }', sites)
        self.assertIn('store.acceptsFilmPlayback(token)', sections)
        self.assertIn('store.acceptsFilmPlayback(token)', detail)

    def test_history_resume_has_page_owner_and_cancels_on_disappear(self):
        history = (UI / "PlaybackHistoryView.swift").read_text()
        view = VIEW
        self.assertIn('@State private var resumeOwner = UUID()', history)
        self.assertIn('owner: resumeOwner', history)
        self.assertIn('store.cancelResume(owner: resumeOwner)', history)
        self.assertIn('store.cancelResume(owner: resumeOwner)', view)

    def test_search_from_non_dock_page_preserves_origin_and_home_resets_stack(self):
        self.assertIn('if destination == .search, previous != .search', NAV)
        self.assertIn('searchOrigin = previous == .live ? .home', NAV)
        self.assertIn('private func returnToOrigin()', SEARCH)
        self.assertIn('returnToTab: returnToOrigin', SEARCH)
        self.assertIn('store.section = origin == .search ? .home : origin', SEARCH)
        self.assertNotIn('openedFromCatalog', SEARCH)
        self.assertIn('environment(\\.filmShowDiscoverRoot, selectHome)', NAV)
        self.assertIn('if let showDiscoverRoot { showDiscoverRoot() }', VIEW)



if __name__ == "__main__":
    unittest.main(verbosity=2)
