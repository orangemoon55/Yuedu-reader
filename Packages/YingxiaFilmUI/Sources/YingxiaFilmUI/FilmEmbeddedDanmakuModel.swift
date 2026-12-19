import Foundation
import Perception
import YingxiaFilmCore

@MainActor @Perceptible final class FilmEmbeddedDanmakuModel {
    var sources: [NativeDanmakuCatalogSource] = []
    var results: [NativeDanmakuCatalogResult] = []
    var chosen: NativeDanmakuCatalogResult?
    var episodes: [NativeDanmakuCatalogEpisode] = []
    var keyword = ""
    private(set) var comments: [Danmaku] = []
    private(set) var revision = UUID().uuidString
    private(set) var status = ""
    private(set) var busy = false
    private(set) var mediaKey = ""
    @PerceptionIgnored private var work: Task<Void, Never>?
    @PerceptionIgnored private var generation = UUID()
    @PerceptionIgnored private var active = false
    @PerceptionIgnored private var enabled = false
    @PerceptionIgnored private var catalog: NativeDanmakuCatalog?
    @PerceptionIgnored private var context: PlaybackHistoryContext?

    func configure(key: String, title: String, episode: String, number: Int?, enabled: Bool, automatic: Bool) {
        stop(); active = true; self.enabled = enabled; mediaKey = key; keyword = title
        let label: String
        // A supplied number supplements a nameless episode, never contradicts an explicit label.
        if CatalogDanmakuMatcher.episodeNumber(episode) == nil, episode.isEmpty, let number, number > 0 {
            label = "第\(number)集"
        } else { label = episode }
        let service = NativeDanmakuCatalog(embeddedTitle: title, episodeTitle: label)
        catalog = service; context = service.context
        guard enabled else { status = L10n.text("Show Danmaku") + ": OFF"; return }
        run { model, ticket in
            let values = await service.sources(includeDisabled: true)
            guard model.accepts(ticket) else { return }
            model.sources = values
            if automatic { try await model.match(service, ticket: ticket) }
            else { model.status = L10n.text("Embedded danmaku automatic matching is off.") }
        }
    }
    func stop() {
        active = false; cancel(); comments = []; revision = UUID().uuidString
        sources = []; results = []; chosen = nil; episodes = []; status = ""
    }
    func cancel() { generation = UUID(); work?.cancel(); work = nil; busy = false }
    func showError(_ error: Error) {
        status = L10n.text("Embedded danmaku request failed: %@", error.localizedDescription)
        Diagnostics.shared.record(.warning, "danmaku.embedded", "Catalog settings failed: \(error)")
    }
    private func accepts(_ ticket: UUID) -> Bool { active && enabled && generation == ticket && !Task.isCancelled }
    private func run(_ action: @escaping @MainActor (FilmEmbeddedDanmakuModel, UUID) async throws -> Void) {
        cancel()
        guard active, enabled else { return }
        let ticket = generation; busy = true
        work = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == ticket { self.busy = false; self.work = nil } }
            do { try await action(self, ticket) }
            catch {
                guard self.accepts(ticket), !(error is CancellationError) else { return }
                self.status = L10n.text("Embedded danmaku request failed: %@", error.localizedDescription)
                Diagnostics.shared.record(.warning, "danmaku.embedded", "Catalog operation failed: \(error)")
            }
        }
    }
    func search() {
        guard let catalog else { return }
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        results = []; chosen = nil; episodes = []
        run { model, ticket in
            var answers: [NativeDanmakuCatalogResult] = [], failures: [String] = []
            for source in model.sources where source.enabled && NativeDanmakuCatalog.isEnabled(source) {
                do { answers += try await catalog.search(query, source: source) }
                catch { if error is CancellationError || Task.isCancelled { throw CancellationError() }; failures.append(error.localizedDescription) }
                guard model.accepts(ticket) else { return }
            }
            guard model.accepts(ticket) else { return }
            model.results = answers
            model.status = answers.isEmpty ? L10n.text("Embedded danmaku found no results.") : L10n.text("Embedded danmaku: select a work and episode.")
            if !failures.isEmpty { model.status += " · " + L10n.text("Embedded danmaku request failed: %@", failures.joined(separator: "; ")) }
        }
    }
    func choose(_ result: NativeDanmakuCatalogResult) {
        guard let catalog else { return }
        run { model, ticket in
            let episodes = try await catalog.episodes(result)
            guard model.accepts(ticket), NativeDanmakuCatalog.isEnabled(result.source) else { return }
            model.chosen = result; model.episodes = episodes
            model.status = episodes.isEmpty ? L10n.text("Embedded danmaku found no results.") : L10n.text("Embedded danmaku: select a work and episode.")
        }
    }
    func load(_ episode: NativeDanmakuCatalogEpisode, result: NativeDanmakuCatalogResult) {
        guard let catalog else { return }
        clearTrack()
        run { model, ticket in
            let values = try await Self.comments(catalog, episode: episode, result: result)
            guard model.accepts(ticket), NativeDanmakuCatalog.isEnabled(result.source) else { return }
            model.install(values, track: result.title + " · " + episode.title)
        }
    }
    func clearTrack() { cancel(); comments = []; revision = UUID().uuidString; status = L10n.text("Clear Danmaku") }
    private func install(_ values: [Danmaku], track: String) {
        comments = values; revision = UUID().uuidString
        status = values.isEmpty ? L10n.text("Embedded danmaku episode has no comments.") : track + " · " + L10n.text("Loaded %lld comments", values.count)
    }
    private func match(_ service: NativeDanmakuCatalog, ticket: UUID) async throws {
        guard let context, !context.videoName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status = L10n.text("Embedded danmaku found no results."); return
        }
        status = L10n.text("Embedded danmaku is matching…")
        var failures: [String] = []
        let selected = sources.filter { $0.enabled && NativeDanmakuCatalog.isEnabled($0) }
        guard !selected.isEmpty else { status = L10n.text("Embedded danmaku has no enabled sources. Configure sources in Film settings."); return }
        for source in selected {
            do {
                let results = try await service.search(context.videoName, source: source)
                guard accepts(ticket) else { return }
                for result in NativeDanmakuCatalogResult.automaticCandidates(in: results, context: context) {
                    let episodes = try await service.episodes(result)
                    guard accepts(ticket) else { return }
                    let simple = episodes.map { CatalogDanmakuEpisode(id: $0.id, title: $0.title) }
                    guard let match = CatalogDanmakuMatcher.episode(name: context.episodeName, in: simple),
                          let episode = episodes.first(where: { $0.id == match.id }) else { continue }
                    let values = try await Self.comments(service, episode: episode, result: result)
                    guard accepts(ticket), NativeDanmakuCatalog.isEnabled(source) else { return }
                    if !values.isEmpty { install(values, track: result.title + " · " + episode.title); return }
                }
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                failures.append(error.localizedDescription)
            }
        }
        guard accepts(ticket) else { return }
        status = failures.isEmpty ? L10n.text("Embedded danmaku found no results.") : L10n.text("Embedded danmaku request failed: %@", failures.joined(separator: "; "))
    }

    /// Same configured catalog feed + parser as Film, with no playback session or engine.
    private static func comments(_ service: NativeDanmakuCatalog, episode: NativeDanmakuCatalogEpisode,
                                 result: NativeDanmakuCatalogResult) async throws -> [Danmaku] {
        let params = try await service.prepareParameters(episode, result: result)
        try Task.checkCancellation()
        let data: Data
        if let text = params["text"]?.string { data = Data(text.utf8) }
        else {
            guard let address = params["url"]?.string, let url = URL(string: address),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { throw TVError.invalidURL }
            var request = URLRequest(url: url, timeoutInterval: 25)
            for (key, value) in params["headers"]?.object ?? [:] { request.setValue(value.string, forHTTPHeaderField: key) }
            data = try await service.http.send(request)
        }
        try Task.checkCancellation()
        guard data.count <= CatalogDanmakuParser.maximumBytes else { throw TVError.unsupported(L10n.text("The danmaku file is too large.")) }
        // prepareParameters returns a normalized array only for the existing official client.
        if params["text"] != nil {
            let rows = try JSONDecoder().decode([JSONValue].self, from: data)
            return rows.prefix(CatalogDanmakuParser.maximumComments).compactMap { NativeDanmakuDecoder.comment($0) }.sorted { $0.time < $1.time }
        }
        return try CatalogDanmakuParser.parse(data).map {
            Danmaku(time: $0.time, position: $0.mode == .top ? .top : $0.mode == .bottom ? .bottom : .scroll, color: $0.color, text: $0.text)
        }
    }
}
