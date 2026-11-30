#!/usr/bin/env python3
"""Offline source/syntax regressions, not an Apple SDK typecheck or UI test.
Run: python3 Packages/CodaMusic/Tests/PlayerRegression/test_now_playing_poster.py
Requires the tree_sitter and tree_sitter_swift Python packages; no networking.
"""
import json
from pathlib import Path
import subprocess
import sys
import unittest

from tree_sitter import Language, Parser
import tree_sitter_swift

ROOT = Path(__file__).resolve().parents[4]
PLAYER = Path("Packages/CodaMusic/Sources/Coda/Features/Player")
BASE = "50e7ac7"
PARENT = "0d320ee47a1f6d9b7ccce7bd13572ca1a138ba54"
SWIFT = ["NowPlayingView.swift", "NowPlayingFluidBackground.swift", "NowPlayingPortraitArtwork.swift",
         "NowPlayingSoftMistBackground.swift", "NowPlayingPosterControls.swift", "NowPlayingPosterLayout.swift"]
PARSER = Parser(Language(tree_sitter_swift.language()))


def read(path):
    return (ROOT / path).read_text()


def baseline(path):
    return subprocess.check_output(["git", "show", f"{BASE}:{path}"], cwd=ROOT).decode()


def parent_source(path):
    return subprocess.check_output(["git", "show", f"{PARENT}:{path}"], cwd=ROOT).decode()


def functions(source):
    data = source.encode()
    result = {}

    def walk(node):
        if node.type == "function_declaration":
            name = node.child_by_field_name("name")
            if name:
                result.setdefault(data[name.start_byte:name.end_byte].decode(), []).append(
                    data[node.start_byte:node.end_byte].decode())
        for child in node.named_children:
            walk(child)
    walk(PARSER.parse(data).root_node)
    return result


class PlayerPosterRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.view = read(PLAYER / "NowPlayingView.swift")
        cls.old = baseline(PLAYER / "NowPlayingView.swift")

    def test_swift_syntax(self):
        paths = [PLAYER / name for name in SWIFT]
        paths.append(Path("Packages/CodaMusic/Tests/CodaCoreTests/NowPlayingPosterLayoutTests.swift"))
        for path in paths:
            with self.subTest(path=str(path)):
                tree = PARSER.parse((ROOT / path).read_bytes())
                self.assertFalse(tree.root_node.has_error, str(path))

    def test_existing_seek_volume_lyrics_and_landscape_functions_unchanged(self):
        old, new = functions(self.old), functions(self.view)
        for name in ["volumeControl", "phoneRegularLayout", "iPadRegularLayout", "desktopRegularLayout",
                     "landscapeLyricsColumn", "togglePlaylistPanel", "cancelScrubbing", "scrubber",
                     "timeLabels"]:
            with self.subTest(function=name):
                self.assertIn(name, old)
                self.assertEqual(old[name], new[name])

        # The requested phone-only return-to-preview branch is verified below;
        # remove only that exact new branch before the original byte equality.
        name = "portraitUtilityBar"
        self.assertEqual(len(new[name]), len(old[name]))
        self.assertEqual(len(new[name]), 1, "No extra overload may escape the exact branch comparison")
        current = new[name][0]
        phone_branch = '''if allowsArtwork && UIDevice.current.userInterfaceIdiom == .phone {
                    // Returning from queue/comments restores only the preview;
                    // the old single-column lyric toggle is not an entry point.
                    iPadPanelButton("chevron.backward", label: "返回播放", selected: false) {
                        portraitFullLyricsPresented = false
                        playlistTrack = nil
                        iPadPanel = .lyrics
                        registerPortraitControlsActivity()
                    }
                } else {
                '''
        self.assertEqual(current.count(phone_branch), 1)
        self.assertEqual(current.count('\n                }\n            }\n            .fixedSize'), 1)
        restored = current.replace(phone_branch, '', 1).replace(
            '\n                }\n            }\n            .fixedSize', '\n            }\n            .fixedSize', 1)
        self.assertEqual(old[name], [restored], "All original non-phone branches and controls must remain exact")

    def test_phone_full_lyrics_are_gesture_entered_and_instance_seekable(self):
        phone = self.view.split('private func phonePortraitLyricsLayout', 1)[1].split(
            'private var portraitShowsArtwork', 1)[0]
        self.assertIn('== .phone && size.height > size.width', self.view)
        for forbidden in ['portraitLyricsToggle', 'AppleMusicLyricsColumn', 'portraitControlsAutoHide']:
            self.assertNotIn(forbidden, phone)
        for token in ['NowPlayingPlayerGestureObserver(expanded: portraitFullLyricsPresented,',
                      'contextID: AnyHashable(PhonePortraitGestureContext',
                      'onLyrics: setPhonePortraitLyricsPresented, onDismiss: close',
                      'setPhonePortraitLyricsPresented(false)']:
            self.assertIn(token, phone)
        self.assertEqual(phone.count('portraitPlaybackControls('), 1)
        self.assertIn('phonePoster: true', phone)
        self.assertIn('.accessibilityAction(named: Text("显示完整歌词"))', phone)
        resident = self.view.split('private var hasLyricsColumn', 1)[0]
        reset = resident.split('.onChange(of: player.currentTrack?.id)', 1)[1]
        self.assertIn('portraitFullLyricsPresented = false', reset.split('#if os(macOS)', 1)[0])
        self.assertIn('.onChange(of: player.showNowPlaying)', resident)
        self.assertIn('phonePoster: Bool = false', self.view)
        self.assertIn('if phonePoster || portraitShowsArtwork', self.view)
        self.assertEqual(self.view.count('phonePoster: true'), 2)
        source = read(PLAYER / 'NowPlayingPortraitArtwork.swift')
        readonly = source.split('struct NowPlayingPortraitLyrics:', 1)[1].split('struct PortraitLyricsSwipeObserver:', 1)[0]
        for forbidden in ['Button(', 'player.seek', 'cursor.seek']:
            self.assertNotIn(forbidden, readonly)
        self.assertIn('.onTapGesture', readonly)
        self.assertIn('guard expanded, !dragging else { return }', readonly)
        self.assertIn('onSeek?(line)', readonly)
        for token in ['let renderedLyrics = player.lyrics', 'let renderedIdentity = player.nowPlayingLyricSeekIdentity',
                      'rendered: renderedIdentity, current: player.nowPlayingLyricSeekIdentity',
                      'lyricsUnchanged: renderedLyrics == player.lyrics',
                      'lineStillPresent: player.lyrics?.lines.contains(line) == true', 'player.seek(to: target)']:
            self.assertIn(token, phone)
        policy = read(PLAYER / 'NowPlayingPlayerGesturePolicy.swift')
        self.assertIn('NowPlayingPortraitLyricsSwipe.targetVisibility(translation: translation, expanded: expanded)', policy)
        self.assertIn('expanded ? translation.width > 0 : translation.width < 0', policy)
        self.assertIn('if !expanded && translation.width < 0 { return true }', source)
        self.assertIn('if expanded && translation.width > 0 { return false }', source)
        self.assertIn('abs(translation.width) >= minimumTravel', source)
        ui = read(Path('Tests/iOS-UI/CodaNowPlayingLyricsTouchUITests.swift'))
        self.assertEqual(ui.count('poster.swipeLeft()'), 3)
        self.assertNotIn('poster.swipeRight()', ui)
        self.assertIn('CGVector(dx: -104, dy: 5)', ui)
        self.assertIn('CGVector(dx: 108, dy: 4)', ui)
        self.assertNotIn('portraitFullLyricsReadOnly', ui)
        self.assertIn('.task(id: expanded)', readonly)
        self.assertIn('.onChange(of: cursor.activeIndex)', readonly)
        self.assertIn('guard expanded, !browsing, !voiceOver else { return }', readonly)
        observer = read(PLAYER / 'NowPlayingPlayerGestureObserver.swift')
        policy = read(PLAYER / 'NowPlayingPlayerGesturePolicy.swift')
        for token in ['recognizer.cancelsTouchesInView = false', 'acceptsStart(at point: CGPoint, hitView: UIView?)',
                      'NowPlayingPlayerGesturePolicy.contains(point, in: bounds)', 'view is UIControl',
                      'startContext = contextID', 'contextUnchanged: startContext == contextID && startExpanded == expanded',
                      'onDismiss?()', 'view.detach()']:
            self.assertIn(token, observer)
        for token in ['downwardTravel: CGFloat = 110', 'downwardDominance: CGFloat = 1.8',
                      'scrollAtTop && isDownward(translation)', 'contextUnchanged', 'targetVisibility']:
            self.assertIn(token, policy)
        self.assertNotIn('player.seek', observer)
        self.assertNotIn('player.stop', observer)

    def test_native_engine_and_shared_integrations_are_not_replaced(self):
        unchanged = [PLAYER / name for name in [
            "IOSSystemVolumeSlider.swift", "SongCommentsColumn.swift", "NowPlayingTrackDestinationLinks.swift"]]
        for path in unchanged:
            with self.subTest(path=str(path)):
                self.assertEqual(read(path), baseline(path))

        # IR01 may add only the iOS instance-identity seek gate; reversing those
        # exact deltas must recover the frozen aba source byte-for-byte, including macOS.
        path = PLAYER / "AppleMusicLyricsColumn.swift"
        current = read(path)
        original = subprocess.check_output(
            ["git", "show", f"{PARENT}:{path}"], cwd=ROOT).decode()
        ir01_changes = [
            ('''    #if os(iOS)
    @ObservedObject private var player = PlayerService.shared
    #else
    private var player: PlayerService { .shared }
    #endif''', '''    private var player: PlayerService { .shared }'''),
            ('''            #if os(iOS)
            let renderedIdentity = player.nowPlayingLyricSeekIdentity
            #else
            let renderedIdentity: NowPlayingLyricSeekIdentity? = nil
            #endif
''', ""),
            ('''                                viewportHeight: viewport.size.height,
                                playbackIdentity: renderedIdentity''',
             '''                                viewportHeight: viewport.size.height'''),
            ('''                                #if os(iOS)
                                guard isPresented, player.showNowPlaying,
                                      let target = NowPlayingLyricSeekPolicy.target(
                                        lyricTime: line.time, offset: player.lyricsTimeOffset,
                                        duration: player.duration, rendered: renderedIdentity,
                                        current: player.nowPlayingLyricSeekIdentity,
                                        lyricsUnchanged: lyrics == player.lyrics,
                                        lineStillPresent: player.lyrics?.lines.contains(line) == true) else { return }
                                #endif
''', ""),
            ('''                                #if os(iOS)
                                player.seek(to: target)
                                #else
                                player.seek(to: line.time - player.lyricsTimeOffset)
                                #endif''',
             '''                                player.seek(to: line.time - player.lyricsTimeOffset)'''),
            ('''    let playbackIdentity: NowPlayingLyricSeekIdentity?
''', ""),
            ('''            && lhs.playbackIdentity == rhs.playbackIdentity
''', ""),
        ]
        for added, removed in ir01_changes:
            with self.subTest(ir01_delta=added[:48]):
                self.assertEqual(current.count(added), 1)
                current = current.replace(added, removed, 1)
        self.assertEqual(current, original, "IR01 is the only AppleMusicLyricsColumn delta; preserve every other byte")

        bar_path = PLAYER / "PlayerBar.swift"
        bar, old_bar = read(bar_path), parent_source(bar_path)
        self.assertEqual(functions(old_bar), functions(bar), "Existing PlayerBar actions remain intact")
        self.assertIn("account.toggleLike(track: track)", bar)
        self.assertIn("localLibrary.favoriteIntent(for: track)", bar)
        self.assertIn("disabled(trackID == nil)", bar)

        service_path = Path("Packages/CodaMusic/Sources/Coda/Core/Player/PlayerService.swift")
        service, old_service = read(service_path), parent_source(service_path)
        old_functions, new_functions = functions(old_service), functions(service)
        intentionally_changed = {"activateAccount", "loadLyrics", "play", "resolveSource", "resolveAndLoad",
                                 "advanceOffline", "invalidateUnfinishedPlaybackResolution",
                                 "isCurrentPlaybackResolution", "selectLyricsSource", "startPlaying", "switchAudioQuality", "schedulePrefetch",
                                 "jumpTo", "playTrack", "addToPlayNext", "scrobbleStartIfNeeded", "restoreState"}
        for name in set(old_functions) | set(new_functions):
            if name not in intentionally_changed:
                self.assertEqual(old_functions.get(name), new_functions.get(name),
                                 f"Unrelated player behavior changed: {name}")
        resolve_and_load = new_functions["resolveAndLoad"][0]
        self.assertIn("&& track.musicProvider == .netease", resolve_and_load)
        self.assertNotIn("MusicProviderContext.shared.current", resolve_and_load)
        advance_offline = new_functions["advanceOffline"][0]
        self.assertIn("guard track.musicProvider == .netease else { return false }", advance_offline)
        current_resolution = new_functions["isCurrentPlaybackResolution"][0]
        self.assertIn("generation == resolveGeneration", current_resolution)
        self.assertIn("playbackProviderSession.check()", current_resolution)
        invalidate = new_functions["invalidateUnfinishedPlaybackResolution"][0]
        self.assertIn("guard trackResolution != nil, !deckLoaded else { return }", invalidate)
        self.assertIn("trackResolution?.task.cancel()", invalidate)
        self.assertIn("playbackProviderSession = nil", invalidate)
        for token in ["MusicPlaybackRouting.validate(track)", "MusicPlaybackRouting.url(for: track",
                      "MusicPlaybackRouting.preferredURL(for: track", "LyricsSource.saved(for: track)"]:
            self.assertIn(token, service)


    def test_queue_and_route_changes_are_exact_requested_expansions(self):
        frozen = "aba039a30629eaea78aba29579f2639c4e87335a"
        def check(name, replacements):
            path = PLAYER / name
            current = read(path)
            original = subprocess.check_output(["git", "show", f"{frozen}:{path}"], cwd=ROOT).decode()
            for added, previous in replacements:
                self.assertEqual(current.count(added), 1, (name, added))
                current = current.replace(added, previous, 1)
            self.assertEqual(current, original, name)
        check("IOSPlaybackQueueView.swift", [
            ("    #if os(iOS)\n    @State private var queueEditMode: EditMode = .inactive\n    #endif\n", ""),
            ("                #if os(iOS)\n                EditButton()\n                    .environment(\\.editMode, $queueEditMode)\n                    .accessibilityIdentifier(\"inlineQueueEditButton\")\n                #endif\n", ""),
            (".environment(\\.editMode, $queueEditMode)", ".environment(\\.editMode, .constant(.active))"),
        ])
        path = PLAYER / "PlaybackDeviceButton.swift"
        old = functions(subprocess.check_output(["git", "show", f"{frozen}:{path}"], cwd=ROOT).decode())
        new = functions(read(path))
        self.assertEqual(set(old), set(new))
        for name in old:
            if name not in {"layoutSubviews", "updateUIView"}:
                self.assertEqual(old[name], new[name], name)
        route = new["layoutSubviews"][0]
        for token in ["let side = max(0, min(44, min(bounds.width, bounds.height)))",
                      "bounds.midX - side / 2", "bounds.midY - side / 2", "fallback.frame = routeFrame",
                      "anchor.frame = routeFrame", "button.frame = bounds"]:
            self.assertIn(token, route)
        self.assertIn("view.centersIcon = centersIcon", new["updateUIView"][0])
        source = read(path)
        ios_source = source.split('#if os(macOS)', 1)[0]
        original = subprocess.check_output(['git', 'show', f'{frozen}:{path}'], cwd=ROOT).decode()
        self.assertEqual(source.split('#if os(macOS)', 1)[1], original.split('#if os(macOS)', 1)[1])
        self.assertNotIn('.offset(x: showsName ? 0 : 4)', ios_source)
        self.assertIn('centersIcon: !showsName', ios_source)

    def test_device_media_delta_in_newly_allowed_functions_is_exact(self):
        path = Path("Packages/CodaMusic/Sources/Coda/Core/Player/PlayerService.swift")
        old, new = functions(parent_source(path)), functions(read(path))
        # Each transform restores exactly the parent body: extra overloads,
        # unrelated mutations or widened exceptions cannot be hidden here.
        changes = {
            "jumpTo": ("$0.id == track.id && $0.musicIdentity == track.musicIdentity", "$0.id == track.id"),
            "playTrack": ("$0.id == track.id && $0.musicIdentity == track.musicIdentity", "$0.id == track.id"),
            "addToPlayNext": ('''        do { try MusicPlaybackRouting.validate(track) }
        catch { ToastCenter.shared.show(error.localizedDescription); return }
        if let current = currentTrack, current.isDeviceMedia || track.isDeviceMedia,
           current.deviceQueueScope != track.deviceQueueScope {
            ToastCenter.shared.show("请从对应音源或本机列表开始播放，不能跨来源插入此队列")
            return
        }
''', ""),
            "scrobbleStartIfNeeded": ("        guard !track.isDeviceMedia else { return }\n", ""),
            "restoreState": ('''                if !session.queue.isEmpty { _ = try MusicPlaybackRouting.validateQueue(session.queue) }
                for track in session.orderedQueue + session.playNext + [session.currentTrack] {
                    try MusicPlaybackRouting.validate(track)
                }''', '''                guard (session.currentTrack.platformSong?.source.rawValue ?? "netease") == MusicProviderContext.shared.current.rawValue else { recentContexts = []; return }'''),
        }
        for name, (added, original) in changes.items():
            with self.subTest(function=name):
                self.assertEqual(len(old[name]), 1)
                self.assertEqual(len(new[name]), 1)
                self.assertEqual(new[name][0].count(added), 1)
                self.assertEqual(new[name][0].replace(added, original, 1), old[name][0])

    def test_mac_renderer_implementation_retained(self):
        path = PLAYER / "NowPlayingFluidBackground.swift"
        old, new = baseline(path), read(path)
        marker = "private struct FluidBackgroundSurface"
        self.assertEqual(old.split(marker, 1)[1], new.split(marker, 1)[1])
        self.assertIn("#if os(iOS)\n        NowPlayingSoftMistBackground", new)
        self.assertIn("#else\n        FluidBackgroundSurface", new)

    def test_poster_transport_uses_real_player_state_and_actions(self):
        source = read(PLAYER / "NowPlayingPosterControls.swift")
        for token in ["@EnvironmentObject private var player: PlayerService", "player.previous", "player.next",
                      "player.togglePlayPause", "player.toggleShuffle()", "player.cycleRepeatMode",
                      "player.fmTrash()", "disabled: player.isFMMode", "player.showsPlaybackLoading"]:
            self.assertIn(token, source)
        self.assertIn("PlayerPlayPauseButton", source)
        self.assertIn("PlayerTransportButton", source)

    def test_poster_panels_favorites_downloads_airplay_and_playlist_are_live(self):
        for token in ["player.loadCurrentLyricsIfNeeded()", "iPadPanel = .queue", "showPortraitLyrics",
                      "SongCommentsStore(trackID: track.id)", "PlayerFavoriteButton(trackID: track.id",
                      "TrackDownloadActions(track: track, showsIcons: true)",
                      "CurrentPlaybackDeviceButton(showsName: false)",
                      "onAddToPlaylist: togglePlaylistPanel", "Button(action: onAddToPlaylist)",
                      "IOSSystemVolumeSlider", "player.seek(to: value * dragDuration)"]:
            self.assertIn(token, self.view)
        for token in ["NowPlayingAddToPlaylistColumn", "SongCommentsColumn", "IOSInlinePlaybackQueueView"]:
            self.assertIn(token, self.view)

    def test_actual_metadata_and_no_fabricated_reference_song(self):
        for token in ["player.currentTrack?.name", "NowPlayingTrackDestinationLinks", "posterMusicSource",
                      "player.unblockSource", "platformSong?.source.rawValue", "player.lyrics?.isInstrumental",
                      '"暂无歌词"', '"歌词加载中…"']:
            self.assertIn(token, self.view)
        source = "\n".join(read(PLAYER / name) for name in SWIFT)
        for fake in ["人生何处不相逢", "陈慧娴", "小芸音乐", "畅怡守", "URLSession", "https://"]:
            self.assertNotIn(fake, source)

    def test_accessibility_and_small_screen_fallbacks(self):
        source = read(PLAYER / "NowPlayingSoftMistBackground.swift")
        for token in ["accessibilityReduceMotion", "accessibilityReduceTransparency", "colorSchemeContrast",
                      "if !reduceTransparency", "reduceMotion ? nil", ".ignoresSafeArea()",
                      ".allowsHitTesting(false)", ".accessibilityHidden(true)"]:
            self.assertIn(token, source)
        self.assertIn("ScrollView(.vertical, showsIndicators: false)", self.view)
        self.assertIn("posterDynamicTypeSize.isAccessibilitySize", self.view)
        self.assertIn("layout.viewportHeight", self.view)
        self.assertIn(".accessibilityLabel(\"待播清单\")", self.view)
        self.assertIn("account.provider.supportsDownloads", self.view)
        self.assertIn('player.singleColumnLyricsVisible', self.view)

    def test_poster_is_stable_when_paused_and_does_not_invent_animation(self):
        source = read(PLAYER / "NowPlayingPortraitArtwork.swift")
        self.assertIn("isArtworkPage ? 1000 : 12", source)
        self.assertNotIn("animateBounce", source)
        self.assertNotIn("pausedInset", self.view)
        for name in ["NowPlayingSoftMistBackground.swift", "NowPlayingPortraitArtwork.swift"]:
            source = read(PLAYER / name)
            for token in ["CADisplayLink", "Timer(", "repeatForever", "rotationEffect"]:
                self.assertNotIn(token, source)
        # The bounded sleep suppresses auto-focus only during manual lyric browsing;
        # it is not an animation loop and must remain cancellation-aware.
        self.assertEqual(source.count("Task.sleep"), 1)
        self.assertIn("Task.sleep(for: .seconds(4))", source)
        self.assertIn("guard browsing, !dragging else { return }", source)
        self.assertIn("guard !Task.isCancelled, !dragging else { return }", source)


if __name__ == "__main__":
    output = None
    if "--json" in sys.argv:
        index = sys.argv.index("--json")
        output = Path(sys.argv[index + 1])
        del sys.argv[index:index + 2]
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(PlayerPosterRegression))
    if output:
        output.write_text(json.dumps({"kind": "offline-source-and-tree-sitter-only", "baseline": BASE,
                                     "tests_run": result.testsRun, "failures": len(result.failures),
                                     "errors": len(result.errors), "passed": result.wasSuccessful(),
                                     "native_typecheck": "unavailable", "native_tests": "not run"}, indent=2) + "\n")
    raise SystemExit(0 if result.wasSuccessful() else 1)
