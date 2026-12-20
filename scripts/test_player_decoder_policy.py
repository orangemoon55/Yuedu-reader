#!/usr/bin/env python3
"""Player source contracts; NOT native UI/playback/typecheck evidence.

The optional Swift test compiles the actual Foundation policy and fixture, not
an independent Python reimplementation. Missing swiftc is an explicit SKIP.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
KS = ROOT / 'Packages/YingxiaFilmUI/Vendor/KSPlayer/Sources/KSPlayer'


def swift_declaration(text, marker):
    """Extract these simple production declarations byte-for-byte, not a model."""
    start = text.index(marker)
    opening = text.index('{', start)
    depth = 1
    for index in range(opening + 1, len(text)):
        depth += (text[index] == '{') - (text[index] == '}')
        if depth == 0:
            return text[start:index + 1]
    raise AssertionError('unterminated Swift declaration: ' + marker)


def native_wrapper_declarations():
    defines = (KS / 'AVPlayer/PlayerDefines.swift').read_text()
    ffmpeg = (KS / 'MEPlayer/AVFFmpegExtension.swift').read_text()
    declarations = [
        'import Foundation\npublic let KSPlayerErrorDomain = "KSPlayerErrorDomain"',
        swift_declaration(defines, 'public enum KSPlayerErrorCode: Int'),
        swift_declaration(defines, 'extension KSPlayerErrorCode: CustomStringConvertible'),
        swift_declaration(defines, 'extension NSError {\n    convenience init(errorCode: KSPlayerErrorCode, userInfo:'),
        swift_declaration(ffmpeg, 'public struct AVError: Error, Equatable'),
        swift_declaration(ffmpeg, 'public extension NSError {\n    convenience init(errorCode: KSPlayerErrorCode, avErrorCode:'),
        # Display text only; no FFmpeg/AVFramework linking is needed for this fixture.
        'extension String { init(avErrorCode code: Int32) { self = "fixture status \\(code)" } }',
    ]
    return '\n\n'.join(declarations)


class PlayerDecoderContracts(unittest.TestCase):
    def test_five_tools_normalize_artwork_not_only_button_frames(self):
        mobile = (UI / 'MobilePlayer.swift').read_text()
        glyph = (UI / 'PlayerToolbarGlyph.swift').read_text()
        tools = mobile.split('private var landscapeQuickTools:', 1)[1].split('private var landscapeMoreMenu:', 1)[0]
        self.assertEqual(tools.count('landscapePanelButton('), 4)
        self.assertIn('landscapeMoreMenu', tools)
        self.assertIn('HStack(spacing: DSPlayerChrome.landscapeToolSpacing)', tools)
        self.assertRegex(mobile, r'landscapeToolSpacing: CGFloat = 8\b')
        for token in ('.resizable()', '.scaledToFit()', 'artworkSize: CGFloat = 24',
                      'targetSize: CGFloat = 44', '.contentShape(Rectangle())', '.accessibilityHidden(true)'):
            self.assertIn(token, glyph)
        self.assertIn('PlayerToolbarGlyph(symbol: "ellipsis.circle")', mobile)
        self.assertIn('PlayerToolbarGlyph(symbol: symbol)', mobile)
        self.assertIn('.accessibilityLabel(panel.localizedTitle)', mobile)
        self.assertIn('identifier ?? "player.panel." + panel.rawValue', mobile)

    def test_manual_decoder_menu_has_one_real_selection_path(self):
        mobile = (UI / 'MobilePlayer.swift').read_text()
        failure = (UI / 'PlayerView.swift').read_text()
        menu = (UI / 'PlayerDecoderMenu.swift').read_text()
        self.assertEqual(mobile.count('PlayerDecoderMenu(session: session, used: poke)'), 2)
        self.assertEqual(failure.count('PlayerDecoderMenu(session: session, used: poke)'), 2)
        for token in ('PlaybackDecoderChoice.allCases', 'session.chooseDecoder(choice)',
                      'session.decoderChoice == choice', 'session.availableDecoders.contains(choice)',
                      'accessibilityValue(session.decoderChoice.localizedTitle)', '"player.decoder."'):
            self.assertIn(token, menu)
        quality = mobile.split('private var qualityPanel:', 1)[1].split('private var audioPanel:', 1)[0]
        self.assertNotIn('chooseDecoder', quality)

    def test_policy_is_finite_and_has_no_text_or_timer_heuristics(self):
        policy = (CORE / 'PlaybackDecoderPolicy.swift').read_text()
        self.assertIn('choice == .automatic, failure == .decoder', policy)
        self.assertIn('available.contains($0) && !attempted.contains($0)', policy)
        self.assertIn('attempted.insert(next); active = next', policy)
        self.assertIn('attempted = [active]', policy)
        self.assertNotIn('localizedDescription', policy)
        self.assertNotIn('Task.sleep', policy)
        for token in ('NSURLErrorCancelled', 'NSUserCancelledError', 'protectedContent',
                      'NSUnderlyingErrorKey', 'seen.count <= 16', 'AVERROR_EXIT'):
            self.assertIn(token, policy)

    def test_session_rotates_only_confirmed_decoder_errors(self):
        session = (UI / 'IOSPlaybackSession.swift').read_text()
        failed = session.split('private func finished(', 1)[1].split('func saveHistory(', 1)[0]
        self.assertIn('if kind == .cancelled { return }', failed)
        self.assertIn('if kind == .decoder, playing != nil, currentPrepared != nil,', failed)
        self.assertIn('decoderPolicy.next(after: kind, available: availableDecoders)', failed)
        self.assertIn('if kind == .network, PlaybackDropRecovery.isDrop(failure), recoverPlayback()', failed)
        self.assertNotIn('else if recoverPlayback()', failed)
        self.assertNotIn('decoderRecoveryAttempts', session)
        self.assertIn('engine.setDecoder(decoderPolicy.active)', session)
        self.assertGreaterEqual(session.count('engine.mediaID == generation.uuidString'), 3)
        self.assertGreaterEqual(session.count('decoderPolicy.beginMedia()'), 4)
        ready = session.split('private func ready()', 1)[1].split('private func updateSubtitles()', 1)[0]
        self.assertNotIn('decoderPolicy.beginMedia()', ready)

    def test_reopen_preserves_transport_tracks_and_invalidates_old_async_work(self):
        session = (UI / 'IOSPlaybackSession.swift').read_text()
        reopen = session.split('private func reopenCurrent()', 1)[1].split('private func activateVideoCache()', 1)[0]
        for token in ('guard ownsAudioLease', 'recovery?.cancel()', 'preparation?.cancel()',
                      'cachePreparationID = UUID()', 'cachePreparation?.cancel()', 'discardUpcoming()',
                      'pendingResume ?? position', 'failedPlaybackPaused ?? paused',
                      'let selections = engine.selections', 'generation = UUID()',
                      'restoringPosition = false; seekingSegment = false', 'selections: selections'):
            self.assertIn(token, reopen)
        self.assertLess(reopen.index('generation = UUID()'), reopen.index('open(prepared'))
        self.assertIn('if keepPausedAfterRestore { engine.pause() }', session)
        self.assertIn('failedPlaybackPaused = failedPlaybackPaused ?? paused', session)
        self.assertIn('guard !paused, error == nil else { return }', session)

    def test_native_callbacks_carry_error_atomically_and_reject_stale_core(self):
        engine = (UI / 'KSPlaybackEngine.swift').read_text()
        self.assertIn('message, cause in', engine)
        self.assertIn('terminalDecoder: true, cause: cause', engine)
        self.assertGreaterEqual(engine.count('self.openID == activeOpen'), 4)
        self.assertIn('guard owns(player), !failedVideo else { return }', engine)
        self.assertIn('return // The failure callback may have opened a different core.', engine)
        self.assertIn('terminalDecoder: Bool = false', engine)
        self.assertIn('options.allowsVideoSoftwareFallback = false', engine)
        self.assertIn('requiresNativeDolbyVision == true', engine)
        self.assertIn('return nativeOnly ? [.hardware] : [.hardware, .software]', engine)

    def test_native_implicit_fallback_is_opt_out_for_other_hosts(self):
        options = (KS / 'AVPlayer/KSOptions.swift').read_text()
        tracks = (KS / 'MEPlayer/MEPlayerItemTrack.swift').read_text()
        self.assertIn('allowsVideoSoftwareFallback = true', options)
        self.assertIn('allowsVideoSoftwareFallback || !hardwareDecode', options)
        self.assertIn('((String, NSError) -> Void)?', options)
        self.assertIn('self.options.allowsVideoSoftwareFallback', tracks)
        self.assertIn('onVideoDecoderFailed?(message, diagnostic)', tracks)
        self.assertIn('return UnavailableHardwareDecode()', tracks)
        self.assertIn('return UnavailableDolbyVisionDecode()', tracks)

    def test_decoder_localizations_exist_once_for_all_package_languages(self):
        files = list((CORE / 'Resources').glob('*.lproj/Localizable.strings'))
        self.assertEqual(len(files), 4)
        for file in files:
            text = file.read_text()
            for key in ('Decoder', 'Hardware Decoder', 'Software Decoder', 'Automatic'):
                self.assertEqual(len(re.findall(rf'(?m)^"{re.escape(key)}"\s*=', text)), 1, f'{file}: {key}')

    def test_existing_nonfilm_engine_paths_are_not_replaced(self):
        reader = (ROOT / 'Modules/Features/Reader/Video/VideoPlaybackController.swift').read_text()
        drama = (ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Playback/PlaybackCoordinator+Failover.swift').read_text()
        self.assertIn('ksKernel.open(stream)', reader)
        self.assertIn('canTryOtherEngine', drama)
        self.assertNotIn('PlaybackDecoderPolicy', reader + drama)

    def test_real_native_wrapper_path_is_normalized_before_both_gates(self):
        declarations = native_wrapper_declarations()
        self.assertIn('let underlyingError = AVError(code: avErrorCode)', declarations)
        self.assertIn('userInfo: [NSUnderlyingErrorKey: underlyingError]', declarations)
        self.assertIn('public var code: Int32', declarations)
        engine = (UI / 'KSPlaybackEngine.swift').read_text()
        self.assertIn('onFinish?(error.map { KSPlayerErrorNormalization.normalize($0) })', engine)
        normalizer = (KS / 'AVPlayer/KSPlayerErrorNormalization.swift').read_text()
        self.assertLess(normalizer.index('error as? AVError'), normalizer.index('error as NSError'))
        self.assertIn('"KSPlayer.NativeIO", code: Int(native.code)', normalizer)
        drop = (CORE / 'PlaybackDropRecovery.swift').read_text()
        policy = (CORE / 'PlaybackDecoderPolicy.swift').read_text()
        self.assertIn('case "KSPlayer.NativeIO", "KSPlayer.NativeCodec":', drop)
        self.assertIn('guard PlaybackDecoderFailurePolicy.classify(error) == .network', drop)
        self.assertIn('PlaybackDropRecovery.nativeConnectionFailures.contains(failure.code)', policy)
        self.assertIn('POSIXErrorCode.ETIMEDOUT', drop)
        self.assertNotIn('[-5, -110, -104, -101, -111]', policy)
        fixture = (ROOT / 'scripts/fixtures/player_native_error_wrapper.swift').read_text()
        self.assertIn('NSError(errorCode: wrapper, avErrorCode: code)', fixture)
        self.assertIn('KSPlayerErrorCode.formatOpenInput, .readFrame', fixture)
        self.assertIn('!PlaybackDropRecovery.isDrop(error)', fixture)

    def test_real_native_wrapper_swift_fixture(self):
        compiler = shutil.which('swiftc')
        if not compiler:
            self.skipTest('swiftc unavailable: REAL KSPlayer Swift AVError wrapper fixture NOT compiled or executed')
        with tempfile.TemporaryDirectory(prefix='readcc-native-error-fixture-') as temp:
            temp = Path(temp)
            declarations = temp / 'KSNativeDeclarations.swift'
            declarations.write_text(native_wrapper_declarations())
            binary = temp / 'native-errors'
            subprocess.run([compiler, '-swift-version', '6', '-parse-as-library',
                            str(declarations), str(KS / 'AVPlayer/KSPlayerErrorNormalization.swift'),
                            str(CORE / 'PlaybackDecoderPolicy.swift'), str(CORE / 'PlaybackDropRecovery.swift'),
                            str(ROOT / 'scripts/fixtures/player_native_error_wrapper.swift'),
                            '-o', str(binary)], check=True, timeout=120)
            subprocess.run([str(binary)], check=True, timeout=30)

    def test_production_swift_fixture(self):
        compiler = shutil.which('swiftc')
        if not compiler:
            self.skipTest('swiftc unavailable: production Swift fixture NOT compiled or executed; no native playback/UI evidence')
        with tempfile.TemporaryDirectory(prefix='readcc-decoder-fixture-') as temp:
            binary = Path(temp) / 'decoder-policy'
            subprocess.run([compiler, '-swift-version', '6', '-parse-as-library',
                            str(CORE / 'PlaybackDecoderPolicy.swift'),
                            str(CORE / 'PlaybackDropRecovery.swift'),
                            str(ROOT / 'scripts/fixtures/player_decoder_policy.swift'),
                            '-o', str(binary)], check=True, timeout=120)
            subprocess.run([str(binary)], check=True, timeout=30)


if __name__ == '__main__':
    unittest.main(verbosity=2)
