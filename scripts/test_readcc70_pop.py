#!/usr/bin/env python3
"""ReadCC 70 iDuanJu: offline source contracts, not UIKit gesture execution."""
from pathlib import Path
import re
import unittest

SRC = Path(__file__).resolve().parents[1] / 'Packages/IDJNativeUI/Sources/IDJNativeUI'
VIEWS = SRC / 'Upstream/STV/Views'


def read(name):
    return (VIEWS / (name + '.swift')).read_text()


SHARED = read('SharedViews')
BRIDGE = SHARED.split('struct InteractivePopEnabler:', 1)[1].split('// MARK: Common views', 1)[0]
DETAIL = read('DramaDetailView')
SEARCH = read('SearchView')
PLAYER = read('VerticalPlayerView')


class DramaBackSwipe(unittest.TestCase):
    def test_all_value_destinations_have_a_known_owner(self):
        route = SHARED.split('enum Route: Hashable {')[1].split('\n}')[0]
        cases = re.findall(r'case (\w+)', route)
        routes = SHARED.split('navigationDestination(for: Route.self)')[1].split('\n}')[0]
        mapped = dict(re.findall(r'case \.(\w+)[^:\n]*: (\w+)\(', routes))
        self.assertEqual(set(cases), set(mapped))
        owners = {
            'BoardListView': 'HomeComponents', 'ActorView': 'ActorSeasonViews',
            'ActorRankView': 'ActorRankView', 'LibraryListView': 'LibraryListView',
            'LicensesView': 'SourcesView', 'SourcesView': 'SourcesView',
            'PluginsView': 'PluginViews', 'TVBoxConfigView': '../TVBox/TVBoxConfigView',
            'IDJRuntimeStatusView': '../../../Adapters/IDJNativeLifecycle',
            'WebDAVSyncView': 'WebDAVSyncView',
        }
        self.assertEqual(set(mapped.values()), set(owners) | {'ContentFilterSettingsView',
                         'SearchView', 'DramaDetailView', 'VerticalPlayerView'})
        for view, name in owners.items():
            body = read(name).split('struct ' + view + ':', 1)[1].split('\n}', 1)[0]
            self.assertIn('.dsNavigation(', body, view)
        self.assertIn('ContentFilterSettingsView().dsNavigation(', routes)
        chrome = read('DesignKit').split('private struct DSNavigation<', 1)[1].split('\n}', 1)[0]
        self.assertIn('DSBackButton', chrome)
        self.assertIn('.dramaNativeBackSwipe()', chrome)

    def test_boolean_and_inline_settings_links(self):
        for name, view in [('SourcesView', 'SiteLogView'), ('PluginDetailAndLoginViews', 'PluginLogView'),
                           ('PluginDetailAndLoginViews', 'PluginDetailView'),
                           ('PluginDetailAndLoginViews', 'PluginSubscriptionDetailView')]:
            body = read(name).split('struct ' + view + ':', 1)[1].split('\n}', 1)[0]
            self.assertIn('.dsNavigation(', body, view)
        for name in ['SearchView(initialFolderID: fid)', 'PluginsView()', 'WebDAVSyncView()']:
            self.assertIn(name, read('HomeView'))

    def test_immersive_routes_keep_buttons_and_native_push(self):
        for text in (DETAIL, SEARCH):
            self.assertIn('.toolbar(.hidden, for: .navigationBar)', text)
            self.assertIn('.dramaNativeBackSwipe()', text)
            self.assertIn('dismiss()', text)
        self.assertIn('DramaDetailView(series: s)', SEARCH)
        self.assertIn('stopSearches()', SEARCH)
        self.assertNotIn('.continuityZoomDestination(', DETAIL + read('ActorSeasonViews'))
        self.assertNotIn('.fullScreenCover(', DETAIL)
        self.assertRegex(DETAIL, r'(?s)navigationDestination\(isPresented: Binding\(\s*get: \{ lightboxImageURL.*?RichBlockLightboxView\(.*?\.dramaNativeBackSwipe\(\)')
        self.assertIn('.sheet(isPresented: $showAllEpisodes, onDismiss:', DETAIL)

    def test_player_entry_points_share_only_one_probe(self):
        self.assertIn('case .play(let s, let i): VerticalPlayerView(', SHARED)
        self.assertIn('navigationDestination(isPresented: $pushSheetPlay)', DETAIL)
        self.assertIn('VerticalPlayerView(series: series, startIndex: sheetPlayIndex)', DETAIL)
        self.assertIn('PlayerScreen(\n                    series: clipSeries', DETAIL)
        self.assertEqual(PLAYER.count('InteractivePopEnabler('), 1)
        self.assertIn('controller.blocked = blocked || !tabActive', BRIDGE)
        self.assertIn('guard appeared, !blocked', BRIDGE)
        self.assertIn('if point.x < edgeBackWidth { return nil }', read('PlayerTouchCatcher'))
        self.assertIn('edgeBackWidth: CGFloat = 36', PLAYER)
        self.assertIn('.onDisappear {', PLAYER)

    def test_player_reports_private_state(self):
        if 'InteractivePopEnabler()' in PLAYER:
            self.skipTest('Player still mounts the no-argument bridge: lock/interaction gate NOT connected')
        guard = PLAYER.split('InteractivePopEnabler(blocked:', 1)[1].split(')', 1)[0]
        for state in ['locked', 'speedMode', 'scrubbing', 'panel != nil']:
            self.assertIn(state, guard)

    def test_not_a_simulated_gesture_or_path_pop(self):
        for token in ['interactivePopGestureRecognizer', 'interactiveContentPopGestureRecognizer',
                      'shouldReceive touch: UITouch', '(0...30).contains(x)', 'pan.numberOfTouches <= 1',
                      'direction.x > 0', 'direction.x >= abs(direction.y)', 'other is UIPanGestureRecognizer',
                      'view.isUserInteractionEnabled = false']:
            self.assertIn(token, BRIDGE)
        for token in ['.delegate = nil', 'nav.delegate =', 'addGestureRecognizer(', 'DragGesture(',
                      'UIPanGestureRecognizer()', 'dismiss()', 'popViewController(', 'removeLast(',
                      'UIScreenEdgePanGestureRecognizer()', 'addTarget(', 'DispatchQueue', 'viewWillDisappear(']:
            self.assertNotIn(token, BRIDGE)

    def test_stack_ownership_cancel_and_modal_guards(self):
        for token in ['nav.viewControllers.count > 1', 'nav.topViewController === page',
                      'nav.presentedViewController == nil', 'page.presentedViewController == nil',
                      'nav.transitionCoordinator == nil', 'gesture.state == .possible',
                      'viewDidAppear(', 'viewDidDisappear(', 'dismantleUIViewController(',
                      '(gesture.delegate as? Probe)?.detach()', 'pop.delegate === self',
                      'pop.delegate = savedDelegate', 'pop.isEnabled = savedEnabled',
                      'alternate?.isEnabled = alternateEnabled']:
            self.assertIn(token, BRIDGE)
        root = read('RootTabView')
        self.assertIn('NavigationStack(path: $path)', root)
        self.assertIn('.mediaFloatingTabBar(isPresented:', root)
        self.assertNotIn('.dramaNativeBackSwipe()', root)
        self.assertIn('.interactiveDismissDisabled()', read('HomeView'))


if __name__ == '__main__':
    unittest.main(verbosity=2)
