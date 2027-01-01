import SwiftUI
import ReadccMediaChrome
import AVFoundation
import AVKit
import UIKit

/// Idle-timer policy for video playback so active long-video watching prevents screen auto-lock.
enum PlaybackIdleTimerPolicy {
    static func shouldKeepScreenAwake(
        paused: Bool,
        pipActive: Bool,
        backgrounded: Bool,
        sceneActive: Bool,
        isAudioOnly: Bool
    ) -> Bool {
        !paused && !pipActive && !backgrounded && sceneActive && !isAudioOnly
    }
}

/// Route entry. Hosts one `PlayerScreen` per series so switching season (多季) rebuilds the coordinator cleanly.
struct VerticalPlayerView: View {
    let series: HGSeries
    let startIndex: Int?
    @State private var switched: HGSeries?

    var body: some View {
        let s = switched ?? series
        PlayerScreen(series: s, startIndex: switched == nil ? startIndex : nil) { next in switched = next }
            .id(s.id)
    }
}

struct PlayerScreen: View {
    let series: HGSeries
    let startIndex: Int?
    private let suppliedDetail: HGSeriesDetail?
    var onSwitchSeries: (HGSeries) -> Void = { _ in }
    @StateObject private var co: PlaybackCoordinator
    @State private var seasons: [HGSeries] = []
    @ObservedObject private var danmaku = DanmakuSettings.shared
    /// 画面铺满 (aspectFill) vs 完整自适应 (aspect) — hongguo-open-player fitMode.
    @AppStorage("stv.player.fill") private var fillScreen = false
    /// Technical info strip (⋯ → 技术信息).
    @AppStorage("stv.player.tech") private var showTech = true
    @State private var muted = false
    @State private var osd: String?
    @State private var verifyTarget: VerifyTarget?
    @StateObject private var adjuster = PlayerAdjuster()
    @State private var loadError: Error?
    @State private var showChrome = true
    @State private var lastInteraction = Date()
    @State private var scrubbing = false
    @State private var panSeekStart: Double?
    @State private var panSeekIdentity: String?
    @State private var pictureTaps = MediaPictureTaps()
    @State private var pictureSettling = false
    @State private var tapSettleGeneration = 0
    @State private var gestureReset = 0

    private var playbackOperable: Bool {
        PlayerTransportPolicy.canOperate(ready: co.current != nil && co.readyIndex == co.current,
            firstFrame: co.hasFirstFrame, buffering: co.waitingForMedia,
            failed: co.current.flatMap { co.errors[$0] } != nil)
    }

    private var canSeek: Bool {
        playbackOperable && !co.isLive && co.duration.isFinite && co.duration > 0
    }
    private var timelineResetID: String {
        "\(co.activation)|\(co.current ?? -1)|\(panel == nil)|\(scenePhase == .active)|\(gestureReset)"
    }

    @State private var locked = false
    @State private var altSources: [HGSeries] = []
    /// nil = not searched yet, false = searching, true = done.
    @State private var altSearched: Bool?
    @State private var noAutoHide = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var panel: PlayerPanel?
    @State private var stableSafeTop: CGFloat = 0
    @State private var speedMode = false
    @State private var boost: MediaHoldSpeed?
    @State private var padDrawerOpen = true
    @State private var nextDramaPick: NextDramaPick?
    @State private var favoriteTick = 0
    /// Feed content offset: the shared video layer rides along with the page. Held as a plain reference so a scrolling
    /// feed moves the video layer only and never re-evaluates this page.
    @State private var feed = FeedOffset()
    /// Running double-tap seek (+10/+20/… s) and which side it is on; drives the side bubble.
    @State private var seekRun: (total: Int, at: Date)?
    @Environment(\.verticalSizeClass) private var vClass
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var library = LibraryStore.shared

    /// The recommender may legitimately find no successor. Never mask play/replay in that case.
    private var finaleVisible: Bool { co.finaleEnded && nextDramaPick != nil && !locked }

    private var canBoost: Bool {
        !co.paused && !co.isLive && playbackOperable && !co.pipActive && feedSettled &&
            !locked && panel == nil && !scrubbing && scenePhase == .active && !finaleVisible
    }

    private var keepScreenAwake: Bool {
        PlaybackIdleTimerPolicy.shouldKeepScreenAwake(
            paused: co.paused,
            pipActive: co.pipActive,
            backgrounded: co.backgrounded,
            sceneActive: scenePhase == .active,
            isAudioOnly: co.openedContainer == .audio
        )
    }

    private var landscape: Bool { vClass == .compact || (layoutMetrics.isPad && layoutMetrics.isLandscape) }
    private var canShowPadSplit: Bool {
        layoutMetrics.isPad && layoutMetrics.isLandscape && layoutMetrics.width >= 840 && aspect < 1.0 && !co.pipActive && !co.episodes.isEmpty
    }

    init(series: HGSeries, startIndex: Int?, detail: HGSeriesDetail? = nil, resolve: ((Int) async throws -> PlaybackCoordinator.Source)? = nil, onSwitchSeries: @escaping (HGSeries) -> Void = { _ in }) {
        self.series = series; self.startIndex = startIndex; self.onSwitchSeries = onSwitchSeries
        suppliedDetail = detail
        _co = StateObject(wrappedValue: PlaybackCoordinator(series: series, resolve: resolve))
    }

    // MARK: Geometry

    /// Video aspect (w/h): the item's presentation size once known, else a guess from the series.
    private var aspect: CGFloat {
        if co.videoSize.width > 0, co.videoSize.height > 0 { return co.videoSize.width / co.videoSize.height }
        return series.orientation == "portrait" || (!series.source.isLongVideo && series.orientation != "landscape") ? 9.0 / 16 : 16.0 / 9
    }
    private var isPortraitVideo: Bool { aspect < 1.0 }

    /// Immutable render viewport. Expanded/compact controls are independent overlays, never an inset.
    private func videoArea(_ full: CGSize) -> CGRect {
        return CGRect(origin: .zero, size: full)
    }

    private func videoRect(_ area: CGRect) -> CGRect {
        if fillScreen { return area }
        let a = aspect
        var w = area.width, h = w / a
        if h > area.height { h = area.height; w = h * a }
        return CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h)
    }

    var body: some View {
        HStack(spacing: 0) {
        GeometryReader { outer in
            let ins = outer.safeAreaInsets
            GeometryReader { geo in
                let full = geo.size
                let area = videoArea(full)
                let rect = videoRect(area)
                ZStack(alignment: .topLeading) {
                    Color.black
                    // Ambient Glass Stage: soft dimmed poster halo behind 9:16 portrait dramas on landscape iPad.
                    if canShowPadSplit, !series.cover.isEmpty {
                        CoverBackdrop(url: series.cover)
                            .opacity(0.24)
                            .overlay(
                                RadialGradient(
                                    colors: [Color.black.opacity(0.18), Color.black.opacity(0.84)],
                                    center: .center,
                                    startRadius: 80,
                                    endRadius: max(full.width, full.height) * 0.65
                                )
                            )
                            .frame(width: full.width, height: full.height)
                            .allowsHitTesting(false)
                    }
                    // A single in-window layer remains the PiP source across paging, rotation and buffering.
                    FeedDrift(feed: feed, index: co.current ?? 0, page: full.height, active: !feedSettled) {
                        videoLayer.frame(width: area.width, height: area.height)
                    }
                    .offset(x: area.minX, y: area.minY)
                    .allowsHitTesting(false)
                    if let held = co.heldFrame {
                        // Previous episode's last frame, riding with the swipe until the next one is on screen.
                        FeedDrift(feed: feed, index: held.index, page: full.height, active: !feedSettled) {
                            Image(uiImage: held.image).resizable().frame(width: area.width, height: area.height)
                        }
                        .offset(x: area.minX, y: area.minY)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    Group {
                        if co.current != nil {
                            episodeFeed(full)
                                .overlay(alignment: .leading) {
                                    // Keep the feed's scroll pan out of the native back-swipe strip.
                                    Color.black.opacity(0.001).frame(width: edgeBackWidth)
                                        .contentShape(Rectangle()).accessibilityHidden(true)
                                }
                        } else if let loadError {
                            ErrorStateView(error: loadError) { Task { await load() } }
                        } else {
                            Group { if series.cover.isEmpty { Color.black } else { PosterBackdrop(url: series.cover) } }
                                .overlay(PlayerLoading())
                        }
                    }
                    .frame(width: full.width, height: full.height)
                    let inPiP = co.pipActive && !co.restoringPiP
                    if !inPiP {
                        PlayerSubtitleOverlay(telemetry: co.telemetry, landscape: landscape, bottom: (landscape ? 70 : 200) + ins.bottom)
                            .frame(width: full.width, height: full.height)
                    }
                    let previewDanmaku = panel == .danmaku
                    if danmakuAvailable, !inPiP, !speedMode,
                       (previewDanmaku || (danmaku.enabled && co.current != nil && co.readyIndex == co.current)) {
                        danmakuLayer(co.current ?? 0, full: full, ins: ins, previewActive: previewDanmaku)
                    }
                    // Expanded controls alone need contrast scrims. Compact always-on chrome is transparent.
                    if !inPiP, controlsVisible && !locked && !previewDanmaku {
                        gradients(full)
                    }
                    if panel != nil {
                        Color.black.opacity(previewDanmaku ? 0.001 : 0.32).frame(width: full.width, height: full.height)
                            .contentShape(Rectangle()).onTapGesture { closePanel() }
                            .accessibilityIdentifier("player.scrim")
                    }
                    if finaleVisible, let pick = nextDramaPick, !inPiP {
                        NextDramaOverlayCard(
                            pick: pick,
                            paused: panel != nil,
                            onPlayNow: {
                                co.clearFinale()
                                onSwitchSeries(pick.series)
                            },
                            onShuffle: {
                                Task {
                                    await NextDramaRecommender.shared.skip(pick.series.seriesId)
                                    let watched = Set(library.continueWatching.map(\.series.seriesId))
                                    if let d = co.detail {
                                        nextDramaPick = await NextDramaRecommender.shared.pickNextDrama(current: d, seasons: seasons, watched: watched)
                                    }
                                    if nextDramaPick == nil { co.clearFinale() }
                                }
                            },
                            onCancel: { co.clearFinale() }
                        )
                        .position(x: full.width / 2, y: full.height / 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                    if inPiP {
                        Button { co.togglePiP() } label: { PlayerGlassPill(title: "返回播放器", symbol: "pip.exit", height: 46) }
                        .buttonStyle(PressScale())
                        .position(x: full.width / 2, y: full.height / 2)
                    } else {
                        if !previewDanmaku {
                            controls(full, ins: ins, chrome: controlsVisible && !locked)
                                .allowsHitTesting(!pictureSettling && panel == nil && feedSettled && !speedMode)
                        }
                        if controlsVisible && !scrubbing && panel == nil && feedSettled && !finaleVisible {
                            lockControl(full, ins: ins)
                                .allowsHitTesting(!pictureSettling)
                                .transition(.opacity)
                        }
                    }
                    if let p = panel, !locked {
                        popover(p, full: full, ins: ins)
                    }
                    if let run = seekRun {
                        Label("\(run.total > 0 ? "+" : "−")\(abs(run.total)) 秒", systemImage: run.total > 0 ? "forward.fill" : "backward.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .liquidGlassCapsule(tone: .clear, onMedia: true)
                            .position(x: run.total > 0 ? full.width * 0.75 : full.width * 0.25, y: landscape ? full.height / 2 - 70 : rect.midY - 70)
                            .transition(.opacity).allowsHitTesting(false)
                            .accessibilityIdentifier("player.seekRun")
                    }
                    if let osd {
                        Text(osd).font(.subheadline.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .liquidGlass(corner: 20, tone: .panel, onMedia: true)
                            .padding(.horizontal, 24)
                            .position(x: full.width / 2, y: landscape ? full.height / 2 : rect.midY - 70)
                            .transition(.opacity).allowsHitTesting(false).accessibilityIdentifier("player.osd")
                    }
                    if let h = adjuster.hud, !speedMode {
                        PlayerAdjustHUD(side: h.side, value: h.value)
                            .position(x: full.width / 2, y: (landscape ? 24 : ins.top + 10) + 18)
                            .transition(.opacity).allowsHitTesting(false)
                    }
                    HiddenVolumeView(adjuster: adjuster)
                        .frame(width: 160, height: 36)
                        .offset(x: -3000, y: -3000)
                        .allowsHitTesting(false)
                    if let boost, !locked, !inPiP, panel == nil {
                        speedLabel(boost, full: full, ins: ins)
                    }
                }
                .frame(width: full.width, height: full.height)
            }
            // GeometryReader can receive an unspecified width from the iPad drawer HStack.
            // Keep the player viewport at the available width when the drawer is absent.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
        }
        if canShowPadSplit && padDrawerOpen {
            padSplitDrawer
                .allowsHitTesting(!locked && !scrubbing && !speedMode && panel == nil)
                .frame(width: 340)
                .transition(.move(edge: .trailing).combined(with: .opacity))
        }
        }
        .background(Color.black.ignoresSafeArea())
        .background(InteractivePopEnabler(blocked: locked || speedMode || scrubbing || panel != nil || adjuster.hud != nil || !feedSettled))
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .statusBarHidden(landscape || !controlsVisible || panel == .danmaku)
        .persistentSystemOverlays(.hidden)
        .task(id: co.current) {
            guard !series.source.isLongVideo, suppliedDetail == nil, co.autoNextDrama,
                  let cur = co.current, let d = co.detail, !co.episodes.isEmpty,
                  cur >= co.episodes.count - 2, nextDramaPick == nil else { return }
            let watched = Set(library.continueWatching.map(\.series.seriesId))
            nextDramaPick = await NextDramaRecommender.shared.pickNextDrama(current: d, seasons: seasons, watched: watched)
        }
        .task {
            // Portrait videos lock auto-rotation to portrait on phones so tilting the phone never
            // flips vertical short dramas sideways; landscape videos unlock sensor rotation.
            if isPortraitVideo { OrientationGate.lockPortrait() } else { OrientationGate.unlock() }
            co.start()
            if co.current == nil { await load() }
        }
        .compatOnChange(of: isPortraitVideo) { portrait in
            if portrait {
                if !landscape { OrientationGate.lockPortrait() }
            } else {
                OrientationGate.unlock()
            }
        }
        .task { await screenshotHooks() }
        .task(id: lastInteraction) {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard !noAutoHide, co.current != nil, !co.paused || locked else { return }
            withAnimation(.easeOut(duration: 0.2)) { showChrome = false }
        }
        // Keep the newly revealed chrome untouchable only during the picture double-tap interval.
        .task(id: tapSettleGeneration) {
            guard pictureSettling else { return }
            try? await Task.sleep(for: .seconds(MediaPictureTaps.interval))
            guard !Task.isCancelled else { return }
            pictureSettling = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            resetMediaInteraction()
            co.didEnterBackground()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { resetMediaInteraction() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            co.willEnterForeground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            co.didBecomeActive()
            flashChrome()
        }
        .dsDialog("画中画暂不可用", isPresented: Binding(get: { co.pipError != nil }, set: { if !$0 { co.pipError = nil } }), message: co.pipError) {
            [.primary("好") { co.pipError = nil }]
        }
        .onAppear {
            StatusBarGate.shared.setHidden(landscape || !controlsVisible || panel == .danmaku, animated: false)
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
        .compatOnChange(of: keepScreenAwake) { awake in
            UIApplication.shared.isIdleTimerDisabled = awake
        }
        .compatOnChange(of: landscape || !controlsVisible || panel == .danmaku) { hideBar in
            StatusBarGate.shared.setHidden(hideBar)
        }
        .onDisappear {
            resetMediaInteraction()
            UIApplication.shared.isIdleTimerDisabled = false
            StatusBarGate.shared.setHidden(false)
            co.teardown()
            adjuster.restoreBrightness()
            OrientationGate.lockPortrait()
        }
        .compatOnChange(of: co.notice) { text in
            guard let text else { return }
            showOSD(text)
            co.notice = nil
        }
        .compatOnChange(of: co.isLive) { live in
            guard live else { return }
            if panel == .rates { panel = nil }
            restoreSpeed()
        }
        .compatOnChange(of: co.paused) { paused in
            if paused { restoreSpeed() }
            else if co.finaleEnded { co.clearFinale() }
        }
        .compatOnChange(of: co.pipActive) { active in if active { resetMediaInteraction() } }
        .compatOnChange(of: feedSettled) { settled in if !settled { resetPictureInteraction() } }
        .compatOnChange(of: co.current) { new in
            resetMediaInteraction()
            if let new, co.channelList, co.episodes.indices.contains(new) {
                LiveHooks.remember(co.episodes[new], in: series)
                showOSD("\(new + 1)  \(co.episodes[new].title)")
                return
            }
            if new != nil {
                if co.lastAdvanceWasAuto {
                    withAnimation(.easeOut(duration: 0.2)) { showChrome = false }
                } else if showChrome {
                    rearmAutoHide()
                }
            }
        }
        .compatOnChange(of: co.hasFirstFrame) { started in
            guard started else { return }
            if showChrome && !co.lastAdvanceWasAuto { rearmAutoHide() }
        }
        .task(id: "\(co.readyIndex ?? -1)|\(co.hasFirstFrame)") {
            guard let idx = co.readyIndex, co.hasFirstFrame else {
                revealedIndex = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, co.readyIndex == idx, co.hasFirstFrame else { return }
            revealedIndex = idx
            releaseHeldIfSettled()
        }
        .task(id: "\(co.current ?? -1)|\(currentIsLoadingOrBuffering)") {
            guard currentIsLoadingOrBuffering else {
                showLoadingSpinner = false
                return
            }
            if !showLoadingSpinner {
                try? await Task.sleep(for: .milliseconds(280))
            }
            if !Task.isCancelled, currentIsLoadingOrBuffering {
                showLoadingSpinner = true
            }
        }
        
        .compatOnChange(of: landscape) { l in resetMediaInteraction(); if !l { locked = false }; panel = nil }
        .sheet(item: $verifyTarget) { t in SiteVerifySheet(target: t) { if let c = co.current { co.activate(c) } } }
        .stvLocalColorScheme(.dark)
    }

    // MARK: Layers

    private func gradients(_ full: CGSize) -> some View {
        VStack(spacing: 0) {
            LinearGradient(stops: [.init(color: .black.opacity(landscape ? 0.62 : 0.45), location: 0), .init(color: .black.opacity(landscape ? 0.30 : 0.16), location: 0.5), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: landscape ? 104 : 110)
            Spacer(minLength: 0)
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(landscape ? 0.34 : 0.16), location: 0.5),
                                   .init(color: .black.opacity(landscape ? 0.62 : 0.45), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: landscape ? 128 : 150)
        }
        .frame(width: full.width, height: full.height)
        .allowsHitTesting(false)
    }

    /// Danmaku is laid out on the SCREEN (not the letterboxed video): full width, lanes from just under the
    /// top bar / cutout, `DanmakuRegion` decides how many fit above the bottom controls & subtitle guard.
    private func danmakuLayer(_ i: Int, full: CGSize, ins: EdgeInsets, previewActive: Bool = false) -> some View {
        let topSafe = max(stableSafeTop, ins.top)
        let effectiveArea = canShowPadSplit ? min(danmaku.area.fraction, 0.22) : danmaku.area.fraction
        let r = DanmakuRegion.compute(
            screen: full,
            safeTop: topSafe,
            safeBottom: ins.bottom,
            landscape: landscape,
            showTech: showTech,
            area: effectiveArea,
            laneHeight: DanmakuOverlay.laneHeight(danmaku),
            avoidSubtitle: danmaku.avoidSubtitle
        )
        let ep = co.episodes.indices.contains(i) ? co.episodes[i] : nil
        let vid = ep?.vid ?? ""
        let ctx = PluginDanmaku.Context(
            seriesTitle: co.detail?.title ?? series.title,
            episodeTitle: ep?.title ?? "",
            epNumber: ep?.ep ?? (i + 1),
            line: ep?.page ?? lineName,
            streamURL: co.chosen[i]?.url ?? ""
        )
        return DanmakuOverlay(co: co, seriesId: series.seriesId, vid: vid, source: co.danmakuURL[i], pluginID: series.source.pluginID, pluginContext: ctx, landscape: landscape, laneTop: r.top, laneCount: r.rows, previewActive: previewActive)
            .onAppear { if ins.top > stableSafeTop { stableSafeTop = ins.top } }
            .compatOnChange(of: ins.top) { newTop in if newTop > stableSafeTop { stableSafeTop = newTop } }
            .frame(width: full.width, height: full.height)
            .allowsHitTesting(false)
            .overlay(alignment: .topLeading) {
                // Invisible marker so UI tests can check the lane region (top / rows / bottom limit).
                Color.clear.frame(width: full.width, height: max(1, CGFloat(r.rows) * DanmakuOverlay.laneHeight(danmaku)))
                    .offset(y: r.top - DanmakuOverlay.laneHeight(danmaku) / 2)
                    .accessibilityElement().accessibilityIdentifier("player.danmaku.region")
                    .accessibilityValue("top=\(Int(r.top)) rows=\(r.rows) limit=\(Int(r.bottomLimit))")
                    .allowsHitTesting(false)
            }
    }

    // MARK: Episode feed

    @ViewBuilder
    private func episodeFeed(_ full: CGSize) -> some View {
        let isScrollDisabled = locked || speedMode || scrubbing || co.pipActive || panel != nil || adjuster.hud != nil || finaleVisible
        if #available(iOS 18.0, *) {
            EpisodeFeed18(
                count: co.episodes.count,
                current: co.current,
                pageSize: full,
                feed: feed,
                isScrollDisabled: isScrollDisabled,
                feedSettled: $feedSettled,
                onSelect: { co.select($0) },
                onSettledCheck: { releaseHeldIfSettled() }
            ) { i in
                stage(i)
            }
            .compatOnChange(of: co.readyIndex) { releaseHeldIfSettled() }
        } else {
            GeometryReader { geo in
                let pageH = max(1, geo.size.height)
                ZStack {
                    if let cur = co.current, co.episodes.indices.contains(cur) {
                        stage(cur, onPage: pageDrag)
                            .frame(width: geo.size.width, height: pageH)
                    }
                }
                .contentShape(Rectangle())
                .onAppear {
                    if let cur = co.current { feed.y = CGFloat(cur) * pageH }
                }
                .compatOnChange(of: pageH) { h in
                    if let cur = co.current, feedSettled { feed.y = CGFloat(cur) * h }
                }
                .compatOnChange(of: co.current) { new in
                    if let new {
                        feed.y = CGFloat(new) * pageH
                        if co.episodes.indices.contains(new), !co.isLive { showOSD("第\(displayEp(new))集") }
                    }
                }
                .compatOnChange(of: co.readyIndex) { releaseHeldIfSettled() }
                .accessibilityIdentifier("player.feed")
                .accessibilityValue(feedSettled ? "idle" : "scrolling")
            }
        }
    }

    /// UIKit fixes the direction and zone once, before a finger can cross into another strip.
    /// iOS 17 drives the same drift and settle animation without a second competing SwiftUI drag.
    private func pageDrag(_ dy: CGFloat, _ height: CGFloat, _ finished: Bool?) {
        guard let cur = co.current, height > 0 else { return }
        let enabled = !locked && !speedMode && !scrubbing && !co.pipActive && panel == nil &&
            adjuster.hud == nil && scenePhase == .active
        if finished == nil && enabled {
            feedSettled = false
            feed.y = CGFloat(cur) * height - dy
            return
        }
        let step = finished == true && enabled ? PlayerTransportPolicy.pageStep(dy: Double(dy), pageHeight: Double(height)) : 0
        let next = max(0, min(co.episodes.count - 1, cur + step))
        if next != cur { co.select(next) }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            feed.y = CGFloat(next) * height
        }
        feedSettled = true
        releaseHeldIfSettled()
    }

    /// Right-hand frameless smoked-glass drawer for 9:16 short dramas on landscape iPad (Ambient Glass Stage).
    private var padSplitDrawer: some View {
        let ranges = EpisodeGroups.ranges(total: co.episodes.count)
        let curIdx = co.current ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(co.detail?.title ?? series.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if co.episodes.count > 1 {
                        Text("第 \(curIdx + 1) / \(co.episodes.count) 集")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.56))
                    }
                }
                Spacer(minLength: 4)
                Button { withAnimation(.compatSnappy) { padDrawerOpen = false } } label: {
                    Image(systemName: "sidebar.trailing")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(width: 34, height: 34)
                        .liquidGlass(Circle(), tone: .clear, interactive: true, onMedia: true)
                }
                .buttonStyle(PressScale())
                .accessibilityLabel("收起侧栏")
            }
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            EpisodePickerSheet(episodes: co.episodes, ranges: ranges, current: curIdx) { i in
                selectEpisode(i)
            }
            .frame(maxHeight: .infinity)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            PlayerDecodeSummary(telemetry: co.telemetry, engine: co.engineKind)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .background {
            ZStack {
                Color(red: 0.067, green: 0.075, blue: 0.090).opacity(0.92)
                if !series.cover.isEmpty {
                    CoverBackdrop(url: series.cover).opacity(0.14)
                }
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1) }
    }

    /// Drop the previous episode's still once the new one has rendered frame 0 and the page has stopped moving.
    private func releaseHeldIfSettled() {
        guard co.heldFrame != nil, let r = revealedIndex, r == co.current, feedSettled else { return }
        co.releaseHeldFrame()
    }
    @State private var feedSettled = true
    @State private var showLoadingSpinner = false
    /// True while the current episode is resolving, waiting for its real first frame, or rebuffering mid-playback.
    private var currentIsLoadingOrBuffering: Bool {
        guard let cur = co.current, co.errors[cur] == nil else { return false }
        if co.readyIndex != cur { return true }
        if co.paused { return false }
        return !co.hasFirstFrame || co.waitingForMedia
    }
    /// Trails `co.hasFirstFrame` by ~90 ms so MPVMetalLayer / AVPlayerLayer presents frame 0 before
    /// the pre-decoded `firstFrames[i]` cover lifts, preventing any 1-frame black flash.
    @State private var revealedIndex: Int?

    /// The single in-window video layer: PiP source across paging, rotation and buffering.
    @ViewBuilder private var videoLayer: some View {
        let layer = PlayerLayerView(coordinator: co, fill: fillScreen, engine: co.engineKind).accessibilityElement(children: .contain)
        if suppliedDetail == nil {
            layer.accessibilityIdentifier("player.video").accessibilityValue(fillScreen ? "fill" : "fit")
        } else {
            layer.accessibilityIdentifier("novel.media.status").modifier(PlayerClockValue(clock: co.clock))
        }
    }

    private var danmakuAvailable: Bool {
        if series.source == .hongguo { return true }
        if co.current.flatMap { co.danmakuURL[$0] } != nil { return true }
        if let p = series.source.pluginID {
            let vid = co.current.flatMap { co.episodes.indices.contains($0) ? co.episodes[$0].vid : nil } ?? ""
            if PluginDanmaku.isCapable(pluginID: p, seriesId: series.seriesId, vid: vid) { return true }
        }
        return false
    }

    private func stage(_ i: Int, onPage: ((CGFloat, CGFloat, Bool?) -> Void)? = nil) -> some View {
        ZStack {
            if revealedIndex != i {
                if let frame = co.firstFrames[i], co.errors[i] == nil {
                    // Douyin-style: show the pre-decoded first video frame of episode `i` while swiping in
                    // and during the ~90 ms render handoff, so switching never flashes a poster cover or black.
                    Color.black
                    Image(uiImage: frame)
                        .resizable()
                        .aspectRatio(contentMode: fillScreen ? .fill : .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .allowsHitTesting(false)
                } else if (i == co.heldFrame?.index || i == co.current || feedSettled) && co.errors[i] == nil {
                    // When settled, never paint an opaque black sheet over the live video surface even if
                    // iOS ScrollPosition briefly lags behind an auto-next episode index.
                    Color.clear
                } else if !series.source.isLongVideo {
                    Color.black.allowsHitTesting(false)
                } else {
                    PosterBackdrop(url: series.cover).allowsHitTesting(false)
                }
            }
            PlayerTouchCatcher(
                playbackReady: co.current == i && playbackOperable, edgeBackWidth: edgeBackWidth, speedMode: speedMode, locked: locked,
                speedEnabled: canBoost,
                seekEnabled: canSeek && co.current == i,
                onPictureTap: handlePictureTap,
                onSpeedBegan: { resetPictureInteraction(); enterSpeedMode() },
                onSpeedChanged: handleSpeedTranslation,
                onSpeedEnded: endSpeedMode,
                onPage: onPage,
                onAdjustBegan: { resetPictureInteraction(); showChrome = false; adjuster.begin($0) },
                onAdjustChanged: { adjuster.change($0, fraction: $1) },
                onAdjustEnded: { adjuster.end() },
                onSeekBegan: {
                    resetPictureInteraction()
                    guard canSeek else { return }
                    panSeekStart = co.clock.sample.time
                    panSeekIdentity = "\(co.activation)|\(co.current ?? -1)"
                    scrubbing = true
                    flashChrome()
                },
                onSeekChanged: { fraction in
                    let identity = "\(co.activation)|\(co.current ?? -1)"
                    guard let start = panSeekStart, panSeekIdentity == identity, canSeek else { return }
                    let upper = max(0, co.duration - 0.5)
                    guard upper > 0, let target = MediaSeekPolicy.pictureTarget(start: start, moved: fraction,
                        width: 1, bounds: 0...upper) else { return }
                    co.clock.scrubPreview = target
                },
                onSeekEnded: { commit in
                    let identity = "\(co.activation)|\(co.current ?? -1)"
                    let target = co.clock.scrubPreview
                    defer { panSeekStart = nil; panSeekIdentity = nil; co.clock.scrubPreview = nil; scrubbing = false }
                    guard commit, panSeekIdentity == identity, canSeek, let target,
                          let safe = PlayerTransportPolicy.seekTarget(time: target, delta: 0, duration: co.duration) else { return }
                    co.seek(fraction: safe / co.duration)
                    flashChrome()
                },
                onPinchFill: setFill
            )
            .id(gestureReset)
            .allowsHitTesting(!co.pipActive && panel == nil && !finaleVisible && (panSeekStart != nil || !scrubbing))
            if co.readyIndex != i, let error = co.errors[i] {
                PlayerErrorCard(message: error, canVerify: co.verifyTargets[i] != nil,
                                hasLines: co.lines.count > 1 || (co.streams[i]?.count ?? 0) > 1,
                                onVerify: { verifyTarget = co.verifyTargets[i] },
                                onLines: { toggle(.quality) },
                                onRetry: { co.retry(i) })
                    .allowsHitTesting(!locked && panel == nil)
            } else if i == co.current, showLoadingSpinner {
                let loadingText: String = {
                    if co.isLive { return co.readyIndex != i ? "正在连接" : "正在缓冲…" }
                    if co.readyIndex != i { return "正在载入分集" }
                    return co.hasFirstFrame ? "正在缓冲…" : "正在加载视频…"
                }()
                PlayerLoading(text: loadingText).allowsHitTesting(false).accessibilityIdentifier("player.loading")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controlsVisible: Bool {
        !speedMode && (showChrome || scrubbing || panel != nil || voiceOver)
    }

    // MARK: Chrome

    /// Dim factor for everything but the progress bar while scrubbing (design: 28 %).
    private var dim: Double { scrubbing ? 0.28 : 1 }

    /// Both orientations use the same transport hierarchy. Spacing adapts to the actual
    /// playback viewport (including iPad split view), not the device orientation alone.
    private func controls(_ full: CGSize, ins: EdgeInsets, chrome: Bool) -> some View {
        let inset = max(ins.leading, ins.trailing, full.width >= 600 ? MediaCinema.edge : 12)
        let available = full.width - inset * 2
        let compact = available < 540
        return VStack(spacing: 0) {
            cinemaTopRow(compact: compact)
                .opacity(dim).playerControlShield()
            if showTech && !landscape {
                PlayerTechStrip(telemetry: co.telemetry).padding(.top, MediaCinema.spacing)
                    .opacity(dim).allowsHitTesting(false)
            }
            Spacer(minLength: 0)
            if let i = co.current, co.episodes.indices.contains(i) {
                VStack(spacing: 0) {
                    HStack {
                        if co.channelList { PlayerLiveBadge(replay: co.replay != nil) }
                        else { skipIntroButton.disabled(!canSeek) }
                        Spacer(minLength: 0)
                    }
                    .opacity(dim)
                    if co.isLive {
                        PlayerProgramLine(series: series, channel: co.episodes[i]).frame(height: 26)
                    } else {
                        PlayerTimelineV3(co: co, scrubbing: $scrubbing, onInteract: flashChrome, resetID: timelineResetID).id(i)
                            .disabled(!canSeek)
                    }
                    transportRow(i, compact: compact, width: available)
                        .opacity(dim).disabled(scrubbing || finaleVisible)
                }
                .playerControlShield()
                .opacity(panel != nil ? 0.35 : 1)
            }
        }
        .padding(.horizontal, inset)
        .padding(.top, max(ins.top, landscape ? 8 : 0))
        .padding(.bottom, max(8, ins.bottom))
        .foregroundStyle(.white)
        .frame(width: full.width, height: full.height)
        .modifier(ChromeFade(on: chrome))
    }

    private func exitPlayer() {
        resetMediaInteraction()
        UIApplication.shared.isIdleTimerDisabled = false
        StatusBarGate.shared.setHidden(false)
        co.teardown()
        adjuster.restoreBrightness()
        OrientationGate.lockPortrait()
        dismiss()
    }

    private func cinemaTopRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : MediaCinema.spacing) {
            PlayerCinemaIconButton(symbol: "xmark", label: "关闭", action: exitPlayer)
                .accessibilityIdentifier("player.close")
            cinemaTitle
            if !compact && co.pipPossible && panel == nil { pipButton }
            if danmakuAvailable {
                PlayerCinemaIconButton(symbol: "text.bubble", label: "弹幕设置") { toggle(.danmaku) }
                    .accessibilityIdentifier("player.danmaku")
            }
            PlayerCinemaIconButton(symbol: "arrow.up.left.and.arrow.down.right.circle", label: "画面比例") {
                setFill(!fillScreen)
            }
            .accessibilityValue(fillScreen ? "铺满" : "适应").accessibilityIdentifier("player.aspect")
            if !compact {
                PlayerCinemaIconButton(symbol: "waveform.circle", label: "音轨与字幕") { toggle(.audio) }
                    .accessibilityIdentifier("player.audio")
            }
            PlayerCinemaIconButton(symbol: "ellipsis", label: "更多") { toggle(.more) }
                .accessibilityIdentifier("player.more")
        }
    }

    private var cinemaTitle: some View {
        let current = co.current.flatMap { co.episodes.indices.contains($0) ? $0 : nil }
        return HStack(spacing: 5) {
            Text(current.map(mainTitle) ?? series.title).truncationMode(.tail)
            if let i = current, !co.channelList {
                Text(suppliedDetail == nil ? "第\(displayEp(i))集" : "第\(displayEp(i))章")
                    .fixedSize(horizontal: true, vertical: false).layoutPriority(1)
                    .accessibilityIdentifier("player.episodeInfo")
            }
        }
        .font(MediaCinema.titleFont).lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("player.title")
    }

    private func setFill(_ fill: Bool) {
        resetPictureInteraction()
        guard fill != fillScreen else { return }
        withAnimation(.easeInOut(duration: 0.25)) { fillScreen = fill }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showOSD(fill ? "画面：铺满全屏" : "画面：完整自适应")
    }

    private func displayEp(_ i: Int) -> Int {
        guard co.episodes.indices.contains(i) else { return i + 1 }
        if !co.channelList, suppliedDetail == nil,
           let first = co.episodes.first?.ep, let last = co.episodes.last?.ep,
           first > 1, last > co.episodes.count {
            return i + 1
        }
        let raw = co.episodes[i].ep
        return raw > 0 ? raw : i + 1
    }

    private func displayEpTitle(_ i: Int) -> String {
        let e = co.episodes[i]
        let epNum = displayEp(i)
        let t = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "第 \(epNum) 集 / 共 \(co.episodes.count) 集" }
        // Guard against cached/upstream cumulative numeric titles like "第161集" in multi-season dramas.
        let core = t.replacingOccurrences(of: "第", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " 集话話回期章EePp."))
        if let n = Int(core), n != epNum {
            return "第\(epNum)集"
        }
        return t
    }

    private func portraitSubline(_ i: Int) -> String {
        let e = co.episodes[i]
        if co.channelList {
            return [e.page ?? "", liveSourceLabel(i)].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        if suppliedDetail != nil { return "第 \(e.ep) 章 · " + e.title }
        var parts: [String] = []
        if !shortFixture { parts.append(series.source.label) }
        if !lineName.isEmpty { parts.append(lineName) }
        if let tag = seasonTag { parts.append(tag) }
        if co.episodes.count > 1 {
            parts.append(displayEpTitle(i))
        } else if let q = qualityTag {
            parts.append(q)
        }
        return parts.joined(separator: " · ")
    }

    private func mainTitle(_ i: Int) -> String {
        if let r = co.replay { return r.title }
        return co.channelList ? co.episodes[i].title : (co.detail?.title ?? series.title)
    }

    @ViewBuilder private var favoriteIcon: some View {
        if co.channelList {
            if let i = co.current, co.episodes.indices.contains(i) {
                let on = LiveHooks.isFavorite(co.episodes[i])
                PlayerClusterIcon(symbol: on ? "star.fill" : "star", label: on ? "取消收藏" : "收藏", tint: on ? STVTheme.accentWarm : .white) {
                    LiveHooks.toggleFavorite(co.episodes[i])
                    favoriteTick += 1
                    flashChrome()
                }
                .id(favoriteTick)
            }
        } else {
            let on = library.isFavorite(series)
            PlayerClusterIcon(symbol: on ? "heart.fill" : "heart", label: on ? "取消收藏" : "收藏", tint: on ? STVTheme.favorite : .white) {
                library.toggleFavorite(series); flashChrome()
            }
        }
    }

    private func transportRow(_ i: Int, compact: Bool, width: CGFloat) -> some View {
        let gap = compact ? min(MediaCinema.spacing, max(0, (width - MediaCinema.target * 6) / 6)) : MediaCinema.section
        return HStack(spacing: gap) {
            PlayerCinemaIconButton(symbol: co.paused ? "play.fill" : "pause.fill", label: co.paused ? "播放" : "暂停",
                                   font: MediaCinema.transportFont) {
                guard playbackOperable else { return }
                co.togglePause(); flashChrome()
            }
            .disabled(!playbackOperable)
            .accessibilityIdentifier("player.playPause")
            PlayerCinemaIconButton(symbol: "forward.end.fill", label: co.channelList ? "下一频道" : "下一集",
                                   font: MediaCinema.transportFont) {
                selectEpisode(i + 1)
            }
            .disabled(!co.episodes.indices.contains(i + 1))
            .accessibilityIdentifier("player.next")
            Spacer(minLength: 0)
            primaryActions(compact: compact)
            PlayerCinemaIconButton(symbol: landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                   label: landscape ? "退出横屏" : "全屏") {
                if landscape { OrientationGate.exitLandscape(reunlockAfter: !isPortraitVideo) }
                else { OrientationGate.enterLandscape() }
                flashChrome()
            }
            .accessibilityIdentifier(landscape ? "player.exitFullscreen" : "player.fullscreen")
        }
    }

    @ViewBuilder private func primaryActions(compact: Bool) -> some View {
        if co.replay != nil {
            PlayerCinemaAction(title: "直播", compact: compact) { co.backToLive(); flashChrome() }
                .accessibilityLabel("返回直播").accessibilityIdentifier("player.backToLive")
        } else {
            let label = co.isLive ? "线路" : (qualityTag ?? "画质")
            PlayerCinemaAction(title: label, compact: compact, quality: true) { toggle(.quality) }
                .accessibilityLabel(co.isLive ? "线路" : "清晰度与播放源")
                .accessibilityValue(label).accessibilityIdentifier("player.quality")
        }
        PlayerCinemaAction(title: co.channelList ? "频道" : "选集", compact: compact) { toggle(.episodes) }
            .accessibilityIdentifier("player.episodes")
        if co.isLive {
            PlayerCinemaAction(title: "节目单", compact: compact) { toggle(.guide) }
                .accessibilityIdentifier("player.guide")
        } else {
            let rate = SpeedPopover.shortLabel(co.playbackRate)
            PlayerCinemaAction(title: co.playbackRate == 1 ? "倍速" : rate, compact: compact) { toggle(.rates) }
                .accessibilityLabel("播放倍速").accessibilityValue(rate).accessibilityIdentifier("player.rate")
        }
    }

    private func selectEpisode(_ index: Int) {
        guard co.episodes.indices.contains(index), !locked, !scrubbing, !speedMode, feedSettled else { return }
        closePanel()
        co.select(index)
    }

    private var lineName: String { co.lines.indices.contains(co.lineIndex) && co.lines.count > 1 ? co.lines[co.lineIndex].name : "" }

    private func lockControl(_ full: CGSize, ins: EdgeInsets) -> some View {
        PlayerCinemaIconButton(symbol: locked ? "lock.fill" : "lock.open", label: locked ? "解锁" : "锁屏") {
            resetMediaInteraction()
            locked.toggle()
            flashChrome()
        }
        .accessibilityIdentifier(locked ? "player.unlock" : "player.lock")
        .position(x: max(ins.leading, edgeBackWidth) + MediaCinema.target / 2, y: full.height / 2)
    }

    private var pipButton: some View {
        PlayerCinemaIconButton(symbol: "pip.enter", label: "画中画") {
            closePanel(); co.togglePiP()
        }
        .accessibilityIdentifier("player.pip")
    }

    /// Secondary transport shortcuts stay available without covering the picture's tap zones.
    private var extraControls: some View {
        VStack(alignment: .leading, spacing: MediaCinema.spacing) {
            if let i = co.current, co.episodes.indices.contains(i) {
                Text(portraitSubline(i)).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
            }
            HStack(spacing: MediaCinema.spacing) {
                if let i = co.current, i > 0 {
                    PlayerCinemaIconButton(symbol: "backward.end.fill", label: co.channelList ? "上一频道" : "上一集") {
                        selectEpisode(i - 1)
                    }.accessibilityIdentifier("player.previous")
                }
                if !co.isLive {
                    PlayerCinemaIconButton(symbol: "gobackward.15", label: "快退15秒") {
                        skipBy(-PlayerTransportPolicy.transportSeconds)
                    }.disabled(!canSeek).accessibilityIdentifier("player.seekBackward15")
                    PlayerCinemaIconButton(symbol: "goforward.15", label: "快进15秒") {
                        skipBy(PlayerTransportPolicy.transportSeconds)
                    }.disabled(!canSeek).accessibilityIdentifier("player.seekForward15")
                }
                if co.pipPossible { pipButton }
                if suppliedDetail == nil { favoriteIcon }
                if canShowPadSplit && !padDrawerOpen {
                    PlayerCinemaIconButton(symbol: "sidebar.trailing", label: "展开选集") {
                        closePanel(); padDrawerOpen = true
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 12)
    }

    private func skipBy(_ seconds: Double) {
        guard canSeek, let fraction = PlayerTransportPolicy.seekFraction(time: co.clock.sample.time,
            delta: seconds, duration: co.duration) else { return }
        co.seek(fraction: fraction)
        closePanel()
    }

    private var moreSettingsContent: some View {
        MoreSettingsHost(telemetry: co.telemetry) { info in
            MoreSettingsPopover(
                fillScreen: fillScreen,
                enhanceLevel: co.enhanceLevel,
                sdrToHdr: co.sdrToHdr,
                isNativeHdr: co.nativeHDR,
                sleepMode: co.sleepMode,
                autoNext: co.autoNext,
                autoNextDrama: co.autoNextDrama,
                showAutoNext: !co.isLive,
                showAutoNextDrama: !series.source.isLongVideo && suppliedDetail == nil,
                showTech: showTech,
                muted: muted,
                showDanmaku: danmakuAvailable,
                danmakuSummary: danmaku.summary,
                prebufferInfo: info,
                qualityLabel: co.lines.count > 1 ? "线路 · \(lineName.isEmpty ? "默认" : lineName)" : (qualityTag.map { "画质 · \($0)" } ?? "画质与线路"),
                onOpenQuality: { withAnimation(DS.panel) { panel = .quality }; flashChrome() },
                onOpenAudio: { withAnimation(DS.panel) { panel = .audio }; flashChrome() },
                onClose: { closePanel() },
                onOpenDanmaku: { withAnimation(DS.panel) { panel = .danmaku }; flashChrome() },
                onFillScreen: { fill in
                    fillScreen = fill
                    showOSD(fill ? "画面：铺满全屏" : "画面：完整自适应")
                },
                onEnhance: { lvl in
                    co.enhanceLevel = lvl
                    showOSD(lvl == 0 ? "画质增强：已关闭" : "画质增强：\(lvl == 1 ? "标准" : "强效")锐化")
                },
                onSdrToHdr: { on in
                    co.sdrToHdr = on
                    showOSD(on ? "SDR 转 HDR：已开启" : "SDR 转 HDR：已关闭")
                },
                onSleep: { mode in
                    co.setSleepTimer(mode) { msg in showOSD(msg) }
                    showOSD(mode == 0 ? "定时关闭：已取消" : (mode == -1 ? "定时关闭：播完本集暂停" : "定时关闭：\(mode) 分钟后暂停"))
                },
                onAutoNext: { on in
                    co.autoNext = on
                    showOSD(on ? "自动连播：已开启" : "自动连播：已关闭")
                },
                onAutoNextDrama: { on in
                    co.autoNextDrama = on
                    showOSD(on ? "播完连刷推荐：已开启" : "播完连刷推荐：已关闭")
                },
                onToggleTech: {
                    showTech.toggle()
                    showOSD(showTech ? "技术信息：已显示" : "技术信息：已隐藏")
                },
                onToggleMute: {
                    muted.toggle()
                    co.setMuted(muted)
                    showOSD(muted ? "已静音" : "已取消静音")
                },
                onCopyTitle: {
                    UIPasteboard.general.string = co.detail?.title ?? series.title
                    closePanel()
                    showOSD("已复制剧名")
                }
            )
        }
    }

    // MARK: Caption pieces

    /// Season number: 「第N季」-style titles, else a trailing number (「…为神8」), else 1.
    static func seasonNo(_ title: String) -> Int {
        let i = SeasonParser.parse(title)
        if i.explicit { return i.number }
        let tail = String(title.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        if (1...2).contains(tail.count), let n = Int(tail), n > 0 { return n }
        return 1
    }

    /// 季 chips, newest first (design: 第8季 · 第7季 …); titles if the numbers don't tell them apart.
    private var seasonChips: [(id: String, title: String)] {
        let nums = seasons.map { Self.seasonNo($0.title) }
        guard Set(nums).count == seasons.count else { return seasons.map { ($0.seriesId, SeasonStore.label($0, in: seasons) ?? $0.title) } }
        return zip(seasons, nums).sorted { $0.1 > $1.1 }.map { ($0.0.seriesId, "第\($0.1)季") }
    }

    private var seasonTag: String? {
        guard seasons.count > 1 else { return nil }
        let nums = seasons.map { Self.seasonNo($0.title) }
        guard Set(nums).count == seasons.count else { return nil }
        return "S\(Self.seasonNo(seasons.first { $0.seriesId == series.seriesId }?.title ?? series.title))"
    }

    private func meta(_ i: Int, skip: Bool) -> some View {
        let e = co.episodes[i]
        let epNum = displayEp(i)
        let longList = longForm
        var source: String? = shortFixture ? "本地彩条测试" : (longList && co.episodes.count > 1 ? nil : series.source.label)
        let line: String, strong: String, rest: String
        if co.channelList {
            source = nil; line = ""; strong = ""
            rest = [co.replay == nil ? "" : e.title, e.page ?? "", liveSourceLabel(i)].filter { !$0.isEmpty }.joined(separator: " · ")
        } else if suppliedDetail != nil {
            line = ""; strong = "第\(e.ep)章"; rest = " · " + e.title
        } else if series.source.isTVBox {
            source = series.source.label
            line = lineName.isEmpty ? "" : lineName + " · "
            strong = e.title.isEmpty ? "第\(epNum)集" : e.title
            rest = co.episodes.count > 1 ? " / 共\(co.episodes.count)集" : ""
        } else if longList {
            if co.episodes.count > 1 { line = ""; strong = "S1:E\(epNum)"; rest = e.title.isEmpty ? "" : " · " + e.title }
            else { line = series.subtitle ?? Fmt.meta(series); strong = ""; rest = "" }
        } else {
            line = seasonTag.map { $0 + " · " } ?? ""; strong = "第\(epNum)集"; rest = " / 共\(co.episodes.count)集"
        }
        return HStack(spacing: 8) {
            if co.channelList { PlayerLiveBadge(replay: co.replay != nil) }
            PlayerMetaRow(source: source, line: line, lineStrong: strong, rest: rest) {
                if skip && !co.channelList { skipIntroButton }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.episodeInfo")
        .accessibilityValue("第\(epNum)集")
    }

    private func liveSourceLabel(_ i: Int) -> String {
        guard let all = co.streams[i], all.count > 1, let c = co.chosen[i], let k = all.firstIndex(of: c) else { return "" }
        return "线路 \(k + 1)/\(all.count)"
    }

    private var skipIntroButton: some View {
        PlayerSkipIntro(clock: co.clock, introEnd: introEnd, ready: co.readyIndex != nil, onSkip: skipIntro)
    }

    private var introEnd: Double { series.source.isLongVideo ? 90 : 15 }
    private func skipIntro() {
        guard canSeek, let fraction = PlayerTransportPolicy.seekFraction(time: 0, delta: introEnd, duration: co.duration) else { return }
        co.seek(fraction: fraction); showOSD("已跳过片头")
    }

    // MARK: Icon row

    private var shortFixture: Bool {
        #if DEBUG
        return series.seriesId.hasPrefix("fixture/") && ProcessInfo.processInfo.environment["STV_FX_SHORT"] == "1"
        #else
        return false
        #endif
    }
    private var longForm: Bool { series.source.isLongVideo && !shortFixture }

    private var qualityTag: String? {
        if !co.resolutionLabel.isEmpty { return co.resolutionLabel }
        if let i = co.current, let q = co.chosen[i]?.quality, !q.isEmpty { return String(q.prefix(5)) }
        return nil
    }

    private func toggle(_ p: PlayerPanel) {
        resetMediaInteraction()
        withAnimation(DS.panel) { panel = panel == p ? nil : p }
        flashChrome()
        if p == .quality, altSearched == nil { altSearched = false; Task { await findAltSources(); altSearched = true } }
    }

    private func closePanel() {
        resetMediaInteraction()
        withAnimation(DS.panel) { panel = nil }
        flashChrome()
    }

    // MARK: Popovers

    /// Panels that scroll fill the height they are given; the others hug their content.
    private func scrolls(_ p: PlayerPanel) -> Bool { p == .episodes || p == .danmaku || p == .more || p == .guide }

    @ViewBuilder private func popover(_ p: PlayerPanel, full: CGSize, ins: EdgeInsets) -> some View {
        let strip = p == .episodes && !co.channelList && full.width > full.height && full.width >= 600
        let tall = co.channelList && (p == .episodes || p == .guide)
        let width: CGFloat = {
            if strip { return full.width - 2 * max(ins.leading, ins.trailing, MediaCinema.edge) }
            switch p {
            case .episodes, .guide: return landscape ? (tall ? 340 : 380) : full.width - 24
            case .danmaku, .more: return landscape ? 356 : min(500, full.width - 24)
            case .rates: return landscape ? 340 : full.width - 24
            default: return landscape ? 290 : full.width - 24
            }
        }()
        let maxH: CGFloat = {
            if strip { return min(256, full.height - 36) }
            if tall { return landscape ? full.height - 28 : full.height * 0.62 }
            if p == .danmaku { return landscape ? full.height * 0.86 : full.height * 0.48 }
            if p == .more { return landscape ? full.height * 0.84 : min(520, full.height * 0.72) }
            return landscape ? (p == .episodes ? min(300, full.height - 60) : full.height - 44 - 110)
                             : min(p == .episodes ? 392 : 440, full.height * 0.52)
        }()
        let body = popoverContent(p, strip: strip)
            .frame(width: width)
            .frame(maxHeight: maxH, alignment: .top)
            .fixedSize(horizontal: false, vertical: !scrolls(p))
            .playerPanel(landscape ? 26 : 30)
            .gesture(DragGesture(minimumDistance: 24).onEnded { v in if v.translation.height > 60 { closePanel() } })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("player.popover.\(p.rawValue)")
            .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: landscape ? .trailing : .bottom)))
        if strip {
            body.frame(width: full.width, height: full.height)
        } else if landscape {
            VStack {
                if p == .danmaku || p == .more || tall { Spacer(minLength: 0) }
                HStack { Spacer(); body }
                Spacer(minLength: 0)
            }
            .padding(.top, (scrolls(p)) ? 14 : 44)
            .padding(.bottom, (p == .danmaku || p == .more || tall) ? 14 : 0)
            .padding(.trailing, (p == .danmaku || p == .more || tall) ? max(16, ins.trailing) : 48)
            .frame(width: full.width, height: full.height)
        } else {
            VStack {
                Spacer()
                HStack {
                    if p == .danmaku || p == .more { Spacer(minLength: 0) }
                    body
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, p == .danmaku ? max(14, ins.bottom) : (max(10, ins.bottom) + 52 + 10))
            .frame(width: full.width, height: full.height)
        }
    }

    @ViewBuilder private func popoverContent(_ p: PlayerPanel, strip: Bool) -> some View {
        let i = co.current ?? 0
        switch p {
        case .rates:
            SpeedPopover(current: co.playbackRate, landscape: landscape, maxRate: co.engine.maxRate, onPick: { r in
                co.lockRate(r)
                flashChrome()
            }, onClose: { closePanel() })
        case .quality:
            ScrollView {
                QualityPopover(streams: co.streams[i] ?? [], chosen: co.chosen[i], sources: sourceRows,
                               streamsTitle: co.isLive ? "线路" : series.source.isTVBox ? "画质" : longForm ? series.source.streamSectionTitle : "画质",
                               lines: co.lines, lineIndex: co.lineIndex,
                               onLine: { idx in co.selectLine(idx); closePanel() }) { s in
                    co.choose(s, for: i); closePanel()
                }
            }.scrollIndicators(.hidden)
        case .audio:
            VStack(alignment: .leading, spacing: 0) {
                TrackPopover(title: "音轨", options: co.audioOptions, selected: co.audioSelected, allowsOff: false,
                             emptyText: "当前视频只有一条音轨") { o in if let o { co.selectAudio(o) }; closePanel() }
                do {
                    Rectangle().fill(.white.opacity(0.10)).frame(height: 1).padding(.horizontal, 14)
                    TrackPopover(title: "字幕", options: co.subtitleOptions, selected: co.subtitleSelected, allowsOff: true,
                                 emptyText: "当前视频没有可选字幕") { o in co.selectSubtitle(o); closePanel() }
                }
            }
        case .subtitles:
            TrackPopover(title: "字幕", options: co.subtitleOptions, selected: co.subtitleSelected, allowsOff: true,
                         emptyText: "当前视频没有可选字幕") { o in co.selectSubtitle(o); closePanel() }
        case .guide:
            if co.episodes.indices.contains(i) {
                GuidePopover(series: series, channel: co.episodes[i], replaying: co.replay,
                             onReplay: { p, v in closePanel(); co.playReplay(p, video: v) },
                             onLive: { closePanel(); co.backToLive() })
            }
        case .episodes:
            if co.channelList {
                ChannelsPopover(series: series, channels: co.episodes, current: i) { idx in
                    if landscape { co.select(idx); flashChrome() } else { closePanel(); co.select(idx) }
                }
            } else {
                EpisodesPopover(episodes: co.episodes, current: i,
                                seasons: seasonChips, currentSeason: series.seriesId,
                                style: series.source.isTVBox || (co.lines.count > 1) ? .titles : (longForm ? .rows : .numbers),
                                horizontal: strip, episodeNumber: displayEp,
                                lines: co.lines, lineIndex: co.lineIndex,
                                dateLine: series.onlineTime > 0 ? Self.date(series.onlineTime) : nil,
                                onPick: selectEpisode,
                                onSeason: { id in
                                    guard id != series.seriesId, let s = seasons.first(where: { $0.seriesId == id }) else { return }
                                    panel = nil; onSwitchSeries(s)
                                },
                                onLine: { idx in co.selectLine(idx) })
            }
        case .danmaku:
            ScrollView {
                DanmakuSettingsSheet(
                    available: danmakuAvailable,
                    onDismiss: { closePanel() },
                    onReset: { showOSD("弹幕设置已重置") }
                )
            }
            .scrollIndicators(.hidden)
        case .more:
            ScrollView {
                extraControls
                moreSettingsContent
            }
            .scrollIndicators(.hidden)
        }
    }

    private static func date(_ t: Int) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy年MM月dd日"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(t)))
    }

    /// 播放源 rows: the current source, plus the same title on the other short-drama source (红果 ⇄ 黄果).
    private var sourceRows: [(title: String, detail: String, current: Bool, action: () -> Void)] {
        // 红果 ⇄ 黄果 only while 黄果 is switched on in 片源管理 (18+).
        guard series.source == .huangguo || (series.source == .hongguo && SourceGate.shared.showHuangguo) else { return [] }
        var rows: [(title: String, detail: String, current: Bool, action: () -> Void)] = [(series.source.label, "当前", true, {})]
        for s in altSources.prefix(2) {
            rows.append((s.source.label, "备用", false, { panel = nil; onSwitchSeries(s) }))
        }
        if altSources.isEmpty {
            let other: DramaSource = series.source == .hongguo ? .huangguo : .hongguo
            rows.append((other.label, altSearched == true ? "无同名剧集" : "查找中…", false, {}))
        }
        return rows
    }

    private func findAltSources() async {
        let title = co.detail?.title ?? series.title
        guard !title.isEmpty else { return }
        func norm(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "").lowercased() }
        var found: [HGSeries] = []
        if series.source == .hongguo {
            if SourceGate.shared.showHuangguo, let r = try? await HuangguoClient.shared.search(title) { found = r.filter { norm($0.title) == norm(title) } }
        } else if series.source == .huangguo {
            if let r = try? await HongguoClient.shared.search(title) { found = r.items.filter { norm($0.title) == norm(title) } }
        }
        altSources = Array(found.prefix(1))
    }

    // MARK: Taps

    private func handlePictureTap(_ xFraction: CGFloat) {
        guard panel == nil, !scrubbing, !speedMode, feedSettled, !co.pipActive else { return }
        if locked {
            if showChrome { showChrome = false } else { flashChrome() }
            return
        }
        guard playbackOperable else { flashChrome(); return }
        let zone = MediaPictureTaps.zone(x: Double(xFraction), width: 1, seekable: canSeek)
        switch pictureTaps.tap(at: ProcessInfo.processInfo.systemUptime, in: zone) {
        case .toggleControls:
            if showChrome && controlsVisible {
                withAnimation(.easeOut(duration: 0.2)) { showChrome = false }
            } else {
                flashChrome()
                if !voiceOver {
                    pictureSettling = true
                    tapSettleGeneration += 1
                }
            }
        case .togglePlayback:
            pictureSettling = false
            tapSettleGeneration += 1
            showChrome.toggle()
            co.togglePause()
            rearmAutoHide()
        case .skip(let seconds, let total, _):
            guard canSeek,
                  let fraction = PlayerTransportPolicy.seekFraction(time: co.clock.sample.time,
                      delta: seconds, duration: co.duration) else { return }
            pictureSettling = false
            tapSettleGeneration += 1
            showChrome = false
            co.seek(fraction: fraction)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let now = Date()
            withAnimation(.easeOut(duration: 0.12)) { seekRun = (seconds > 0 ? Int(total) : -Int(total), now) }
            rearmAutoHide()
            Task {
                try? await Task.sleep(for: .seconds(MediaPictureTaps.streak + 0.1))
                if seekRun?.at == now { withAnimation(.easeIn(duration: 0.2)) { seekRun = nil } }
            }
        }
    }

    private func resetPictureInteraction() {
        pictureTaps = MediaPictureTaps()
        pictureSettling = false
        tapSettleGeneration += 1
    }

    private func resetMediaInteraction() {
        restoreSpeed()
        if adjuster.hud != nil { adjuster.end() }
        gestureReset += 1
        seekRun = nil
        if #unavailable(iOS 18.0) { feedSettled = true }
        resetPictureInteraction()
        panSeekStart = nil
        panSeekIdentity = nil
        co.clock.scrubPreview = nil
        scrubbing = false
    }

    private func showOSD(_ text: String) {
        withAnimation(.easeOut(duration: 0.15)) { osd = text }
        flashChrome()
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if osd == text { withAnimation(.easeIn(duration: 0.25)) { osd = nil } }
        }
    }

    // MARK: Speed gesture
    private let edgeBackWidth: CGFloat = 36

    private func enterSpeedMode() {
        guard canBoost else { return }
        let started = MediaHoldSpeed()
        speedMode = true
        boost = started
        co.applyRate(min(started.rate, co.engine.maxRate))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func handleSpeedTranslation(_ translation: CGSize) {
        // Changing rate may transfer AV playback to MPV. Don't disarm the gesture while
        // this same episode is opening; do stop immediately if an interruption pauses it.
        guard speedMode, !co.paused, !co.isLive, let previous = boost else { return }
        var moved = previous
        moved.moved(x: Double(translation.width), y: Double(translation.height))
        guard previous != moved else { return }
        boost = moved
        if previous.locked != moved.locked { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        let rate = min(moved.rate, co.engine.maxRate)
        if co.playbackRate != rate {
            co.applyRate(rate)
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func endSpeedMode(_ completed: Bool) {
        guard speedMode else { return }
        speedMode = false
        guard completed, boost?.locked == true, !co.paused, !co.isLive else { restoreSpeed(); return }
        showChrome = false
    }

    private func restoreSpeed() {
        guard boost != nil else { return }
        boost = nil
        speedMode = false
        // A kept hold is transient, not a change to the user's chosen rate. A paused
        // AVPlayer must not receive setRate, which could start playback on its own.
        if co.paused || co.isLive || co.readyIndex == nil {
            co.playbackRate = co.lockedRate ?? 1
        } else {
            co.restoreLockedOrNormal()
        }
    }

    private func speedLabel(_ speed: MediaHoldSpeed, full: CGSize, ins: EdgeInsets) -> some View {
        let offset: CGFloat = controlsVisible ? (showTech && !landscape ? 98 : 64) : 12
        return Button { restoreSpeed() } label: {
            PlayerSpeedHUD(rate: min(speed.rate, co.engine.maxRate), locked: speed.locked, holding: speedMode)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("player.holdSpeed")
        .accessibilityHint("点击恢复原倍速")
        .allowsHitTesting(!speedMode && speed.locked && !pictureSettling)
        .position(x: full.width / 2, y: ins.top + offset + MediaCinema.target / 2)
        .transition(.opacity)
    }

    private func flashChrome() {
        showChrome = true
        lastInteraction = Date()
    }

    private func rearmAutoHide() { lastInteraction = Date() }

    private func load() async {
        do {
            let d: HGSeriesDetail
            // the list may be refreshed between the tap and here
            let picked = startIndex.flatMap { i in series.source.tvboxLiveUID.flatMap { TVBoxStore.engine.listedChannel($0, i) } }
            if let suppliedDetail { d = suppliedDetail } else { d = try await Catalog.detail(series) }
            try Task.checkCancellation()
            loadError = nil
            guard !d.episodes.isEmpty else { throw ProviderError.upstream(d.isLive ? "这个直播源没有频道" : "暂无可播放分集") }
            if d.isLive {
                co.detail = d
                let last = LiveHooks.lastChannel(series)?.index(in: d.episodes)
                co.select(min(max(0, startIndex.map { LiveHooks.place($0, picked, in: d.episodes) } ?? last ?? 0), d.episodes.count - 1))
                flashChrome()
                return
            }
            let start = min(max(0, startIndex ?? (shortFixture ? Int(ProcessInfo.processInfo.environment["STV_FX_START"] ?? "") : nil) ?? library.progress(for: series)?.episodeIndex ?? 0), d.episodes.count - 1)
            co.detail = d
            co.adoptPreferredLine()
            co.select(min(start, max(0, co.episodes.count - 1)))
            flashChrome()
            if suppliedDetail == nil, !series.source.isTVBox { seasons = await SeasonStore.seasons(for: d, series: series) }
        } catch { if !Task.isCancelled { loadError = error } }
    }

    /// DEBUG / screenshot hooks (design-v3 state shots):
    /// STV_PANEL=episodes|rates|quality|audio|subtitles|osd, STV_PANEL_DELAY, STV_PAUSE=1, STV_HIDE_CHROME=1,
    /// STV_LANDSCAPE=1, STV_FILL=1, STV_KEEP_CHROME=1.
    private func screenshotHooks() async {
        let env = ProcessInfo.processInfo.environment
        if let v = env["STV_FILL"] { fillScreen = v == "1" }
        if env["STV_KEEP_CHROME"] == "1" { noAutoHide = true }
        #if DEBUG
        if let a = env["STV_ADJUST"], !a.isEmpty {
            try? await Task.sleep(for: .seconds(6))
            let parts = a.split(separator: ":"); let side: AdjustSide = parts.first == "volume" ? .volume : .brightness
            adjuster.begin(side); adjuster.change(side, fraction: (Double(parts.last ?? "") ?? 0.5) - (adjuster.hud?.value ?? 0))
        }
        #endif
        let wantsState = env["STV_PANEL"] != nil || env["STV_PAUSE"] == "1" || env["STV_HIDE_CHROME"] == "1" || env["STV_LANDSCAPE"] == "1"
            || env["STV_SEEK"] != nil
        guard wantsState else { return }
        if let t = Double(env["STV_SEEK"] ?? "") {
            for _ in 0..<80 where co.duration <= 0 || co.readyIndex == nil { try? await Task.sleep(for: .milliseconds(250)) }
            if co.duration > 0 { co.seek(fraction: t / co.duration) }
        }
        try? await Task.sleep(for: .seconds(Double(env["STV_PANEL_DELAY"] ?? "") ?? 8))
        if env["STV_LANDSCAPE"] == "1" { OrientationGate.enterLandscape(); try? await Task.sleep(for: .seconds(1.5)) }
        if env["STV_PAUSE"] == "1", !co.paused { co.togglePause() }
        if env["STV_HIDE_CHROME"] == "1" { noAutoHide = false; withAnimation { showChrome = false }; return }
        flashChrome()
        if let p = env["STV_PANEL"], !p.isEmpty {
            if p == "osd" { showOSD(env["STV_OSD"] ?? "画面：铺满全屏") }
            else if let panelKind = PlayerPanel(rawValue: p) { toggle(panelKind) }
        }
    }
}

