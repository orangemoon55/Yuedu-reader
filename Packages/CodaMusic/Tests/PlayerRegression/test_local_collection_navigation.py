"""Focused source contracts; these are not simulator/runtime results."""
import os
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
BASE = Path(os.environ.get('CODA_LIBRARY_SOURCE_ROOT', ROOT / 'Sources' / 'Coda'))
LIBRARY = (BASE / 'Features/Pages/LibraryView.swift').read_text()
DETAIL_PATH = BASE / 'Features/Detail/CodaLocalPlaylistDetailView.swift'
DETAIL = DETAIL_PATH.read_text() if DETAIL_PATH.exists() else ''


class LocalCollectionNavigationSourceTests(unittest.TestCase):
    def test_one_stable_root_create_presentation(self):
        self.assertEqual(LIBRARY.count('.sheet(item: $localPresentation)'), 1)
        self.assertIn('@State private var localPresentation: CodaLibraryPresentation?', LIBRARY)
        self.assertIn('case .createLocal: return "create-local-playlist"', DETAIL)
        self.assertNotIn('UUID()', DETAIL)

    def test_local_entries_have_real_unlogged_destinations(self):
        self.assertIn('CodaLocalPlaylistDetailView(collection: .favorites, library: localLibrary)', LIBRARY)
        self.assertIn('CodaLocalPlaylistDetailView(collection: .playlist(playlist.id), library: localLibrary)', LIBRARY)
        self.assertNotIn('LocalMusicLibrarySection(importingAudio:', LIBRARY)
        self.assertNotIn('AccountStore', DETAIL)
        self.assertNotIn('showLogin', DETAIL)

    def test_entire_song_label_and_card_are_hit_targets(self):
        self.assertIn('.frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)', DETAIL)
        self.assertGreaterEqual(DETAIL.count('.contentShape(Rectangle())'), 2)
        self.assertIn('} else { play(startAt: item.identity) }', DETAIL)
        self.assertIn('.buttonStyle(.plain).accessibilityIdentifier("coda.localLibrary.favorites")', LIBRARY)

    def test_reference_hierarchy_and_actions_are_present(self):
        for label in ['收藏', '收藏的歌单', '我的歌单', '我喜欢']:
            self.assertIn('"' + label + '"', LIBRARY)
        for symbol in ['arrow.up.arrow.down', 'qrcode.viewfinder', 'square.and.arrow.down', 'plus']:
            self.assertIn('"' + symbol + '"', LIBRARY)
        for label in ['播放全部', '排序', '选择', '在歌单中搜索歌曲/歌手', 'minus.circle']:
            self.assertIn(label, DETAIL)

    def test_playback_only_occurs_on_explicit_action(self):
        self.assertEqual(DETAIL.count('PlayerService.shared.play('), 1)
        self.assertNotIn('.task', DETAIL)
        self.assertNotIn('.onAppear', DETAIL)
        self.assertNotIn('.onChange', DETAIL)
        self.assertNotIn('MusicProviderContext', DETAIL)
        self.assertNotIn('.activate(', DETAIL)
        self.assertNotIn('.stop(', DETAIL)

    def test_per_row_provider_and_existing_queue_validation_are_preserved(self):
        self.assertIn('$0.identity.provider == first.identity.provider', DETAIL)
        self.assertIn('MusicPlaybackRouting.validateQueue(tracks, startAt: start)', DETAIL)
        self.assertIn('startAt: plan.start', DETAIL)
        self.assertIn('其他来源或当前不可用条目已略过', DETAIL)
        # Only unavailable peers may be omitted. The explicitly selected row
        # still resolves first, propagates its error, and must retain identity.
        self.assertIn('let start = try resolver(first)', DETAIL)
        self.assertIn('guard start.musicIdentity == first.identity else { throw MusicProviderError.missingTrack }', DETAIL)
        self.assertLess(DETAIL.index('let start = try resolver(first)'),
                        DETAIL.index('sameProvider.compactMap'))
        self.assertEqual(DETAIL.count('try?'), 1)
        self.assertIn('return try? resolver(item)', DETAIL)
        self.assertIn('(identity == nil ? songs.first : nil)', DETAIL)
        self.assertIn('omittedCount: songs.count - tracks.count', DETAIL)
        self.assertIn('try library.add(item, to: playlist.id)', DETAIL)

    def test_routes_read_current_store_and_keep_persistence_errors_visible(self):
        self.assertIn('library.playlist(id)?.songs ?? []', DETAIL)
        self.assertIn('library.favorites', DETAIL)
        self.assertIn('try library.createPlaylist(named: name); dismiss()', DETAIL)
        self.assertIn('guard !isSaving, !name.trimmingCharacters', DETAIL)
        self.assertIn('catch { self.error = error.localizedDescription; isSaving = false }', DETAIL)
        self.assertIn('try library.removeFavorite(item.makeTrack())', DETAIL)
        self.assertIn('try library.remove(item, from: id)', DETAIL)

    def test_real_app_chrome_not_reference_tab_or_player_replacements(self):
        self.assertIn('PlayerClearanceSpacer()', DETAIL)
        self.assertIn('.playerContentInset()', DETAIL)
        self.assertNotIn('TabView', DETAIL)
        self.assertNotIn('NowPlayingView(', DETAIL)
        self.assertNotIn('阅读', DETAIL)

    def test_qr_is_honestly_catalog_only_and_import_is_audio_importer(self):
        self.assertIn('CIFilter.qrCodeGenerator()', DETAIL)
        self.assertIn('这不是平台登录码或可导入歌单链接', DETAIL)
        self.assertIn('Button { importingLocalAudio = true }', LIBRARY)
        self.assertIn('CodaAudioFileImporter(presenting: $importingLocalAudio)', LIBRARY)


if __name__ == '__main__':
    unittest.main()
