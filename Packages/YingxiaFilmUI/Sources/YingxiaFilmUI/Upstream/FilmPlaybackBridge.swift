#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// The screen subscribes to a *value*, not a closure retaining the source view.
/// The resource owner handles requests and revalidates its current selection.
struct FilmPlayable: Equatable {
    let owner: UUID
    let line: String
    let file: Episode
    let season: Int?
    let number: Int?
    let seconds: Double?
    let fraction: Double?
    let saved: Bool
    let busy: Bool
    var time: String? { seconds.flatMap(FilmDetailFormat.time) }
    var caption: String? {
        if let season, let number { return FilmDetailFormat.badge(season: season, episode: number, time: time) }
        if let number { return ["第 \(number) 集", time].compactMap { $0 }.joined(separator: "  ") }
        return time
    }
    func matches(_ s: Int, _ n: Int, single: Bool) -> Bool {
        number == n && (season == s || (season == nil && single && s == 1))
    }
}
struct FilmPlaybackCommand: Equatable {
    enum Action { case resume, restart, favorite, download }
    let id = UUID()
    let target: FilmPlayable
    let action: Action
}

/// The catalog payload stays in memory. It carries no source URLs or permissions.
private struct FilmRevisionKey: EnvironmentKey { static let defaultValue = -1 }
extension EnvironmentValues {
    var filmEpisodeRevision: Int {
        get { self[FilmRevisionKey.self] }
        set { self[FilmRevisionKey.self] = newValue }
    }
}
struct FilmSeasonPreview {
    let scope: String
    let work: TMDBMatch.Details
    let revision: Int
    var patches: [Int: TMDBMatch.EpisodeInfo] = [:]
    var current: Bool { scope == TMDBServiceSettings.identity + "|" + TMDBMatch.language }

    func matches(_ hint: MediaMetadataHint?) -> Bool {
        guard current, let hint, hint.mediaType == .tv, work.mediaType == .tv, work.id == hint.id,
              let season = work.season, season.number > 0, !season.episodes.isEmpty else { return false }
        return hint.season == season.number
    }

    func entries(_ items: [Episode], flag: String, title: String) -> [Episode.ID: TMDBMatch.EpisodeInfo] {
        guard current, let season = work.season else { return [:] }
        let line = LocalCatalogDetailRules.numbers(flag).season
        let series = LocalCatalogDetailRules.numbers(title).season
        let single = Set(work.seasons.map(\.number).filter { $0 > 0 }) == [1] && season.number == 1
        let info = work.episodes(for: items.map(\.name), numbering: .season)
        var result = [Episode.ID: TMDBMatch.EpisodeInfo]()
        for (file, entry) in zip(items, info) where file.flag == flag {
            guard let entry else { continue }
            let evidence = [line, series, LocalCatalogDetailRules.numbers(file.name).season].compactMap { $0 }
            guard evidence.isEmpty ? single : evidence.allSatisfy({ $0 == season.number }) else { continue }
            result[file.id] = patches[entry.number] ?? entry
        }
        return result
    }
}

/// Relay command and selection over the same mounted, validated source. Kept
/// local to one page, never shared between tabs, navigation destinations or titles.
@MainActor @Perceptible final class FilmPlaybackBridge {
    var preview: FilmSeasonPreview?
    var ready: FilmPlayable?
    var command: FilmPlaybackCommand?
    func send(_ action: FilmPlaybackCommand.Action) {
        guard let ready, !ready.busy else { return }
        command = FilmPlaybackCommand(target: ready, action: action)
    }
    func clear(_ owner: UUID) {
        if ready?.owner == owner { ready = nil }
        if command?.target.owner == owner { command = nil }
    }
}
#endif
