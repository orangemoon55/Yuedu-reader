import SwiftUI
#if os(iOS)
import UIKit

/// Entire iOS surface opened from the music capsule. Independently implemented
/// against confirmed Changyishou interaction boundaries; not recovered source.
/// Capsule, engine, source resolution and audio-item identity stay in Readcc.
struct ChangyishouExpandedPlayer: View {
    let onOpenDestination: (Destination) -> Void
    @EnvironmentObject private var player: PlayerService
    @Environment(\.dismissNowPlayingAction) private var dismissNowPlayingAction
    @Environment(\.dismissNowPlayingThenAction) private var dismissNowPlayingThenAction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var surface = ChangyishouExpandedPlayerState()
    @State private var comments: SongCommentsStore?
    @State private var lyricSelection: LyricSelection?
    @State private var artwork: PlatformImage?
    @State private var artworkColors: ArtworkColors = .fallback
    @State private var loadedArtworkIdentity: ArtworkIdentity?
    @State private var artworkGeneration = UUID()

    private struct LyricSelection: Identifiable {
        let id = UUID()
        let text: String
    }
    private struct ArtworkIdentity: Hashable {
        let track: Track?
        let url: URL?
        let customArtworkData: Data?
    }
    private struct GestureContext: Hashable {
        let track: Track?
        let queue: [Track]
        let shown: Bool
        let playback: NowPlayingLyricSeekIdentity?
    }
    private var artworkIdentity: ArtworkIdentity {
        .init(track: player.currentTrack,
              url: player.currentTrack?.album.picUrl?.resizedImageURL(1536),
              customArtworkData: player.currentTrack?.customSource == nil ? nil : player.customArtworkData)
    }
    private var currentArtwork: PlatformImage? {
        loadedArtworkIdentity == artworkIdentity ? artwork : nil
    }
    private var colors: ArtworkColors { currentArtwork == nil ? .fallback : artworkColors }
    private var theme: NowPlayingReferenceLyricsTheme { .init(colors: colors) }
    private var expanded: Bool { surface.page == .lyrics }

    var body: some View {
        GeometryReader { geometry in
            let layout = ChangyishouExpandedPlayerLayout(size: geometry.size)
            ZStack {
                NowPlayingTouchShield().ignoresSafeArea()
                NowPlayingReferenceLyricsBackground(artwork: currentArtwork,
                    artworkKey: "\(artworkGeneration)", colors: colors)
                    .ignoresSafeArea()
                VStack(spacing: layout.isCompact ? 0 : 8) {
                    header
                        .padding(.horizontal, layout.inset)
                    pagePicker
                        .padding(.horizontal, layout.inset)
                    upperSurface(layout: layout)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                    // One footer survives cover/lyrics/panel switches; the pan
                    // recognizer never owns its sliders or transport buttons.
                    footer(layout: layout)
                        .frame(width: layout.footerWidth)
                        .background(NowPlayingPlayerGestureExclusion())
                }
                .padding(.top, 26) // local spacing; the duplicate host handle is disabled
                .padding(.bottom, layout.isCompact ? 0 : 8)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .accessibilityIdentifier("portraitNowPlaying")
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(UIDevice.current.userInterfaceIdiom == .pad ? nil : .dark)
        .modifier(OfflinePlaybackAlert(player: player, onDownloads: { openDestination(.downloaded) },
            enabled: player.showNowPlaying))
        .modifier(MeteredDownloadAlert(enabled: player.showNowPlaying))
        .task(id: artworkIdentity) { await loadArtwork() }
        .task(id: player.currentTrack) { await player.loadCurrentLyricsIfNeeded() }
        .onChange(of: player.currentTrack) { _ in resetPresentation() }
        .onChange(of: player.showNowPlaying) { shown in
            if !shown { resetPresentation() }
        }
        .onChange(of: player.nowPlayingLyricSeekIdentity) { _ in lyricSelection = nil }
        .onChange(of: player.lyrics) { _ in lyricSelection = nil }
        .onChange(of: surface) { _ in lyricSelection = nil }
        .sheet(item: $lyricSelection) { selection in
            NowPlayingLyricActionsSheet(text: selection.text)
        }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            if CodaPaths.isNowPlayingUITestFixture {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    Text("Native playback observation")
                        .font(.system(size: 1)).frame(width: 1, height: 1)
                        .accessibilityLabel("Native playback observation")
                        .accessibilityValue(player.nowPlayingUITestNativeSnapshot)
                        .accessibilityIdentifier("codaUITest.nativePlayback")
                        .allowsHitTesting(false)
                }
            }
        }
        #endif
        .accessibilityIdentifier("changyishouExpandedPlayer")
    }

    private var header: some View {
        HStack(spacing: 8) {
            iconButton("chevron.down", label: "收起播放页", action: close)
                .accessibilityIdentifier("changyishouPlayerClose")
            VStack(spacing: 3) {
                Text(player.currentTrack?.name ?? "未在播放")
                    .font(.headline).foregroundStyle(.white).lineLimit(1)
                Text(player.currentTrack?.artistNames ?? "选择一首歌曲开始播放")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("immersiveTrackMetadata")
            if let track = player.currentTrack {
                NowPlayingTrackMoreMenu(track: track, showsPlaybackControls: true,
                    onAddToPlaylist: { togglePanel(.playlist) },
                    onShowQueue: { togglePanel(.queue) }, onOpenDestination: openDestination)
            } else {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .background(NowPlayingPlayerGestureExclusion())
    }

    private var pagePicker: some View {
        HStack(spacing: 24) {
            pageButton("封面", lyrics: false)
            pageButton("歌词", lyrics: true)
            Spacer(minLength: 0)
            if surface.panel != nil {
                Button("返回播放") { surface.closePanel() }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("changyishouPanelBack")
            } else {
                NowPlayingQualityControl()
            }
        }
        .foregroundStyle(.white)
        .background(NowPlayingPlayerGestureExclusion())
    }

    private func pageButton(_ title: String, lyrics: Bool) -> some View {
        let selected = surface.panel == nil && expanded == lyrics
        return Button { setLyrics(lyrics) } label: {
            Text(title).font(.subheadline.weight(selected ? .bold : .medium))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                .frame(minWidth: 44, minHeight: 44)
                .overlay(alignment: .bottom) {
                    Capsule().fill(.white).frame(width: 18, height: 2).opacity(selected ? 1 : 0)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? "已显示" : "已收起")
        .accessibilityIdentifier(lyrics ? "portraitLyricsToggle" : "changyishouCoverToggle")
    }

    private func upperSurface(layout: ChangyishouExpandedPlayerLayout) -> some View {
        Group {
            if layout.isSplit {
                HStack(spacing: layout.inset) {
                    coverPage(showsPreview: false)
                        .frame(maxWidth: .infinity)
                    contentPane(isSplit: true)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, layout.inset)
            } else {
                contentPane(isSplit: false)
            }
        }
        .background {
            // A sheet/panel owns its gestures outright. In particular, text
            // selection cannot compete with a still-attached window pan.
            if surface.panel == nil && lyricSelection == nil {
                NowPlayingPlayerGestureObserver(expanded: expanded,
                    contextID: AnyHashable(GestureContext(track: player.currentTrack,
                        queue: player.queue, shown: player.showNowPlaying,
                        playback: player.nowPlayingLyricSeekIdentity)),
                    onLyrics: setLyrics, onDismiss: close)
            }
        }
        .accessibilityAction(named: Text("收起播放页"), close)
        .accessibilityIdentifier("changyishouPlayerUpperSurface")
    }

    @ViewBuilder
    private func contentPane(isSplit: Bool) -> some View {
        switch surface.panel {
        case .queue:
            IOSInlinePlaybackQueueView()
                .padding(.horizontal, 24)
                .environment(\.nowPlayingFlushPanelEdges, true)
        case .comments:
            if let track = player.currentTrack, let comments, comments.trackID == track.id {
                SongCommentsColumn(track: track, model: comments)
                    .id(track)
                    .padding(.horizontal, 24)
                    .environment(\.nowPlayingFlushPanelEdges, true)
            } else {
                Text("当前歌曲暂无可用评论").foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .playlist:
            if let track = player.currentTrack {
                NowPlayingAddToPlaylistColumn(track: track) { surface.closePanel() }
                    .id(track)
                    .padding(.horizontal, 24)
                    .environment(\.nowPlayingFlushPanelEdges, true)
            }
        case nil:
            if expanded || isSplit { lyricPage(expanded: expanded) }
            else { coverPage(showsPreview: true) }
        }
    }

    private func coverPage(showsPreview: Bool) -> some View {
        GeometryReader { geometry in
            let previewHeight = showsPreview ? min(136, max(0, geometry.size.height * 0.30)) : 0
            let side = max(0, min(380, min(geometry.size.width - 48,
                geometry.size.height - previewHeight - 20)))
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                NowPlayingPortraitArtwork(image: currentArtwork, isArtworkPage: true,
                    isPlaying: player.isPlaying)
                    .frame(width: side, height: side)
                    .contentShape(Circle())
                    .onTapGesture { setLyrics(true) }
                    .accessibilityLabel("歌曲封面")
                    .accessibilityHint("轻点显示完整歌词")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { setLyrics(true) }
                    .accessibilityIdentifier("portraitArtwork")
                if showsPreview {
                    NowPlayingPortraitLyrics(lyrics: player.lyrics, cursor: player.lyricsCursor,
                        expanded: false, loadFailed: player.lyricsLoadFailed)
                        .frame(height: previewHeight)
                        .contentShape(Rectangle())
                        .onTapGesture { setLyrics(true) }
                }
                Spacer(minLength: 0)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityIdentifier("changyishouCoverPage")
    }

    private func lyricPage(expanded: Bool) -> some View {
        // Snapshot exactly what is being rendered, before any tap/long press.
        let lyrics = player.lyrics
        let identity = player.nowPlayingLyricSeekIdentity
        return NowPlayingPortraitLyrics(lyrics: lyrics, cursor: player.lyricsCursor,
            expanded: expanded, loadFailed: player.lyricsLoadFailed, onSeek: { line in
                guard expanded, self.expanded, surface.panel == nil, player.showNowPlaying,
                      let target = NowPlayingLyricSeekPolicy.target(
                        lyricTime: line.time, offset: player.lyricsTimeOffset, duration: player.duration,
                        rendered: identity, current: player.nowPlayingLyricSeekIdentity,
                        lyricsUnchanged: lyrics == player.lyrics,
                        lineStillPresent: player.lyrics?.lines.contains(line) == true) else { return }
                // No Task/await between identity validation and engine action.
                player.seek(to: target)
            }, onLyricLongPress: { text in
                guard expanded, self.expanded, surface.panel == nil, player.showNowPlaying,
                      let identity, identity == player.nowPlayingLyricSeekIdentity,
                      lyrics == player.lyrics,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      player.lyrics?.lines.contains(where: {
                          $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == text
                      }) == true else { return }
                lyricSelection = LyricSelection(text: text)
            })
            .id(identity)
            .accessibilityIdentifier(expanded ? "portraitFullLyrics" : "portraitLyricsPreview")
    }

    private func footer(layout: ChangyishouExpandedPlayerLayout) -> some View {
        VStack(spacing: layout.isCompact ? 0 : 4) {
            NowPlayingScrubber(showsRemainingTime: true,
                rowHeight: layout.isCompact ? 32 : 48, trackHeight: 5,
                tint: .white, showsQualityControl: false)
            transport(width: layout.footerWidth, height: layout.transportHeight)
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.white.opacity(0.5))
                IOSSystemVolumeSlider(trackHeight: 3)
                Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.white.opacity(0.5))
            }
            .frame(height: layout.isCompact ? 24 : 30)
            utilityBar
        }
        .foregroundStyle(.white)
        .accessibilityIdentifier("portraitSharedPlaybackControls")
    }

    private func transport(width: CGFloat, height: CGFloat) -> some View {
        let playSide = min(height, max(44, width * 0.22))
        let side = max(0, (width - playSide) / 4)
        return HStack(spacing: 0) {
            PlayerTransportButton(icon: player.repeatMode == .one ? "repeat.1" : "repeat",
                label: "循环模式", size: 21, width: side, height: height,
                active: player.repeatMode != .off, showsActiveBackground: false,
                disabled: player.isFMMode, action: player.cycleRepeatMode)
                .background(NowPlayingPlaybackModeGlass())
                .accessibilityIdentifier("posterRepeatModeButton")
            PlayerTransportButton(icon: "backward.fill", label: "上一首", size: 27,
                width: side, height: height, disabled: player.isFMMode, action: player.previous)
            PlayerPlayPauseButton(isPlaying: player.isPlaying, isLoading: player.showsPlaybackLoading,
                size: 30, width: playSide, tint: .black, height: playSide, action: player.togglePlayPause)
                .background(Circle().fill(theme.accent))
                .accessibilityIdentifier("iPadPlayPauseButton")
            PlayerTransportButton(icon: "forward.fill", label: "下一首", size: 27,
                width: side, height: height, action: player.next)
            PlayerTransportButton(icon: "list.bullet", label: "待播清单", size: 23,
                width: side, height: height, action: { togglePanel(.queue) })
                .accessibilityIdentifier("portraitPlaybackQueueButton")
        }
        .frame(width: width, height: height)
        .accessibilityIdentifier("posterTransportControls")
    }

    private var utilityBar: some View {
        HStack(spacing: 0) {
            iconButton("text.bubble", label: "歌曲评论") { togglePanel(.comments) }
                .disabled(player.currentTrack == nil)
                .accessibilityIdentifier("changyishouCommentsButton")
            Spacer(minLength: 0)
            if let track = player.currentTrack {
                PlayerFavoriteButton(trackID: track.id, size: 22, side: 44, tint: .white)
                    .accessibilityIdentifier("immersiveFavoriteButton")
                Spacer(minLength: 0)
                Menu {
                    TrackDownloadActions(track: track, showsIcons: true)
                } label: {
                    Image(systemName: "arrow.down.circle").font(.system(size: 22))
                        .frame(width: 44, height: 44)
                }
                .disabled(track.isDeviceMedia)
                .accessibilityLabel("下载操作")
                .accessibilityIdentifier("posterDownloadMenu")
                Spacer(minLength: 0)
                iconButton("text.badge.plus", label: "添加到歌单") { togglePanel(.playlist) }
                    .accessibilityIdentifier("iPadAddToPlaylistButton")
                Spacer(minLength: 0)
            }
            CurrentPlaybackDeviceButton(showsName: false, tint: .white)
        }
        .frame(height: 44)
        .accessibilityIdentifier("changyishouUtilityControls")
    }

    private func iconButton(_ symbol: String, label: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 21, weight: .medium))
                .foregroundStyle(.white).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func setLyrics(_ shown: Bool) {
        lyricSelection = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            surface.setLyrics(shown)
        }
    }

    private func togglePanel(_ panel: ChangyishouPlayerPanel) {
        lyricSelection = nil
        surface.togglePanel(panel)
        if surface.panel == .comments {
            comments = player.currentTrack.map { SongCommentsStore(trackID: $0.id) }
        } else {
            comments = nil
        }
    }

    private func resetPresentation() {
        surface.reset()
        lyricSelection = nil
        comments = nil
    }

    private func close() {
        lyricSelection = nil
        if let dismissNowPlayingAction { dismissNowPlayingAction() }
        else { player.showNowPlaying = false }
    }

    private func openDestination(_ destination: Destination) {
        lyricSelection = nil
        if player.showNowPlaying, let dismissThen = dismissNowPlayingThenAction {
            dismissThen.perform { onOpenDestination(destination) }
        } else {
            onOpenDestination(destination)
        }
    }

    private func loadArtwork() async {
        let identity = artworkIdentity
        let generation = UUID()
        guard !Task.isCancelled else { return }
        artworkGeneration = generation
        loadedArtworkIdentity = identity
        artwork = nil
        artworkColors = .fallback
        if let data = identity.customArtworkData {
            guard let image = PlatformImage(data: data) else { return }
            applyArtwork(image, identity: identity, generation: generation)
            return
        }
        guard let url = identity.url else { return }
        let image = await ImageCache.shared.image(for: url) { preview in
            applyArtwork(preview, identity: identity, generation: generation)
        }
        if let image { applyArtwork(image, identity: identity, generation: generation) }
    }

    private func applyArtwork(_ image: PlatformImage, identity: ArtworkIdentity, generation: UUID) {
        guard !Task.isCancelled, artworkIdentity == identity,
              loadedArtworkIdentity == identity, artworkGeneration == generation else { return }
        let palette = ArtworkPalette.extract(from: image,
            cacheKey: "expanded-player|\(generation)|\(ObjectIdentifier(image))")
        guard !Task.isCancelled, artworkIdentity == identity,
              artworkGeneration == generation else { return }
        artwork = image
        artworkColors = palette
    }
}
#endif
