"""ReadCC70: mobile title chrome only; compile the real title and number rules when swiftc exists."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

SOURCES = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI/Sources'
UI = SOURCES / 'YingxiaFilmUI/Upstream'
PLAYER = (UI / 'MobilePlayer.swift').read_text()
TITLE = (UI / 'PlayerEpisodeTitle.swift').read_text()
LABEL = PLAYER.split('private var playbackTitleLabel: some View {', 1)[1].split('\n    }', 1)[0]


class PlayerTitle70(unittest.TestCase):
    def test_committed_channel_is_the_only_source(self):
        root = (UI / 'RootView.swift').read_text()
        store = (UI / 'Store.swift').read_text()
        self.assertIn('PlaybackView(channel: playing ?? perceptionArgument0.channel', root)
        self.assertIn('MobilePlayerView(channel: channel, session: session', (UI / 'PlayerView.swift').read_text())
        self.assertIn('self.playing = self.catalogChannel(', store)  # manual selection
        self.assertIn('playing = next', store.split('func advance(to next:', 1)[1].split('\n    }', 1)[0])
        self.assertIn('context: session.isLive ? nil : channel.historyContext', LABEL)
        self.assertIn('video: store.catalog(for: channel)?.video', LABEL)
        self.assertIn('Self.number(context.episodeName)', TITLE)
        for forbidden in ('resolvingEpisode', 'firstIndex', 'selectedFlag', 'store.playing', '@State', 'TMDB', 'channel.name ='):
            self.assertNotIn(forbidden, LABEL + TITLE)
        self.assertIn('nowPlaying.update(title: channel.name, session: session)', PLAYER)

    def test_landscape_portrait_and_inline_reserve_the_number(self):
        for block in ('landscapeTitleLabel', 'topRow'):
            view = PLAYER.split('private var ' + block + ': some View {', 1)[1].split('\n    }', 1)[0]
            self.assertIn('playbackTitleLabel', view)
            self.assertNotIn('episodeName', view)
        self.assertIn('Text(title.name).truncationMode(.tail)', LABEL)
        self.assertIn('Text(episode).fixedSize(horizontal: true, vertical: false).layoutPriority(1)', LABEL)
        self.assertIn('.accessibilityLabel(Text(verbatim: title.label))', LABEL)
        self.assertIn('.accessibilityIdentifier("player.title")', LABEL)

    def test_production_patterns_do_not_infer_from_unrelated_digits(self):
        # Exercise only the common Python/ICU subset here, not a reimplementation of the Swift parser.
        def pattern(name):
            return re.compile(TITLE.split('let ' + name + ' = #"', 1)[1].split('"#', 1)[0], re.I)
        marker, bare = pattern('marker'), pattern('bare')
        for text in ('第02集', '第二集 初见', 'S01E02', '美顺与长生.s02e03.1080p.mkv', 'EP04 · 2GB', '第 2 集'):
            self.assertIsNotNone(marker.search(text), text)
        for text in ('2', '02', '002.mp4', '02 · 1080p', '02集'):
            self.assertIsNotNone(bare.fullmatch(text), text)
        for text in ('流浪地球2', '正片', '预告', '第2季', '2026', '2026.mp4', '1080', '1080p', '4K', '01-03', '1.2GB', 'HEVC', 'E1080P'):
            self.assertFalse(marker.search(text) or bare.fullmatch(text), text)

    def test_number_evidence_not_index_or_raw_filename(self):
        for token in ('LocalDetailEpisodeNumbers.numbers(text)', 'LocalDetailEpisodeNumbers.isExtra',
                      'LocalDetailEpisodeNumbers.isNumberedFile', '电影|電影', 'item.flag == context.episodeFlag',
                      'return other != number', 'Self.markerRange(in: work)', 'episode = "第\\(number)集"'):
            self.assertIn(token, TITLE)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc absent; actual title fixture not run')
    def test_production_title_on_channel_changes(self):
        core = (SOURCES / 'YingxiaFilmCore/LocalDetailEpisodeNumbers.swift').read_text()
        getter = PLAYER.split('private var landscapeTitle: String {', 1)[1].split('\n    }', 1)[0]
        expression = LABEL.split('let title = ', 1)[1].split('return HStack', 1)[0]
        code = core + '\n' + TITLE + '''
struct PlaybackHistoryContext { let videoName, episodeName, episodeFlag: String }
struct Episode { let name, flag: String }
struct Video { let name: String; let category: String?; let episodes: [Episode] }
struct Catalog { let video: Video }
struct Channel { let name: String; let historyContext: PlaybackHistoryContext? }
struct Fixture {
    var channel: Channel
    var video: Video?
    var isLive = false
    var session: Self { self }
    var store: Self { self }
    func catalog(for channel: Channel) -> Catalog? { video.map { Catalog(video: $0) } }
    var landscapeTitle: String {
''' + getter + '''
    }
    var title: PlayerEpisodeTitle {
        return ''' + expression + '''
    }
}
'''
        code += r'''
let work = "美顺与长生"
func source(_ episode: String, _ name: String = work) -> Channel {
    Channel(name: name + " · " + episode,
            historyContext: PlaybackHistoryContext(videoName: name, episodeName: episode, episodeFlag: "A"))
}
func video(_ names: [String], _ category: String? = nil) -> Video {
    Video(name: work, category: category, episodes: names.map { Episode(name: $0, flag: "A") })
}
var player = Fixture(channel: source("1"), video: video(["2", "1"]))
precondition(player.title.label == "美顺与长生 第1集")
player.channel = source("2")
precondition(player.title.label == "美顺与长生 第2集")
precondition(player.channel.name == "美顺与长生 · 2")
player.isLive = true
precondition(player.title.label == player.channel.name && player.title.episode == nil)
player.isLive = false
for name in ["２", "02", "第02集 初遇", "第二集", "S01E02 第2集", "S02E02 · 1080p · 2GB", "EP02", "[1GB]02.mkv【剧名-6集】"] {
    player.video = video([name, "01"])
    for title in [work, work + " 第 02 集", work + " · S01E02", work + "第1集", " "] {
        player.channel = source(name, title)
        precondition(player.title.label == "美顺与长生 第2集", player.title.label)
    }
}
player.channel = source("2")
for list in [video(["2"]), video(["2", "02", "预告E03"]), video(["1", "2"], "电影"),
             Video(name: work, category: nil, episodes: [Episode(name: "2", flag: "A"), Episode(name: "3", flag: "B")])] {
    player.video = list
    precondition(player.title.label == work)
}
player.video = nil
precondition(player.title.episode == nil)
player.channel = source("S02E03")
precondition(player.title.episode == "第3集")
player.video = video(["1"], "电视剧")
for name in ["", "全剧终", "正片", "流浪地球2", "1080p", "2026", "第2集预告", "E01-E04", "S01E01-S01E04", "S00E01", "0"] {
    player.channel = source(name)
    precondition(player.title.label == work, name)
}
let long = String(repeating: work, count: 80)
player.channel = source("第123集", long)
precondition(player.title.name == long && player.title.episode == "第123集")
'''
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / 'main.swift'
            main.write_text(code)
            exe = Path(tmp) / 'title'
            subprocess.run(['swiftc', str(main), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
