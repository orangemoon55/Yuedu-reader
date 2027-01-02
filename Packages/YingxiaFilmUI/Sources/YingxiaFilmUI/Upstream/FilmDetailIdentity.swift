import Foundation
import YingxiaFilmCore

/// A source is not a TMDB identifier. Scope automatic results more narrowly than a
/// user override: a provider can recycle an id, or serve a different cut/season.
/// MediaCache hashes the entire key; never persist the source URL or the search.
struct FilmDetailIdentity: Sendable {
    let service: String
    let language: String
    let source: String
    let title: String
    let year: Int?
    let kind: TMDBMatch.MediaType?
    let season: Int?

    var key: String {
        let fields: [String] = [service, language, source, title, year.map(String.init) ?? "",
                                kind?.rawValue ?? "", season.map(String.init) ?? ""]
        return "film.detail.identity.v1|" + fields.map { "\($0.utf8.count):\($0)" }.joined()
    }

    // This record carries only a genuine type-qualified TMDB id. Artwork and
    // metadata have independent caches and lifetimes. No negative entries.
    private struct Record: Codable {
        let id: Int
        let kind: TMDBMatch.MediaType
    }

    private func valid(_ record: Record) -> Bool {
        record.id > 0 && (kind == nil || record.kind == kind) &&
            (season == nil || record.kind == .tv) && !title.isEmpty && !source.isEmpty
    }

    func read() async -> MediaMetadataHint? {
        let revision = MediaCache.shared.revision
        guard !Task.isCancelled, service == TMDBServiceSettings.identity,
              let data = MediaCache.shared.data(for: key, kind: .lookup), data.count <= 256,
              !Task.isCancelled, service == TMDBServiceSettings.identity,
              let record = try? JSONDecoder().decode(Record.self, from: data), valid(record),
              revision == MediaCache.shared.revision else { return nil }
        return MediaMetadataHint(id: record.id, mediaType: record.kind, season: season)
    }

    func save(_ item: TMDBCatalog.Item, ticket: MediaCache.Ticket) async {
        let record = Record(id: item.id, kind: item.mediaType)
        guard !Task.isCancelled, service == TMDBServiceSettings.identity, valid(record),
              let data = try? JSONEncoder().encode(record) else { return }
        MediaCache.shared.store(data, for: key, kind: .lookup, ttl: 7 * 86400, ticket: ticket)
    }
}
