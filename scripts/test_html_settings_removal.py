#!/usr/bin/env python3
"""HTML entry removal: source/Tree-sitter checks; optional real Swift fixture.

These checks do not substitute for an iOS build or device UI verification.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / 'Packages/YingxiaFilmUI/Sources'
UI = BASE / 'YingxiaFilmUI/Upstream'
CORE = BASE / 'YingxiaFilmCore'
SWIFT_FILES = [UI / 'LocalSettingsView.swift', UI / 'LocalHomeSourcePanel.swift',
               CORE / 'LocalHomeDestination.swift']


def block(text, marker):
    opening = text.index('{', text.index(marker))
    depth, cursor = 1, opening + 1
    while depth:
        depth += (text[cursor] == '{') - (text[cursor] == '}')
        cursor += 1
    return text[opening + 1:cursor - 1]


# Keep this isolation-only stub's API visibility aligned with the public
# production YingxiaFilmStorage referenced by public default arguments.
HTML_STORAGE_STUB = '''
public enum YingxiaFilmStorage {
    public static let defaults = UserDefaults(suiteName: "readcc.html-removal.fixture")!
    public static func scoped(_ url: URL) -> URL { url }
}
'''


class HTMLSettingsRemovalTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.settings, cls.panel, cls.destination = [p.read_text() for p in SWIFT_FILES]

    def test_home_settings_keep_original_controls_without_html_management(self):
        home = block(self.settings, 'struct LocalHomeSettingsView:')
        self.assertNotIn('LocalHTMLHomeSettingsSection', self.settings)
        for marker in ('LocalAppearanceSettingsSection()', 'LocalHomeDestination.allCases',
                       'Toggle("继续观看", isOn: $recent)', 'local.home.continueWatching'):
            self.assertIn(marker, home)
        for marker in ('LocalSourceSettingsView(kind: .subscription)',
                       'LocalSourceSettingsView(kind: .python)'):
            self.assertIn(marker, self.settings)

    def test_source_picker_has_only_subscription_and_python_segments(self):
        tags = re.findall(r'\.tag\(LocalHomeSourceKind\.(\w+)\)', self.panel)
        self.assertEqual(tags, ['sites', 'python'])
        self.assertIn('case sites, python\n', self.panel)
        self.assertNotIn('case sites, python, html', self.panel)
        self.assertIn('_kind = State(initialValue: initialKind)', self.panel)
        for marker in ('htmlSources', 'htmlHomes', 'htmlFailure', 'LocalHTMLHomeStore',
                       'LocalHTMLHomeSettingsSection', 'home.source.html',
                       '.fileImporter(', 'importHTML(', 'addRemote(', 'chooseHome('):
            self.assertNotIn(marker, self.panel)

    def test_only_original_source_management_and_stable_selection_remain(self):
        for marker in ('LocalSourceSettingsView(kind: sourceGroup)',
                       'store.managedSubscriptions(in: sourceGroup)',
                       'sourceKey == remembered.sourceKey',
                       'LocalHomeSourceSelection.stableOrigin', '{ pick(site) }',
                       'selected: homeSelected, action: home'):
            self.assertIn(marker, self.panel)
        self.assertNotIn('next.save()', self.panel)
        self.assertNotIn('next.select(', self.panel)
        self.assertNotIn('home.source.settings.html', self.panel)

    def test_ordinary_website_configuration_stays_available(self):
        for marker in ('if kind == .sites && websiteSite != nil',
                       '.sheet(isPresented: $websiteShown)',
                       'ConfigCenterView { await CatPawOpen.configCenter(',
                       'site: site, origin: document.origin, jarURL: document.spiderURL',
                       '.accessibilityIdentifier("home.source.website")'):
            self.assertIn(marker, self.panel)

    def test_startup_choices_exclude_html_but_decode_its_legacy_raw_value(self):
        self.assertIn('case home, lastSite, lastPython, lastHTML', self.destination)
        self.assertIn('public static let allCases: [Self] = [.home, .lastSite, .lastPython]',
                      self.destination)
        decoder = block(self.destination, 'public init?(rawValue: String)')
        self.assertIn('case "home", "lastHTML": self = .home', decoder)
        self.assertIn('case "lastSite": self = .lastSite', decoder)
        self.assertIn('case "lastPython": self = .lastPython', decoder)
        self.assertIn('default: return nil', decoder)
        self.assertNotIn('上次html', self.destination.lower())
        self.assertIn('"local.home.defaultDestination"', self.destination)

    def test_no_data_or_preference_deletion_was_added(self):
        # Public production default arguments must not be compiled against an
        # internal-only fixture dependency. Check this even without swiftc.
        production_storage = (CORE / 'YingxiaFilmStorage.swift').read_text()
        for marker in ('public enum YingxiaFilmStorage {',
                       'public static let defaults', 'public static func scoped('):
            with self.subTest(storage_api=marker):
                self.assertIn(marker, production_storage)
                self.assertIn(marker, HTML_STORAGE_STUB)
        for source in (self.settings, self.panel, self.destination):
            for marker in ('removeObject(', 'removeItem(', 'removePersistentDomain(',
                           'LocalHTMLHomeStore.directory', 'defaults.set('):
                self.assertNotIn(marker, source)
        legacy = (CORE / 'LocalHTMLHomeStore.swift').read_text()
        for marker in ('case sources, activeID, lastHTMLID',
                       'try values.decodeIfPresent(String.self, forKey: .lastHTMLID)',
                       '?? (activeID == "builtin" ? nil : activeID)'):
            self.assertIn(marker, legacy)

    def test_html_runtime_and_sdk_are_excluded_from_the_app_target(self):
        package = (ROOT / 'Packages/YingxiaFilmUI/Package.swift').read_text()
        target = package.split('.target(name: "YingxiaFilmUI",', 1)[1]
        exclude = target.split('exclude: [', 1)[1].split(']', 1)[0]
        for name in ('LocalHTMLHomeView', 'LocalHTMLHomeBridge', 'LocalHTMLHomeActions',
                     'LocalHTMLHomeBrowser', 'LocalHTMLHomeMedia', 'LocalHTMLHomeNetwork'):
            self.assertIn('"Upstream/' + name + '.swift"', exclude)
        self.assertIn('"Upstream/Resources/local-html-home-sdk.js"', exclude)
        self.assertIn('.process("Upstream/Resources")', target)

    def test_active_navigation_has_no_html_mount_or_environment_dependency(self):
        for name in ('LocalNavigation.swift', 'LocalDiscoverSourcePicker.swift',
                     'LocalHomeSourcePicker.swift', 'LocalHomeSourcePanel.swift',
                     'LocalSettingsView.swift'):
            source = (UI / name).read_text()
            with self.subTest(file=name):
                for marker in ('LocalHTMLHome', 'localHTMLDock', 'discoverHTML',
                               'LocalDiscoverHTMLPage', 'runtime == .html'):
                    self.assertNotIn(marker, source)
        navigation = (UI / 'LocalNavigation.swift').read_text()
        self.assertNotIn('prepareHomeDestination', navigation)
        self.assertNotIn('restoreStartup(', navigation)

    def test_changed_swift_has_no_tree_sitter_errors(self):
        from tree_sitter import Language, Parser
        import tree_sitter_swift
        parser = Parser(Language(tree_sitter_swift.language()))
        for path in SWIFT_FILES:
            with self.subTest(file=str(path.relative_to(ROOT))):
                tree = parser.parse(path.read_bytes())
                self.assertFalse(tree.root_node.has_error, str(tree.root_node))

    @unittest.skipUnless(shutil.which('swiftc'), 'No Swift compiler: runtime fixture not executed')
    def test_real_startup_enum_and_legacy_dto_fixture(self):
        stub = HTML_STORAGE_STUB
        fixture = r'''
let defaults = YingxiaFilmStorage.defaults
let key = LocalHomeDestination.key
defaults.set("lastHTML", forKey: key)
let decoded = LocalHomeDestination(rawValue: defaults.string(forKey: key)!)
precondition(decoded == .home)
precondition(defaults.string(forKey: key) == "lastHTML")
precondition(LocalHomeDestination.allCases == [.home, .lastSite, .lastPython])
precondition(LocalHomeDestination.lastHTML.rawValue == "lastHTML")
precondition(LocalHomeDestination(rawValue: "lastSite") == .lastSite)
precondition(LocalHomeDestination(rawValue: "lastPython") == .lastPython)
precondition(LocalHomeDestination(rawValue: "unknown") == nil)
let data = Data(#"{"sources":[{"id":"old-home","name":"Saved HTML","address":"https://example.org/"}],"activeID":"old-home"}"#.utf8)
var legacy = try JSONDecoder().decode(LocalHTMLHomeStore.self, from: data)
precondition(legacy.lastHTMLID == "old-home")
let sources = legacy.sources
legacy.restoreStartup(decoded!)
precondition(legacy.activeID == "builtin")
precondition(legacy.sources == sources && legacy.lastHTMLID == "old-home")
print("PASS: legacy HTML startup falls back without data/preference deletion")
'''
        with tempfile.TemporaryDirectory(prefix='readcc-html-removal-') as tmp:
            path = Path(tmp) / 'main.swift'
            path.write_text(self.destination + stub +
                            (CORE / 'LocalHTMLHomeStore.swift').read_text() + fixture)
            executable = Path(tmp) / 'fixture'
            subprocess.run(['swiftc', str(path), '-o', str(executable)], check=True)
            result = subprocess.run([str(executable)], check=True, capture_output=True, text=True)
            self.assertIn('PASS: legacy HTML startup falls back', result.stdout)


if __name__ == '__main__':
    unittest.main(verbosity=2)
