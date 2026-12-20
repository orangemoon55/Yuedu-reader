import Foundation

@main struct RexSearchPolicyFixture {
    static func main() {
        typealias Policy = LocalCatalogSearchPolicy
        precondition(Policy.keyword("  嫁金钗\n") == "嫁金钗")
        precondition(Policy.keyword(String(repeating: "书", count: 120)).count == 100)
        precondition(Policy.isLanding(keyword: "", hasFilters: false))
        precondition(!Policy.isLanding(keyword: "", hasFilters: true))
        precondition(!Policy.isLanding(keyword: "片名", hasFilters: false))
        precondition(Policy.remembering(" rex ", in: ["REX", "书"]) == ["rex", "书"])
        precondition(Policy.remembering("  ", in: ["书"]) == ["书"])
        precondition(Policy.remembering("new", in: (0..<20).map(String.init)).count == 12)
        struct Item { let key: String; let title: String }
        let old = [Item(key: "movie:7", title: "first"), Item(key: "tv:7", title: "series"), Item(key: "movie:7", title: "duplicate")]
        precondition(Policy.recent(old, by: \.key).map(\.title) == ["first", "series"])
        let updated = Policy.remembering(Item(key: "movie:7", title: "new"), in: old, by: \.key)
        precondition(updated.map(\.title) == ["new", "series"])
        precondition(Policy.rating(nil) == nil)
        precondition(Policy.rating(.nan) == nil)
        precondition(Policy.rating(.infinity) == nil)
        precondition(Policy.rating(-1) == nil && Policy.rating(11) == nil)
        precondition(Policy.rating(0) == 0 && Policy.rating(10) == 10)
        precondition(Policy.rating(7.163) == 7.163)
        precondition(Policy.date("2024-02-29", year: 2024) == "2024-02-29")
        precondition(Policy.date("2023-02-29", year: 2023) == "2023")
        precondition(Policy.date("2024-13-01", year: nil) == nil)
        precondition(Policy.date("2024-2-01", year: 2024) == "2024")
        precondition(Policy.date(nil, year: nil) == nil)
        print("PASS: real search policy, IME-independent normalization, split histories, identity, dates, ratings")
    }
}
