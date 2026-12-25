#!/usr/bin/env python3
"""ReadCC 59 player chrome contracts; source-only, not UIKit/runtime playback evidence."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
PLAYER = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/MobilePlayer.swift'

def src(path):
    return (ROOT / path).read_text()

class PlayerChrome59Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.player = PLAYER.read_text()
        cls.project = src('Yuedu-Reader.xcodeproj/project.pbxproj')
        cls.config = src('xcconfig/Yuedu-reader_version.xcconfig')
        cls.metadata = src('Build/ReadccUnified/BUILD_METADATA.json')

    def test_landscape_reference_layout_is_ui_only(self):
        for marker in (
            'private var isLandscapePlayer',
            'private var landscapeTopRow',
            'private var landscapeQuickTools',
            'private var landscapeMoreMenu',
            'private var landscapeBottomControls',
            'private var landscapePrimaryActions',
            'private var landscapeQualityTitle',
            'emphasizedTime: isLandscapePlayer',
        ):
            self.assertIn(marker, self.player)

    def test_reference_controls_keep_existing_actions_and_accessibility(self):
        for marker in (
            'landscapePanelButton(.cast,', 'landscapePanelButton(.aspect,',
            'landscapePanelButton(.danmaku,', 'landscapePanelButton(.audio,',
            'landscapeMoreMenu', 'togglePanel(.quality)', 'togglePanel(.episodes)', 'togglePanel(.speed)',
            'session.togglePlayback(); poke()', 'player.playPause', 'player.next',
            'player.more', 'player.panel.quality', 'player.panel.episodes',
            'player.panel.speed', 'player.fullScreen', 'panel.localizedTitle',
        ):
            self.assertIn(marker, self.player)
        menu = self.player.split('private var landscapeMoreMenu: some View {', 1)[1].split('private var landscapeTitle:', 1)[0]
        self.assertIn('$0 == .video', menu)
        self.assertGreaterEqual(self.player.count('.accessibilityLabel('), 18)

    def test_quality_and_episodes_are_real_player_actions_not_decoder_aliases(self):
        quality = self.player.split('private var qualityPanel: some View {', 1)[1].split('private var audioPanel:', 1)[0]
        self.assertIn('session.qualities', quality)
        self.assertIn('session.choose(quality:', quality)
        self.assertNotIn('decoderChoices', quality)
        self.assertNotIn('视频解码', quality)
        self.assertIn('case .episodes: CompactPlayerQueuePanel(channel: channel)', self.player)
        self.assertIn('case .quality: qualityPanel', self.player)

    def test_quality_selection_re_resolves_source_and_reopens_playback(self):
        catalog = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Catalog.swift')
        registry = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/PlaybackQualityRegistry.swift')
        ios = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/IOSPlaybackSession.swift')
        resolved = catalog.split('public func resolvePlayback(_ plan:', 1)[1].split('private func resolveSelectedPlayback', 1)[0]
        self.assertIn('PlaybackQualityRegistry.register(channel.url, client: self, plan: plan, selected: choice.id)', resolved)
        self.assertIn('entry.client.resolvePlayback(entry.plan, choice: choice)', registry)
        self.assertIn('if let quality {', registry)
        self.assertIn('entry.plan.choices.first(where: { $0.id == quality })', registry)
        self.assertIn('entry.plan.choices.first(where: { $0.id == entry.selected })', registry)
        self.assertIn('guard let choice else { return nil }', registry)
        self.assertNotIn('entry.plan.choices.first else', registry)
        self.assertIn('self.qualities = !sourceQualities.isEmpty ? sourceQualities : !liveQualities.isEmpty ? liveQualities : dashQualities', ios)
        self.assertIn('DashStreams.qualities(for: next.url)', ios)
        self.assertNotIn('DashStreams.qualities(for: prepared.url)', ios)
        dash = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/DashStreams.swift')
        services = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/MobileMediaServices.swift')
        self.assertIn('if let wanted = named ?? quality, let match = sources.first(where: { $0.quality == wanted })', dash)
        self.assertIn('if let files = DashStreams.files(for: url), let video = files.video.first', services)
        self.assertIn('url = video; headers = files.headers', services)
        self.assertIn('self.automatic = next.url', ios)
        self.assertIn('if let quality, !qualities.contains(where: { $0.id == quality }) { return }', ios)
        choose = ios.split('func choose(quality: Int?) {', 1)[1].split('func chooseDecoder(', 1)[0]
        for marker in (
            'sourceChannel?.url ?? channel.url',
            'PlaybackQualityRegistry.resolve(for: sourceURL, quality: requested)',
            'self.qualities.first { $0.id == id }?.url',
            '?? self.automatic',
            'let prepared = try await self.prepare(next)',
            'self.pendingResume = savedPosition',
            'self.open(prepared, channel: next)',
        ):
            self.assertIn(marker, choose)
        quality = self.player.split('private var qualityPanel: some View {', 1)[1].split('private var audioPanel:', 1)[0]
        self.assertIn('session.choose(quality: nil)', quality)
        self.assertIn('session.choose(quality: quality.id)', quality)
        panels = self.player.split('private var availablePanels: [LocalPlayerPanel] {', 1)[1].split('@ViewBuilder private func localPanelContent', 1)[0]
        self.assertIn('if session.qualities.count > 1 { panels.insert(.quality, at: 1) }', panels)
        landscape = self.player.split('private var landscapePrimaryActions: some View {', 1)[1].split('private var landscapeQualityTitle:', 1)[0]
        self.assertIn('if session.qualities.count > 1 {', landscape)

    def test_landscape_keeps_title_artwork_and_media_badges(self):
        controls = self.player.split('private var controls: some View {', 1)[1].split('// MARK: Top row', 1)[0]
        self.assertIn('if isLandscapePlayer { landscapeInfoRow } else { infoRow }', controls)
        metadata = self.player.split('private var landscapeInfoRow: some View {', 1)[1].split('private func landscapePanelButton', 1)[0]
        self.assertIn('PlayerTitleLogo(channel: channel, compact: true)', metadata)
        self.assertIn('PlayerMediaBadges(session: session, channel: channel)', metadata)
        self.assertIn('player.landscape.metadata', metadata)

    def test_landscape_spacing_and_secondary_subtitle_action(self):
        controls = self.player.split('private var controls: some View {', 1)[1].split('// MARK: Top row', 1)[0]
        self.assertIn('landscapeEdgeInset', controls)
        self.assertIn('landscapeVerticalInset', controls)
        self.assertIn('VStack(spacing: isLandscapePlayer ? DSPlayerChrome.landscapeTimelineSpacing : 0)', controls)
        self.assertNotIn('landscapeRowSpacing', controls)
        self.assertRegex(self.player, r'static let landscapeTimelineSpacing:\s*CGFloat\s*=\s*4\b')
        bottom = self.player.split('private var landscapeBottomControls: some View {', 1)[1].split('private var landscapePrimaryActions:', 1)[0]
        self.assertIn('.padding(.top, seekable ? 0 : DSPlayerChrome.landscapeTimelineSpacing)', bottom)
        self.assertRegex(controls, r'if seekable \{\s+VStack\(spacing: 0\) \{\s+bottomRow\s+localBottomControls')
        self.assertIn('static let landscapeControlSize: CGFloat = 44',self.player)
        tools = self.player.split('private var landscapeQuickTools: some View {', 1)[1].split('private var landscapeMoreMenu', 1)[0]
        self.assertLessEqual(tools.count('landscapePanelButton('), 5)
        menu = self.player.split('private var landscapeMoreMenu: some View {', 1)[1].split('private var landscapeTitle:', 1)[0]
        self.assertIn('$0 == .subtitle', menu)

    def test_hidden_background_and_exit_clear_transient_panels(self):
        # Check the mounted modifier chain, not an unused cleanup helper.
        presentations = self.player.split('private var playbackPresentations: some View {', 1)[1].split('private struct OrientationSample:', 1)[0]
        self.assertIn('playbackPresentations', self.player.split('private var playbackPresentations:', 1)[0])
        self.assertRegex(presentations, r'\.appOnChange\(of: chromeVisible\)\s*\{\s*_, visible in\s*if !visible\s*\{\s*localPanel = nil; keyboardTop = nil\s*\}')
        self.assertRegex(presentations, r'\.appOnChange\(of: scenePhase\)\s*\{\s*_, phase in\s*if phase != \.active\s*\{\s*localPanel = nil; keyboardTop = nil\s*\}')
        disappearance = presentations.split('.onDisappear {', 1)[1]
        for action in ('localPanel = nil', 'keyboardTop = nil', 'hold(false)'):
            self.assertIn(action, disappearance)
        panel_change = presentations.split('.appOnChange(of: localPanel)', 1)[1].split('.appOnChange(of: chromeVisible)', 1)[0]
        self.assertIn('hold(panel != nil)', panel_change)
        self.assertIn('if panel == nil { keyboardTop = nil }', panel_change)
        self.assertIn('.allowsHitTesting(chromeVisible && !locked && localPanel != nil)', self.player)
        self.assertNotRegex(presentations, r'(?:session|engine)\.(?:pause|play|stop|shutdown|seek)\(')

    def test_ios_decoder_recovery_is_session_owned_and_other_platform_is_untouched(self):
        # The follow-up explicitly changes iOS decoder recovery. The old
        # UI-only 'all engine files untouched' assertion is no longer valid.
        import subprocess
        path = 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/'
        self.assertEqual(subprocess.run(['git', 'diff', '--quiet', '--', path + 'PlaybackView.swift']).returncode, 0)
        session = src(path + 'IOSPlaybackSession.swift')
        engine = src(path + 'KSPlaybackEngine.swift')
        self.assertIn('decoderPolicy.next(after: kind, available: availableDecoders)', session)
        self.assertIn('func chooseDecoder(_ choice: PlaybackDecoderChoice)', session)
        self.assertIn('self.openID == activeOpen', engine)
        self.assertIn('options.allowsVideoSoftwareFallback = false', engine)

    def test_pip_tone_maps_only_metadata_marked_hdr_video(self):
        compositor = src('Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/KSCompositedPictureInPicture.swift')
        self.assertIn('original.transferFunction == kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ', compositor)
        self.assertIn('original.transferFunction == kCVImageBufferTransferFunction_ITU_R_2100_HLG', compositor)
        self.assertIn('let imageOptions: [CIImageOption: Any] = toneMapToSDR ? [.toneMapHDRtoSDR: true] : [:]', compositor)
        self.assertNotIn('options: [.toneMapHDRtoSDR: true]', compositor)

        self.assertEqual(set(re.findall(r'CURRENT_PROJECT_VERSION\s*=\s*([^;]+);', self.project)), {'65'})
        self.assertIn('CURRENT_PROJECT_VERSION = 65', self.config)
        self.assertIn('"build": "65"', self.metadata)
        for lang in ('en', 'zh-Hans', 'zh-Hant', 'ja'):
            text = src(f'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Resources/{lang}.lproj/Localizable.strings')
            for key in ('Player Speed', 'Aspect Ratio', 'Video Track', 'Audio Track', 'Skip Intro and Outro'):
                self.assertEqual(len(re.findall(rf'(?m)^"{re.escape(key)}"\s*=', text)), 1, f'{lang}: {key}')

if __name__ == '__main__':
    unittest.main(verbosity=2)
