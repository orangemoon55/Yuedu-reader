"""Readcc #232 repair regressions. Offline only; no device automation."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'
MUSIC = ROOT / 'Packages/CodaMusic/Sources/Coda/Features'

class SourceContracts(unittest.TestCase):
    def test_music_bottom_only(self):
        source = (MUSIC / 'IOSMainWindow.swift').read_text()
        self.assertNotIn('MusicDesk', source)
        self.assertNotIn('曲藏', source)
        self.assertIn('GlassTabBar(items: IOSTab.barItems', source)
        self.assertIn('.fixedSize(horizontal: false, vertical: true)', source)
        self.assertIn('isPhoneRoot: true', source)
        self.assertNotIn('appRootNavigationTitle(inDesk', (MUSIC / 'Pages/SearchView.swift').read_text())

    def test_shared_python_registered_before_film_load(self):
        source = (ROOT / 'Modules/Features/Music/MediaHubRootView.swift').read_text()
        self.assertIn('YingxiaFilmLifecycle.installPythonOwnership', source)
        self.assertIn('BundledPython/lib/python3.14', source)
        self.assertLess(source.index('_ = Self.installFilmPython'), source.index('self.kind = kind'))
        self.assertIn('return ReadccPythonYingxiaRequest', (ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaApplePython/ApplePython.c').read_text())
        host = (CORE / 'EmbeddedPythonHost.swift').read_text()
        self.assertIn('try pythonRequest(resources, json)', host)
        self.assertIn('try? pythonRequest(resources, command)', host)

    def test_node_does_not_accept_disk_state_before_current_launch(self):
        source = (CORE / 'EmbeddedNodeHost.swift').read_text()
        start = source.split('private func start() async throws -> Control {', 1)[1].split('/// The control port', 1)[0]
        self.assertLess(start.index('if let control {'), start.index('Data(contentsOf:'))
        self.assertLess(start.index('try await control.value'), start.index('Data(contentsOf:'))
        self.assertIn('launched.ready == true', start)
        self.assertEqual(source.count('nodeStart(Int32(arguments.count)'), 1)

    def test_md5_import_paths_use_one_parser(self):
        self.assertIn('LocalSourceLibrary.parseMD5(data, name: script.lastPathComponent)', (CORE / 'CatPawOpen.swift').read_text())
        source = (CORE / 'LocalSourceLibrary.swift').read_text()
        self.assertIn('guard Self.md5(data) == expected', source)
        self.assertIn('guard data.count <= 4096', source)

    def test_short_drama_header_and_site_selection(self):
        base = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
        self.assertIn('return 8 + 42 + 4 + 44', (base / 'HomeModels.swift').read_text())
        self.assertIn('compatOnChange(of: entries.map(\\.token))', (base / 'HomeComponents.swift').read_text())

        strip = (base / 'HomeComponents.swift').read_text().split('struct HomeTopChannelBar')[1].split('struct HomeFolderEditorSheet')[0]
        for item in ('siteTitle(s.label', 'siteTitle(f.name', '.contextMenu { sourceMenu(s) }', 'home.channels.empty'):
            self.assertIn(item, strip)
        self.assertNotIn('UnderlineTabLabel', strip)
        self.assertNotIn('.mask(', strip)
        source_button = strip.split('case .source(let s):', 1)[1].split('case .folder(let f, let members):', 1)[0]
        self.assertIn('LazyHStack(alignment: .center, spacing: 8)', strip)
        self.assertIn('siteTitle(s.label, selected: on)\n                                    .padding(.horizontal, 12)', source_button)
        self.assertIn('.contentShape(Rectangle())', source_button)

class NativeMD5Fixtures(unittest.TestCase):
    @unittest.skipUnless(shutil.which('swiftc'), 'Swift compiler unavailable; run on macOS before packaging')
    def test_exact_swift_parser(self):
        source = (CORE / 'LocalSourceLibrary.swift').read_text()
        parser = source[source.index('    static func parseMD5('):source.index('    static func md5(')]
        harness = r'''
import Foundation
enum ChecksumFailure: Error { case invalid }
private func failure(_ message: String) -> ChecksumFailure { .invalid }
struct Parser {
PARSER
}
let hash = "0123456789abcdef0123456789abcdef"
let valid = [hash, hash.uppercased(), "\u{FEFF}" + hash + "\r\n", "  " + hash + "  ", hash + "  index.js", hash + " *./index.js", hash + "  a\\index.js", "MD5 (index.js) = " + hash, "md5(index.js)= " + hash]
let invalid = ["", "z" + String(hash.dropFirst()), hash + "  other.js", hash + "\n" + hash, "<html>" + hash, hash + "\u{FEFF}", "MD5 (other.js) = " + hash, hash + "  index.js\nother", String(repeating: " ", count: 4097)]
for text in valid {
    guard try Parser.parseMD5(Data(text.utf8), name: "index.js") == hash else { fatalError("valid checksum rejected") }
}
for text in invalid {
    do { _ = try Parser.parseMD5(Data(text.utf8), name: "index.js"); fatalError("invalid checksum accepted") } catch ChecksumFailure.invalid { }
}
print("MD5 fixtures passed: \(valid.count + invalid.count)")
'''.replace('PARSER', parser)
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp); (path / 'main.swift').write_text(harness)
            compile_result = subprocess.run(['swiftc', str(path / 'main.swift'), '-o', str(path / 'md5')], capture_output=True, text=True, timeout=90)
            self.assertEqual(compile_result.returncode, 0, compile_result.stderr)
            run = subprocess.run([str(path / 'md5')], capture_output=True, text=True, timeout=10)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertIn('MD5 fixtures passed: 18', run.stdout)

if __name__ == '__main__': unittest.main()
