import Foundation

/// Display only validated catalog facts. Never infer a season or time from the
/// row index, use provider IDs as TMDB IDs or use watch-list ticks as playback.
enum FilmDetailFormat {
    static func date(_ raw: String?, year: Int?) -> String? {
        if let raw, raw.count == 10 {
            let f = raw.split(separator: "-").compactMap { Int($0) }
            if f.count == 3, (1800...2200).contains(f[0]), (1...12).contains(f[1]), (1...31).contains(f[2]) {
                let calendar = Calendar(identifier: .gregorian)
                if let day = calendar.date(from: DateComponents(year: f[0], month: f[1], day: f[2])),
                   calendar.component(.day, from: day) == f[2] {
                    return "\(f[0])年\(f[1])月\(f[2])日"
                }
            }
        }
        guard let year, (1800...2200).contains(year) else { return nil }
        return "\(year)年"
    }
    static func facts(date raw: String?, year: Int?, minutes: Double?, episodes: Int?) -> String {
        var parts: [String] = []
        if let d = date(raw, year: year) { parts.append(d) }
        if let m = minutes, m.isFinite, (1...1440).contains(m) { parts.append("\(Int(m.rounded())) 分钟") }
        if let n = episodes, (1...100000).contains(n) { parts.append("\(n) 集") }
        return parts.joined(separator: "  ·  ")
    }
    static func time(_ seconds: Double) -> String? {
        guard seconds.isFinite, seconds >= 1, seconds < 360000 else { return nil }
        let n = Int(seconds)
        return n >= 3600 ? String(format: "%d:%02d:%02d", n/3600, (n/60)%60, n%60) : String(format: "%d:%02d", n/60, n%60)
    }
    static func badge(season: Int, episode: Int, time: String?) -> String {
        ["第 \(season) 季 · \(episode) 集", time].compactMap { $0 }.joined(separator: "  ")
    }
}
