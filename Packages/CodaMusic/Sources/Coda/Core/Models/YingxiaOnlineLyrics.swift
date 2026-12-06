// Adapter over pinned Yingxia MusicOnlineTTMLSource; no second network/parser implementation.
import Foundation
import YingxiaMusic

/// Optional enrichment only. Returning nil means the caller keeps its existing lyrics.
/// Readcc's lyric views, media clock, navigation and local/imported data remain unchanged.
@MainActor
enum YingxiaOnlineLyrics {
    /// The caller supplies exact playback/request identity and imported/selected-lyric priority.
    /// Both guards are evaluated before AND after suspension, including a settings revision guard.
    static func replacement(
        for track: MusicTrack,
        playing platform: MusicPlatform?,
        isCurrent: @MainActor () -> Bool,
        hasManualOverride: @MainActor () -> Bool,
        settings suppliedSettings: YingxiaMusicSettings? = nil,
        transport: any MusicTransport = URLSessionMusicTransport(),
        cache: MusicOnlineTTMLCache = .shared
    ) async -> ParsedLyrics? {
        let settings = suppliedSettings ?? .shared
        let snapshot = settings.onlineLyricsSettings
        let revision = settings.lyricsRevision
        guard snapshot.enabled, !Task.isCancelled, isCurrent(), !hasManualOverride(),
              MusicOnlineTTMLSettings.isValidMirrorTemplate(snapshot.mirrorTemplate) else { return nil }
        let source = MusicOnlineTTMLSource(settings: snapshot, transport: transport, cache: cache)
        guard let result = await source.lyrics(for: track, playing: platform) else { return nil }
        // A song switch, a new lyric request, manual import/selection, cancellation, or even
        // an off/on settings round-trip while awaiting must never overwrite newer lyrics.
        guard !Task.isCancelled, isCurrent(), !hasManualOverride(),
              settings.lyricsRevision == revision, settings.onlineLyricsSettings == snapshot else { return nil }
        return adapt(result)
    }

    /// Preserve authored word boundaries, spaces, translations, explicit line ends and overlap.
    /// No pseudo-word timings are fabricated from a line-only document.
    static func adapt(_ source: MusicLyrics, requiresWords: Bool = true) -> ParsedLyrics? {
        guard source.synced, !source.lines.isEmpty,
              !requiresWords || source.lines.contains(where: { !($0.words?.isEmpty ?? true) }) else { return nil }
        let ordered = source.lines.enumerated().sorted {
            $0.element.time == $1.element.time ? $0.offset < $1.offset : $0.element.time < $1.element.time
        }.map(\.element)
        var result = ParsedLyrics()
        result.contributor = source.sourceName ?? "AMLL TTML DB"
        var timeline: [TimedLyricLine] = []
        for (index, line) in ordered.enumerated() {
            guard line.time.isFinite, line.time >= 0 else { return nil }
            if let end = line.endTime, !end.isFinite || end < line.time { return nil }
            let nativeWords = line.words ?? []
            guard nativeWords.allSatisfy({ word in
                word.time.isFinite && word.endTime.isFinite && word.time >= 0 && word.endTime >= word.time
            }) else { return nil }
            let words = nativeWords.map {
                LyricWord(text: $0.text, start: $0.time, duration: $0.endTime - $0.time)
            }
            let end = line.endTime ?? nativeWords.map(\.endTime).max()
            let duration = end.flatMap { $0 > line.time ? $0 - line.time : nil }
            result.lines.append(LyricLine(id: index, time: line.time, text: line.text,
                translation: line.translation, words: words.isEmpty ? nil : words))
            timeline.append(TimedLyricLine(id: "yingxia-ttml:\(index):\(line.time.bitPattern)",
                time: line.time, duration: duration,
                timingKind: words.isEmpty ? .lineSynchronized : .precise,
                text: line.text, syllables: words.map {
                    LyricSyllable(text: $0.text, startTime: $0.start, endTime: $0.end)
                }, translation: line.translation))
        }
        guard result.lines.contains(where: { !$0.text.isEmpty && (!requiresWords || !($0.words?.isEmpty ?? true)) }) else { return nil }
        result.timeline = timeline
        return result
    }
}
