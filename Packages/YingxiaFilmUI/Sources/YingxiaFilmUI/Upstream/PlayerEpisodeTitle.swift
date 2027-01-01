import Foundation
#if canImport(YingxiaFilmCore)
import YingxiaFilmCore
#endif

/// Presentation only. Never feed the shortened title back to the source, history or media matching.
struct PlayerEpisodeTitle {
    let name: String
    let episode: String?
    var label: String { episode.map { name.isEmpty ? $0 : name + " " + $0 } ?? name }

    init(work: String, context: PlaybackHistoryContext?, video: Video?) {
        guard let context,
              !context.videoName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                !(video?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
              let number = Self.number(context.episodeName),
              Self.isSeries(video, context: context, number: number) else {
            name = work
            episode = nil
            return
        }

        // A provider may already put “第02集” or “S01E02” in the work title.
        // Split that suffix out too, so an ellipsis can only hide the work, never the number.
        var base = work[...]
        if let marker = Self.markerRange(in: work) {
            base = work[..<marker.lowerBound]
            while let last = base.last, last.isWhitespace || "·._-—|【[(（".contains(last) { base.removeLast() }
            if base.isEmpty { base = work[marker.upperBound...] }
        } else if work == context.episodeName {
            base = work.prefix(0)
        }
        name = String(base).trimmingCharacters(in: .whitespacesAndNewlines)
        episode = "第\(number)集"
    }

    private static func isSeries(_ video: Video?, context: PlaybackHistoryContext, number: Int) -> Bool {
        // Without a catalog, only a literal episode marker is evidence; a bare '1' can be a movie.
        guard let video else { return markerRange(in: context.episodeName) != nil }
        let category = video.category ?? ""
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        if category.range(of: "电影|電影|剧场版|劇場版|movie|film", options: options) != nil { return false }
        if category.range(of: "电视剧|電視劇|连续剧|連續劇|剧集|劇集|短剧|短劇|综艺|綜藝|国产剧|日剧|韩剧|美剧|港剧|番剧|series|tv", options: options) != nil { return true }
        // More qualities, duplicate lines, and trailers do not turn a film into a series.
        return video.episodes.contains { item in
            guard item.flag == context.episodeFlag, item.name != context.episodeName,
                  let other = Self.number(item.name) else { return false }
            return other != number
        }
    }

    private static func markerRange(in text: String) -> Range<String.Index>? {
        let marker = #"第\s*[零〇一二两兩三四五六七八九十百千0-9]{1,8}\s*[集话話期回]|(?<![a-z0-9])(?:s[ ._-]*[0-9]{1,3}[ ._-]*)?ep?[ ._-]*[0-9]{1,4}(?![a-z0-9])"#
        return text.range(of: marker, options: [.regularExpression, .caseInsensitive])
    }

    private static func number(_ source: String) -> Int? {
        let text = source.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !LocalDetailEpisodeNumbers.isExtra(text) else { return nil }
        if let marker = markerRange(in: text) {
            // Some lines repeat S01E02 as 第2集. A range with *different* numbers is not one episode.
            let tail = String(text[marker.upperBound...])
            if let second = markerRange(in: tail) {
                guard LocalDetailEpisodeNumbers.numbers(String(text[marker])).episode ==
                        LocalDetailEpisodeNumbers.numbers(String(tail[second])).episode,
                      markerRange(in: String(tail[second.upperBound...])) == nil else { return nil }
            }
        } else {
            // The shared parser accepts loose digits for matching. Only let it see unambiguous
            // numbers, marked episodes or recognized files; e.g. “流浪地球2” is not episode 2.
            let bare = #"^(?!(?:19|20)[0-9]{2}|(?:480|720|1080|1440|2160|4320)\b)[0-9]{1,4}(?:\s*集)?(?:\s*·\s*.+|\.(?:mkv|mp4|m4v|ts|mov|m3u8))?$"#
            guard text.range(of: bare, options: [.regularExpression, .caseInsensitive]) != nil ||
                    LocalDetailEpisodeNumbers.isNumberedFile(text) else { return nil }
        }
        let parsed = LocalDetailEpisodeNumbers.numbers(text)
        guard parsed.season != 0, let value = parsed.episode, (1...9999).contains(value) else { return nil }
        return value
    }
}
