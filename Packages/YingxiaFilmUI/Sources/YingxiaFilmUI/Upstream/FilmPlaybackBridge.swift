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

/// Relay command and selection over the same mounted, validated source. Kept
/// local to one page, never shared between tabs, navigation destinations or titles.
@MainActor @Perceptible final class FilmPlaybackBridge {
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
