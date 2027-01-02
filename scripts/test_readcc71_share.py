#!/usr/bin/env python3
"""Offline ReadCC71 drama sharing contracts; exercise the actual resolver if swiftc is available."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

STV = Path(__file__).resolve().parents[1] / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV'
VIEW = (STV / 'Views/DramaDetailView.swift').read_text()
NAV = VIEW.split('private var navBar: some View', 1)[1].split('private var overArt:', 1)[0]
SHARE = VIEW.split('// MARK: - Public series sharing', 1)[1].split('// MARK:', 1)[0]
WEB = (STV / 'Providers/Hongguo/HongguoClient+SeriesAndWeb.swift').read_text()
MODELS = (STV / 'Providers/Common/CatalogModels.swift').read_text()


class DramaShareTests(unittest.TestCase):
    def test_system_receives_url_for_current_series(self):
        self.assertIn('activeSeriesOverride ?? initialSeries', VIEW)
        self.assertIn('activeSeriesOverride = target', VIEW)
        self.assertIn('DramaShare(series: series, detailTitle: detail?.title)', NAV)
        self.assertEqual(re.findall(r'ShareLink\(item: ([^,\)]+)', NAV), ['share.url'])
        self.assertIn('let url: URL', SHARE)
        for text in ('message: Text(share.caption)', 'preview: SharePreview(share.caption)',
                     'share.isSearch ? "分享剧名搜索链接"', '.accessibilityIdentifier("detail.share")'):
            self.assertIn(text, NAV)
        self.assertNotIn('shareText', VIEW)

    def test_hongguo_uses_public_series_route_not_an_episode(self):
        self.assertIn('static let webOrigin = "https://hongguoduanju.com"', WEB)
        self.assertIn('Self.webOrigin + "/player/" + sid', WEB)
        self.assertIn('J.str(sd["series_id"]) == sid', WEB)
        self.assertIn('series.source == .hongguo || series.source.pluginID == "com.iduanju.hongguo"', SHARE)
        self.assertIn('hongguo ? Self.hongguoPage(series.seriesId) : Self.builtinPage(series)', SHARE)
        self.assertIn('HongguoClient.looksSID(id)', SHARE)
        self.assertIn('id.utf8.allSatisfy({ (48...57).contains($0) })', SHARE)
        self.assertIn('return URL(string: HongguoClient.webOrigin + "/player/" + id)', SHARE)
        for forbidden in ('series.cover', '.episodes', '.vid)', '.media', 'HGStream', 'LibraryStore',
                          'URLSession', 'URLRequest', 'UserDefaults', 'PluginStore', 'fileURLWithPath'):
            self.assertNotIn(forbidden, SHARE)

    def test_metadata_and_explicit_exact_title_fallback(self):
        for part in ('Self.safeTitle(detailTitle) ?? Self.safeTitle(series.title)',
                     'series.source.isDynamic ? "" : series.source.label', 'name != series.seriesId',
                     'text.range(of: unsafe, options: .regularExpression) == nil',
                     'URLComponents(string: "https://cn.bing.com/search")',
                     r'search.queryItems = [URLQueryItem(name: "q", value: "\"\(name)\"")]',
                     'replacingOccurrences(of: "+", with: "%2B")', 'url = link',
                     'caption = "按剧名搜索：" + description', 'isSearch = true'):
            self.assertIn(part, SHARE)
        self.assertEqual(SHARE.count('URLQueryItem('), 1)

    def test_only_matching_builtin_public_pages(self):
        for check in ('!series.source.isDynamic', 'parts.scheme == "https"', 'parts.user == nil',
                      'parts.password == nil', 'parts.port == nil', 'parts.fragment == nil',
                      'page == origin + route', 'series.source.siteHosts.contains(host)',
                      'HuangguoClient.aiMirrors.contains(origin)', 'origin == HuangguoClient.videoBase',
                      'parts.percentEncodedQuery', 'validID(id)', 'validID(ref)', 'default: return nil',
                      r'guard route.range(of: "\\A\(pattern)\\z", options: .regularExpression) != nil'):
            self.assertIn(check, SHARE)
        # Exercise the actual route patterns rather than a second URL resolver.
        patterns = re.findall(r'pattern = (".+")', SHARE)
        self.assertTrue(patterns)
        for pattern in patterns:
            route = json.loads(pattern.replace(r'\(id)', '123').replace(r'\(ref)', '123'))
            for rejected in ('/api/123', '/detail/456', '/123.mp4', '/video/123/index.m3u8',
                             '/detail/123/?sign=x', '/watch?v=123&token=x', '/video/123/%2Fsecret'):
                self.assertIsNone(re.fullmatch(route, rejected), (route, rejected))

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: resolver runtime not executed')
    def test_swift_resolver_runtime(self):
        # Reuse the production identifier model, SID guard, web origin and complete resolver.
        source = MODELS.split('    var label: String', 1)[0]
        constants = '\n'.join(re.findall(r'^    static (?:let webOrigin|func looksSID).*$', WEB, re.M))
        harness = source + FIXTURES + '\nenum HongguoClient {\n' + constants + '\n}\n' + SHARE + CHECKS
        with tempfile.TemporaryDirectory() as tmp:
            swift = Path(tmp) / 'main.swift'
            swift.write_text(harness)
            out = Path(tmp) / 'check'
            subprocess.run(['swiftc', '-swift-version', '5', str(swift), '-o', str(out)], check=True, timeout=90)
            subprocess.run([str(out)], check=True, timeout=15)


FIXTURES = r'''
    var label: String { self == .hongguo ? "红果短剧" : rawValue }
    var siteHosts: [String] { [] }
}
struct HGSeries { let source: DramaSource; let seriesId: String; let title: String; let page: String? }
enum HuangguoClient {
    enum Kind { case ai, video, legacy }
    static let aiMirrors = ["https://ai.example.org"]
    static let videoBase = "https://video.example.org"
    static func split(_ id: String) -> (Kind, String) { (.ai, String(id.dropFirst(3))) }
}
'''

CHECKS = r'''
private func check() {
    let sid = "7503745441910017049", title = "重逢：A+B & 100% #?= 第二季"
    func share(_ source: DramaSource, _ id: String, _ page: String? = nil,
               _ name: String = "原名", _ detail: String? = nil) -> DramaShare? {
        DramaShare(series: HGSeries(source: source, seriesId: id, title: name, page: page), detailTitle: detail)
    }
    for source in [DramaSource.hongguo, .plugin("com.iduanju.hongguo")] {
        let direct = share(source, sid, "https://example.org/?token=x", "原名", title)!
        precondition(!direct.isSearch && direct.url.absoluteString == "https://hongguoduanju.com/player/" + sid)
        precondition(direct.caption == "《\(title)》 · 红果短剧")
        for id in ["", "12", sid + "?a", sid + "/", String(repeating: "５", count: 19)] {
            precondition(share(source, id)?.isSearch == true)
        }
    }
    let plugin = DramaSource.plugin("untrusted")
    let item = share(plugin, sid, "file:///private/a", title, "  ")!
    let query = URLComponents(url: item.url, resolvingAgainstBaseURL: false)!
    precondition(item.isSearch && item.caption.hasPrefix("按剧名搜索："))
    precondition(query.host == "cn.bing.com" && query.path == "/search")
    precondition(query.queryItems == [URLQueryItem(name: "q", value: "\"\(title)\"")])
    precondition(item.url.absoluteString.contains("%2B"))
    for unsafe in ["", "file:///private/a", "token=x", "https://example.org/a.mp4", "local.m3u8"] {
        precondition(share(plugin, sid, nil, unsafe) == nil)
    }
    let page = "https://ai.example.org/detail/123/"
    precondition(share(.huangguo, "ai:123", page)?.url.absoluteString == page)
    for bad in [page + "?sig=x", page + "#x", "https://u:p@ai.example.org/detail/123/",
                "https://ai.example.org/detail/124/", "https://localhost/detail/123/",
                "https://ai.example.org/stream.m3u8", "https://ai.example.org.evil.test/detail/123/"] {
        precondition(share(.huangguo, "ai:123", bad)?.isSearch == true)
    }
}
check()
'''


if __name__ == '__main__':
    unittest.main(verbosity=2)
