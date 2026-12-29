"""ReadCC film feedback change: wiring contracts + production Swift policy fixtures.
Run on a Swift host for executable checks. Not a substitute for UIKit or device input.
"""
from pathlib import Path
import shutil,subprocess,tempfile,unittest
S=Path(__file__).resolve().parents[1]/'Packages/YingxiaFilmUI/Sources'
def ui(n): return (S/'YingxiaFilmUI/Upstream'/(n+'.swift')).read_text()
P=ui('DiscoverHeroPager');H=ui('DiscoverView');A=ui('DiscoverArtwork')
F=ui('FilmPeoplePool');D=ui('FilmTitleDestination');Q=ui('DiscoverSearchView')
M=(S/'YingxiaFilmCore/TMDBMatch.swift').read_text()

def fixture():
    race=F[F.index('enum FilmCatalogRace {'):F.index('/// Coalesce requests')]
    race=race[:race.index('    static let session:')]+race[race.index('    private enum Reply'):]
    return P.split('#if os(iOS)',1)[0]+'''\nenum Probe: Error { case offline, forbidden }
enum TMDBCatalog {
    static func canRecoverTitleSearch(_ e: Error) -> Bool { (e as? Probe) == .offline }
}
actor Hits { var n = 0; func add(){ n += 1 } }
'''+race+'''
@main struct Check {
    static func main() async throws {
        let target = DiscoverHeroPaging.target
        for count in 1...10 { for page in 0..<count {
            let first = CGFloat(page)
            for velocity: CGFloat in [-1, 0, 1] { for step in -20...20 {
                let end = target(first, first + CGFloat(step)/10, velocity, count)
                precondition(end >= 0 && end < count && abs(end - page) <= 1)
            }}
            precondition(target(first,first+0.08,0,count)==page)
            precondition(target(first,first+0.09,0,count)==min(page+1,count-1))
        }}
        precondition(target(2,2.01,0.21,5)==3 && target(2,1.99,-0.21,5)==1)
        precondition(DiscoverHeroPaging.position(offset: 33,width: 0,count: 3)==0)
        for i in 0...100 {
            let x=Double(i)/100
            let t=DiscoverHeroPaging.snapTime(distance: CGFloat(x),velocity: 0)
            precondition(t >= 0.105 && t <= 0.1951)
            precondition(DiscoverHeroPaging.eased(x) >= DiscoverHeroPaging.eased(x-0.01))
        }
        let hits=Hits()
        let fast: [Int] = try await FilmCatalogRace.first(delay: 1_000_000_000,
            primary: { [7] }, alternate: { await hits.add(); return [9] },
            useful: { !$0.isEmpty }, combine: { $0+$1 })
        let calls=await hits.n
        precondition(fast == [7] && calls == 0)
        let backup: [Int] = try await FilmCatalogRace.first(delay: 1_000_000,
            primary: { try await Task.sleep(nanoseconds: 5_000_000_000);return [1] }, alternate: { [2] },
            useful: { !$0.isEmpty }, combine: { $0+$1 })
        precondition(backup == [2])
        let recovered: [Int] = try await FilmCatalogRace.first(delay: 0,
            primary: { throw Probe.offline }, alternate: { [42] },
            useful: { !$0.isEmpty }, combine: { $0+$1 })
        precondition(recovered == [42])
        let partial: [Int] = try await FilmCatalogRace.first(delay: 0,
            primary: { [1] }, alternate: { [2] }, useful: { _ in false }, combine: { $0+$1 })
        precondition(partial == [1,2])
        do {
            let _: [Int] = try await FilmCatalogRace.first(delay: 1_000_000_000,
                primary: { throw Probe.forbidden }, alternate: { await hits.add(); return [9] },
                useful: { !$0.isEmpty }, combine: { $0+$1 })
            fatalError("authorization must not trigger fallback")
        } catch Probe.forbidden {}
        let attempts=await hits.n
        precondition(attempts == 0)
        print("hero and catalog policies passed")
    }
}
'''

class Feedback(unittest.TestCase):
    def test_release_not_tail(self):
        release=P.split('func scrollViewWillEndDragging',1)[1].split('func scrollViewDidEndDragging',1)[0]
        self.assertEqual(P.count('model.onCommit('),1)
        for marker in ['guard target == nil', 'page != model.selection', 'model.onCommit(page)', '.cancelled', '.failed']:
            self.assertIn(marker,release)
        self.assertIn('if dot, id == requested',H)
        self.assertIn('feedback.prepare()',H)
        self.assertNotIn('animated: true',P)
        self.assertIn('snapLink?.invalidate()',P)
        self.assertIn('UIAccessibility.isReduceMotionEnabled',P)
        self.assertIn('coordinator.stopSnap()',P)
        self.assertIn('view.delaysContentTouches = false',P)
    def test_leaf_drag(self):
        strip=H.split('private struct DiscoverHeroStrip:',1)[1].split('private struct DiscoverHeroCaptions:',1)[0]
        self.assertNotIn('state.pageProgress',strip.split('onMove:',1)[0])
        for token in ['.equatable()', 'delta * width', 'panX:', 'accessibilityHidden(page != index)']:
            self.assertIn(token,H)
        self.assertIn('.offset(x: panX',A)
    def test_builtin_only(self):
        self.assertIn('if service == "builtin", let kind = media', D)
        self.assertIn('guard page.page == 1',D)
        self.assertIn('remote + shelf',D)
        self.assertIn('if global && cold',F)
        self.assertIn('TMDBCatalog.suggestedPage(other.people)',F)
        self.assertIn('defer { group.cancelAll() }',F)
        self.assertIn('TMDBCatalog.canRecoverTitleSearch(error)',F)
        self.assertIn('request.keyword.isEmpty, request.filter == nil',Q)
        self.assertIn('if isLanding && kind == .person',Q)
        self.assertNotIn('286160',F+D+M)
    def test_preview_never_extends_freshness(self):
        body=M.split('public static func savedDetails(',1)[1].split('public static func details(',1)[0]
        for marker in ['custom == nil','entry.value.id == id','entry.value.mediaType == type','cache.revision == epoch','259_200.0']:
            self.assertIn(marker,body)
        self.assertNotIn('cache.store(',body)
        self.assertIn('900.0).contains(Date().timeIntervalSince(entry.date))',M)
        self.assertIn('displayedScope != scope',ui('DiscoverDetailView'))
    @unittest.skipUnless(shutil.which('swiftc'),'no Swift toolchain')
    def test_swift(self):
        with tempfile.TemporaryDirectory() as t:
            f=Path(t)/'fixture.swift'; f.write_text(fixture());exe=f.with_suffix('')
            subprocess.run(['swiftc','-parse-as-library','-swift-version','5',str(f),'-o',str(exe)],check=True,timeout=90)
            subprocess.run([str(exe)],check=True,timeout=10)
if __name__=='__main__': unittest.main()
