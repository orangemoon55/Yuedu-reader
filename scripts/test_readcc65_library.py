"""65 regressions: mobile routing, provider scoping, executable policy fixtures."""
import shutil, subprocess, tempfile, unittest
from pathlib import Path
UI = Path(__file__).resolve().parents[1]/'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
def read(name): return (UI/(name+'.swift')).read_text()

class LibraryContracts(unittest.TestCase):
    def test_video_paths_converge(self):
        douban=read('DiscoverView').split('private struct DoubanTitleView:')[1]
        self.assertNotIn('DiscoverFindSourcesButton',douban)
        self.assertIn('FilmTitleDestination(douban: item',douban)
        path=read('SitesView').split('struct CatalogDestination:')[1].split('struct PluginActionPage:')[0]
        self.assertLess(path.index('video.isFolder'),path.index('FilmTitleDestination('))
        self.assertIn('FilmTitleDestination(video: video, client: client)',path)
        self.assertIn('!autoPlayOnOpen && preferredFlag == nil && preferredEpisode == nil',path)
        title=read('FilmTitleDestination')
        for s in ['DoubanCatalog.catalogMatches', 'DiscoverDetailView(item: match, openingSeason: opening, initialSource: seed,',
                  'direct: direct, rematch:', 'listing: FilmDetailListing(', 'FilmTitlePicker(initial: term,',
                  'FilmTitlePolicy.accepts(', 'retry: { restart(force: true) }', 'hits.count == 1',
                  'generation == attempt', 'service == TMDBServiceSettings.identity']:
            self.assertIn(s,title)
        self.assertNotIn('provisional',title)
        self.assertEqual(title.count('DiscoverDetailView('),1)
        self.assertNotIn('direct.resources(',title)
        self.assertNotIn('LocalFilmPosterResources(',title)
        surface = read('DiscoverDetailView').split('private func resources(width:',1)[1].split('private var mobileFacts:',1)[0]
        self.assertEqual(surface.count('direct.resources('),1)
        self.assertEqual(surface.count('LocalFilmPosterResources('),1)
        self.assertIn('initialSource: initialSource', surface)
        self.assertIn('keepSource ? original : displayName', surface)
        self.assertNotIn('store.searchVideos(',title)
        self.assertNotIn('隐瞒之事',title)

    def test_mobile_global_route_not_compiled(self):
        page=read('DiscoveryView')
        self.assertIn('#if !os(iOS)\nprivate struct SearchSourceItem:',page)
        self.assertLess(page.index('struct GlobalSearchView:'),page.index('#endif\n\nprivate func uniqueVideos('))
        for n in ['DiscoverSearchView','LocalFilmSearchHub','PanSearchView','FilmModuleBoard','FilmModuleGrid','FilmTitleDestination']:
            for forbidden in ['sourceSearchIntent','chooseSources','GlobalSearchView','全局搜索','store.searchVideos(']:
                self.assertNotIn(forbidden,read(n))
        self.assertIn('current != .search && !keyboardVisible && !moduleOwnsDock',read('LocalNavigation'))

    def test_source_retained(self):
        page=read('LocalFilmPosterResources')
        for s in ['site.provenance == seed.site.provenance','site.origin(or: config.origin) == seed.origin',
                  'selectedID = initialSource?.id', '$0.id != seedID', 'video: selected.video, client: selected.client', 'embeddedResourcesOnly: true']:
            self.assertIn(s,page)

    def test_text_recovery_and_ime(self):
        view=read('DiscoverSearchView')
        for s in ['parent.submit(lastPublished)', 'feed: request.feed', 'FilmTextResults(', 'let titleStatus = await (movies, series)', 'requestingTitles && titleStatus.0 && titleStatus.1', 'FilmTitlePolicy.allowsLibrary(']:self.assertIn(s,view)
        text=read('FilmTextResults')
        for s in ['guard input.active, input.confirmed', 'search.selectGroup(nil)', 'search.publicationRevision == revision', 'CatalogDestination(video: video', 'hidden.contains(site', 'self.owner == owner']:
            self.assertIn(s,text)
        self.assertNotIn('嫁金钗',text+view)

    def test_module_uses_real_content(self):
        board=read('FilmModuleBoard');grid=read('FilmModuleGrid')
        for s in ['store.visibleHistory','store.favorites.titleVideos','client.list(category:', 'loading.count >= 2','FilmModuleHero(', 'TMDBCatalog.collections()', 'layout.move(', 'layout.remove(', 'layout.toggle(', 'layout.selectBanner(', 'copyRow(', 'YingxiaFilmStorage.defaults','FilmModuleChromeKey.self']:
            self.assertIn(s,board)
        self.assertIn('CatalogDestination(video: video, client: client)',read('FilmModuleCards'))
        self.assertIn('query: query, page: 1',grid)
        self.assertNotIn('SearchModel',grid)
        self.assertIn('client.site.provenance',grid)
        self.assertIn('browser.loadMore(client: client)',grid)

    @unittest.skipUnless(shutil.which('swiftc'),'native Swift unavailable')
    def test_production_policies(self):
        with tempfile.TemporaryDirectory() as tmp:
            d=Path(tmp); source=d/'main.swift';exe=d/'library'
            source.write_text(read('FilmModuleLayout')+'\n'+read('FilmTitlePolicy')+'''\n
let ids = FilmModuleLayout.fixed + ["a", "b", "b"]
var x = FilmModuleLayout()
precondition(x.arranged(ids, editing:false).count == 7)
x.move("b", step:-1, within:ids)
precondition(x.arranged(ids,editing:true).last == "a")
x.toggle("a"); x.remove("b")
precondition(!x.arranged(ids,editing:false).contains("a"))
precondition(x.arranged(ids,editing:true).contains("a"))
precondition(!x.arranged(ids,editing:true).contains("b"))
x.selectBanner("b"); x.remove("b"); precondition(x.bannerOff)
let data = try JSONEncoder().encode(x)
let y = try JSONDecoder().decode(FilmModuleLayout.self, from:data)
precondition(x == y)
var z = FilmModuleLayout(); z.copyRow("a",from:y)
precondition(z.arranged(ids,editing:false).filter{$0=="a"}.count == 1)
func matches(_ year:Int?,_ type:String,_ name:String = "隐瞒之事") -> Bool {
    FilmTitlePolicy.accepts("隐瞒之事",year:2026,kind:"tv",id:42,name:name,original:"",candidateYear:year,candidateKind:type)
}
precondition(matches(2026,"tv")); precondition(!matches(2020,"tv"))
precondition(!matches(2026,"movie")); precondition(!matches(nil,"tv"))
precondition(!matches(2026,"tv","隐瞒之事 第二季"))
precondition(FilmTitlePolicy.allowsLibrary(term:"嫁金钗",confirmed:"嫁金钗",approved:true))
precondition(!FilmTitlePolicy.allowsLibrary(term:"嫁金",confirmed:"嫁金钗",approved:true))
precondition(!FilmTitlePolicy.allowsLibrary(term:"嫁金钗",confirmed:"嫁金钗",approved:false))
print("65 policies OK")
''')
            subprocess.run(['swiftc',str(source),'-o',str(exe)],check=True,timeout=90)
            self.assertIn('65 policies OK',subprocess.check_output([str(exe)],text=True,timeout=10))

if __name__=='__main__':unittest.main()
