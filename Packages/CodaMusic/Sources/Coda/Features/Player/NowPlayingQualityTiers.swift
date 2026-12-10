import Foundation

extension AudioQualityOption {
    static func selectableTiers(_ options: [AudioQualityOption]) -> [AudioQualityOption] {
        var firstByQuality: [AudioQuality: AudioQualityOption] = [:]
        for option in options where firstByQuality[option.quality] == nil { firstByQuality[option.quality] = option }
        let ordered = AudioQuality.allCases.compactMap { firstByQuality[$0] }.map { option in
            AudioQualityOption(quality: option.quality, title: selectableTitle(for: option))
        }
        let titleCounts = Dictionary(grouping: ordered, by: \.title).mapValues(\.count)
        return ordered.map { option in
            guard titleCounts[option.title, default: 0] > 1 else { return option }
            return AudioQualityOption(quality: option.quality,
                title: "\(option.title) · \(option.quality.displayName)")
        }
    }
    private static func selectableTitle(for option: AudioQualityOption) -> String {
        let title = option.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return option.quality.displayName }
        if title == "音质" || title.hasPrefix("音质 · ") {
            return option.quality.displayName + String(title.dropFirst("音质".count))
        }
        if [.higher, .exhigh].contains(option.quality), title == "高品质" || title.hasPrefix("高品质 · ") {
            return option.quality.displayName + String(title.dropFirst("高品质".count))
        }
        return title
    }
}
