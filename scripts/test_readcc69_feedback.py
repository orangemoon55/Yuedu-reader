"""69: offline source checks and executable Swift replays; not a device test."""
import json, re, shutil, subprocess, tempfile, unittest
from pathlib import Path
from test_film_metadata_safety import CORE, UI, ROOT, FIXTURES, declaration
from test_tmdb_recovery import fixture as models

MATCH=(CORE/'TMDBMatch.swift').read_text()
NUMBER=(CORE/'LocalDetailEpisodeNumbers.swift').read_text()
CASES=json.loads((FIXTURES.parent/'tmdb_detail_recovery.json').read_text())['probes']
QUEUE=(UI/'CompactPlayerQueuePanel.swift').read_text()

def replay():
    # Only replace the transport and settings boundary. Use real URLRequest, HTTP
    # response, JSON decoding, status handling, title matching, and queue filter.
    base=models().split('\nlet decoder = JSONDecoder()',1)[0]
    assert 'let decoder = JSONDecoder()' not in base
    return '\n'.join([base, NUMBER, (UI/'PlayerPopupLayout.swift').read_text(),
      declaration((UI/'PlayerBadgeRules.swift').read_text(),'enum PlayerQueueFilter {'),
      (CORE/'TMDBTitleMatching.swift').read_text().split('public struct FilmLookupName:')[0],
      r'''
struct TMDBServiceSettings {
    static var usesCustom = false
    static func load() -> Self { Self() }
    var custom: Bool? { Self.usesCustom ? true : nil }
}
final class Replay {
    var seasons = [String]()
    let configuration = URLSessionConfiguration.ephemeral
    var movie = false
    var codes: [Int]
    let body: String
    init(_ codes: [Int], _ body: String) { self.codes=codes; self.body=body }
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url!
        precondition(url.host == "fixture.invalid" && url.path == "/v1/details")
        precondition(request.cachePolicy == .reloadIgnoringLocalCacheData)
        precondition(request.value(forHTTPHeaderField:"Cache-Control") == "no-cache")
        let items = URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!
        let params = Dictionary(uniqueKeysWithValues:items.map { ($0.name,$0.value ?? "") })
        precondition(params["id"] == "203483" && params["language"] == "zh-CN" && params["v"] == "4")
        seasons.append(params["season"] ?? "-")
        precondition(params["type"] == (movie ? "movie" : "tv"))
        let code = codes.removeFirst()
        if code == -1 { throw URLError(.timedOut) }
        if code == -2 { throw CancellationError() }
        return (Data(body.utf8), HTTPURLResponse(url:url,statusCode:code,httpVersion:nil,headerFields:nil)!)
    }
}
extension TMDBMatch {
    typealias URLSession = Replay
    static var base: URL { URL(string:"https://fixture.invalid/v1/")! }
    struct Request { let title:String; let category:String?; let year:String?; let episodes:[String] }
''', *(declaration(MATCH,mark) for mark in ('public struct Failure:', 'static func episodeNumber(',
          'static func get<T:', 'static func transient(', 'static func canUseAlternateRequest(', 'private static func builtinDetails(')),
      r'''
    static func check(_ codes:[Int], _ expected:[String], _ success:Bool, season:Int?=nil,
                      type:MediaType = .tv, id:Int=203483, kind:String="tv", returned:Int?=1) async {
        let seasonJSON = returned.map { ",\"season\":{\"number\":\($0),\"episodes\":[{\"number\":1}]}" } ?? ""
        let stub = Replay(codes,"{\"id\":\(id),\"name\":\"两京十五日\",\"mediaType\":\"\(kind)\"\(seasonJSON)}")
        do {
            stub.movie = type == .movie
            let value = try await builtinDetails(type,id:203483,season:season,language:"zh-CN",session:stub)
            precondition(success && value.id == 203483 && value.mediaType == type)
        } catch { precondition(!success, String(describing:error)) }
        precondition(stub.seasons == expected && stub.codes.isEmpty)
    }
}
struct Probe: Decodable {
    struct Expected: Decodable { let id:Int; let mediaType:String }
    let title:String; let year:Int?; let category:String?; let results:[TMDBMatch.SearchResult]; let expected:Expected?
}
@main struct Runner {
    static func main() async throws {
        let probes = try JSONDecoder().decode([Probe].self,from:Data(#"PROBES"#.utf8))
        for p in probes {
            let hit = TMDBTitleMatching.pick(p.results,request:.init(title:p.title,category:p.category,year:p.year.map { String($0) },episodes:[]))
            precondition(hit?.id == p.expected?.id && hit?.mediaType.rawValue == p.expected?.mediaType)
        }
        await TMDBMatch.check([200],["-"],true)
        for status in [404,405] { await TMDBMatch.check([status,200],["-","1"],true) }
        for status in [401,403,429,-1,-2] { await TMDBMatch.check([status],["-"],false) }
        await TMDBMatch.check([404],["-"],false,type:.movie)
        await TMDBMatch.check([404,404],["-","1"],false)
        await TMDBMatch.check([404,200],["-","1"],false,id:286160)
        await TMDBMatch.check([404,200],["-","1"],false,kind:"movie")
        await TMDBMatch.check([404,200],["-","1"],false,returned:2)
        await TMDBMatch.check([404,200],["-","1"],false,returned:nil)
        await TMDBMatch.check([404,200],["2","-"],false,season:2)
        await TMDBMatch.check([404,200],["2","-"],true,season:2,returned:2)
        TMDBServiceSettings.usesCustom = true
        await TMDBMatch.check([404],["-"],false)
        await TMDBMatch.check([200],["-"],false)
        TMDBServiceSettings.usesCustom = false
        let names = ["[2.8GB]01 4K.mp4【两京十五日-6集】","[816.0MB]01.mp4【两京十五日-6集】","预告01","02-4K.高码率.mkv【两-京-十-五-日】"]
        precondition(PlayerQueueFilter.visibleIndices(names:names,query:"第1集",group:0,descending:true) == [1,0])
        precondition(PlayerQueueFilter.visibleIndices(names:names,query:"2",group:0,descending:false) == [3])
        let v = CGSize(width:852,height:393)
        precondition(PlayerPopupLayout.commentsWidth(in:v) == 308)
        precondition(PlayerPopupLayout.size(viewport:v,keyboardOverlap:270,preferred:CGSize(width:308,height:520)).height == 99)
        print("69 replay OK")
    }
}
'''.replace('PROBES',json.dumps(CASES,ensure_ascii=False))])


class Feedback69(unittest.TestCase):
    def test_production_policy_extracted(self):
        code=replay()
        for marker in ('private static func builtinDetails(', 'static func get<T:', 'static func transient(',
                       'static func canUseAlternateRequest('):
            self.assertEqual(code.count(declaration(MATCH,marker)),1)
        self.assertNotIn('PROBES',code)
        self.assertIn('await TMDBMatch.check([404,200],["-","1"],false,returned:nil)',code)
        self.assertEqual([p['expected'] and p['expected']['id'] for p in CASES],[203483,286160,None])
        self.assertNotIn('203483',MATCH)
        self.assertNotIn('286160',MATCH)

    def test_request_safety(self):
        body=declaration(MATCH,'private static func builtinDetails(')
        self.assertEqual(body.count('try await get('),2)
        for m in ('guard type == .tv, TMDBServiceSettings.load().custom == nil',
                  '["HTTP 404", "HTTP 405"].contains(failure.message)',
                  'expectedSeason = 1','value.season?.number == expectedSeason',
                  'value.mediaType == type, value.id == id','retry: false, refresh: true'):
            self.assertIn(m,body)
        self.assertNotIn('try await builtinDetails(',body)
        self.assertNotIn('URLSession.shared',body)
        self.assertIn('if searching || detailing { session.configuration.urlCache?.removeCachedResponse(for: request) }',MATCH)

    def test_screenshot_stems_in_product_regex(self):
        rex=re.compile(NUMBER.split('static let annotatedVideo = #"')[1].split('"#')[0],re.I)
        case=json.loads((FIXTURES/'cases.json').read_text())['mapping']
        v=next(x for x in case if x['name']=='annotated-video-variants')
        self.assertEqual([rex.fullmatch(x)[1] for x in v['names'][:4]],
          ['[2.8GB]01 4K','[816.0MB]01','[4.1GB]02-4K.高码率','S01E10'])
        for x in ('2026.mp4【两京十五日】','预告01.mp4【6集】','01-06.mkv【6集】','E1-E2.mp4【全】','4K.mp4【6集】'):
            self.assertIsNone(rex.fullmatch(x))
        self.assertIn('if isExtra(text) { return (nil, nil) }',NUMBER)

    def test_detail_and_player_share_titles_but_not_file_identity(self):
        detail=(UI/'LocalCatalogEpisodes.swift').read_text()
        sites=(UI/'SitesView.swift').read_text().split('private func mobileEpisodeButton(',1)[1].split('private var mobileFlagPicker',1)[0]
        self.assertIn('CompactQueueLabels.titles(episodes.map(\\.name))',detail)
        self.assertIn('sourceLabel: labels[index]',detail)
        for source in (detail,QUEUE): self.assertIn('CompactQueueLabels.caption(',source)
        self.assertIn('let episode = value.episode',sites)
        self.assertIn('selectedEpisode = episode; startPlayback(episode)',sites)
        self.assertIn('Text(episode.name)',sites)
        self.assertIn('duplicates.contains(versions[$0]) ? sourceTitle(names[$0])',QUEUE)
        self.assertIn('public static func isNumberedFile(',NUMBER)

    def test_season_preview_is_replaced_only_after_validated_publish(self):
        detail=(UI/'DiscoverDetailView.swift').read_text()
        rail=(UI/'FilmSeasonRail.swift').read_text()
        self.assertEqual(detail.count('catalogRevision += 1'),1)
        self.assertLess(detail.index('guard value.id == item.id, value.mediaType == item.mediaType'),detail.index('catalogRevision += 1'))
        self.assertIn('revision: model.catalogRevision',detail)
        for m in ('season: current, revision: revision','installedRevision == input.revision',
                  'installedRevision = failed ? nil : revision','retry = 0; installedRevision = nil',
                  'generation == token, !Task.isCancelled, request == input','value.number == input.season'):
            self.assertIn(m,rail)

    def test_dock_owns_no_navigation(self):
        music=(ROOT/'Packages/CodaMusic/Sources/Coda/Features/GlassTabBar.swift').read_text()
        for n in ['Modules/Features/Music/CodaMusicDestination.swift','Modules/SharedUI/Adaptive/FloatingRootTabBar.swift',
            'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/RootTabView.swift',
            'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalNavigation.swift']:
            self.assertIn('MediaFloatingTabBar(', (ROOT/n).read_text())
        for marker in ['let metrics = hostMetrics, let menu = categoryMenu','activate(tab)','originalBar','onReselect(tab)']:
            self.assertIn(marker,music)

    def test_layout_and_pending_identity(self):
        for m in ['store.resolvingEpisode?.flag == episode.flag','store.resolvingEpisode?.id == episode.id',
                  'EpisodeFileInfo.summary(episode.name','store.selectEpisode(episode, from: playing)',
                  'LocalCatalogEpisodeArtwork(primary: info?.still ?? (info == nil ? backdrop : nil)']:
            self.assertIn(m,QUEUE)
        self.assertIn('case .danmaku, .danmakuList, .danmakuConfiguration: PlayerPopupLayout.commentsWidth', (UI/'MobilePlayer.swift').read_text())

    @unittest.skipUnless(shutil.which('swiftc'),'swiftc missing: request and queue replay not executed')
    def test_run_swift(self):
        with tempfile.TemporaryDirectory() as directory:
            f=Path(directory)/'replay.swift'; f.write_text(replay()); exe=f.with_suffix('')
            subprocess.run(['swiftc','-parse-as-library','-swift-version','5',str(f),'-o',str(exe)],check=True,timeout=120)
            self.assertIn('69 replay OK',subprocess.check_output([str(exe)],timeout=15,text=True))

if __name__=='__main__': unittest.main(verbosity=2)
