import Foundation

/// Shared by detail, trailer and resume *requests*, never by decoder or PiP sessions.
struct FilmPlaybackIntent {
    private var current: UUID?
    mutating func begin() -> UUID {
        let token = UUID()
        current = token
        return token
    }
    mutating func invalidate() { current = nil }
    func accepts(_ token: UUID) -> Bool { current == token }
}

/// A sheet edits a snapshot of this season's real episode numbers, not 1...count.
/// Apply only its delta: an incomplete refresh cannot silently clear unseen marks.
struct FilmSeasonDraft: Equatable {
    let available: Set<Int>
    let original: Set<Int>
    private(set) var selected: Set<Int>

    init(episodes: [Int], marked: Set<Int>) {
        let numbers = Set(episodes.filter { $0 > 0 })
        available = numbers
        original = numbers.intersection(marked)
        selected = original
    }
    var changed: Bool { selected != original }
    mutating func toggle(_ number: Int) {
        guard available.contains(number) else { return }
        if !selected.insert(number).inserted { selected.remove(number) }
    }
    mutating func selectAll() { selected = available }
    mutating func clear() { selected.removeAll() }
    func applying(to current: Set<Int>) -> Set<Int> {
        current.subtracting(original.subtracting(selected)).union(selected.subtracting(original))
    }
}

/// No playback, provider, credentials, cursors, or URL query strings in catalog tickets.
struct FilmShelfTitle: Codable, Identifiable, Equatable {
    let catalogID: Int
    let series: Bool
    let name: String
    let year: Int?
    let poster: URL?
    var id: String { (series ? "tv:" : "movie:") + String(catalogID) }

    init(catalogID: Int, series: Bool, name: String, year: Int?, poster: URL?) {
        self.catalogID = catalogID
        self.series = series
        self.name = String(name.unicodeScalars.prefix(256)).trimmingCharacters(in: .whitespacesAndNewlines)
        self.year = year
        self.poster = poster.flatMap(Self.safeArtwork)
    }
    static func safeArtwork(_ url: URL) -> URL? {
        guard url.absoluteString.utf8.count <= 1024, url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { return nil }
        return url
    }
}

struct FilmShelfRecord: Identifiable, Codable, Equatable {
    let title: FilmShelfTitle
    var id: String { title.id }
    var queued = false
    var watched: [Int: Set<Int>] = [:]
    var lastSeason: Int?
    var count: Int { watched.values.reduce(0) { $0 + $1.count } }
}

struct FilmShelfArchive: Codable, Equatable {
    private(set) var records: [FilmShelfRecord] = []
    func record(_ key: String) -> FilmShelfRecord? { records.first { $0.id == key } }
    mutating func toggle(_ title: FilmShelfTitle) {
        update(title) { $0.queued.toggle() }
    }
    mutating func save(_ draft: FilmSeasonDraft, title: FilmShelfTitle, season: Int) {
        guard title.series, season > 0, draft.changed else { return }
        update(title) { record in
            let marked = draft.applying(to: record.watched[season] ?? [])
            record.watched[season] = marked.isEmpty ? nil : marked
            record.lastSeason = marked.isEmpty ? record.watched.keys.max() : season
        }
    }
    mutating func clearProgress(_ title: FilmShelfTitle) {
        update(title) { $0.watched = [:]; $0.lastSeason = nil }
    }
    private mutating func update(_ title: FilmShelfTitle, edit: (inout FilmShelfRecord) -> Void) {
        guard title.catalogID > 0, !title.name.isEmpty else { return }
        let previous = record(title.id)
        var next = FilmShelfRecord(title: title, queued: previous?.queued ?? false,
                                   watched: previous?.watched ?? [:], lastSeason: previous?.lastSeason)
        edit(&next)
        records.removeAll { $0.id == title.id }
        if next.queued || !next.watched.isEmpty { records.insert(next, at: 0) }
    }
    var valid: Bool {
        Set(records.map(\.id)).count == records.count && records.allSatisfy { record in
            let title = record.title
            return title.catalogID > 0 && !title.name.isEmpty && title.name.unicodeScalars.count <= 256
                && title.poster.flatMap(FilmShelfTitle.safeArtwork) == title.poster
                && (record.queued || !record.watched.isEmpty)
                && (title.series || record.watched.isEmpty)
                && record.watched.allSatisfy { season, marks in
                    season > 0 && !marks.isEmpty && marks.allSatisfy { $0 > 0 }
                }
        }
    }
}
