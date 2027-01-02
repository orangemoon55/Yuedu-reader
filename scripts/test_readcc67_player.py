"""67: test the mounted iOS queue and landscape chrome, not the separate sheet.

The source and regex checks do not replace iOS layout/VoiceOver testing. If
swiftc exists, also run the actual Foundation labels and landscape title getter.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

UI = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
PLAYER = (UI / 'MobilePlayer.swift').read_text()
QUEUE = (UI / 'CompactPlayerQueuePanel.swift').read_text()
PANELS = (UI / 'CompactPlayerPanels.swift').read_text()
TITLE = PLAYER.split('private var landscapeTitle: String {', 1)[1].split('\n    }', 1)[0]


class Player67(unittest.TestCase):
    def test_landscape_title_not_a_filename_parser_or_metadata_rewrite(self):
        self.assertIn('PlayerEpisodeTitle(work: landscapeTitle,', PLAYER)
        self.assertIn('guard !session.isLive else { return channel.name }', TITLE)
        self.assertIn('channel.historyContext?.videoName', TITLE)
        self.assertIn('store.catalog(for: channel)?.video.name', TITLE)
        self.assertTrue(TITLE.strip().endswith('return channel.name'))
        for wrong in ('episodeName', 'regularExpression', 'components(', 'replacingOccurrences'):
            self.assertNotIn(wrong, TITLE)
        self.assertIn('playbackTitleLabel', PLAYER.split('private var topRow:', 1)[1].split('private var infoRow:', 1)[0])
        self.assertIn('nowPlaying.update(title: channel.name, session: session)', PLAYER)

    def test_lock_uses_toolbar_artwork_and_target(self):
        lock = PLAYER.split('private var lockButton:', 1)[1].split('private func setLocked(', 1)[0]
        self.assertRegex(lock, r'if isLandscapePlayer \{\s*PlayerToolbarGlyph\(symbol: locked \? "lock.fill" : "lock.open.fill"\)')
        for token in ('setLocked(!locked)', '"Unlock Controls" : "Lock Controls"', '"player.lock"',
                      '.allowsHitTesting(visible && !settling)'):
            self.assertIn(token, lock)
        glyph = (UI / 'PlayerToolbarGlyph.swift').read_text()
        for token in ('artworkSize: CGFloat = 24', 'targetSize: CGFloat = 44', '.scaledToFit()', '.contentShape(Rectangle())'):
            self.assertIn(token, glyph)

    def test_one_combined_header_and_only_line_controls(self):
        self.assertIn('CompactPlayerPopup(title: panel == .episodes ? nil : panel.title', PLAYER)
        self.assertIn('case .episodes: CompactPlayerQueuePanel(channel: channel) { localPanel = nil; poke() }', PLAYER)
        self.assertIn('panelContent.textFieldStyle(LocalGlassTextFieldStyle())\n            } else { panelContent }', PANELS)
        self.assertIn('queueHeader(nil)', QUEUE)
        header = QUEUE.split('private func queueHeader(', 1)[1].split('private func lineName(', 1)[0]
        for token in ('Text("选集")', 'value.episodes.count', 'lineChoice(value)', 'CompactPlayerCloseButton(close: close)'):
            self.assertIn(token, header)
        self.assertNotIn('TextField(', QUEUE)
        self.assertNotIn('LocalGlassTextFieldStyle', QUEUE)
        self.assertIn('queueHeader(value)', QUEUE)
        self.assertEqual(QUEUE.count('CompactPlayerCloseButton(close: close)'), 1)
        for removed in ('editingSearch', 'queueSearch', 'rangePicker', 'locateRevision',
                        'descending', 'player.queue.layout', 'playbackSettings', 'Toggle('):
            self.assertNotIn(removed, QUEUE)

    def test_browsing_keeps_source_order_and_only_cards_start_playback(self):
        for token in ('let episodes = catalog.video.episodes.filter { $0.flag == flag }',
                      'let names = episodes.map(\\.name)', 'selectedFlag = item',
                      'visible: Array(episodes.indices)', 'proxy.scrollTo(id, anchor: .center)',
                      'hasMetadata && sameSeason ? tmdb.episodes(episodes) : [:]',
                      'backdrop: value.preview?.work.backdrop ?? (value.hasMetadata ? tmdb.details?.backdrop : nil)',
                      'fallback: catalog.video.poster, headers: catalog.video.posterHeaders'):
            self.assertIn(token, QUEUE)
        for preference in ('@AppStorage', 'store.autoPlayNext', 'local.playback.prefetchNext', 'local.playback.queueView'):
            self.assertNotIn(preference, QUEUE)
        self.assertEqual(QUEUE.count('store.selectEpisode('), 1)
        button = QUEUE.split('private func episodeButton(', 1)[1].split('private func thumbnail(', 1)[0]
        for token in ('let episode = value.episodes[index]', 'episode.id == value.current?.id',
                      'value.flag == value.current?.flag', 'guard !active, store.resolvingEpisode == nil',
                      'store.selectEpisode(episode, from: playing)', '.disabled(store.resolvingEpisode != nil)',
                      '.accessibilityAddTraits(active ? .isSelected : [])', 'CompactQueueLabels.sourceTitle(episode.name)'):
            self.assertIn(token, button)

    def test_cards_are_still_tappable_and_selection_is_not_color_only(self):
        grid = QUEUE.split('private func episodeGrid(', 1)[1].split('private func lookup(', 1)[0]
        for token in ('GridItem(.adaptive(minimum: max(134, tileWidth * 2.5)), spacing: 10)',
                      '.contentShape(Rectangle())', 'systemImage: "play.fill"', 'shape.strokeBorder', 'value.titles[index]'):
            self.assertIn(token, grid)
        # The card image's minimum grid width gives a 75pt 16:9 hit area,
        # already taller than the removed dense tile's 44pt target.
        self.assertIn('16.0 / 9.0', grid)
        self.assertNotIn('index + 1', grid)
        self.assertNotIn('String(format:', grid)

    def test_actual_pattern_is_conservative(self):
        # Exercise the production regex (common ICU/Python subset), not a second parser.
        pattern = re.compile(QUEUE.split('pattern: #"', 1)[1].split('"#', 1)[0], re.I)
        for name, marker in [('E11 · 1.2G · MKV', 'E11'), ('S02E01 · 4K · 600MiB · mp4', 'S02E01'),
                             ('第3集 · 1080p', '第3集'), ('EP04 · 2GB', 'EP04')]:
            self.assertEqual(pattern.fullmatch(name)[1], marker)
        for name in ('花絮', '普通话 · 4K', '首映 · 特别版', '预告 E11 · 1.2G', 'E01 · 上', 'E1-E4 · MKV'):
            self.assertIsNone(pattern.fullmatch(name))

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc absent; Foundation fixture not run')
    def test_production_swift_getter_and_labels(self):
        core = UI.parents[1] / 'YingxiaFilmCore'
        labels = '\n'.join([
            'public struct Episode: Identifiable { public let id: String; public let name: String }',
            (core/'LocalDetailEpisodeNumbers.swift').read_text(),
            (core/'EpisodeFileInfo.swift').read_text(),
            QUEUE[QUEUE.index('enum CompactQueueLabels {'):].split('#endif', 1)[0]])
        code = 'import Foundation\n' + labels + '''
struct Context { let videoName: String }
struct Channel { let name: String; let historyContext: Context? }
struct Catalog { let name: String; var video: Self { self } }
struct Fixture {
    let channel: Channel, isLive: Bool, fallback: Catalog?
    var session: Self { self }
    var store: Self { self }
    func catalog(for channel: Channel) -> Catalog? { fallback }
    var title: String {
''' + TITLE + '''
    }
}
let channel = Channel(name: "嫁金钗 · E01 · 1.7G · MKV", historyContext: Context(videoName: "嫁金钗"))
precondition(Fixture(channel: channel, isLive: false, fallback: nil).title == "嫁金钗")
precondition(Fixture(channel: channel, isLive: true, fallback: nil).title == channel.name)
let raw = Channel(name: "星际 · E01", historyContext: Context(videoName: " "))
precondition(Fixture(channel: raw, isLive: false, fallback: nil).title == raw.name)
precondition(Fixture(channel: raw, isLive: false, fallback: Catalog(name: "星际 · 2049")).title == "星际 · 2049")
let names = ["E11 · 1.2G · MKV", "E12 · 1.2G · MKV", "预告", "星际 · 特别版", " "]
precondition(CompactQueueLabels.titles(names) == ["E11", "E12", "预告", "星际 · 特别版", "未命名剧集"])
let variants = ["E01 · 1G · MKV", "E01 · 2G · MKV", "S02E01", "花絮"]
precondition(CompactQueueLabels.titles(variants) == variants)
let files = ["[2.8GB]01 4K.mp4【两京十五日-6集】", "[816.0MB]01.mp4【两京十五日-6集】", "02-4K.高码率.mkv【两-京-十-五-日】"]
let titles = CompactQueueLabels.titles(files)
precondition(titles == ["第 1 集 · 4K · 2.8G", "第 1 集 · 816M", "第 2 集"])
for i in 0...1 {
    let spec = EpisodeFileInfo.summary(files[i])
    precondition(CompactQueueLabels.caption(titles[i], source: files[i], catalog: nil, specification: spec) == "第 1 集")
    precondition(CompactQueueLabels.caption(titles[i], source: files[i], catalog: "集名", specification: spec) == "集名")
}
let twins = ["[1GB]01.mkv【国语】", "[1GB]01.mkv【粤语】"]
precondition(CompactQueueLabels.titles(twins) == twins)
precondition(CompactQueueLabels.caption(twins[0], source: twins[0], catalog: "集名", specification: "1G") == twins[0])
let specials = ["01.mp4【预告】", "花絮.mp4【共6集】", "E01-E02.mkv【6集】", "2026.mp4【6集】"]
precondition(CompactQueueLabels.titles(specials) == specials)
precondition(specials.allSatisfy { LocalDetailEpisodeNumbers.numbers($0).episode == nil })
'''
        with tempfile.TemporaryDirectory() as temp:
            src = Path(temp) / 'main.swift'
            exe = Path(temp) / 'fixture'
            src.write_text(code)
            subprocess.run(['swiftc', str(src), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
