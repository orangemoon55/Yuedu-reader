// Stand-ins for external models/artwork/checksum ONLY. The actual production
// aggregation declarations are inserted at the marker by the Python runner.
// This fixture does not execute SwiftUI, image loading, or cryptographic code.
import Foundation
public struct Episode: Sendable { let address: String }
public struct Site: Sendable { let id: String }
public struct Video: Sendable {
    let id: String
    var name: String = "同名作品"
    var poster: URL? = nil
    var posterHeaders: [String: String] = [:]
    var year: String? = nil
    var category: String? = nil
    var remarks: String = ""
    var episodes: [Episode] = []
    var action: String? = nil
    var isFolder = false
}
public struct SearchVideoResult: Sendable {
    let id: String
    let video: Video
    let site: Site
}
enum PluginChecksum {
    static func sha256(_ data: Data) -> String { data.base64EncodedString() }
}
enum PosterPresentation {
    static func imageURL(_ value: URL?, excluding: [String]) -> URL? { value }
}
// PRODUCTION_DECLARATIONS

func make(_ id: String, year: String? = nil, category: String? = nil, season: String = "",
          poster: Bool = false, action: String? = nil, folder: Bool = false) -> SearchVideoResult {
    var video = Video(id: id)
    video.year = year; video.category = category; video.remarks = season
    video.action = action; video.isFolder = folder
    if poster {
        video.poster = URL(string: "https://example.invalid/poster.jpg")
        video.posterHeaders = ["Referer": "fixture-origin"]
    }
    return SearchVideoResult(id: id, video: video, site: Site(id: id))
}
func permutations<T>(_ values: [T]) -> [[T]] {
    if values.isEmpty { return [[]] }
    return values.indices.flatMap { index in
        var rest = values
        let head = rest.remove(at: index)
        return permutations(rest).map { [head] + $0 }
    }
}
func partition(_ items: [SearchVideoResult]) -> Set<Set<String>> {
    Set(FilmSearchAggregation.groups(items).map { Set($0.resources.map(\.id)) })
}

let a = make("A", year: "2020")
let b = make("B", category: "series", season: "S1")
let c = make("C", year: "2021", category: "series", season: "S1")
for ordering in permutations([a, b, c]) {
    precondition(partition(ordering) == Set([Set(["A"]), Set(["B", "C"])]), "unknown evidence bridged conflicting years")
}
let otherYear = make("Y", year: "2021")
let unknown = make("U")
for ordering in permutations([a, otherYear, unknown]) {
    precondition(partition(ordering).count == 3, "ambiguous unknown must stay separate")
}
let film = make("film", year: "2020", category: "movie")
let series = make("series", year: "2020", category: "series")
precondition(partition([film, series, a]).count == 3, "ambiguous media type")
let s1 = make("s1", year: "2020", category: "series", season: "S1")
let s2 = make("s2", year: "2020", category: "series", season: "S2")
precondition(partition([s1, s2, series]).count == 3, "ambiguous season")
let full = make("full", year: "2020", category: "movie", season: "S1")
for ordering in permutations([a, film, full]) {
    precondition(partition(ordering) == Set([Set(["A", "film", "full"])]), "unique refinement should merge")
}
let artwork = make("poster", year: "2020", poster: true)
let group = FilmSearchAggregation.groups([a, artwork])[0]
precondition(group.representative.id == "poster")
precondition(group.video.posterHeaders["Referer"] == "fixture-origin")
precondition(FilmSearchAggregation.groups([a, a]).count == 1)
precondition(FilmSearchAggregation.groups([make("action1", action: "login"), make("action2", action: "login")]).count == 2)
precondition(FilmSearchAggregation.groups([make("folder1", folder: true), make("folder2", folder: true)]).count == 2)
print("PASS: production aggregation with model/artwork/checksum mocks; not an iOS target build")
