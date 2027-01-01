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
    // Only decoded text survives the picker. Keep a small, session-only history
    // so returning to an episode doesn't require another file permission grant.
    private struct LocalTrack {
        let key: String
        let title: String
        let comments: [Danmaku]
        var selected = true
    }
    private var files: [LocalTrack] = []
    private var local: LocalTrack? { files.first { $0.key == mediaKey } }
    var hasFile: Bool { local != nil }
    var usingFile: Bool { local?.selected == true }
    var hasSource: Bool { sources.contains(where: \.enabled) }
    var canSearch: Bool { !busy && !importing && !usingFile && hasSource }
    private(set) var importing = false
    private(set) var fileError: String?
    @PerceptionIgnored private var fileWork: Task<Void, Never>?
    @PerceptionIgnored private var work: Task<Void, Never>?
    @PerceptionIgnored private var generation = UUID()
    @PerceptionIgnored private var active = false
    @PerceptionIgnored private var enabled = false
    @PerceptionIgnored private var catalog: NativeDanmakuCatalog?
    @PerceptionIgnored private var context: PlaybackHistoryContext?

    func configure(key: String, title: String, episode: String, number: Int?, enabled: Bool, automatic: Bool) {
        stop(); active = true; self.enabled = enabled; mediaKey = key; keyword = title
        guard enabled else { status = L10n.text("Show Danmaku") + ": OFF"; return }
        if let local, local.selected {
            install(local.comments, track: local.title)
            return // Never start a catalog request over an explicit file choice.
        }
        let label: String
        // A supplied number supplements a nameless episode, never contradicts an explicit label.
        if CatalogDanmakuMatcher.episodeNumber(episode) == nil, episode.isEmpty, let number, number > 0 {
            label = "第\(number)集"
        } else { label = episode }
        let service = NativeDanmakuCatalog(embeddedTitle: title, episodeTitle: label)
        catalog = service; context = service.context
        status = L10n.text("Loading…")
        run { model, ticket in
            let values = await service.sources(includeDisabled: true)
            guard model.accepts(ticket) else { return }
            model.sources = values
            guard model.hasSource else { model.status = model.noSource; return }
            if automatic { try await model.match(service, ticket: ticket) }
            else { model.status = L10n.text("Embedded danmaku automatic matching is off.") }
        }
    }
    private var noSource: String {
        L10n.text("Embedded danmaku: enable a source, configure an API or import a file.")
    }
    func stop() {
        active = false; cancel(); comments = []; revision = UUID().uuidString
        sources = []; results = []; chosen = nil; episodes = []; status = ""
        catalog = nil; context = nil
    }
    private func cancel() {
        generation = UUID(); work?.cancel(); work = nil; busy = false
        fileWork?.cancel(); fileWork = nil; importing = false; fileError = nil
    }
    // Capture both identifiers BEFORE presenting Files. A→B→A, clearing,
    // settings changes and leaving the player all invalidate a pending picker.
    struct FileTicket {
        let key: String
        let generation: UUID
    }
    var fileTicket: FileTicket { FileTicket(key: mediaKey, generation: generation) }
    func importFile(_ result: Result<URL, Error>, ticket: FileTicket) {
        guard ticket.key == mediaKey, accepts(ticket.generation), !importing else { return }
        fileError = nil
        switch result {
        case .failure(let error):
            if (error as? CocoaError)?.code != .userCancelled { fileError = error.localizedDescription }
        case .success(let url):
            importing = true
            fileWork = Task { [weak self] in
                do {
                    let values = try await Self.readFile(url)
                    guard let self, self.mediaKey == ticket.key, self.accepts(ticket.generation) else { return }
                    // Commit only after successful parsing. Failure leaves both
                    // the current track and any running catalog work intact.
                    self.fileWork = nil
                    self.cancel()
                    let title = L10n.text("Imported file") + " · " + url.lastPathComponent
                    self.files.removeAll { $0.key == ticket.key }
                    self.files.insert(LocalTrack(key: ticket.key, title: title, comments: values), at: 0)
                    if self.files.count > 3 { self.files.removeLast() }
                    self.install(values, track: title)
                } catch {
                    guard let self, self.accepts(ticket.generation) else { return }
                    self.fileWork = nil; self.importing = false
                    self.fileError = error.localizedDescription
                }
            }
        }
    }
    func selectFile(_ selected: Bool) {
        guard let index = files.firstIndex(where: { $0.key == mediaKey }) else { return }
        cancel()
        files[index].selected = selected
    }
    func showError(_ error: Error) {
        status = L10n.text("Embedded danmaku request failed: %@", error.localizedDescription)
        Diagnostics.shared.record(.warning, "danmaku.embedded", "Catalog settings failed: \(error)")
    }
    private func accepts(_ ticket: UUID) -> Bool { active && enabled && generation == ticket && !Task.isCancelled }
    private func run(_ action: @escaping @MainActor (FilmEmbeddedDanmakuModel, UUID) async throws -> Void) {
        cancel()
        guard active, enabled, !usingFile else { return }
        let ticket = generation; busy = true
        work = Task { [weak self] in
            guard let self, self.accepts(ticket) else { return }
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
        guard canSearch, let catalog else { return }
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
        guard canSearch, let catalog else { return }
        run { model, ticket in
            let episodes = try await catalog.episodes(result)
            guard model.accepts(ticket), NativeDanmakuCatalog.isEnabled(result.source) else { return }
            model.chosen = result; model.episodes = episodes
            model.status = episodes.isEmpty ? L10n.text("Embedded danmaku found no results.") : L10n.text("Embedded danmaku: select a work and episode.")
        }
    }
    func load(_ episode: NativeDanmakuCatalogEpisode, result: NativeDanmakuCatalogResult) {
        guard canSearch, let catalog else { return }
        run { model, ticket in
            let values = try await Self.comments(catalog, episode: episode, result: result)
            guard model.accepts(ticket), NativeDanmakuCatalog.isEnabled(result.source) else { return }
            model.install(values, track: result.title + " · " + episode.title)
        }
    }
    func clearTrack() {
        cancel()
        let key = mediaKey
        if usingFile { files.removeAll { $0.key == key } }
        comments = []; revision = UUID().uuidString; status = L10n.text("Automatic matching is idle.")
    }
    private func install(_ values: [Danmaku], track: String) {
        if !values.isEmpty { comments = values; revision = UUID().uuidString }
        status = values.isEmpty ? L10n.text("Embedded danmaku episode has no comments.") : track + " · " + L10n.text("Loaded %lld comments", values.count)
    }
    private func match(_ service: NativeDanmakuCatalog, ticket: UUID) async throws {
        guard let context, !context.videoName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status = L10n.text("Embedded danmaku found no results."); return
        }
        status = L10n.text("Embedded danmaku is matching…")
        var failures: [String] = []
        let selected = sources.filter { $0.enabled && NativeDanmakuCatalog.isEnabled($0) }
        guard !selected.isEmpty else { status = noSource; return }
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
        return try Self.plainComments(data)
    }

    // Value-only conversion. Do not send imported text through plugin, BAS,
    // URL or native effect loaders, even when the payload contains those keys.
    private nonisolated static func plainComments(_ data: Data) throws -> [Danmaku] {
        try CatalogDanmakuParser.parse(data).compactMap { row in
            guard row.text.utf8.count <= 1024 else { return nil }
            return Danmaku(time: row.time, position: row.mode == .top ? .top : row.mode == .bottom ? .bottom : .scroll,
                           color: row.color, text: row.text)
        }
    }

    // Nonisolated async work keeps file I/O and parsing off the UI actor.
    private nonisolated static func readFile(_ url: URL) async throws -> [Danmaku] {
        try Task.checkCancellation()
        let invalid = TVError.unsupported(L10n.text("Embedded danmaku: no readable XML or JSON comments in this file."))
        let tooLarge = TVError.unsupported(L10n.text("The danmaku file is too large."))
        let ext = url.pathExtension.lowercased()
        guard url.isFileURL, ["xml", "json"].contains(ext) else { throw invalid }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw invalid }
        let limit = CatalogDanmakuParser.maximumBytes
        if let size = info.fileSize, size > limit { throw tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        // Enforce the limit even if provider metadata is absent or changes.
        var data = Data()
        while true {
            try Task.checkCancellation()
            let chunk = min(64 * 1024, limit + 1 - data.count)
            guard let next = try handle.read(upToCount: chunk), !next.isEmpty else { break }
            data.append(next)
            guard data.count <= limit else { throw tooLarge }
        }
        if data.starts(with: [0xef, 0xbb, 0xbf]) { data.removeFirst(3) }
        guard !data.contains(0), let text = String(data: data, encoding: .utf8),
              let first = data.first(where: { ![9, 10, 13, 32].contains($0) }),
              first == (ext == "xml" ? 60 : 123) else { throw invalid }
        if ext == "xml" {
            // Reject DTDs, entities and alternate encodings before XMLParser.
            guard !text.contains("<!DOCTYPE"), !text.contains("<!ENTITY"),
                  text.range(of: #"(?i)^\s*<\?xml\s+[^?]*\bencoding\s*=\s*["'](?!utf-?8["'])"#,
                             options: .regularExpression) == nil else { throw invalid }
        }
        try Task.checkCancellation()
        guard let values = try? plainComments(data), !values.isEmpty else { throw invalid }
        try Task.checkCancellation()
        return values
    }
}
