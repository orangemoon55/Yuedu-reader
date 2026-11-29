"""Offline source/linkage + real LX bootstrap JS execution. Not a Swift typecheck."""
from pathlib import Path
import json, re, subprocess, unittest
from tree_sitter import Language, Parser
import tree_sitter_swift
R=Path(__file__).resolve().parents[1]
B=R/'Packages/CodaMusic/Sources/Coda'

class OfflineDeviceMediaChecks(unittest.TestCase):
    def text(self, name): return (B/name).read_text()
    def test_swift_tree_sitter_syntax(self):
        parser=Parser(Language(tree_sitter_swift.language()))
        paths=list((B/'Core/Storage').glob('Coda*.swift'))+list((B/'Features/Pages').glob('Coda*Source*.swift'))
        paths += [B/p for p in ['Core/Models/Track.swift','Core/Player/MusicPlaybackRouting.swift','Core/Player/PlayerService.swift','Core/Player/PlayerServiceIOS.swift','Core/Player/QueuePrefetcher.swift','Features/Pages/SettingsView.swift','Features/Pages/LibraryView.swift','Features/Pages/LocalMusicLibrarySection.swift','Features/Pages/CodaAudioFileImporter.swift']]
        paths += list((R/'Packages/CodaMusic/Tests/CodaCoreTests').glob('CodaDeviceMedia*Tests.swift'))
        paths += [R/'Packages/CodaMusic/Tests/CodaCoreTests/CodaCatalogLXBindingTests.swift']
        paths += list((R/'Tests/iOS/yuedu appTests').glob('ReadccCodaDeviceMedia*Tests.swift'))
        paths += [R/'Tests/iOS/yuedu appTests/ReadccCodaCatalogLXBindingTests.swift']
        paths += [R/'scripts/CodaDeviceMediaFoundationChecks.swift', R/'Tests/iOS-UI/CodaProviderSearchUITests.swift']
        paths += [B/p for p in ['Core/Storage/AccountStore.swift', 'Core/Storage/LocalMusicLibrary.swift', 'Core/Storage/DownloadManager.swift', 'Core/Player/SongCommentsStore.swift', 'Features/Shared/TrackList.swift', 'Features/Player/NowPlayingAddToPlaylistColumn.swift', 'Features/Pages/DownloadedMusicView.swift']]
        for path in paths:
            with self.subTest(path=str(path.relative_to(R))):
                tree=parser.parse(path.read_bytes())
                errors=[]
                def walk(node):
                    if node.type=='ERROR' or node.is_missing: errors.append((node.type, tuple(node.start_point),tuple(node.end_point)))
                    for child in node.children: walk(child)
                walk(tree.root_node)
                self.assertFalse(errors, str(path)+': '+repr(errors[:12]))
        print('Swift parser checked',len(paths),'files; syntax only, not native compilation')
    def test_package_and_host_test_registration(self):
        package=(R/'Packages/CodaMusic/Package.swift').read_text()
        self.assertIn('path: "Sources/Coda"',package);self.assertIn('path: "Tests/CodaCoreTests"',package)
        pbx=(R/'Yuedu-Reader.xcodeproj/project.pbxproj').read_text()
        self.assertIn('PBXFileSystemSynchronizedRootGroup',pbx);self.assertIn('path = Tests/iOS;',pbx)
        for name in ['CodaDeviceMediaOfflineTests.swift','CodaDeviceMediaNativeTests.swift','CodaCatalogLXBindingTests.swift']:
            core=(R/'Packages/CodaMusic/Tests/CodaCoreTests'/name).read_text()
            host=(R/'Tests/iOS/yuedu appTests'/('Readcc'+name)).read_text()
            self.assertEqual(core.replace('final class '+name[:-6],'final class Readcc'+name[:-6]),host)
        ui=(R/'Tests/iOS-UI/CodaProviderSearchUITests.swift').read_text()
        self.assertIn('coda.localAudio.import',ui); self.assertIn('coda.customSource.import',ui)
        self.assertIn('path = "Tests/iOS-UI";',pbx)
        print('CodaCore auto-discovery, host synchronized-group mirrors and existing UI-test group registered')
    def test_native_import_playback_boundaries_are_linked(self):
        view=self.text('Features/Pages/LocalMusicLibrarySection.swift')
        self.assertIn('files.audio',view);self.assertIn('removeAudio',view)
        self.assertIn('CodaAudioFileImporter', self.text('Features/Pages/LibraryView.swift'))
        self.assertIn('CodaSourceFileImporter',self.text('Features/Pages/SettingsView.swift'))
        lib=self.text('Core/Storage/CodaDeviceMediaLibrary.swift')
        self.assertIn('startAccessingSecurityScopedResource()',lib);self.assertIn('stopAccessingSecurityScopedResource()',lib)
        self.assertIn('AVURLAsset(url: ownedURL)',lib)
        for name in ['PlayerService.swift','PlayerServiceIOS.swift']:
            text=self.text('Core/Player/'+name)
            branch=text[text.index('    private func resolveAndLoad(_ track: Track,'):]
            self.assertLess(branch.index('track.localAudioID'),branch.index('let settings =') if 'IOS' in name else branch.index('let resolveHighestFirst ='))
            self.assertIn('CodaPinnedMediaDownload.download(url)',branch)
            self.assertIn('guard !track.isDeviceMedia else { return }',text)
        row=self.text('Features/Shared/TrackList.swift')
        self.assertIn('deviceMedia.canMakeSelectedLXBoundTrack(from: track)',row)
        self.assertIn('deviceMedia.makeSelectedLXBoundTrack(from: track)',row)
        self.assertIn('player.play(tracks: [bound], source: .none, startAt: bound)',row)
        lib=self.text('Core/Storage/CodaDeviceMediaLibrary.swift')
        self.assertIn('func makeSelectedLXBoundTrack(from nativeTrack: Track)',lib)
        self.assertIn('func canMakeSelectedLXBoundTrack(from nativeTrack: Track)',lib)
        track=self.text('Core/Models/Track.swift')
        self.assertIn('localAudioID',track); self.assertIn('customSource?.validate()',track)
        self.assertNotIn('let musicURL',track); self.assertNotIn('let musicHeaders',track)
    def test_runtime_http_has_independent_fail_closed_boundaries(self):
        runtime=self.text('Core/Storage/CodaCustomSourceRuntime.swift')
        for part in ['.nonPersistent()', 'WKProcessPool()', 'CodaCustomSourceDenyNetwork-v1', "connect-src 'none'", 'guard permitsHTTP', 'CodaPinnedHTTP.perform']:
            self.assertIn(part,runtime)
        pin=self.text('Core/Storage/CodaPinnedHTTP.swift')
        for part in ['getaddrinfo', 'publicIPv4(address)', 'NWEndpoint.Host(address)', 'sec_protocol_options_set_tls_server_name', 'CodaHTTPResponseFraming(']:
            self.assertIn(part,pin)
        framing=self.text('Core/Storage/CodaHTTPResponseFraming.swift')
        media=self.text('Core/Storage/CodaPinnedMediaDownload.swift')
        self.assertIn('!(300...399).contains(status)',framing)
        self.assertIn('transfer == nil || rawLength == nil',framing)
        self.assertIn('state = count == 0 ? .trailers : .chunk(count)',framing)
        self.assertIn('CodaHTTPResponseFraming(',media)
        self.assertIn('guard self.parser.isComplete',media.replace('guard self.parser.isComplete,', 'guard self.parser.isComplete,'))
        selection=(R/'scripts/test_qingyun_regressions.sh').read_text()
        for name in ['ReadccCodaDeviceMediaNativeTests','ReadccCodaDeviceMediaOfflineTests',
                     'ReadccCodaHTTPResponseFramingTests','ReadccCodaBoundedDNSResolverTests',
                     'ReadccCodaNetworkPolicyBoundaryTests','ReadccCodaCatalogLXBindingTests']:
            self.assertIn("-only-testing:'yuedu appTests/"+name+"'",selection)
        self.assertNotIn('URLSession',pin.replace("URLSession's",''))
        self.assertNotIn('set_verify_block',pin)
        policy=self.text('Core/Storage/CodaSourceNetworkPolicy.swift')
        self.assertIn('validateHeaders',policy);self.assertIn('publicIPv4',policy)
        self.assertIn('guard !tracks.contains(where: { $0.isDeviceMedia })',self.text('Core/Storage/DownloadManager.swift'))
    def test_native_catalog_and_remote_favorite_regressions(self):
        lib=self.text('Core/Storage/CodaDeviceMediaLibrary.swift')
        branch=lib[lib.index('    static func nativeLXMetadata('):lib.index('    func importSource(')]
        for part in ['let song = track.platformSong', 'let source = song?.source ?? .netease',
                     'let id = song?.id ?? track.id', 'guard id > 0', 'targetProvider == expected',
                     '!track.isCloud', '!track.noCopyright', 'track.fee == 0',
                     '(song?.fee ?? 0) == 0', 'song?.kugouCloud == nil',
                     '(track.embeddedPrivilege?.fee ?? 0) == 0',
                     'track.embeddedPrivilege?.st.map({ $0 >= 0 }) ?? true']:
            self.assertIn(part, branch)
        self.assertNotIn('guard let song = track.platformSong', branch)
        row=self.text('Features/Shared/TrackList.swift')
        menu=row[row.index('    private var contextMenuItems:'):]
        self.assertIn('let remoteLiked = account.likedTrackIDs.contains(track.id)', menu)
        self.assertIn('Button(remoteLiked ? String(localized:', menu)
        self.assertNotIn('let liked = account.isLiked(track)', menu)
        self.assertIn('account.isLoggedIn && account.provider == track.musicProvider', menu)
        tests=(R/'Packages/CodaMusic/Tests/CodaCoreTests/CodaCatalogLXBindingTests.swift').read_text()
        for name in ['testNativeNetEaseCatalogWithoutPlatformSongCanBindOnlyToWY',
                     'testNativeNetEaseBindingKeepsAvailabilityAndPaymentGuards',
                     'testLocalLikedRemoteUnlikedMatchingProviderKeepsRemoteAddState']:
            self.assertIn('func '+name+'()', tests)

    def test_real_lx_bootstrap_search_resolve_and_http_cancellation(self):
        text=self.text('Core/Storage/CodaSourceBootstrap.swift')
        bootstrap=re.search(r'#"""\n(.*?)\n"""#',text,re.S).group(1)
        js=r'''
const vm=require('node:vm'), assert=require('node:assert/strict');
const messages=[];
const context=vm.createContext({window:{webkit:{messageHandlers:{codaSource:{postMessage: text=>messages.push(JSON.parse(text))}}}}});
vm.runInContext(BOOTSTRAP,context,{timeout:1000});
vm.runInContext(`
lx.on(lx.EVENT_NAMES.request, async ({action,source,info}) => {
 if(action === 'search') return [{id:'42',name:info.keyword,provider:source}];
 if(action === 'musicUrl') return 'https://example.test/audio.mp3?signature=fixture';
 throw Error('unsupported');
});
lx.send(lx.EVENT_NAMES.inited,{sources:{kw:{actions:['search','musicUrl'],qualitys:['128k']}}});
__codaSourceInvoke('search',{action:'search',source:'kw',info:{keyword:'fixture'}});
__codaSourceInvoke('resolve',{action:'musicUrl',source:'kw',info:{musicInfo:{id:'42'},type:'128k'}});
const cancel = lx.request('https://example.test/api',{},()=>{}); cancel();
`,context,{timeout:1000});
setImmediate(()=>{
 assert.ok(messages.find(x=>x.kind==='inited').data.sources.kw);
 assert.equal(messages.find(x=>x.id==='search').data[0].provider,'kw');
 assert.equal(messages.find(x=>x.id==='search').data[0].name,'fixture');
 assert.equal(messages.find(x=>x.id==='resolve').data,'https://example.test/audio.mp3?signature=fixture');
 const request=messages.find(x=>x.kind==='http');
 assert.ok(request);assert.ok(messages.find(x=>x.kind==='cancelHTTP'&&x.id===request.id));
 process.stdout.write('PASS actual LX bootstrap: local init/search/resolve/cancel; no HTTP performed\n');
});
'''.replace('BOOTSTRAP',json.dumps(bootstrap))
        p=subprocess.run(['node'],input=js,text=True,capture_output=True,timeout=15)
        print(p.stdout,end=''); self.assertEqual(p.returncode,0,p.stderr)

if __name__=='__main__': unittest.main(verbosity=2)
