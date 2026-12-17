import Foundation

// Compiled with REAL LocalDetailEpisodeNumbers, merge helper, extracted SearchGroup,
// and real catalog value declarations. Runtime guards are extracted from the views.
// No SwiftUI, dependency resolution, fake Swift interpreter, network, or installation.
struct MappingCase: Decodable {
    let name: String
    let names: [String]
    let season: Int
    let counts: [String: String]
    let absolute: Bool
    let offset: String
    let expected: [String?]
}
struct RuntimeCase: Decodable {
    let value: String
    let truncated: String?
    let rounded: String?
}
struct RawItem: Decodable { let id: Int; let mediaType: TMDBMatch.MediaType; let name: String }
struct RawPerson: Decodable { let id: Int; let name: String }
struct RawPage: Decodable {
    let items: [RawItem]
    let people: [RawPerson]
    let page: Int
    let totalPages: Int
    var value: TMDBCatalog.SearchPage {
        .init(items: items.map { .init(id: $0.id, mediaType: $0.mediaType, name: $0.name, originalName: "", year: nil,
                                      overview: "", poster: nil, backdrop: nil, rating: nil, genreIDs: []) },
              people: people.map { .init(id: $0.id, name: $0.name, profile: nil, department: nil, works: []) },
              keywords: [], page: page, totalPages: totalPages)
    }
}
struct Cases: Decodable {
    let mapping: [MappingCase]
    let runtime: [RuntimeCase]
    let firstPage: RawPage
    let nextPage: RawPage
    let expectedFirstItemKeys: [String]
    let expectedMergedItemKeys: [String]
    let expectedFirstPeople: [Int]
    let expectedMergedPeople: [Int]
}
func integer(_ value: String) -> Int {
    switch value {
    case "max": return Int.max
    case "maxMinusOne": return Int.max - 1
    case "min": return Int.min
    default: return Int(value)!
    }
}
func runtime(_ value: String) -> Double {
    switch value {
    case "nan": return .nan
    case "infinity": return .infinity
    case "-infinity": return -.infinity
    case "intMaxRounded": return Double(Int.max)
    case "intMaxNextDown": return Double(Int.max).nextDown
    default: return Double(value)!
    }
}
@main struct FilmMetadataSafetyFixture {
    static func main() throws {
        precondition(MemoryLayout<Int>.size == 8, "Fixtures target iOS 64-bit Int")
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let cases = try JSONDecoder().decode(Cases.self, from: data)
        for test in cases.mapping {
            let counts = test.counts.reduce(into: [Int: Int]()) { result, entry in
                result[integer(entry.key)] = integer(entry.value)
            }
            let actual = LocalDetailEpisodeNumbers.mappedNumbers(test.names, season: test.season, seasonCounts: counts,
                                                                absolute: test.absolute, offset: integer(test.offset))
            precondition(actual == test.expected.map { $0.map(integer) }, "mapping failed: \(test.name): \(actual)")
            precondition(actual.count == test.names.count, "mapping shape changed")
        }
        for test in cases.runtime {
            let value = runtime(test.value)
            let truncated = test.truncated.map(integer), rounded = test.rounded.map(integer)
            precondition(localEpisodeMinutes(value) == truncated, "local runtime failed: \(test.value)")
            precondition(tmdbEpisodeMinutes(value) == truncated, "TMDB episode runtime failed: \(test.value)")
            precondition(tmdbFactsMinutes(value) == rounded, "facts rounding failed: \(test.value)")
        }
        var group = DiscoverSearchGroup()
        group.merge(cases.firstPage.value)
        precondition(group.items.map(\.key) == cases.expectedFirstItemKeys, "first-page item identities")
        precondition(group.people.map(\.id) == cases.expectedFirstPeople, "first-page people identities")
        precondition(group.items[0].name == "same-title" && group.people[0].name == "first-person", "first occurrence wins")
        precondition(group.page == 1 && group.totalPages == 3 && group.hasMore, "first-page paging state")
        group.loadingMore = true; group.failedMore = true
        group.merge(cases.nextPage.value)
        precondition(group.items.map(\.key) == cases.expectedMergedItemKeys, "pagination item identities")
        precondition(group.people.map(\.id) == cases.expectedMergedPeople, "pagination people identities")
        precondition(group.items[0].name == "same-title" && group.items.last?.name == "next-first", "pagination preserves first payload")
        precondition(group.people[1].name == "first-person" && group.people.last?.name == "next-person", "people preserve first payload")
        precondition(group.page == 2 && group.totalPages == 3 && !group.loadingMore && !group.failedMore, "pagination state")
        let stableItems = group.items, stablePeople = group.people
        group.merge(cases.nextPage.value)
        precondition(group.items == stableItems && group.people == stablePeople, "merge idempotence")
        // Repair duplicates even if an existing group predates the boundary normalization.
        group.items = cases.firstPage.value.items; group.people = cases.firstPage.value.people
        group.merge(cases.nextPage.value)
        precondition(group.items.map(\.key) == cases.expectedMergedItemKeys && group.people.map(\.id) == cases.expectedMergedPeople)
        var empty = DiscoverSearchGroup()
        empty.merge(.init(items: [], people: [], keywords: [], page: 1, totalPages: 1))
        precondition(empty.count == 0 && !empty.hasMore)
        print("PASS: \(cases.mapping.count) real episode mappings, \(cases.runtime.count) runtime cases x 3 production guards, first page/pagination identity and state")
    }
}
