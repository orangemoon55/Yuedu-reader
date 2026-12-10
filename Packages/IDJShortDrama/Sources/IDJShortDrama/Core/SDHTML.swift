// SPDX-License-Identifier: GPL-3.0-only
// Bounded video HTML helpers adapted from iDuanJu STV/Providers/Common/HTMLScrape.swift.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

enum SDHTML {
    static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard text.utf8.count <= 2 << 20, let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).prefix(500).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }
    static func first(_ pattern: String, _ text: String) -> String? { matches(pattern, text).first.flatMap { $0.count > 1 ? $0[1] : $0[0] } }
    static func attr(_ block: String, names: [String]) -> String {
        for name in names { if let value = first("\\b" + NSRegularExpression.escapedPattern(for: name) + "\\s*=\\s*[\"']([^\"']+)[\"']", block) { return unescape(value) } }; return ""
    }
    static func unescape(_ input: String) -> String {
        var text = input
        for (a, b) in ["&amp;":"&", "&lt;":"<", "&gt;":">", "&quot;":"\"", "&#39;":"'", "&apos;":"'", "&nbsp;":" ", "&#x2F;":"/"] { text = text.replacingOccurrences(of: a, with: b) }
        return text
    }
    static func clean(_ input: String) -> String {
        unescape(input.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func episode(_ text: String) -> Int { Int(first("(?:第\\s*|episode\\s*|ep\\s*#?)([0-9]+)", text) ?? "") ?? Int.max }
}
