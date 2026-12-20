import Foundation

/// Value-only rules shared by the catalog view, its storage model and fixtures.
/// These rules do not invent catalog data or change playback source selection.
enum LocalCatalogSearchPolicy {
    static let keywordLimit = 100
    static let recentLimit = 12

    static func keyword(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(keywordLimit))
    }

    static func isLanding(keyword: String, hasFilters: Bool) -> Bool {
        keyword.isEmpty && !hasFilters
    }

    static func remembering(_ value: String, in history: [String]) -> [String] {
        let value = keyword(value)
        guard !value.isEmpty else { return history }
        return Array(([value] + history.filter { $0.caseInsensitiveCompare(value) != .orderedSame }).prefix(recentLimit))
    }

    static func recent<Element, ID: Hashable>(_ values: [Element], by key: KeyPath<Element, ID>) -> [Element] {
        var seen = Set<ID>()
        return Array(values.filter { seen.insert($0[keyPath: key]).inserted }.prefix(recentLimit))
    }

    static func remembering<Element, ID: Hashable>(_ value: Element, in values: [Element], by key: KeyPath<Element, ID>) -> [Element] {
        recent([value] + values, by: key)
    }

    static func rating(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (0...10).contains(value) else { return nil }
        return value
    }

    /// Only display a complete date when the provider actually returned one.
    static func date(_ value: String?, year: Int?) -> String? {
        if let value, value.utf8.count == 10 {
            let parts = value.split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
               value.utf8.allSatisfy({ (48...57).contains($0) || $0 == 45 }),
               let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) {
                let calendar = Calendar(identifier: .gregorian)
                let components = DateComponents(year: y, month: m, day: d)
                if y > 0, let date = calendar.date(from: components) {
                    let actual = calendar.dateComponents([.year, .month, .day], from: date)
                    if actual.year == y, actual.month == m, actual.day == d { return value }
                }
            }
        }
        return year.map(String.init)
    }
}
