"""ReadCC floating media-bar regressions. Source-level; no UI automation or network."""
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
BAR = ROOT / 'Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaFloatingTabBar.swift'
SELECTION = ROOT / 'Packages/ReadccMediaChrome/Sources/ReadccMediaChrome/MediaGlassSelection.swift'
FILM = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalNavigation.swift'
DRAMA = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/RootTabView.swift'
SETTINGS = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalSettingsView.swift'
HISTORY = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/PlaybackHistoryView.swift'
FAVORITES = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LiveView.swift'
LAYOUT = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/LocalDockLayout.swift'


class SharedBar(unittest.TestCase):
    def test_matches_reading_module_geometry_and_selection(self):
        source = BAR.read_text()
        selection = SELECTION.read_text()
        for expression in [
            'public static let clearance: CGFloat = 59',
            'private var mainItems: [MediaFloatingTabBarItem] { items.filter { !$0.detached } }',
            'private var detachedItem: MediaFloatingTabBarItem? { items.first { $0.detached } }',
            'MediaFloatingBarSurface(shape: Capsule(style: .continuous))',
            'MediaGlassSelectionSurface(\n                        shape: Capsule(style: .continuous),\n                        tint: tint\n                    )',
            'MediaGlassSelectionSurface(shape: Circle(), tint: tint).padding(5)',
            '.matchedGeometryEffect(id: "media-tab-selection", in: selectionNamespace)',
            '.spring(response: 0.30, dampingFraction: 0.88)',
            'iconSize: CGFloat = 27', 'FloatingMediaMetrics.sanitizedIconSize(iconSize)',
            '.font(.system(size: drawnIconSize, weight: .regular))',
            '.symbolRenderingMode(.monochrome)', 'if let customIcon = item.customIcon',
            '.padding(.horizontal, 2)', '.padding(.vertical, 4)', '.contentShape(Circle())',
            'MediaFloatingBarSurface(shape: Circle())', 'diameter: FloatingMediaMetrics.compactHeight',
        ]:
            self.assertIn(expression, source)
        ring = selection.split('public struct MediaGlassSelectionSurface', 1)[1]
        self.assertIn('shape.stroke(Color.primary.opacity(', ring)
        self.assertIn('shape.fill(Color.primary.opacity(scheme == .dark ? 0.15 : 0.08))', ring)
        self.assertIn('if contrast == .increased || differentiate {', ring)
        self.assertNotIn('MediaGlassSelectionTint.resolve(', ring)
        self.assertNotIn('.symbolRenderingMode(.hierarchical)', source)
        self.assertNotIn(' LiquidGlassGroup', source)
        self.assertNotIn('ymDockSurface', source)
        self.assertNotIn('capsuleStretching', source)

    def test_narrow_widths_wrap_instead_of_horizontal_scroll(self):
        source = BAR.read_text()
        self.assertIn('columns = mainCount > 0 ? min(mainCount, max(1, Int(mainSpace / Self.minimumHitSize))) : 0', source)
        self.assertNotIn('ScrollView(.horizontal', source)
        self.assertIn('rows = columns > 0 ? (mainCount + columns - 1) / columns : 0', source)

    def test_caption_and_height_follow_reading_baseline(self):
        source = BAR.read_text()
        self.assertIn('VStack(spacing: 0)', source)
        self.assertIn('Text(item.title).font(.system(size: labelFontSize, weight: .semibold))', source)
        self.assertIn('line * (accessibilityText ? 2 : 1) + 2', source)
        self.assertIn('FloatingMediaMetrics.visibleHeight(iconSize: drawnIconSize, lineHeight: labelLineHeight', source)
        self.assertIn('touchHeight = max(Self.compactHeight, rowHeight.isFinite ? rowHeight : Self.compactHeight)', source)

    def test_container_reserves_scroll_content_only(self):
        source = BAR.read_text()
        self.assertIn('.contentMargins(.bottom, isPresented ? barHeight : 0, for: .scrollContent)', source)
        self.assertIn('.contentMargins(.bottom, isPresented ? barHeight : 0, for: .scrollIndicators)', source)
        self.assertIn('.overlay(alignment: .bottom) {', source)
        self.assertNotIn('safeAreaInset(edge: .bottom', source)


class FilmBar(unittest.TestCase):
    def test_uses_shared_bar_and_preserves_reading_labels_rule(self):
        source = FILM.read_text()
        self.assertIn('private var hidesFloatingDockLabels: Bool {', source)
        self.assertIn('dynamicType.isAccessibilitySize', source)
        self.assertIn('title: "资源库"', source)
        self.assertIn('title: "我的"', source)
        self.assertIn('MediaFloatingTabBar(', source)
        self.assertIn('hidesLabels: hidesFloatingDockLabels', source)
        self.assertIn('tint: Brand.accent', source)
        self.assertIn('accessibilityIdentifier: "local.dock.home"', source)
        self.assertIn('accessibilityIdentifier: "local.search"', source)
        self.assertNotIn('accessibilityIdentifier: "local.dock.history"', source)
        self.assertNotIn('accessibilityIdentifier: "local.push"', source)
        self.assertNotIn('id: "history"', source)
        self.assertNotIn('id: "push"', source)
        self.assertIn('case .settings, .more, .push: "settings"', source)
        self.assertIn('case .favorites, .history, .profile, .downloads: "profile"', source)
        self.assertNotIn('private func dock(availableWidth: CGFloat)', source)
        self.assertNotIn('private func dockButton(_ entry: AppSection', source)
        self.assertNotIn('private func searchButton(width: CGFloat)', source)
        self.assertNotIn('private func pushButton(width: CGFloat)', source)
        self.assertNotIn('localDockHitRegions(frames:', source)

    def test_music_strip_keeps_shared_capsule_style(self):
        source = FILM.read_text()
        music = source.split('if store.music.showsStrip', 1)[1].split('MediaFloatingTabBar(', 1)[0]
        self.assertIn('MusicMiniPlayer().frame(height: LocalDockLayout.musicHeight)', music)
        self.assertIn('.localGlassSurface(cornerRadius: 28)', music)
        self.assertIn('.padding(.horizontal, LocalDockLayout.horizontalPadding)', music)


class DramaBar(unittest.TestCase):
    def test_uses_shared_bar_with_measured_container(self):
        source = DRAMA.read_text()
        self.assertIn('import ReadccMediaChrome', source)
        self.assertIn('MediaFloatingTabBar(', source)
        self.assertIn('hidesLabels: hidesFloatingTabLabels', source)
        self.assertIn('tint: STVTheme.accent', source)
        self.assertIn('.mediaFloatingTabBar(isPresented: showsFloatingBar) { floatingBar() }', source)
        self.assertNotIn('safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: reserveBottomBar ? GlassTabBar.clearance : 0) }', source)
        self.assertNotIn('private struct Stack<V: View>: View {', source)
        self.assertIn('private struct Stack<V: View, Bar: View>: View {', source)

    def test_keeps_wide_rail_but_not_capsule_on_root_overlay(self):
        source = DRAMA.read_text()
        self.assertIn('if showNav && metrics.useRail {', source)
        self.assertIn('GlassNavigationRail(selection: $tab, items: items)', source)
        self.assertIn('showsFloatingBar: paths[idx].isEmpty && !metrics.useRail', source)
        self.assertNotIn('.overlay(alignment: .bottom) {\n                    if showNav && !metrics.useRail {', source)


class SettingsAndFavorites(unittest.TestCase):
    def test_history_and_push_are_available_from_settings(self):
        settings = SETTINGS.read_text()
        self.assertIn('LocalSettingsCard(symbol: AppSection.history.icon, title: "观看记录") { PlaybackHistoryView() }', settings)
        self.assertIn('LocalSettingsCard(symbol: AppSection.push.icon, title: "推送") { LocalPushView() }', settings)
        history = HISTORY.read_text()
        self.assertIn('(store.section == .history || store.section == .profile || store.section == .settings || store.section == .more)', history)
        self.assertIn('RouteLink { PlaybackHistoryView() }', (FILM.parent / 'FilmViewingBoard.swift').read_text())

    def test_film_favorites_use_perforated_ticket_cards(self):
        source = FAVORITES.read_text()
        self.assertIn('FavoriteFilmTicket(video: video)', source)
        self.assertIn('private struct FavoriteTicketShape: InsettableShape', source)
        self.assertIn('private struct FavoriteTicketBarcode: View', source)
        self.assertIn('FavoriteTicketPerforation()', source)
        self.assertIn('PosterImage(url: video.poster, headers: video.posterHeaders)', source)
        self.assertIn('.favoriteMenu(.video(video), name: video.videoName)', source)
        self.assertIn('store.favorites.removeTitle(video)', source)
        self.assertNotIn('FavoriteFilmCard(video: video)', source)
        ticket = source.split('struct FavoriteFilmTicket: View', 1)[1].split('private struct FavoriteTicketPerforation', 1)[0]
        self.assertIn('FavoriteFilmTicket(video: video)', (FILM.parent / 'FilmViewingBoard.swift').read_text())
        self.assertNotRegex(ticket.lower(), r'\b(rating|score|tmdb|imdb)\b')
        self.assertIn('.frame(width: 44, height: 44)', ticket)
        self.assertIn('bounds.maxX - min(63, bounds.width / 3)', source)


class FilmLayout(unittest.TestCase):
    def test_scroll_reservation_uses_measured_bar_height(self):
        source = LAYOUT.read_text()
        self.assertIn('59 + (showsMusic ? musicHeight + musicSpacing : 0)', source)
        self.assertNotIn('topPadding + dockHeight + bottomPadding + (showsMusic', source)
        navigation = FILM.read_text()
        self.assertIn('LocalFloatingDockHeightKey.self, value: geometry.size.height', navigation)
        self.assertIn('measuredDockHeight > 0 ? measuredDockHeight', navigation)
        self.assertIn('MediaFloatingKeyboardObserver(isVisible: $keyboardVisible)', navigation)
        self.assertNotIn('publisher(for: UIResponder.keyboardWillShowNotification)', navigation)


class ReaderSettingsOwnership(unittest.TestCase):
    def test_settings_presentation_is_outside_conditional_controls(self):
        reader = (ROOT / 'Modules/Features/FixedPageReader/FixedPageReaderView.swift').read_text()
        root, overlay = reader.split('struct FixedPageReaderControlsOverlay: View', 1)
        self.assertIn('@State private var showReaderSettings = false', root)
        self.assertIn('.sheet(isPresented: $showReaderSettings, onDismiss:', root)
        self.assertIn('onOpenSettings: { showReaderSettings = true }', root)
        self.assertIn('onClose: { showReaderSettings = false }', root)
        self.assertNotIn('.sheet(', overlay.split('struct FixedPageReaderSettingsView', 1)[0])
        self.assertNotIn('@State private var showSettings', overlay)
        dismissal = root.split('.sheet(isPresented: $showReaderSettings, onDismiss:', 1)[1].split('FixedPageReaderSettingsView(', 1)[0]
        self.assertIn('showTouchZoneEditor = true', dismissal)
        self.assertIn('readerSettingsPaywallFeature = feature', dismissal)
        self.assertIn('if UIAccessibility.isVoiceOverRunning { state.showControls = true }', root)

    def test_idle_regression_waits_without_changing_settings(self):
        test = (ROOT / 'Tests/iOS-UI/DetailReaderBackSwipeUITests.swift').read_text()
        idle = test.split('func testMangaSettingsStayOpenWhileIdleUntilExplicitClose()', 1)[1].split('func testMangaSettingsStayOpenWhenChangingDefaultMode()', 1)[0]
        self.assertIn('timeout: 10), .timedOut', idle)
        self.assertIn('close.tap()', idle)
        self.assertIn('Reading Progress', idle)
        self.assertNotIn('Webtoon', idle)


class RealSwiftGeometry(unittest.TestCase):
    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable: real Swift geometry fixture NOT executed')
    def test_actual_media_and_reading_metrics_agree(self):
        media = BAR.read_text().split('public struct FloatingMediaMetrics: Equatable {', 1)[1].split('private struct FloatingMediaContentsLayout', 1)[0]
        baseline = (ROOT / 'Modules/SharedUI/Adaptive/FloatingRootTabBar.swift').read_text().split('struct FloatingRootTabBarLayout:', 1)[1].split('/// A presentation of', 1)[0]
        # Use the full real layout struct, stopping at its balanced closing brace.
        def balanced(text):
            start = text.index('{')
            level = 1
            for index in range(start + 1, len(text)):
                level += (text[index] == '{') - (text[index] == '}')
                if level == 0:
                    return text[:index + 1]
            raise AssertionError('unbalanced Swift struct')
        reading = balanced('struct FloatingRootTabBarLayout:' + baseline)
        # Both declarations now use the product metrics, with no test doubles.
        swift = 'import Foundation\n' + reading + '\npublic struct FloatingMediaMetrics: Equatable {' + media + '''
        let normal = FloatingMediaMetrics.visibleHeight(lineHeight: 34.0 / 3, hidesLabels: false, accessibilityText: false)
        precondition(normal == 55)
        let ref = FloatingMediaMetrics(availableWidth: 393, mainCount: 4, hasDetached: true, rowHeight: normal)
        let x = (393 - ref.contentWidth) / 2
        let y = 852 - 34 + FloatingMediaMetrics.bottomOverlap(safeAreaBottom: 34) - ref.totalHeight
        precondition(x == 21 && y == 776 && ref.capsuleWidth == 288 && ref.itemWidth == 71)
        precondition(x + ref.capsuleWidth + ref.gap == 317 && ref.detachedHitWidth == 55)
        precondition(ref.itemWidth - 4 == 67 && ref.touchHeight - 8 == 47)
        precondition(FloatingMediaMetrics.bottomOverlap(safeAreaBottom: 0) == 0)
        precondition(FloatingMediaMetrics.bottomOverlap(safeAreaBottom: .nan) == 0)
        precondition(FloatingMediaMetrics.bottomOverlap(safeAreaBottom: 85) == 13)
        for width in [CGFloat(200), 240, 320, 390, 744] {
            for count in 0...5 {
                for detached in [false, true] {
                    for height in [CGFloat(52), 60, 113] {
                        let r = FloatingRootTabBarLayout(availableWidth: width, mainTabCount: count, hasSearch: detached, height: height)
                        let m = FloatingMediaMetrics(availableWidth: width, mainCount: count, hasDetached: detached, rowHeight: height)
                        precondition(r.capsuleWidth == m.capsuleWidth && r.totalHeight == m.totalHeight)
                        precondition(r.columns == m.columns && r.rows == m.rows && r.contentWidth == m.contentWidth)
                        precondition(m.contentWidth <= width && (count == 0 || m.itemWidth >= 48))
                        precondition(!detached || m.detachedHitWidth == 55)
                        precondition(count == 0 || m.mainHeight == CGFloat(m.rows) * max(55, height) + CGFloat(m.rows-1) * 4)
                    }
                }
            }
        }
        print("PASS real Swift geometry: 180 layouts")
        '''
        with tempfile.TemporaryDirectory() as temp:
            source = pathlib.Path(temp) / 'main.swift'
            executable = pathlib.Path(temp) / 'geometry'
            source.write_text(swift)
            subprocess.run(['swiftc', '-swift-version', '5', str(source), '-o', str(executable)], check=True)
            subprocess.run([str(executable)], check=True)


if __name__ == '__main__':
    unittest.main()
