import Foundation

/// Limits are UTF-16 code units, not Character counts. A single hostile grapheme can
/// contain arbitrarily many scalars; cut BEFORE normalization, HTML, or label parsing.
/// The raw cap applies independently to each of the fixed set of source/TMDB fields.
enum LocalCatalogPresentationLimits {
    static let rawText = 32_768
    static let synopsis = 4_096
    static let title = 256
    static let year = 32
    static let area = 80
    static let type = 80
    static let remarks = 80
    static let director = 1_024
    static let actor = 2_048
    static let person = 96
    static let truncation = "…（展示已截断）"
}

/// Display values only. Never replace the Video used for playback/configuration.
struct LocalCatalogSourceMetadata: Sendable, Equatable {
    let title: String
    let year: String?
    let area: String?
    let type: String?
    let remarks: String?
    let director: String?
    let actor: String?
    let overview: String
    let isTruncated: Bool

    init(name: String = "", synopsis: String = "", year: String? = nil, area: String? = nil,
         category: String? = nil, remarks: String? = nil, director: String? = nil, actor: String? = nil) {
        let name = LocalCatalogBoundedText.display(name, limit: LocalCatalogPresentationLimits.title)
        title = name.text
        let plot = LocalCatalogBoundedText.normalized(synopsis)
        var description = LocalCatalogBoundedText.cut(LocalCatalogBoundedText.separatingLabels(plot.text), limit: LocalCatalogPresentationLimits.synopsis)
        var overviewTruncated = plot.truncated || description.truncated
        var fieldTruncated = false

        func field(_ value: String?, label: String, own: [String], limit: Int, credit: Bool = false) -> String? {
            let input = LocalCatalogBoundedText.normalized(value ?? "")
            let original = LocalCatalogBoundedText.separatingLabels(input.text)
            let units = Array(original.utf16)
            var start = LocalCatalogBoundedText.labelEnd(units, at: 0, labels: own) ?? 0
            while start < units.count, units[start] == 32 { start += 1 }
            var end = units.count
            if start < units.count {
                for index in start..<units.count where units[index] == 10 {
                    if LocalCatalogBoundedText.labelEnd(units, at: index + 1) != nil { end = index; break }
                }
            }
            let candidate = String(decoding: units[start..<end], as: UTF16.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let result = candidate.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " / ")
            let readable = result.utf16.count <= limit && (!credit || result.components(separatedBy:
                CharacterSet(charactersIn: ",，、/／;；")).allSatisfy {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count <= LocalCatalogPresentationLimits.person
                })
            fieldTruncated = fieldTruncated || input.truncated || !readable
            // Pasted metadata stays in the bounded overview, not in a multi-kilobyte pill.
            if !original.isEmpty, end != units.count || !readable || input.truncated {
                let compactOriginal = LocalCatalogBoundedText.compact(original)
                if !LocalCatalogBoundedText.compact(description.text).contains(compactOriginal) {
                    let addition = (description.text.isEmpty ? "" : "\n\n") + label + "：" + original
                    let next = LocalCatalogBoundedText.cut(description.text + addition, limit: LocalCatalogPresentationLimits.synopsis)
                    description = next
                    overviewTruncated = overviewTruncated || next.truncated || input.truncated
                }
            }
            return readable && !input.truncated && !result.isEmpty ? result : nil
        }
        self.year = field(year, label: "年份", own: ["年份", "上映日期", "首播日期"], limit: LocalCatalogPresentationLimits.year)
        self.area = field(area, label: "地区", own: ["制片国家/地区", "制片国家／地区", "国家/地区", "国家／地区", "地区"], limit: LocalCatalogPresentationLimits.area)
        type = field(category, label: "类型", own: ["类型"], limit: LocalCatalogPresentationLimits.type)
        self.remarks = field(remarks, label: "备注", own: ["备注"], limit: LocalCatalogPresentationLimits.remarks)
        self.director = field(director, label: "导演", own: ["导演"], limit: LocalCatalogPresentationLimits.director, credit: true)
        self.actor = field(actor, label: "主演", own: ["主演", "演员"], limit: LocalCatalogPresentationLimits.actor, credit: true)
        overview = LocalCatalogBoundedText.finish(description.text, limit: LocalCatalogPresentationLimits.synopsis, truncated: overviewTruncated)
        isTruncated = name.truncated || overviewTruncated || fieldTruncated
    }
}

/// Build once off-main for listing/preloaded/detail arrivals; body only reads this value.
struct LocalCatalogDetailPresentation: Sendable, Equatable {
    let metadata: LocalCatalogSourceMetadata
    let boundedSynopsis: String
    var title: String { metadata.title }

    init(metadata: LocalCatalogSourceMetadata) {
        self.metadata = metadata
        boundedSynopsis = metadata.overview
    }

    /// Reuse source work when TMDB changes; normalize only the three optional match fields.
    func merging(matchedTitle: String? = nil, originalTitle: String? = nil, overview: String? = nil) -> LocalCatalogMatchedPresentation {
        LocalCatalogMatchedPresentation(source: self, matchedTitle: matchedTitle, originalTitle: originalTitle, overview: overview)
    }
}

struct LocalCatalogMatchedPresentation: Sendable, Equatable {
    let title: String
    let originalTitle: String?
    let boundedSynopsis: String
    let sourceSynopsis: String
    let isTruncated: Bool

    init(source: LocalCatalogDetailPresentation, matchedTitle: String?, originalTitle: String?, overview: String?) {
        let name = LocalCatalogBoundedText.display(matchedTitle ?? "", limit: LocalCatalogPresentationLimits.title)
        let original = LocalCatalogBoundedText.display(originalTitle ?? "", limit: LocalCatalogPresentationLimits.title)
        let plot = LocalCatalogBoundedText.display(overview ?? "", limit: LocalCatalogPresentationLimits.synopsis)
        title = name.text.isEmpty ? source.title : name.text
        self.originalTitle = original.text.isEmpty || original.text == title ? nil : original.text
        boundedSynopsis = plot.text.isEmpty ? source.boundedSynopsis : plot.text
        sourceSynopsis = !plot.text.isEmpty && LocalCatalogBoundedText.compact(source.boundedSynopsis).lowercased()
            != LocalCatalogBoundedText.compact(plot.text).lowercased() ? source.boundedSynopsis : ""
        isTruncated = source.metadata.isTruncated || name.truncated || original.truncated || plot.truncated
    }
}

/// Foundation-only to permit a standalone Swift fixture without iOS/SwiftUI or package resolution.
enum LocalCatalogBoundedText {
    struct Result: Sendable {
        let text: String
        let truncated: Bool
    }

    static func runtimeMinutes(_ value: Double?) -> Int? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return Int(exactly: value.rounded(.towardZero))
    }

    static func cut(_ value: String, limit: Int) -> Result {
        var units = Array(value.utf16.prefix(limit + 1))
        let truncated = units.count > limit
        if truncated { units.removeLast() }
        // Never turn a split surrogate pair into a replacement character.
        if truncated, let last = units.last, (0xD800...0xDBFF).contains(last) { units.removeLast() }
        return Result(text: String(decoding: units, as: UTF16.self), truncated: truncated)
    }

    static func finish(_ text: String, limit: Int, truncated: Bool) -> String {
        guard truncated else { return text }
        let marker = LocalCatalogPresentationLimits.truncation
        let prefix = cut(text, limit: limit - marker.utf16.count).text.trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + marker
    }

    static func display(_ raw: String, limit: Int) -> Result {
        let cleaned = normalized(raw)
        let bounded = cut(cleaned.text, limit: limit)
        let truncated = cleaned.truncated || bounded.truncated
        return Result(text: finish(bounded.text, limit: limit, truncated: truncated), truncated: truncated)
    }

    static func compact(_ bounded: String) -> String {
        String(String.UnicodeScalarView(bounded.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }))
    }

    private static let labels = ["制片国家/地区", "制片国家／地区", "国家/地区", "国家／地区", "上映日期", "首播日期", "豆瓣评分", "剧情简介", "影片简介", "资源信息", "官方网站", "单集片长", "导演", "編劇", "编剧", "主演", "演员", "类型", "年份", "地区", "语言", "語言", "首播", "季数", "集数", "片长", "又名", "IMDb", "简介", "备注"].map { Array($0.utf16) }

    /// Fixed label vocabulary and a bounded input: no regex/backtracking over source text.
    static func labelEnd(_ units: [UInt16], at start: Int, labels own: [String]? = nil) -> Int? {
        guard start < units.count else { return nil }
        let candidates = own.map { $0.map { Array($0.utf16) } } ?? labels
        func folded(_ value: UInt16) -> UInt16 { (65...90).contains(value) ? value + 32 : value }
        for label in candidates {
            guard start + label.count < units.count else { continue }
            var matches = true
            for offset in label.indices where folded(units[start + offset]) != folded(label[offset]) { matches = false; break }
            guard matches else { continue }
            var end = start + label.count
            while end < units.count, units[end] == 32 { end += 1 }
            if end < units.count, units[end] == 58 || units[end] == 0xFF1A { return end + 1 }
        }
        return nil
    }

    static func separatingLabels(_ text: String) -> String {
        var units = Array(text.utf16)
        for index in units.indices where units[index] == 32 {
            if labelEnd(units, at: index + 1) != nil { units[index] = 10 }
        }
        return String(decoding: units, as: UTF16.self)
    }

    static func normalized(_ raw: String) -> Result {
        let input = cut(raw, limit: LocalCatalogPresentationLimits.rawText)
        var text = input.text
        // Match provider double/triple-escaped HTML, but never decode to an unbounded fixed point.
        for _ in 0..<3 {
            let decoded = decodeEntities(text)
            if decoded == text { break }
            text = decoded
        }
        let plain = stripTags(text)
        var output = String.UnicodeScalarView()
        var space = false
        var newlines = 0
        for scalar in plain.unicodeScalars {
            if scalar == "\n" || scalar == "\r" {
                space = false
                if !output.isEmpty, newlines < 2 { output.append("\n"); newlines += 1 }
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !output.isEmpty, newlines == 0 { space = true }
            } else if !CharacterSet.controlCharacters.contains(scalar) {
                if space { output.append(" ") }
                space = false; newlines = 0
                output.append(scalar)
            }
        }
        return Result(text: String(output).trimmingCharacters(in: .whitespacesAndNewlines), truncated: input.truncated)
    }

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "hellip": "…", "mdash": "—", "ndash": "–", "middot": "·"
    ]

    private static func decodeEntities(_ text: String) -> String {
        let input = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var index = 0
        while index < input.count {
            guard input[index] == "&" else { output.append(input[index]); index += 1; continue }
            var end = index + 1
            while end < input.count, end - index <= 12 {
                let code = input[end].value
                if (48...57).contains(code) || (65...90).contains(code) || (97...122).contains(code) || code == 35 { end += 1 }
                else { break }
            }
            let token = String(String.UnicodeScalarView(input[(index + 1)..<end]))
            var decoded = entities[token]
            if token.hasPrefix("#") {
                let hex = token.hasPrefix("#x") || token.hasPrefix("#X")
                let digits = token.dropFirst(hex ? 2 : 1)
                if !digits.isEmpty, let code = UInt32(digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code), code > 0 {
                    decoded = String(scalar)
                }
            }
            if let decoded {
                output.append(contentsOf: decoded.unicodeScalars)
                index = end < input.count && input[end] == ";" ? end + 1 : end
            } else { output.append(input[index]); index += 1 }
        }
        return String(output)
    }

    /// A single forward scan, including malformed/unclosed tags. In particular a run
    /// of '<' cannot trigger quadratic <[^>]+> regex searches. This never uses WebKit.
    private static func stripTags(_ text: String) -> String {
        let input = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var suppressed: String?
        var index = 0
        func letter(_ scalar: Unicode.Scalar) -> Bool { (65...90).contains(scalar.value) || (97...122).contains(scalar.value) }
        while index < input.count {
            let next = index + 1
            if input[index] == "<", next < input.count,
               letter(input[next]) || input[next] == "/" || input[next] == "!" || input[next] == "?" {
                var end = next
                var quote: Unicode.Scalar?
                while end < input.count {
                    let scalar = input[end]
                    if let current = quote {
                        if scalar == current { quote = nil }
                    } else if scalar == "\"" || scalar == "'" { quote = scalar }
                    else if scalar == ">" { break }
                    end += 1
                }
                guard end < input.count else {
                    if suppressed == nil { output.append(contentsOf: input[index...]) }
                    break
                }
                let closing = input[next] == "/"
                var position = next + (closing ? 1 : 0)
                let start = position
                while position < end, letter(input[position]) { position += 1 }
                let tag = String(String.UnicodeScalarView(input[start..<position])).lowercased()
                if tag == "script" || tag == "style" {
                    if closing, suppressed == tag { suppressed = nil }
                    else if !closing, suppressed == nil { suppressed = tag }
                } else if suppressed == nil, ["br", "p", "div", "li", "hr", "tr", "h1", "h2"].contains(tag) {
                    output.append("\n")
                }
                index = end + 1
            } else {
                if suppressed == nil { output.append(input[index]) }
                index += 1
            }
        }
        return String(output)
    }
}
