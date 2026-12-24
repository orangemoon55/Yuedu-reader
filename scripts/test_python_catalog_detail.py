#!/usr/bin/env python3
"""Offline only. No site scripts, accounts, network, TMDB, playback or dependency resolution."""
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'
UI = CORE.parent / 'YingxiaFilmUI/Upstream'
VIEW = (UI / 'SitesView.swift').read_text()
CAT = (CORE / 'Catalog.swift').read_text()
PY_DETAIL = (CORE / 'PythonCatalogDetail.swift').read_text()
HOST = CORE / 'RuntimeResources/PythonHost'


class PythonDetailTests(unittest.TestCase):
    def test_bundled_catalog_preserves_opaque_ids(self):
        # Execute only the bundled stdlib-only normalization helper, not any spider.
        state = runpy.run_path(str(HOST / 'base/catalog.py'))['CatalogState']()
        listing = {'vod_id': 'hit', 'vod_name': '新聊斋2026', 'vod_remarks': '更新至第24集'}
        state.normalize({'list': [listing]})
        self.assertFalse(state.details)
        detail = dict(listing, vod_play_from='夸克$$$UC', vod_play_url='第01集$file$part#第09集$opaque$$$第01集$alt')
        self.assertEqual(state.normalize({'list': [detail]}, detail=True)['list'][0], detail)
        self.assertEqual(state.alternatives('夸克', 'file$part'), [('UC', 'alt')])
        self.assertEqual(len(state.details['hit'][0][1]), 2)

    def test_exact_hit_and_runtime_bridge(self):
        dest = (UI / 'LocalFilmGroupDestination.swift').read_text()
        host = (HOST / 'host.py').read_text()
        self.assertIn('client: selectedSource.client', dest)
        self.assertIn('video: selectedSource.video', dest)
        self.assertIn("spider.detailContent([params['ids']])", host)
        self.assertIn("spider.playerContent(flag, params['play'], [])", host)
        self.assertIn('PythonCatalogDetail.envelope', (CORE / 'EmbeddedPythonHost.swift').read_text())
        self.assertIn('PythonCatalogDetail.row(json, id: id)', CAT)
        self.assertIn('PythonCatalogDetail.groups(fields, videoID: id)', CAT)
        self.assertIn('["play": episode.address, "flag": episode.flag]', CAT)
        self.assertNotIn('remarks', PY_DETAIL)
        self.assertNotIn('TMDB', PY_DETAIL)

    def test_routes_and_real_retry(self):
        self.assertIn('let sourceResolvesRoutes = client.site.runtime == .python', VIEW)
        self.assertIn('allowSourceSignIn: client.site.isCatPawOpen || sourceResolvesRoutes', VIEW)
        self.assertIn('if detail.episodes.isEmpty || flags.isEmpty', VIEW)
        retry = VIEW.split('private func noEpisodes(', 1)[1].split('private func configCenterAddress', 1)[0]
        self.assertIn('await loadDetail(forceRefresh: true)', retry)
        self.assertNotIn('tmdb.', retry)
        self.assertNotIn('autoPlay', retry)
        self.assertIn('let useCache = !forceRefresh && !python', VIEW)
        self.assertIn('value = try await client.detail(video.id, cached: useCache)', VIEW)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable; native parser fixture NOT executed')
    def test_production_swift_parser(self):
        models = (CORE / 'Models.swift').read_text()
        source = '\n'.join(['import Foundation',
            models[models.index('public enum JSONValue:'):models.index('public enum WebAddress')],
            CAT[CAT.index('public struct Episode:'):CAT.index('public struct Video:')],
            CAT[CAT.index('enum HTMLText {'):CAT.index('public struct CatalogPage:')],
            'enum L10n { static func text(_ s: String) -> String { s } }', PY_DETAIL,
            (CORE / 'CloudDriveRoutePolicy.swift').read_text(), ROUTE_ADAPTER,
            VIEW[VIEW.index('    private var flags: [String] {'):VIEW.index('    private var wideMinWidth:')],
            'var visible: [Episode] { activeEpisodes }\n}', FIXTURE])
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'main.swift'
            path.write_text(source)
            exe = Path(tmp) / 'parser'
            subprocess.run(['swiftc', '-swift-version', '5', str(path), '-o', str(exe)], check=True, timeout=90)
            subprocess.run([str(exe)], check=True, timeout=10)


# Only input models are stubs. Use the actual route visibility and active-line code.
ROUTE_ADAPTER = '''
struct XunleiAccount { var deviceId = "", deviceSign = "", peerId = "" }
public struct CloudDriveAccounts {
    var baiduCookie = "", token = "", pan115Cookie = "", quarkCookie = "", ucCookie = "", ucToken = ""
    var xunlei: XunleiAccount? = nil
    var wexPreferences: [String:String]? = nil
    static func load() throws -> Self { Self() }
}
enum Runtime { case python, api }
struct Site { let runtime: Runtime; var isCatPawOpen = false }
struct Client { let site: Site }
struct Video { let episodes: [Episode] }
struct Detail {
    let client: Client
    let detail: Video?
    let selectedFlag: String?
    let cloudDriveRevision = ""
'''

FIXTURE = r'''
func extract(_ raw: String) -> [Episode]? {
    let source = try! PythonCatalogDetail.envelope(Data(raw.utf8))
    guard let row = PythonCatalogDetail.row(source, id: "hit") else { return nil }
    return PythonCatalogDetail.groups(row, videoID: "hit").flatMap { $0 }
}
let episodes = extract(##"{"list":[{"vod_id":"other","vod_play_url":"wrong"},{"vod_id":"hit","vod_play_from":"夸克$$$UC","vod_play_url":"第一集$opaque$part#未就绪$#第九集$file2$$$正片$alt","vod_remarks":"更新至第24集"}]}"##)!
precondition(episodes.map(\.flag) == ["夸克", "夸克", "UC"])
precondition(episodes.map(\.id) == ["0-0", "0-2", "1-0"])
precondition(episodes.map(\.address) == ["opaque$part", "file2", "alt"])
precondition(episodes.allSatisfy { $0.videoID == "hit" })
func visible(_ runtime: Runtime, _ flag: String?) -> [Episode] {
    Detail(client: Client(site: Site(runtime: runtime)), detail: Video(episodes: episodes), selectedFlag: flag).visible
}
precondition(visible(.python, nil).map(\.address) == ["opaque$part", "file2"])
precondition(visible(.python, "UC").map(\.address) == ["alt"])
precondition(visible(.python, "old").count == 2)
precondition(visible(.api, nil).isEmpty)
precondition(extract(#"{"vod_id":"hit","vod_remarks":"更新至第24集"}"#) == [])
precondition(extract(#"[{"vod_id":"wrong","vod_play_url":"bad"}]"#) == nil)
precondition(extract(#"[{"vod_play_url":"a"},{"vod_play_url":"b"}]"#) == nil)
let array = extract(##"{"data":{"list":[{"vod_play_from":["115"],"vod_play_url":[{"name":"第2集","url":"file#1$2"},{"name":"第4集","id":123}]}]}}"##)!
precondition(array.map(\.address) == ["file#1$2", "123"] && array.allSatisfy { $0.flag == "115" })
let routes = extract(#"[{"vod_play_list":[{"from":"PY","urls":[{"name":"正片","url":"opaque"}]}]}]"#)!
precondition(routes.first?.address == "opaque" && routes.first?.flag == "PY")
let duplicate = extract(#"[{"vod_id":"hit","vod_play_url":null},{"vod_id":"hit","vod_play_url":"正片$second"}]"#)
precondition(duplicate?.first?.address == "second")
let backup = extract(#"{"vod_id":"hit","vod_play_url":[""],"vod_play_list":[{"from":"PY","urls":[{"id":9007199254740993}]}]}"#)
precondition(backup?.first?.address == "9007199254740993" && backup?.first?.flag == "PY")
'''

if __name__ == '__main__':
    unittest.main(verbosity=2)
