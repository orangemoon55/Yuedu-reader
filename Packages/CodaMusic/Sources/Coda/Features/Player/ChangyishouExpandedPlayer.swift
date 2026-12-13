import SwiftUI
#if os(iOS)
import UIKit

/// iOS capsule player, laid out against the user's 2026-12-04 reference.
/// This is a visual reimplementation, not recovered original SwiftUI source.
struct ChangyishouExpandedPlayer: View {
    let onOpenDestination: (Destination) -> Void
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var sourceLibrary = CodaDeviceMediaLibrary.shared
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
    private var accent: Color { ReferenceReplicaPalette.accent(colors: colors) }
    private var expanded: Bool { surface.page == .lyrics }
    private var panelBinding: Binding<ChangyishouPlayerPanel?> {
        Binding(get: { surface.panel }, set: { value in
            if value == nil { surface.closePanel(); comments = nil }
        })
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = ChangyishouExpandedPlayerLayout(size: geometry.size)
            ZStack(alignment: .topLeading) {
                NowPlayingTouchShield().ignoresSafeArea()
                ReferenceReplicaBackground(artwork: currentArtwork, colors: colors)
                    .ignoresSafeArea()
                upperSurface(layout: layout)
                footer(layout: layout)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .accessibilityIdentifier("portraitNowPlaying")
        }
        // Reference measurements include the status and home-indicator areas.
        // Do not add a second title bar, tab strip, handle or volume row here.
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(UIDevice.current.userInterfaceIdiom == .pad ? nil : .dark)
        .modifier(OfflinePlaybackAlert(player: player, onDownloads: { openDestination(.downloaded) },
            enabled: player.showNowPlaying))
        .modifier(MeteredDownloadAlert(enabled: player.showNowPlaying))
        .task(id: artworkIdentity) { await loadArtwork() }
        .task(id: player.currentTrack) { await player.loadCurrentLyricsIfNeeded() }
        .onChange(of: player.currentTrack) { track in
            if surface.panel == .comments, let track {
                comments = commentStore(for: track)
            } else {
                resetPresentation()
            }
        }
        .onChange(of: player.showNowPlaying) { shown in
            if !shown { resetPresentation() }
        }
        .onChange(of: player.nowPlayingLyricSeekIdentity) { _ in lyricSelection = nil }
        .onChange(of: player.lyrics) { _ in lyricSelection = nil }
        .onChange(of: surface) { _ in lyricSelection = nil }
        .sheet(item: panelBinding) { panel in
            referencePanel(panel)
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
                .presentationDetents([.fraction(0.90)])
                .presentationDragIndicator(.hidden)
        }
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

    private func upperSurface(layout: ChangyishouExpandedPlayerLayout) -> some View {
        ZStack(alignment: .topLeading) {
            if expanded {
                lyricPage(expanded: true, scale: layout.scale)
                    .frame(width: layout.length(430),
                           height: layout.length(ChangyishouExpandedPlayerLayout.referenceLyricsBottom
                                                 - ChangyishouExpandedPlayerLayout.referenceLyricsTop))
                    .position(x: layout.x(215), y: layout.y(382))
                    .transition(.opacity)
            } else {
                coverPage(layout: layout)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.viewportSize.width,
               height: layout.y(ChangyishouExpandedPlayerLayout.referenceLyricsBottom), alignment: .topLeading)
        .contentShape(Rectangle())
        .background {
            if surface.panel == nil && lyricSelection == nil {
                NowPlayingPlayerGestureObserver(expanded: expanded,
                    contextID: AnyHashable(GestureContext(track: player.currentTrack,
                        queue: player.queue, shown: player.showNowPlaying,
                        playback: player.nowPlayingLyricSeekIdentity)),
                    onLyrics: setLyrics, onDismiss: close)
            }
        }
        .accessibilityAction(named: Text("收起播放页"), close)
        .accessibilityAction(named: Text(expanded ? "显示封面" : "显示歌词")) { setLyrics(!expanded) }
        .accessibilityIdentifier("changyishouPlayerUpperSurface")
    }

    private func coverPage(layout: ChangyishouExpandedPlayerLayout) -> some View {
        let scale = layout.scale
        return ZStack(alignment: .topLeading) {
            NowPlayingPortraitArtwork(image: currentArtwork, isArtworkPage: true,
                isPlaying: player.isPlaying, referenceReplica: true)
                .frame(width: layout.length(ChangyishouExpandedPlayerLayout.referenceArtworkSide),
                       height: layout.length(ChangyishouExpandedPlayerLayout.referenceArtworkSide))
                .contentShape(Circle())
                .onTapGesture { setLyrics(true) }
                .accessibilityLabel("歌曲封面")
                .accessibilityHint("轻点显示完整歌词")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { setLyrics(true) }
                .accessibilityIdentifier("portraitArtwork")
                .position(x: layout.x(215), y: layout.y(276))
            Text(player.currentTrack?.name ?? "未在播放")
                .font(.system(size: 26 * scale, weight: .bold))
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: layout.length(390), height: layout.length(42))
                .position(x: layout.x(215), y: layout.y(ChangyishouExpandedPlayerLayout.referenceTitleY))
                .accessibilityIdentifier("immersiveTrackMetadata")
            artistLine(scale: scale)
                .frame(width: layout.length(382), height: layout.length(36))
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(215), y: layout.y(ChangyishouExpandedPlayerLayout.referenceArtistY))
            detailBadges(scale: scale)
                .position(x: layout.x(215), y: layout.y(ChangyishouExpandedPlayerLayout.referenceBadgesY))
        }
        .accessibilityIdentifier("changyishouCoverPage")
    }

    @ViewBuilder
    private func artistLine(scale: CGFloat) -> some View {
        HStack(spacing: 6 * scale) {
            if let track = player.currentTrack {
                NowPlayingTrackDestinationLinks(track: track, font: .system(size: 18 * scale, weight: .semibold),
                    color: .white.opacity(0.65), onOpenDestination: openDestination)
                if track.artists.contains(where: { $0.id != 0 && !$0.name.isEmpty }) {
                    Image(systemName: "chevron.right").font(.system(size: 13 * scale, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
        }
    }

    private func detailBadges(scale: CGFloat) -> some View {
        HStack(spacing: 8 * scale) {
            Menu {
                if let track = player.currentTrack, track.localAudioID == nil, track.customSource == nil {
                    Button {
                        Task { await player.switchPlaybackSource(to: .platform) }
                    } label: {
                        if player.currentUnblockSourceID == nil && player.activeCustomSourceReference == nil {
                            Label("平台 · \(track.musicProvider.name)", systemImage: "checkmark")
                        } else {
                            Text("平台 · \(track.musicProvider.name)")
                        }
                    }
                }
                if selectableImportedSources.isEmpty {
                    Text("没有已启用的导入音源").disabled(true)
                } else {
                    Section("导入音源") {
                        ForEach(selectableImportedSources, id: \.id) { source in
                            Button {
                                Task { await player.switchPlaybackSource(to: .imported(source.id)) }
                            } label: {
                                if isSelectedImportedSource(source) {
                                    Label(source.name, systemImage: "checkmark")
                                } else {
                                    Text(source.name)
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5 * scale) {
                    Text(sourceTitle).lineLimit(1)
                    if player.isSwitchingPlaybackSource {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "chevron.down").font(.system(size: 9 * scale, weight: .bold))
                    }
                }
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.horizontal, 12 * scale).frame(height: 26 * scale)
                .background(Capsule().fill(.white.opacity(0.09)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(player.currentTrack == nil || player.currentTrack?.localAudioID != nil
                || player.isSwitchingPlaybackSource || player.isSwitchingAudioQuality || player.isBuffering)
            .accessibilityLabel("播放音源：\(sourceTitle)")
            .accessibilityHint("选择平台原始音源或已启用的导入音源")
            .accessibilityIdentifier("referencePlaybackSource")

            NowPlayingQualityControl(referenceReplica: true)
                .fixedSize().scaleEffect(scale)

            Menu {
                ForEach(PlayerService.playbackSpeedOptions, id: \.self) { rate in
                    Button { player.setPlaybackSpeed(rate) } label: {
                        if abs(player.playbackSpeed - rate) < 0.001 {
                            Label(playbackSpeedTitle(rate), systemImage: "checkmark")
                        } else {
                            Text(playbackSpeedTitle(rate))
                        }
                    }
                }
            } label: {
                Text(playbackSpeedTitle(player.playbackSpeed))
                    .font(.system(size: 13 * scale, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 52 * scale, height: 26 * scale)
                    .background(Capsule().fill(.white.opacity(0.09)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(player.currentTrack == nil)
            .accessibilityLabel("播放速度，当前为\(playbackSpeedTitle(player.playbackSpeed))")
            .accessibilityHint("选择后立即改变实际播放速率")
            .accessibilityIdentifier("referencePlaybackSpeed")
        }
        .frame(width: 394 * scale, height: 32 * scale)
        .background(NowPlayingPlayerGestureExclusion())
    }

    private func lyricPage(expanded: Bool, scale: CGFloat) -> some View {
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
            }, referenceReplica: true, referenceStyle: replicaLyricsStyle(scale: scale))
            .id(identity)
            .accessibilityIdentifier(expanded ? "portraitFullLyrics" : "portraitLyricsPreview")
    }

    private func replicaLyricsStyle(scale: CGFloat) -> NowPlayingPortraitReferenceLyricsStyle {
        var style = NowPlayingPortraitReferenceLyricsStyle()
        style.inactiveFontSize *= scale
        style.activeFontSize *= scale
        style.translationFontSize *= scale
        style.expandedRowHeight *= scale
        style.previewRowHeight *= scale
        return style
    }

    private func footer(layout: ChangyishouExpandedPlayerLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ReferenceReplicaScrubber(accent: accent, scale: layout.scale)
                .frame(width: layout.length(374), height: layout.length(74))
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(215), y: layout.y(670))
            transport(layout: layout)
            utilityBar
                .scaleEffect(layout.scale)
                .frame(width: layout.length(300), height: layout.length(44))
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(215), y: layout.y(ChangyishouExpandedPlayerLayout.referenceUtilityY))
        }
        .frame(width: layout.viewportSize.width, height: layout.viewportSize.height, alignment: .topLeading)
        .foregroundStyle(.white)
        .accessibilityIdentifier("portraitSharedPlaybackControls")
    }

    private var modeIcon: String {
        if player.shuffleEnabled { return "shuffle" }
        switch player.repeatMode {
        case .off: return "arrow.right"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    private func cyclePlaybackMode() {
        guard !player.isFMMode else { return }
        if player.shuffleEnabled {
            player.toggleShuffle()
            // Leave shuffle at sequential, then all, one, shuffle again.
            for _ in 0..<3 where player.repeatMode != .off { player.cycleRepeatMode() }
        } else if player.repeatMode == .one {
            player.cycleRepeatMode()
            player.toggleShuffle()
        } else {
            player.cycleRepeatMode()
        }
    }

    private func transport(layout: ChangyishouExpandedPlayerLayout) -> some View {
        let side = layout.length(ChangyishouExpandedPlayerLayout.referenceTransportSide)
        let playSide = layout.length(ChangyishouExpandedPlayerLayout.referencePlaySide)
        let y = layout.y(ChangyishouExpandedPlayerLayout.referenceTransportY)
        return ZStack(alignment: .topLeading) {
            PlayerTransportButton(icon: modeIcon, label: "播放模式", size: 28 * layout.scale,
                width: side, height: side, active: player.shuffleEnabled || player.repeatMode != .off,
                showsActiveBackground: false, disabled: player.isFMMode, action: cyclePlaybackMode)
                .background(ReferenceReplicaControlDisc())
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(42), y: y)
                .accessibilityIdentifier("posterRepeatModeButton")
            PlayerTransportButton(icon: "backward.fill", label: "上一首", size: 29 * layout.scale,
                width: side, height: side, disabled: player.isFMMode, action: player.previous)
                .background(ReferenceReplicaControlDisc())
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(121), y: y)
            PlayerPlayPauseButton(isPlaying: player.isPlaying, isLoading: player.showsPlaybackLoading,
                size: 36 * layout.scale, width: playSide, tint: Color.black.opacity(0.88),
                height: playSide, action: player.togglePlayPause)
                .background {
                    Circle().fill(accent)
                        .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1))
                        .shadow(color: accent.opacity(0.26), radius: 16 * layout.scale)
                }
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(215), y: y)
                .accessibilityIdentifier("iPadPlayPauseButton")
            PlayerTransportButton(icon: "forward.fill", label: "下一首", size: 29 * layout.scale,
                width: side, height: side, action: player.next)
                .background(ReferenceReplicaControlDisc())
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(309), y: y)
            PlayerTransportButton(icon: "list.bullet", label: "待播清单", size: 28 * layout.scale,
                width: side, height: side, action: { togglePanel(.queue) })
                .background(ReferenceReplicaControlDisc())
                .background(NowPlayingPlayerGestureExclusion())
                .position(x: layout.x(388), y: y)
                .accessibilityIdentifier("portraitPlaybackQueueButton")
        }
        .accessibilityIdentifier("posterTransportControls")
    }

    private var utilityBar: some View {
        HStack(spacing: 20) {
            iconButton("text.bubble", label: "歌曲评论") { togglePanel(.comments) }
                .disabled(player.currentTrack == nil)
                .accessibilityIdentifier("changyishouCommentsButton")
            if let track = player.currentTrack {
                PlayerFavoriteButton(trackID: track.id, size: 18, side: 44, tint: .white.opacity(0.85))
                    .background(ReferenceReplicaControlDisc())
                    .accessibilityIdentifier("immersiveFavoriteButton")
                Menu { TrackDownloadActions(track: track, showsIcons: true) } label: {
                    Image(systemName: "arrow.down.circle").font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(ReferenceReplicaControlDisc())
                }
                .disabled(track.isDeviceMedia).accessibilityLabel("下载操作")
                .accessibilityIdentifier("posterDownloadMenu")
            } else {
                iconButton("heart", label: "收藏") {}.disabled(true)
                iconButton("arrow.down.circle", label: "下载") {}.disabled(true)
            }
            Image(systemName: "airplayaudio")
                .font(.system(size: 21, weight: .medium)).frame(width: 44, height: 44)
                .background(ReferenceReplicaControlDisc())
                .overlay { AnchoredAirPlayPicker(accessibilityName: "隔空播放", centersIcon: true) }
            if let track = player.currentTrack {
                NowPlayingTrackMoreMenu(track: track, showsPlaybackControls: true,
                    onAddToPlaylist: { togglePanel(.playlist) },
                    onShowQueue: { togglePanel(.queue) }, onOpenDestination: openDestination)
                    .background(ReferenceReplicaControlDisc())
            } else {
                iconButton("ellipsis", label: "更多操作") {}.disabled(true)
            }
        }
        .frame(width: 300, height: 44)
        .accessibilityIdentifier("changyishouUtilityControls")
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85)).frame(width: 44, height: 44)
                .background(ReferenceReplicaControlDisc()).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private var sourceTitle: String {
        guard let track = player.currentTrack else { return "未在播放" }
        if let reference = player.activeCustomSourceReference ?? track.customSource {
            return sourceLibrary.sources.first(where: { $0.id == reference.sourceID })?.name
                ?? "自定义音源"
        }
        if let source = player.unblockSource, !source.isEmpty { return source }
        if track.localAudioID != nil { return "本机音频" }
        return track.musicProvider.name
    }

    private var selectableImportedSources: [CodaSourceManifest] {
        sourceLibrary.sources
            .filter { $0.isEnabled && $0.isApproved && $0.providers.contains(where: { $0.actions.contains("musicUrl") }) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func isSelectedImportedSource(_ source: CodaSourceManifest) -> Bool {
        player.activeCustomSourceReference?.sourceID == source.id
            || (player.activeCustomSourceReference == nil && player.currentTrack?.customSource?.sourceID == source.id)
    }

    private func playbackSpeedTitle(_ rate: Float) -> String {
        rate.rounded() == rate ? "\(Int(rate))x" : "\(rate)x"
    }

    @ViewBuilder
    private func referencePanel(_ panel: ChangyishouPlayerPanel) -> some View {
        switch panel {
        case .queue:
            ReferenceReplicaQueue(onClose: { surface.closePanel() })
        case .comments:
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.currentTrack?.name ?? "").font(.system(size: 11, weight: .semibold))
                        Text(player.currentTrack?.artistNames ?? "").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(comments.map { "评论 · " + $0.provider.name } ?? "歌曲评论").font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 12)
                    Button {
                        guard let track = player.currentTrack, let comments,
                              comments.trackID == track.id, comments.provider == track.musicProvider else { return }
                        Task { await comments.reload() }
                    } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 32, height: 44)
                    }
                    .disabled(comments == nil)
                    Button("关闭") { surface.closePanel(); comments = nil }
                        .font(.system(size: 12))
                }
                .foregroundStyle(.primary).tint(.pink).padding(.horizontal, 12).frame(height: 44)
                if let track = player.currentTrack, let comments,
                   comments.trackID == track.id, comments.provider == track.musicProvider {
                    SongCommentsColumn(track: track, model: comments, referenceReplica: true)
                        .id(track).padding(.horizontal, 12)
                        .environment(\.nowPlayingFlushPanelEdges, true)
                } else {
                    Text("当前歌曲暂无可用评论").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color.white)
            .accessibilityIdentifier("referenceCommentsSheet")
        case .playlist:
            if let track = player.currentTrack {
                AddToPlaylistSheet(track: track)
            }
        }
    }

    private func setLyrics(_ shown: Bool) {
        lyricSelection = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            surface.setLyrics(shown)
        }
    }

    private func commentStore(for track: Track) -> SongCommentsStore? {
        guard !track.isDeviceMedia, track.localAudioID == nil, track.customSource == nil else { return nil }
        let store = SongCommentsStore(trackID: track.id, provider: track.musicProvider)
        store.bind(track)
        return store
    }

    private func togglePanel(_ panel: ChangyishouPlayerPanel) {
        lyricSelection = nil
        surface.togglePanel(panel)
        if surface.panel == .comments {
            comments = player.currentTrack.flatMap { commentStore(for: $0) }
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

private enum ReferenceReplicaPalette {
    static func accent(colors: ArtworkColors) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(colors.primary).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return Color(red: 0.87, green: 0.42, blue: 0.36)
        }
        return Color(hue: Double(hue), saturation: Double(min(0.65, max(0.38, saturation * 0.75))),
                     brightness: 0.87)
    }
}

private struct ReferenceReplicaControlDisc: View {
    var body: some View {
        Circle().fill(.white.opacity(0.035))
            .overlay(Circle().strokeBorder(.white.opacity(0.085), lineWidth: 0.8))
            .allowsHitTesting(false)
    }
}

private struct ReferenceReplicaBackground: View {
    let artwork: PlatformImage?
    let colors: ArtworkColors
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                colors.secondary
                if !reduceTransparency {
                    if let artwork {
                        Image(platformImage: artwork).resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .scaleEffect(1.35).blur(radius: 90, opaque: true).saturation(0.65)
                    } else {
                        LinearGradient(colors: [colors.primary, colors.secondary],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    LinearGradient(stops: [
                        .init(color: .white.opacity(0.20), location: 0),
                        .init(color: .black.opacity(0.30), location: 0.40),
                        .init(color: .black.opacity(0.78), location: 0.80),
                        .init(color: .black.opacity(0.96), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Keeps the shared native slider interaction; only its rail/thumb presentation
/// and labels differ. Commits still require the same rendered audio instance.
private struct ReferenceReplicaScrubber: View {
    @EnvironmentObject private var player: PlayerService
    @ObservedObject private var clock = PlayerService.shared.clock
    @Environment(\.scenePhase) private var scenePhase
    let accent: Color
    let scale: CGFloat
    @State private var dragging = false
    @State private var dragProgress: Double = 0
    @State private var dragDuration: Double = 0
    @State private var dragIdentity: NowPlayingLyricSeekIdentity?
    @State private var cancelledDuringGesture = false

    var body: some View {
        TimelineView(.animation(paused: !player.isPlaying || player.isBuffering || scenePhase == .background || dragging)) { _ in
            let duration = dragging ? dragDuration : player.duration
            let raw = dragging ? dragProgress : player.livePlaybackTime
            let elapsed = raw.isFinite ? max(0, raw) : max(0, clock.progress)
            let fraction = duration.isFinite && duration > 0 ? min(1, max(0, elapsed / duration)) : 0
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    PlayerSlider(fraction: fraction, fillColor: accent,
                        trackColor: .white.opacity(0.20), trackHeight: 4 * scale,
                        onChanged: { value in changed(value) },
                        onEnded: { value in ended(value) },
                        onCancelled: { cancel(); cancelledDuringGesture = false })
                        .frame(width: geometry.size.width, height: 44 * scale)
                        .overlay(alignment: .leading) {
                            Circle().fill(accent)
                                .frame(width: 18 * scale, height: 18 * scale)
                                .offset(x: geometry.size.width * fraction - 9 * scale)
                                .allowsHitTesting(false)
                        }
                        .accessibilityLabel("播放进度")
                        .accessibilityValue(Formatters.duration(elapsed))
                        .accessibilityAdjustableAction { direction in
                            guard duration.isFinite, duration > 0 else { return }
                            let step: Double = direction == .increment ? 5 : -5
                            player.seek(to: min(duration, max(0, elapsed + step)))
                        }
                    HStack {
                        Text(time(elapsed)).accessibilityIdentifier("nowPlayingElapsedTime")
                        Spacer()
                        Text("−" + time(max(0, duration - elapsed)))
                            .accessibilityIdentifier("nowPlayingRemainingTime")
                    }
                    .font(.system(size: 14 * scale, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: geometry.size.width, height: 24 * scale)
                    .offset(y: 38 * scale)
                }
            }
        }
        .onChange(of: player.nowPlayingLyricSeekIdentity) { _ in
            if dragging { cancelledDuringGesture = true; cancel() }
        }
        .onDisappear { cancel() }
        .accessibilityIdentifier("nowPlayingProgress")
    }
    private func changed(_ fraction: Double) {
        guard !cancelledDuringGesture else { return }
        if !dragging {
            guard player.duration.isFinite, player.duration > 0,
                  let identity = player.nowPlayingLyricSeekIdentity else { return }
            dragIdentity = identity; dragDuration = player.duration
            dragging = true; player.isScrubbing = true
        }
        guard dragIdentity == player.nowPlayingLyricSeekIdentity else {
            cancelledDuringGesture = true; cancel(); return
        }
        dragProgress = fraction * dragDuration
    }
    private func ended(_ fraction: Double) {
        if dragging, !cancelledDuringGesture, dragIdentity != nil,
           dragIdentity == player.nowPlayingLyricSeekIdentity {
            player.seek(to: fraction * dragDuration)
        }
        cancel(); cancelledDuringGesture = false
    }
    private func cancel() {
        if dragging { player.isScrubbing = false }
        dragging = false; dragIdentity = nil; dragDuration = 0
    }
    private func time(_ value: Double) -> String {
        let seconds = value.isFinite ? Int(min(359999, max(0, value))) : 0
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct ReferenceReplicaQueue: View {
    @EnvironmentObject private var player: PlayerService
    let onClose: () -> Void
    @State private var rows: [Row] = []
    private struct Row: Identifiable {
        let id = UUID()
        var track: Track
    }
    var body: some View {
        VStack(spacing: 0) {
            Text("播放列表 (\(player.queueHistoryTracks.count + rows.count + (player.currentTrack == nil ? 0 : 1)))")
                .font(.system(size: 15, weight: .bold))
                .frame(maxWidth: .infinity).frame(height: 44)
            List {
                // A playback list includes the earlier favorites too, not only
                // the suffix after the tapped track. Keep upcoming editing separate.
                ForEach(Array(player.queueHistoryTracks.enumerated()), id: \.offset) { index, track in
                    Button {
                        guard player.activeQueue.indices.contains(index),
                              player.activeQueue[index].musicIdentity == track.musicIdentity,
                              player.activeQueue[index].id == track.id else { return }
                        player.jumpToQueueHistory(at: index, matching: track)
                    } label: { line(track, number: index + 1, current: false) }
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden).listRowInsets(.init(top: 5, leading: 16, bottom: 5, trailing: 16))
                }
                if let track = player.currentTrack {
                    line(track, number: player.queueHistoryTracks.count + 1, current: true)
                        .listRowSeparator(.hidden).listRowInsets(.init(top: 5, leading: 16, bottom: 5, trailing: 16))
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    Button { player.jumpToUpcoming(at: index, matching: item.track.id) } label: {
                        line(item.track, number: player.queueHistoryTracks.count + index + 2, current: false)
                    }
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden).listRowInsets(.init(top: 5, leading: 16, bottom: 5, trailing: 16))
                    .contextMenu {
                        Button("从待播清单移除", role: .destructive) {
                            player.removeUpcoming(at: index, matching: item.track.id)
                        }
                    }
                    .accessibilityAction(named: Text("上移")) { if index > 0 { move(index, to: index - 1) } }
                    .accessibilityAction(named: Text("下移")) { if index + 1 < rows.count { move(index, to: index + 2) } }
                }
                .onMove { indices, destination in
                    if player.moveUpcoming(from: indices, to: destination, matching: rows.map { $0.track.id }) {
                        rows.move(fromOffsets: indices, toOffset: destination)
                    } else { reconcile(player.upcomingTracks) }
                }
                if rows.isEmpty && player.currentTrack == nil {
                    Text("播放队列是空的").foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
        }
        .foregroundStyle(.black).background(Color.white)
        .onAppear { reconcile(player.upcomingTracks) }
        .onChange(of: player.upcomingTracks) { reconcile($0) }
        .accessibilityAction(named: Text("关闭播放列表"), onClose)
        .accessibilityIdentifier("referenceQueueSheet")
    }
    private func line(_ track: Track, number: Int, current: Bool) -> some View {
        HStack(spacing: 8) {
            if current { Image(systemName: "waveform").frame(width: 18) }
            else { Text("\(number)").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 18) }
            Text(track.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(track.artistNames).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                .frame(maxWidth: 100, alignment: .trailing)
        }
        .foregroundStyle(current ? Color.pink : Color.black).frame(minHeight: 28)
    }
    private func reconcile(_ tracks: [Track]) {
        var available = Dictionary(grouping: rows, by: { $0.track.id })
        rows = tracks.map { track in
            if var matches = available[track.id], !matches.isEmpty {
                var row = matches.removeFirst(); available[track.id] = matches
                row.track = track; return row
            }
            return Row(track: track)
        }
    }
    private func move(_ index: Int, to destination: Int) {
        if player.moveUpcoming(from: IndexSet(integer: index), to: destination, matching: rows.map { $0.track.id }) {
            rows.move(fromOffsets: IndexSet(integer: index), toOffset: destination)
        }
    }
}
#endif
