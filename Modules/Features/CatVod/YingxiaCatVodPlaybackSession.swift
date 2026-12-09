import Foundation
import Observation

/// A single source lease and cancellable generation per displayed movie.
@MainActor @Observable
final class YingxiaCatVodPlaybackSession: Identifiable {
    let id = UUID()
    let sourceID: String
    let siteKey: String
    let detail: CatVodVideo
    private(set) var routeID: String
    private(set) var episodeID: String
    private(set) var controller: VideoPlaybackController?
    private(set) var isResolving = false
    private(set) var failure: String?
    private(set) var subtitleFailure: String?
    @ObservationIgnored private var ticket: CatVodPlayTicket?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var subtitleTask: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    typealias Resolver = @MainActor (CatVodRoute, CatVodEpisode) async throws -> CatVodPlayTicket
    @ObservationIgnored private let resolve: Resolver
    @ObservationIgnored private let release: @MainActor (UUID) -> Void

    init(sourceID: String, siteKey: String, detail: CatVodVideo, route: CatVodRoute, episode: CatVodEpisode, resolver: Resolver? = nil, releaser: (@MainActor (UUID) -> Void)? = nil) {
        self.sourceID = sourceID; self.siteKey = siteKey; self.detail = detail
        routeID = route.id; episodeID = episode.id
        resolve = resolver ?? { route, episode in
            try await CatVodCatalog.shared.play(sourceID: sourceID, siteKey: siteKey,
                videoID: detail.id, flag: route.flag, episode: episode)
        }
        release = releaser ?? { CatVodCatalog.shared.release($0) }
    }
    var route: CatVodRoute? { detail.routes.first { $0.id == routeID } }
    var episode: CatVodEpisode? { route?.episodes.first { $0.id == episodeID } }
    var subtitles: [VideoSubtitleSource] { ticket?.stream.subtitles ?? [] }

    func start() { if controller == nil && !isResolving { play(routeID: routeID, episodeID: episodeID) } }
    func play(routeID: String, episodeID: String) {
        guard let route = detail.routes.first(where: { $0.id == routeID }),
              let episode = route.episodes.first(where: { $0.id == episodeID }) else { return }
        close()
        let token = UUID(); generation = token
        self.routeID = route.id; self.episodeID = episode.id
        isResolving = true; failure = nil; subtitleFailure = nil
        pending = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.generation == token { self.isResolving = false; self.pending = nil } }
            do {
                let next = try await self.resolve(route, episode)
                guard !Task.isCancelled, self.generation == token else {
                    self.release(next.id); return
                }
                self.ticket = next
                self.controller = VideoPlaybackController(link: next.stream, title: "\(self.detail.title) · \(episode.title)", allowsAVFallback: false)
                self.controller?.onRetryResolve = { [weak self] in self?.retryResolution() }
                self.controller?.onExternalTakeover = { [weak self] in
                    self?.close(); self?.failure = "另一媒体已接管播放，点击重试可重新解析本集。"
                }
            } catch { if !Task.isCancelled, self.generation == token { self.failure = CatVodCatalog.message(error) } }
        }
    }
    func waitForResolution() async { await pending?.value }
    func advanceToNextEpisode() {
        guard let route, let index = route.episodes.firstIndex(where: { $0.id == episodeID }),
              route.episodes.indices.contains(index + 1) else { return }
        play(routeID: route.id, episodeID: route.episodes[index + 1].id)
    }
    func retryResolution() { play(routeID: routeID, episodeID: episodeID) }
    func selectExternal(_ candidate: VideoSubtitleSource) {
        subtitleTask?.cancel(); subtitleFailure = nil
        let token = generation
        subtitleTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let item = CatVodExternalSubtitle(id: candidate.id, name: candidate.name,
                    url: candidate.url.absoluteString, language: candidate.language)
                let data = try await CatVodRuntime.shared.downloadSubtitle(item, sourceID: self.sourceID)
                guard !Task.isCancelled, self.generation == token, let controller = self.controller else { return }
                try controller.ksKernel.addExternalSubtitle(item, data: data)
            } catch { if !Task.isCancelled, self.generation == token { self.subtitleFailure = error.localizedDescription } }
        }
    }
    func close() {
        generation = UUID(); pending?.cancel(); pending = nil
        subtitleTask?.cancel(); subtitleTask = nil
        controller?.close(); controller = nil
        if let ticket { release(ticket.id) }
        ticket = nil; isResolving = false
    }
}

@MainActor enum FilmAudioHost {
    private static weak var current: VideoPlaybackController?
    static func claim(_ player: VideoPlaybackController) {
        guard current !== player else { return }
        ReadccCodaAudioHost.claimReadcc()
        current = player
    }
    static func release(_ player: VideoPlaybackController) { if current === player { current = nil } }
    static func revoke() { let old = current; current = nil; old?.onExternalTakeover?(); old?.close() }
}
