import AVFoundation
import AVKit
import SwiftUI
import YingxiaFilmUI
import ReadccMediaChrome

/// Reading-owned playback with film toolbar tokens, bottom transport and picture gestures.
/// The existing reading engine, episode sheet, subtitles and persistence remain authoritative.
///
/// On an iPhone it opens in landscape and turns to portrait for a portrait picture, as the
/// picture reports its size (maintainer, 2026-11-01: 「依影片比例」). A button turns it the other way
/// by hand — a short drama framed in a landscape picture is still watched upright, filling the
/// screen (FB-163) — and the choice holds over the episodes after it.
struct VideoPlayerView: View {
    enum Content {
        /// A shelf book: its position is saved to the shelf.
        case session(VideoPlaybackController)
        case shelf(UUID)
        /// A book played from its detail page without being shelved: position in memory only.
        case transient(ReadingBook)
        /// A source script's one link (`java.openVideoPlayer`).
        case link(VideoStream, title: String)
    }

    let content: Content
    let onClose: () -> Void

    @EnvironmentObject private var store: BookStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var systemControls = VideoSystemControls()
    @State private var pictureTaps = VideoPictureTaps()
    @State private var gestureReset = 0
    @State private var pictureSettling = false
    @State private var tapSettleGeneration = 0
    @State private var controller: VideoPlaybackController?
    @State private var showsControls = true
    /// Bumped by every interaction; the controls hide a while after the last one.
    @State private var interaction = 0
    @State private var showsEpisodes = false
    @State private var readingDanmakuEnabled = true
    @State private var showsReadingDanmakuSettings = false
    /// The time under the finger while the timeline is dragged.
    @State private var scrubTime: Double?
    /// A drag on the picture in progress.
    @State private var pan: VideoPan?
    @State private var boost: MediaHoldSpeed?
    @State private var holding = false
    @State private var fillsScreen = false
    /// What the window was last turned to; nil until it is in one that turns (an iPhone's).
    @State private var orientation: FixedLayoutOrientation?
    /// Set once the person turns the window themselves: the picture's size no longer turns it.
    @State private var turnedByHand = false
    @State private var window = ReaderWindowReference()

    var body: some View {
        ZStack {
            DSColor.videoPlayerBackground.ignoresSafeArea()
            VideoVolumeHost(controls: systemControls)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if let controller {
                Group {
                    if controller.usesKSPlayer {
                        KSVideoSurface(renderView: controller.ksKernel.view, fillsScreen: fillsScreen)
                    } else {
                        VideoPlayerLayerView(player: controller.player, fillsScreen: fillsScreen,
                                             onLayer: controller.attachPictureInPicture(to:))
                    }
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
                // A values-only overlay: reading retains its current engine, clock,
                // audio ownership and subtitle rendering. Keep mounted even when off.
                FilmEmbeddedDanmaku(title: controller.book.title,
                                     episodeTitle: controller.episodeTitle,
                                     episodeNumber: controller.episodeNumber,
                                     position: controller.currentTime,
                                     isPlaying: controller.phase == .playing && scenePhase == .active,
                                     isEnabled: $readingDanmakuEnabled,
                                     showsSettings: $showsReadingDanmakuSettings,
                                     rate: Double(controller.playbackRate),
                                     episodeID: controller.danmakuEpisodeID)
                    .allowsHitTesting(false)
                FilmSubtitleOverlay(parts: controller.ksKernel.subtitleParts).id(controller.subtitleClock)
                    .allowsHitTesting(false)
                gestureSurface(controller)
                if showsControls {
                    controls(controller)
                        .allowsHitTesting(!pictureSettling)
                        .transition(.opacity)
                }
                if controller.isLongPressing {
                    longPressBadge
                }
                if let pan, pan.kind == .seek, let range = controller.seekableRange {
                    VideoSeekBadge(time: pan.value, end: range.upperBound, delta: pan.value - pan.origin)
                }
                if let pan, pan.kind == .brightness || pan.kind == .volume {
                    VideoLevelBadge(kind: pan.kind, value: pan.value)
                }
            } else {
                ProgressView()
                    .tint(DSColor.textOnFixedFill)
            }
        }
        .readerWindowProbe(window)
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(.hidden)
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : DSAnimation.fast, value: showsControls)
        .task {
            guard controller == nil, let controller = makeController() else { return }
            self.controller = controller
            turn(to: .landscape)
            controller.start()
        }
        .onChange(of: controller?.pictureSize) { _, size in
            guard let size, !turnedByHand else { return }
            turn(to: size.height > size.width ? .portrait : .landscape)
        }
        // An inactivity timeout, not a wait for state: the controls get out of the picture's
        // way, as every video player's do. VoiceOver keeps them, as it cannot find a hidden one.
        .task(id: interaction) {
            guard showsControls, !voiceOverEnabled, controller?.phase == .playing else { return }
            try? await Task.sleep(for: DSAnimation.videoControlsAutoHide)
            guard !Task.isCancelled, scrubTime == nil, pan == nil, !showsEpisodes,
                  !showsReadingDanmakuSettings, controller?.isLongPressing != true else { return }
            showsControls = false
        }
        // Gesture recognition interval, not a wait for playback state. As in film's settle(),
        // a second tap reaches the picture instead of a transport button just revealed by tap one.
        .task(id: tapSettleGeneration) {
            guard pictureSettling else { return }
            try? await Task.sleep(for: .seconds(VideoPictureTaps.interval))
            guard !Task.isCancelled else { return }
            pictureSettling = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                resetPictureInteraction(restoreBrightness: true)
                controller?.saveProgress(force: true)
            }
        }
        .onChange(of: showsEpisodes) { _, shown in
            if shown { resetPictureInteraction(restoreBrightness: true) }
            touched()
        }
        .onChange(of: showsReadingDanmakuSettings) { _, shown in
            if shown { resetPictureInteraction(restoreBrightness: true) }
            touched()
        }
        .onChange(of: controller?.chapterIndex) { _, _ in
            resetPictureInteraction(restoreBrightness: true)
        }
        .onChange(of: controller?.phase) { _, phase in
            if phase != .playing { resetPictureInteraction(restoreBrightness: true) }
            switch phase {
            case .loading?, .failed?, .ended?: showsControls = true
            default: break
            }
            touched()
        }
        // The picture's gesture surface is hidden from VoiceOver; the controls are all it can
        // reach, so they come back when it turns on over hidden ones.
        .onChange(of: voiceOverEnabled) { _, enabled in
            if enabled {
                resetPictureInteraction(restoreBrightness: true)
                showsControls = true
            }
        }
        .onDisappear {
            resetPictureInteraction(restoreBrightness: true)
            controller?.close()
            if turnsWindow { ReaderOrientationController.shared.restoreDefault(in: window.windowScene) }
        }
        .sheet(isPresented: $showsEpisodes) {
            if let controller {
                VideoEpisodeSheet(
                    guide: controller.guide,
                    current: controller.chapterIndex,
                    title: controller.title(of:),
                    onSelect: { chapterIndex in
                        showsEpisodes = false
                        controller.play(chapterIndex: chapterIndex)
                    }
                )
                .presentationDetents([.medium, .large])
            }
        }
    }

    private func makeController() -> VideoPlaybackController? {
        switch content {
        case .session(let controller):
            controller
        case .shelf(let id):
            store.readingBook(id: id).map { VideoPlaybackController(book: $0, store: store, persists: true) }
        case .transient(let book):
            VideoPlaybackController(book: book, store: store, persists: false)
        case .link(let stream, let title):
            VideoPlaybackController(link: stream, title: title)
        }
    }

    /// Whether the player turns its window: an iPhone's only. An iPad's window is the size the
    /// person made it, and turning the device is theirs.
    private var turnsWindow: Bool {
        window.windowScene?.traitCollection.userInterfaceIdiom == .phone
    }

    private func turn(to orientation: FixedLayoutOrientation) {
        window.withWindow { uiWindow in
            guard let scene = uiWindow.windowScene, scene.traitCollection.userInterfaceIdiom == .phone else { return }
            ReaderOrientationController.shared.request(orientation, in: scene)
            self.orientation = orientation
        }
    }

    private func touched() {
        interaction += 1
    }

    // MARK: Gestures

    /// Film picture gestures: tap/double tap, seek, left/right levels and movable hold speed.
    /// VoiceOver uses the labeled controls and timeline rather than this picture surface.
    private func gestureSurface(_ controller: VideoPlaybackController) -> some View {
        VideoGestureSurface(
            isLocked: false,
            isEnabled: scenePhase == .active && !showsEpisodes && !showsReadingDanmakuSettings && !voiceOverEnabled,
            resetID: gestureReset,
            onTap: { point, size in pictureTapped(point, size, controller) },
            onLongPress: { held($0, controller) },
            onPan: { panned($0, controller) },
            onPinch: { scale in
                pictureTaps = VideoPictureTaps()
                fillsScreen = VideoGestureMath.fill(scale: Double(scale), current: fillsScreen,
                                                    threshold: 0.1)
                touched()
            }
        )
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func pictureTapped(_ point: CGPoint, _ size: CGSize, _ controller: VideoPlaybackController) {
        let zone = VideoPictureTaps.zone(x: Double(point.x), width: Double(size.width), seekable: controller.canSkip)
        switch pictureTaps.tap(at: ProcessInfo.processInfo.systemUptime, in: zone) {
        case .toggleControls:
            showsControls.toggle()
            pictureSettling = showsControls && !voiceOverEnabled
            tapSettleGeneration += 1
        case .togglePlayback:
            pictureSettling = false
            showsControls.toggle() // Undo the first tap, just like film PictureTaps.
            controller.togglePlayPause()
        case .skip(let seconds, _, _):
            pictureSettling = false
            showsControls = false
            controller.skip(by: seconds)
        }
        touched()
    }

    private func held(_ event: VideoGestureSurface.HoldEvent, _ controller: VideoPlaybackController) {
        switch event {
        case .began:
            guard controller.phase == .playing, controller.canSkip else { return }
            pictureTaps = VideoPictureTaps()
            let started = MediaHoldSpeed(rate: Double(VideoPlaybackController.longPressRate))
            boost = started
            holding = true
            controller.setBoost(Float(started.rate))
            showsControls = false
        case .moved(let offset):
            guard holding, var moved = boost else { return }
            moved.moved(x: Double(offset.width), y: Double(offset.height))
            boost = moved
            controller.setBoost(Float(moved.rate))
        case .ended:
            guard holding else { return }
            holding = false
            if boost?.locked != true { endBoost() }
        case .cancelled:
            endBoost()
        }
        touched()
    }

    private func endBoost() {
        boost = nil
        holding = false
        controller?.setLongPressing(false)
        touched()
    }

    private func resetPictureInteraction(restoreBrightness: Bool) {
        gestureReset += 1
        tapSettleGeneration += 1
        pictureSettling = false
        pictureTaps = VideoPictureTaps()
        endBoost()
        pan = nil
        scrubTime = nil
        if restoreBrightness { systemControls.restoreBrightness() }
    }

    private func closePlayer() {
        resetPictureInteraction(restoreBrightness: true)
        onClose()
    }

    private func panned(_ event: VideoGestureSurface.PanEvent, _ controller: VideoPlaybackController) {
        switch event {
        case .began(let start, let translation, let size):
            pictureTaps = VideoPictureTaps()
            let kind = VideoPanKind(start: start, translation: translation, in: size)
            guard kind != .seek || controller.canSkip else { return }
            let origin: Double
            switch kind {
            case .seek: origin = controller.currentTime
            case .brightness: origin = systemControls.brightness
            case .volume: origin = systemControls.volume
            }
            pan = VideoPan(kind: kind, origin: origin, value: origin)
            updatePan(translation, size: size, controller)
            touched()
        case .changed(let translation, let size):
            updatePan(translation, size: size, controller)
        case .ended(let translation, let size, _):
            // UIKit can coalesce the final movement until touch-up.
            updatePan(translation, size: size, controller)
            guard let finished = pan else { return }
            pan = nil
            switch finished.kind {
            case .seek:
                controller.seek(to: finished.value)
                scrubTime = nil
            case .brightness, .volume:
                break // Edge slides must NEVER open episodes.
            }
            touched()
        case .cancelled:
            pan = nil
            scrubTime = nil
            controller.setLongPressing(false)
            systemControls.restoreBrightness()
            touched()
        }
    }

    private func updatePan(_ translation: CGSize, size: CGSize, _ controller: VideoPlaybackController) {
        guard var current = pan else { return }
        switch current.kind {
        case .seek:
            guard let range = controller.seekableRange else { return }
            current.value = VideoPan.seekTime(origin: current.origin, translation: translation.width,
                                              width: size.width, in: range)
            scrubTime = current.value
        case .brightness, .volume:
            current.value = VideoPan.level(origin: current.origin, translation: translation.height, height: size.height)
            if current.kind == .brightness { systemControls.setBrightness(current.value) }
            else { systemControls.setVolume(current.value) }
        }
        pan = current
    }

    private var longPressBadge: some View {
        VStack {
            Button(action: endBoost) {
                HStack(spacing: 6) {
                    if boost?.locked == true { Image(systemName: "lock.fill") }
                    Label(VideoPlayerFormat.rate(controller?.playbackRate ?? 1), systemImage: "forward.fill")
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minHeight: MediaCinema.target)
                .readccGlassSurface(cornerRadius: 24, onDark: true)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(boost?.locked == true)
            .accessibilityLabel(localized("倍速"))
            .accessibilityValue(VideoPlayerFormat.rate(controller?.playbackRate ?? 1))
            .accessibilityIdentifier("video.holdSpeed")
            .padding(.top, showsControls ? 64 : 24)
            Spacer()
        }
    }

    // MARK: Controls

    private func controls(_ controller: VideoPlaybackController) -> some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: DSColor.videoControlScrim, location: 0),
                    .init(color: .clear, location: 0.3),
                    .init(color: .clear, location: 0.7),
                    .init(color: DSColor.videoControlScrim, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
            VStack(spacing: 0) {
                topBar(controller)
                Spacer()
                if controller.phase != .loading && !isFailure(controller.phase) {
                    bottomBar(controller)
                }
            }
            .padding(.horizontal, MediaCinema.edge)
            .padding(.vertical, MediaCinema.spacing)
            // Loading/error remains central; film transport lives at the lower leading edge.
            if controller.phase == .loading || isFailure(controller.phase) {
                playPauseButton(controller)
            }
        }
        .foregroundStyle(DSColor.textOnFixedFill)
    }

    private func topBar(_ controller: VideoPlaybackController) -> some View {
        HStack(spacing: MediaCinema.spacing) {
            Button(action: closePlayer) {
                Image(systemName: "xmark")
                    .font(MediaCinema.iconFont)
                    .frame(width: MediaCinema.target, height: MediaCinema.target)
            }
            .accessibilityLabel(localized("關閉"))
            Text(controller.book.title)
                .font(MediaCinema.titleFont)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(subtitle(controller))
                .accessibilityShowsLargeContentViewer()
            Button {
                showsReadingDanmakuSettings = true
                touched()
            } label: {
                Image(systemName: "text.bubble")
                    .font(MediaCinema.iconFont)
                    .frame(width: DSLayout.minimumTapTarget, height: DSLayout.minimumTapTarget)
            }
            .accessibilityLabel(localized("彈幕"))
            .accessibilityIdentifier("video.danmaku.settings")
            // Native route picker must stay a real view (it cannot work inside a Menu).
            AirPlayButton()
                .scaleEffect(0.78)
                .frame(width: DSLayout.minimumTapTarget, height: DSLayout.minimumTapTarget)
                .contentShape(Rectangle())
            Menu {
                Button {
                    controller.playPrevious()
                    touched()
                } label: {
                    Label(localized("上一集"), systemImage: "backward.end.fill")
                }
                .disabled(!controller.hasPrevious)
                .accessibilityIdentifier("video.previous")
                Button {
                    fillsScreen.toggle()
                    touched()
                } label: {
                    Label(fillsScreen ? localized("完整畫面") : localized("填滿螢幕"),
                          systemImage: fillsScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                if let orientation { rotateButton(from: orientation) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(MediaCinema.iconFont)
                    .frame(width: DSLayout.minimumTapTarget, height: DSLayout.minimumTapTarget)
            }
            .accessibilityLabel(localized("更多"))
            .accessibilityIdentifier("video.more")
        }
    }

    /// Turns an iPhone's window the other way and keeps it there (FB-163).
    private func rotateButton(from orientation: FixedLayoutOrientation) -> some View {
        let toPortrait = orientation != .portrait
        return Button {
            turnedByHand = true
            turn(to: toPortrait ? .portrait : .landscape)
            touched()
        } label: {
            Label(toPortrait ? localized("轉為直向") : localized("轉為橫向"),
                  systemImage: toPortrait ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
        }
        .accessibilityLabel(toPortrait ? localized("轉為直向") : localized("轉為橫向"))
    }

    /// A script's single link has no episodes to choose from.
    private func hasEpisodes(_ controller: VideoPlaybackController) -> Bool {
        controller.hasNext || controller.hasPrevious
    }

    private func subtitle(_ controller: VideoPlaybackController) -> String {
        let episode = controller.episodeTitle
        guard let route = controller.route?.title, controller.guide.routes.count > 1 else { return episode }
        return "\(route) · \(episode)"
    }

    private func speedMenu(_ controller: VideoPlaybackController) -> some View {
        Menu {
            Picker(localized("倍速"), selection: Binding(
                get: { controller.rate },
                set: { controller.setRate($0); touched() }
            )) {
                ForEach(VideoPlaybackController.rates, id: \.self) { rate in
                    Text(VideoPlayerFormat.rate(rate)).tag(rate)
                }
            }
        } label: {
            Text(VideoPlayerFormat.rate(controller.rate))
                .font(MediaCinema.actionFont)
                .monospacedDigit()
                .frame(minWidth: DSLayout.minimumTapTarget, minHeight: DSLayout.minimumTapTarget)
        }
        .accessibilityLabel(localized("倍速"))
        .accessibilityValue(VideoPlayerFormat.rate(controller.rate))
    }

    private func isFailure(_ phase: VideoPlaybackController.Phase) -> Bool {
        if case .failed = phase { return true }
        return false
    }

    private func transportButtons(_ controller: VideoPlaybackController) -> some View {
        HStack(spacing: dynamicTypeSize.isAccessibilitySize ? MediaCinema.spacing : MediaCinema.section) {
            playPauseButton(controller)
            Button {
                controller.playNext()
                touched()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(MediaCinema.transportFont)
                    .frame(width: MediaCinema.target, height: MediaCinema.target)
            }
            .disabled(!controller.hasNext)
            .accessibilityLabel(localized("下一集"))
            .accessibilityIdentifier("video.next")
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func playPauseButton(_ controller: VideoPlaybackController) -> some View {
        switch controller.phase {
        case .loading:
            ProgressView()
                .controlSize(.large)
                .tint(DSColor.textOnFixedFill)
                .frame(width: DSLayout.videoCenterControlSide, height: DSLayout.videoCenterControlSide)
        case .failed(let message):
            VStack(spacing: DSSpacing.sm) {
                Text(message)
                    .font(DSFont.subheadline)
                    .multilineTextAlignment(.center)
                Button(localized("重試")) { controller.retry() }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: DSLayout.readableListWidth)
        default:
            Button(action: { controller.togglePlayPause(); touched() }) {
                Image(systemName: playSymbol(controller.phase))
                    .font(MediaCinema.transportFont)
                    .frame(width: MediaCinema.target, height: MediaCinema.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controller.phase == .playing ? localized("暫停") : localized("播放"))
            .accessibilityIdentifier("video.playPause")
        }
    }

    private func playSymbol(_ phase: VideoPlaybackController.Phase) -> String {
        switch phase {
        case .playing: "pause.fill"
        case .ended: "arrow.counterclockwise"
        default: "play.fill"
        }
    }

    private func bottomBar(_ controller: VideoPlaybackController) -> some View {
        VStack(alignment: .leading, spacing: DSSpacing.xs) {
            VideoTimelineBar(
                shown: scrubTime ?? controller.currentTime,
                end: controller.seekableRange?.upperBound ?? controller.duration,
                range: controller.seekableRange,
                resetID: "\(controller.chapterIndex)|\(gestureReset)",
                isInteractive: scenePhase == .active && !showsEpisodes && !showsReadingDanmakuSettings && pan == nil,
                onScrub: { time in
                    if scrubTime == nil || time == nil { touched() }
                    scrubTime = time
                },
                onSeek: { time in
                    controller.seek(to: time)
                    scrubTime = nil
                    touched()
                },
                onSkip: { seconds in
                    controller.skip(by: seconds)
                    touched()
                }
            )
            ViewThatFits(in: .horizontal) {
                HStack(spacing: MediaCinema.section) {
                    transportButtons(controller)
                    Spacer(minLength: MediaCinema.spacing)
                    bottomActions(controller, compact: false)
                }
                VStack(alignment: .leading, spacing: MediaCinema.spacing) {
                    transportButtons(controller)
                    bottomActions(controller, compact: true)
                }
            }
        }
    }

    private func bottomActions(_ controller: VideoPlaybackController, compact: Bool) -> some View {
        HStack(spacing: DSSpacing.sm) {
            if !compact, !subtitle(controller).isEmpty, subtitle(controller) != controller.book.title {
                Text(subtitle(controller))
                    .font(DSFont.caption)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
            if hasEpisodes(controller) {
                Button {
                    showsEpisodes = true
                    touched()
                } label: {
                    Group {
                        if compact {
                            Image(systemName: "list.bullet")
                                .accessibilityHidden(true)
                        } else {
                            Label(localized("選集"), systemImage: "list.bullet")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    .font(DSFont.subheadline)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: DSLayout.minimumTapTarget, minHeight: DSLayout.minimumTapTarget)
                }
                .accessibilityLabel(localized("選集"))
                .accessibilityIdentifier("video.episodes")
            }
            speedMenu(controller)
        }
    }
}

// MARK: - Transport button

enum VideoTransportLayout {
    static let skipVisibleSide: CGFloat = 54
    static let skipHitSide: CGFloat = 72
    static let skipGlyphSize: CGFloat = 26
    static let primaryVisibleSide: CGFloat = 54
    static let primaryHitSide: CGFloat = 76
    static let primaryGlyphSize: CGFloat = 28
}

/// A local, testable transport button. Episode selection lives in the bottom bar and its sheet.
struct VideoSkipButton: View {
    enum Direction: Equatable {
        case backward
        case forward

        var seconds: Double { self == .backward ? -VideoSeek.transportSeconds : VideoSeek.transportSeconds }
        var symbol: String { self == .backward ? "gobackward.15" : "goforward.15" }
        var label: String { self == .backward ? localized("快退15秒") : localized("快进15秒") }
        var identifier: String { self == .backward ? "video.seekBackward15" : "video.seekForward15" }
    }

    let direction: Direction
    let onSkip: (Double) -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button { onSkip(direction.seconds) } label: {
            Image(systemName: direction.symbol)
                .font(.system(size: VideoTransportLayout.skipGlyphSize, weight: .semibold))
                .frame(width: VideoTransportLayout.skipVisibleSide, height: VideoTransportLayout.skipVisibleSide)
                .readccGlassSurface(cornerRadius: VideoTransportLayout.skipVisibleSide / 2, onDark: true)
                .frame(width: VideoTransportLayout.skipHitSide, height: VideoTransportLayout.skipHitSide)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(direction.label)
        .accessibilityIdentifier(direction.identifier)
        .accessibilityAction {
            guard isEnabled else { return }
            onSkip(direction.seconds)
        }
    }
}

// MARK: - Timeline

/// Film-style timeline: time labels flank a 44pt track. The shared component previews
/// while dragging and calls the existing reader transport only once, on a normal release.
struct VideoTimelineBar: View {
    let shown: Double
    let end: Double
    /// Keep the reader's real live/DVR seek window; metadata duration is not a substitute.
    let range: ClosedRange<Double>?
    var resetID = ""
    var isInteractive = true
    let onScrub: (Double?) -> Void
    let onSeek: (Double) -> Void
    let onSkip: (Double) -> Void

    var body: some View {
        HStack(spacing: DSSpacing.xs) {
            Text(VideoPlayerFormat.time(shown))
                .lineLimit(1).fixedSize().accessibilityHidden(true)
            MediaSeekTrack(
                value: shown,
                bounds: range ?? 0...max(shown.isFinite ? shown : 1, 1),
                tint: DSColor.textOnFixedFill,
                resetID: resetID,
                onScrub: onScrub,
                onCommit: onSeek,
                onIncrement: { onSkip(VideoPan.jumpSeconds) },
                onDecrement: { onSkip(-VideoPan.jumpSeconds) }
            )
            .disabled(range == nil || !isInteractive)
            .accessibilityLabel(localized("播放進度"))
            .accessibilityValue(VideoPlayerFormat.position(shown, of: end))
            .accessibilityIdentifier("video.seek")
            Text(VideoPlayerFormat.time(end))
                .lineLimit(1).fixedSize().accessibilityHidden(true)
        }
        .font(MediaCinema.timeFont)
    }
}

#Preview {
    var book = ReadingBook(title: "示範短劇", author: "", contentFilename: "")
    book.isOnline = true
    book.contentPipelineKind = .video
    book.onlineChapters = [
        OnlineChapterRef(index: 0, title: "第1集", url: "https://example.com/1.m3u8"),
        OnlineChapterRef(index: 1, title: "第2集", url: "https://example.com/2.m3u8"),
    ]
    return VideoPlayerView(content: .transient(book), onClose: {})
        .environmentObject(BookStore())
}

#Preview("Timeline") {
    @Previewable @State var time = 93.0
    @Previewable @State var scrub: Double?
    ZStack {
        DSColor.videoPlayerBackground.ignoresSafeArea()
        VideoTimelineBar(
            shown: scrub ?? time, end: 531, range: 0...531,
            onScrub: { scrub = $0 },
            onSeek: { time = $0; scrub = nil },
            onSkip: { time = min(531, max(0, time + $0)) }
        )
        .foregroundStyle(DSColor.textOnFixedFill)
        .padding(DSSpacing.lg)
    }
}

#Preview("Seek badge") {
    ZStack {
        DSColor.videoPlayerBackground.ignoresSafeArea()
        VideoSeekBadge(time: 754, end: 2700, delta: 65)
    }
}

// MARK: - Seek badge

/// Where a swipe across the picture will land: 「12:34 / 45:00」 over how far it moves.
struct VideoSeekBadge: View {
    let time: Double
    let end: Double
    let delta: Double

    var body: some View {
        VStack(spacing: DSSpacing.xxs) {
            Text("\(VideoPlayerFormat.time(time)) / \(VideoPlayerFormat.time(end))")
                .font(DSFont.title3.weight(.semibold))
            Text(VideoPlayerFormat.delta(delta))
                .font(DSFont.subheadline)
                .opacity(DSLayout.cardSecondaryTextOpacity)
        }
        .monospacedDigit()
        .foregroundStyle(DSColor.textOnFixedFill)
        .padding(.horizontal, DSSpacing.lg)
        .padding(.vertical, DSSpacing.sm)
        .background(DSColor.videoControlScrim, in: RoundedRectangle(cornerRadius: DSRadius.md))
        .allowsHitTesting(false)
        // The surface that drives it is hidden from VoiceOver, whose timeline announces itself.
        .accessibilityHidden(true)
    }
}

// MARK: - Formatting

@MainActor
enum VideoPlayerFormat {
    static func time(_ seconds: Double) -> String {
        AudiobookReaderView.formatTime(seconds)
    }

    /// How far a swipe moves: 「+1:05」, 「−0:30」.
    static func delta(_ seconds: Double) -> String {
        (seconds < 0 ? "−" : "+") + time(abs(seconds))
    }

    static func rate(_ rate: Float) -> String {
        AudiobookReaderView.rateLabel(rate)
    }

    /// The timeline's VoiceOver value: where it is, of how long.
    static func position(_ seconds: Double, of duration: Double) -> String {
        guard duration > 0 else { return time(seconds) }
        return String(format: localized("%1$@，共 %2$@"), time(seconds), time(duration))
    }
}

// MARK: - Picture

/// The picture: an `AVPlayerLayer`, so the controls over it are ours (彈幕 and the episode
/// list have no place in `AVPlayerViewController`).
struct VideoPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let fillsScreen: Bool
    /// Hands over the layer once, for Picture in Picture.
    var onLayer: @MainActor (AVPlayerLayer) -> Void = { _ in }

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = UIColor(DSColor.videoPlayerBackground)
        view.playerLayer.player = player
        onLayer(view.playerLayer)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
        view.playerLayer.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect
    }
}

/// The system's AirPlay route button.
private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(DSColor.textOnFixedFill)
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
