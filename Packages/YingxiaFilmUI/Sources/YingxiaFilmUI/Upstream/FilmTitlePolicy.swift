import Foundation

/// Exact title, not fuzzy matching. A remake, season and subtitle are distinct.
enum FilmTitlePolicy {
    static func normalized(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    static func accepts(_ title: String, year: Int?, kind: String?, id: Int,
                        name: String, original: String, candidateYear: Int?, candidateKind: String) -> Bool {
        guard id > 0, year == nil || candidateYear == year, kind == nil || kind == candidateKind else { return false }
        let wanted = normalized(title)
        return !wanted.isEmpty && (normalized(name) == wanted || normalized(original) == wanted)
    }
    static func allowsLibrary(term: String, confirmed: String, approved: Bool) -> Bool {
        approved && !term.isEmpty && term == confirmed
    }
}
