// SPDX-License-Identifier: GPL-3.0-only
// Adapted from public iDuanJu 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5:
// STV/Playback/PlaybackCoordinator.swift:24-38 (AVURLAsset header option),
// STV/Playback/Engine/AVPlayerEngine.swift:76-128,209-223 (generation, status/end, release).
// Rewritten for the fixed SDStore authority facade and AVKit native controls.
// No upstream custom engine, proxy, DRM, or non-video module copied. See ui-report/PROVENANCE.json.
import SwiftUI
import AVFoundation
import AVKit
import Combine

@MainActor
final class SDPlaybackController: ObservableObject {
    enum Phase: Equatable { case idle, resolving, loading, ready, ended, stopped, failed, revoked }
    @Published private(set) var player: AVPlayer?
    // Captured on MainActor; nonisolated deinit reads only a Sendable fallback.
    private var playerCleanup: (@MainActor @Sendable () -> Void)?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var streams: [SDStream] = []
    @Published private(set) var selectedStreamID: String?
    @Published private(set) var message: String?
    private weak var store: SDStore?
    private var sourceID: String?
    private var revision: Int?
    private var generation = UUID()
    private var mediaGeneration = UUID()
    private var resolveTask: Task<Void, Never>?
    private var resourceSession: SDMediaAssetSession?
    private var timeoutTask: Task<Void, Never>?
    private var itemObservation: NSKeyValueObservation?
    private var transportObservation: NSKeyValueObservation?
    private var audioToken: UUID?
    private var ownsAudioSession = false
    private var notifications: [NSObjectProtocol] = []
    private var authorityObservation: AnyCancellable?
    private var sourcesObservation: AnyCancellable?
    private var selectionObservation: AnyCancellable?
    private var onEnded: (() -> Void)?

    var isWorking: Bool { phase == .resolving || phase == .loading }
    var status: String {
        switch phase {
        case .idle: return "选择剧集开始播放"
        case .resolving: return "正在解析播放地址…"
        case .loading: return "正在缓冲…"
        case .ready: return "播放控制可用"
        case .ended: return "本集已播完"
        case .stopped: return "播放已停止，点按剧集可重新开始"
        case .failed: return "播放未完成，请重试或更换播放源"
        case .revoked: return "片源权限已变化，播放已撤销"
        }
    }

    func start(store: SDStore, item: SDItem, episode: SDEpisode, onEnded: @escaping () -> Void) {
        stop(); self.store = store; sourceID = item.sourceID
        revision = store.authorizationRevision; self.onEnded = onEnded
        guard store.selectedSourceID == item.sourceID,
              store.sources.contains(where: { $0.id == item.sourceID && $0.enabled }) else {
            revoke(); return
        }
        guard claimAudioOwnership() else { stop(); return }
        let token = generation, expectedRevision = store.authorizationRevision
        // SDStore is @MainActor. Receive synchronously so revocation tears down AVPlayer
        // in the mutation turn, not after a deferred SwiftUI redraw or a network completion.
        authorityObservation = store.$authorizationRevision.dropFirst().sink { [weak self] value in
            MainActor.assumeIsolated {
                guard let self, value != self.revision else { return }
                self.revoke()
            }
        }
        sourcesObservation = store.$sources.dropFirst().sink { [weak self] sources in
            MainActor.assumeIsolated {
                guard let self, let id = self.sourceID,
                      !sources.contains(where: { $0.id == id && $0.enabled }) else { return }
                self.revoke()
            }
        }
        selectionObservation = store.$selectedSourceID.dropFirst().sink { [weak self] value in
            MainActor.assumeIsolated {
                guard let self, value != self.sourceID else { return }
                self.revoke()
            }
        }
        phase = .resolving
        resolveTask = Task { @MainActor [weak self] in
            do {
                let resolved = try await store.resolve(item, episode: episode)
                try Task.checkCancellation()
                guard let self, self.generation == token, self.revision == expectedRevision,
                      store.authorizationRevision == expectedRevision,
                      store.sources.contains(where: { $0.id == item.sourceID && $0.enabled }) else { return }
                let allowed = resolved.filter { stream in
                    guard stream.sourceID == item.sourceID, stream.authorizationRevision == expectedRevision else { return false }
                    do { try store.checkAuthority(stream); return true } catch { return false }
                }
                guard let first = allowed.first else {
                    self.fail("未获得可播放且已授权的地址。请更换线路或片源。", token: token); return
                }
                self.streams = allowed; self.resolveTask = nil
                self.install(first, token: token)
            } catch {
                guard !Task.isCancelled, let self, self.generation == token else { return }
                self.fail(sdErrorMessage(error), token: token)
            }
        }
    }

    func selectStream(_ id: String) {
        guard let stream = streams.first(where: { $0.id == id }) else { return }
        install(stream, token: generation)
    }

    private func authorized(_ stream: SDStream) -> Bool {
        guard let store, sourceID == stream.sourceID, store.selectedSourceID == stream.sourceID,
              revision == store.authorizationRevision, stream.authorizationRevision == store.authorizationRevision else { return false }
        do { try store.checkAuthority(stream); return true } catch { return false }
    }

    private func install(_ stream: SDStream, token: UUID) {
        guard token == generation, authorized(stream) else { revoke(); return }
        guard claimAudioOwnership(), token == generation else { stop(); return }
        releaseMedia(); message = nil; selectedStreamID = stream.id
        guard let parts = URLComponents(url: stream.url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false,
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.port == nil || parts.port == 443 else {
            fail("已拒绝不安全的媒体地址；仅允许核心批准的 HTTPS:443 媒体。", token: token); return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
            ownsAudioSession = true
        } catch {
            fail("无法取得短剧播放音频，请重试。", token: token); return
        }
        // AVFoundation receives only session-bound local resource references.
        // Headers, redirects and child resources are handled by the checked core API.
        let asset: AVURLAsset
        do {
            guard let store else { throw SDError.stale }
            let checked = try SDMediaAssetSession(store: store, stream: stream)
            asset = try checked.makeAsset()
            resourceSession = checked
        } catch {
            fail("受控媒体加载未完成，请检查片源权限或更换线路。", token: token); return
        }
        let item = AVPlayerItem(asset: asset)
        let av = AVPlayer(playerItem: item)
        av.allowsExternalPlayback = false
        av.automaticallyWaitsToMinimizeStalling = true
        av.audiovisualBackgroundPlaybackPolicy = .pauses
        playerCleanup = { @MainActor [av] in
            av.pause(); av.currentItem?.cancelPendingSeeks()
            av.currentItem?.asset.cancelLoading(); av.replaceCurrentItem(with: nil)
        }
        player = av; phase = .loading
        let mediaToken = mediaGeneration
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            let status = observed.status
            Task { @MainActor in
                guard let self, self.generation == token, self.mediaGeneration == mediaToken else { return }
                guard self.authorized(stream) else { self.revoke(); return }
                if status == .failed { self.fail("媒体加载失败。请重试或更换播放源。", token: token) }
                else if status == .readyToPlay { self.phase = .ready; self.timeoutTask?.cancel(); self.timeoutTask = nil }
            }
        }
        transportObservation = av.observe(\.timeControlStatus, options: [.new]) { [weak self] observed, _ in
            let waiting = observed.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in
                guard let self, self.generation == token, self.mediaGeneration == mediaToken else { return }
                guard self.authorized(stream) else { self.revoke(); return }
                if waiting { self.phase = .loading }
                else if self.player?.currentItem?.status == .readyToPlay { self.phase = .ready }
            }
        }
        notifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == token, self.mediaGeneration == mediaToken else { return }
                guard self.authorized(stream) else { self.revoke(); return }
                self.releaseMedia(); self.releaseAudioOwnership(); self.phase = .ended; self.onEnded?()
            }
        })
        notifications.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == token, self.mediaGeneration == mediaToken else { return }
                self.fail("本集播放中断，请重试或选择其他播放源。", token: token)
            }
        })
        notifications.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let began = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            guard began else { return }
            Task { @MainActor in
                guard let self, self.generation == token, self.mediaGeneration == mediaToken else { return }
                self.stop()
            }
        })
        timeoutTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(30)); try Task.checkCancellation() }
            catch { return }
            guard let self, self.generation == token, self.mediaGeneration == mediaToken,
                  self.phase == .loading else { return }
            self.fail("媒体响应超时，请重试或更换播放源。", token: token)
        }
        guard authorized(stream), token == generation else { revoke(); return }
        guard claimAudioOwnership(), token == generation else { stop(); return }
        av.play()
    }

    private func claimAudioOwnership() -> Bool {
        if audioToken == nil {
            audioToken = IDJShortDramaAudioHost.register { [weak self] in self?.stop() }
        }
        guard let token = audioToken, IDJShortDramaAudioHost.claim(token) else { return false }
        return audioToken == token
    }

    private func releaseAudioOwnership() {
        guard let token = audioToken else { return }
        audioToken = nil
        let owned = IDJShortDramaAudioHost.release(token)
        if owned, ownsAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        ownsAudioSession = false
    }

    private func fail(_ text: String, token: UUID) {
        guard generation == token else { return }
        resolveTask?.cancel(); resolveTask = nil; releaseMedia(); releaseAudioOwnership()
        phase = .failed; message = text
    }

    private func revoke() {
        stop(); phase = .revoked
        message = "片源已停用、移除或权限版本发生变化。重新进入片源并选择剧集后才能播放。"
    }

    func stop() {
        generation = UUID(); resolveTask?.cancel(); resolveTask = nil
        authorityObservation = nil; sourcesObservation = nil; selectionObservation = nil
        releaseMedia(); releaseAudioOwnership(); streams = []; selectedStreamID = nil
        sourceID = nil; revision = nil; store = nil; onEnded = nil
        message = nil; phase = .stopped
    }

    private func releaseMedia() {
        mediaGeneration = UUID(); timeoutTask?.cancel(); timeoutTask = nil
        resourceSession?.cancelAll(); resourceSession = nil
        itemObservation = nil; transportObservation = nil
        for observer in notifications { NotificationCenter.default.removeObserver(observer) }
        notifications.removeAll()
        player?.pause(); player?.currentItem?.cancelPendingSeeks()
        player?.currentItem?.asset.cancelLoading()
        player?.replaceCurrentItem(with: nil); player = nil
        playerCleanup = nil
    }

    deinit {
        resolveTask?.cancel(); timeoutTask?.cancel()
        let checkedResource = resourceSession
        let cleanupPlayer = playerCleanup
        // Normal stop/revocation cancels synchronously; deinit is a fallback only.
        // Actor-bound published state is untouched; schedule only captured values.
        Task { @MainActor in
            checkedResource?.cancelAll()
            cleanupPlayer?()
        }
        itemObservation = nil; transportObservation = nil
        for observer in notifications { NotificationCenter.default.removeObserver(observer) }
        if let token = audioToken {
            let active = ownsAudioSession
            // Fallback only: normal stop/yield releases synchronously on MainActor.
            // A stale deinit token cannot deactivate a newer owner while this task waits.
            Task { @MainActor in
                if IDJShortDramaAudioHost.release(token), active {
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }
    }
}

// System transport controls: scrubbing, pause/play, fullscreen, in-band captions/audio.
// PiP/AirPlay are deliberately disabled: no detached player may outlive UI authority.
@MainActor
struct SDNativePlayer: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player; controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        controller.allowsPictureInPicturePlayback = false
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause(); controller.player = nil
    }
}
