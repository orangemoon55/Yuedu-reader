#!/usr/bin/env python3
"""ReadCC 56 source-contract checks; not a substitute for Xcode/UIKit/WebKit tests."""
from pathlib import Path
import json
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]

def src(path):
    return (ROOT / path).read_text()

class NavigationTests(unittest.TestCase):
    def test_short_drama_has_no_bottom_search_but_keeps_home_and_find_search(self):
        root = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/RootTabView.swift')
        home = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/HomeView.swift')
        category = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/CategoryView.swift')
        self.assertNotIn('searchTabId', root)
        self.assertNotIn('NavSearchButton', root)
        self.assertIn('accessibilityIdentifier("home.search")', home)
        self.assertIn('accessibilityIdentifier("category.search")', category)
        self.assertIn('Route.searchFromSource(activeSearchSource)', home)
        self.assertIn('NavigationLink(value: Route.search)', category)

    def test_search_for_route_still_presets_and_submits_query(self):
        routes = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/SharedViews.swift')
        search = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/SearchView.swift')
        self.assertIn('case searchFor(String, source: DramaSource? = nil)', routes)
        self.assertIn('SearchView(initialQuery: query, initialSource: source)', routes)
        self.assertIn('if hasInitialQuery { submit() }', search)

    def test_home_page_scroll_keeps_top_channel_selection_synchronized(self):
        home = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/HomeView.swift')
        pager = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/HomePagerState.swift')
        self.assertIn('.scrollPosition(id: Binding(', home)
        self.assertIn('receivePagePosition($0, revision: revision)', home)
        self.assertIn('pager.receive(id, revision: revision)', home)
        self.assertIn('func receive(_ id: HomePagerPageID<Page>?', pager)
        self.assertIn('selection = id.page', pager)
        self.assertNotIn('scrollSourceKey', home)

class DockTests(unittest.TestCase):
    def test_four_phone_docks_are_captioned_and_27_point(self):
        host = src('Targets/Yuedu/SharedApp/ContentView.swift')
        reader = src('Modules/SharedUI/Adaptive/FloatingRootTabBar.swift')
        drama = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/RootTabView.swift')
        film = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalNavigation.swift')
        chrome = src('Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaFloatingTabBar.swift')
        policy = host.split('private var shouldHideRootTabLabels: Bool {', 1)[1].split('}', 1)[0]
        self.assertEqual(''.join(s.split('//')[0].strip() for s in policy.splitlines()), 'gs.rootTabHidesLabels')
        self.assertIn('private var hidesFloatingTabLabels: Bool {\n        false', drama)
        self.assertIn('hidesLabels: Bool = false', chrome)
        self.assertIn('static let defaultIconSize: CGFloat = 27', reader)
        self.assertIn('vertical ? 21 : 27', drama)
        self.assertIn('if vertical {\n                    Text(title)', drama)
        self.assertIn('static let iconSize: CGFloat = 27', chrome)
        self.assertIn('MediaFloatingTabBar(', film)
        self.assertIn('hidesLabels: hidesFloatingDockLabels', film)
        self.assertIn('tabBarIconSize: floatingRootTabIconSize', host)
        self.assertIn('tabBarHidesLabels: shouldHideRootTabLabels', host)

class BuildIdentityTests(unittest.TestCase):
    def test_build_70_is_consistent_without_relaxing_native_evidence(self):
        # Build 70 follows the successful 69 tree; native evidence stays required.
        project = src('Yuedu-Reader.xcodeproj/project.pbxproj')
        versions = set(re.findall(r'CURRENT_PROJECT_VERSION\s*=\s*([^;]+);', project))
        self.assertEqual(versions, {'70'})
        config = src('xcconfig/Yuedu-reader_version.xcconfig')
        self.assertIn('MARKETING_VERSION = 1.0.3', config)
        self.assertIn('CURRENT_PROJECT_VERSION = 70', config)
        build = json.loads(src('Build/ReadccUnified/BUILD_METADATA.json'))
        self.assertEqual((build['branch'], build['version'], build['build']),
                         ('minis/readcc70-feedback-20270101', '1.0.3', '70'))
        about = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalSettingsView.swift')
        self.assertIn('ReadCC · 67 · iOS 17+', about)
        self.assertIn('film.about.revision.67', about)
        ci = src('scripts/build_trollstore_test.sh')
        self.assertIn('scripts/native_test_evidence.py verify', ci)
        for name in ('test_readcc_56.py', 'test_film_source_navigation.py', 'test_media_floating_bar.py',
                     'test_book_source_file_import.py', 'test_idj_source_search.py', 'idj_home_pager_test.py',
                     'test_film_search_ui.py', 'test_film_metadata_safety.py',
                     'test_local_catalog_presentation.py', 'test_player_ui58.py', 'test_player_ui59.py',
                     'test_config_center56.py', 'test_python56.py', 'test_coda_daily_recommendation.py'):
            self.assertIn(name, ci)
        self.assertIn('scripts/test_coda_daily_recommendation.py --require-swift', ci)

class CatPawAndPluginTests(unittest.TestCase):
    def test_catpaw_config_links_open_inside_site_page(self):
        cat = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/CatPawOpen.swift')
        site = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/SitesView.swift')
        web = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/WebSignInView.swift')
        self.assertIn('public static func websiteURL(from text: String)', cat)
        self.assertIn('if site.isCatPawOpen, CatPawOpen.isWebsiteCategory(item)', site)
        self.assertIn('if let configCenterURL = ConfigCenter.page(of: video, site: site)', site)
        self.assertIn('if let catalogWebsiteLink', site)
        self.assertLess(site.index('let fresh = await CatPawOpen.configCenter(site: site'), site.index('if let catalogWebsiteLink'))
        self.assertIn('webView.scrollView.delaysContentTouches = false', web)
        self.assertIn('webView.isUserInteractionEnabled = true', web)

    def test_plugin_new_public_host_is_granted_without_prompt_but_guarded(self):
        net = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Plugins/PluginNet.swift')
        manifest = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Plugins/PluginManifest.swift')
        self.assertIn('PluginStore.shared.addDomain(pluginID, exactHost)', net)
        self.assertIn('!NetGuard.isIPLiteral(exact.suffix)', net)
        self.assertIn('NetGuard.resolvesToBlockedStrict(normalizedHost)', net)
        self.assertIn('private static let multiTenantSuffixes', manifest)
        automatic = net.split('func authorizeExactHost(', 1)[1].split('private func requestApproval(', 1)[0]
        self.assertIn('Self.storeMatchingRule(pluginID: pluginID, host: rule.suffix)', automatic)
        self.assertNotRegex(automatic, r'(?<![.\w])storeMatchingRule\(')
        self.assertIn('PluginStore.shared.addDomain(pluginID, rule.suffix)', automatic)

    def test_new_plugin_domain_revalidates_dns_and_fails_closed(self):
        net = src('Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Plugins/PluginNet.swift')
        strict = net.split('static func resolvesToBlockedStrict(', 1)[1].split('static func resolvesToBlocked(', 1)[0]
        self.assertIn('guard !addrs.isEmpty else { return true }', strict)
        self.assertIn('addrs.allSatisfy', strict)
        self.assertIn('isProxySyntheticIPv4($0) || isIPv6ULA($0)', strict)
        self.assertIn('return addrs.contains { isBlockedIP($0) && !(proxyFakeAnswers && isIPv6ULA($0)) }', strict)
        self.assertNotIn('cache[', strict)
        self.assertIn('NetGuard.resolvesToBlockedStrict(host)', net)
        self.assertIn('resolvesToBlockedStrict(exact.suffix)', net)

if __name__ == '__main__':
    unittest.main(verbosity=2)
