import Foundation

// Only input models are adapters; the production classifier/index is inserted
// verbatim below. This fixture does not instantiate a player or make requests.
public struct Episode: Equatable, Sendable {
    public var flag: String
    public var name: String
    public var address: String = ""
}
public struct Video: Equatable, Sendable {
    public var name: String
    public var remarks: String = ""
    public var episodes: [Episode] = []
}

// PRODUCTION_DECLARATIONS

var checks = 0
@MainActor
func expect(_ actual: [FilmResourceResolution], _ wanted: [FilmResourceResolution], _ message: String) {
    checks += 1
    precondition(actual == wanted, "\(message): \(actual) != \(wanted)")
}
func classify(_ name: String, remarks: String = "", episodes: [Episode] = []) -> [FilmResourceResolution] {
    FilmResourceResolution.categories(for: Video(name: name, remarks: remarks, episodes: episodes))
}
expect(classify("作品.2160p.WEB-DL"), [.uhd4K], "2160p")
expect(classify("作品【4K】"), [.uhd4K], "standalone 4K")
expect(classify("作品 3840 × 2160"), [.uhd4K], "explicit raster")
expect(classify("作品 4096x2160"), [.uhd4K], "cinema raster")
expect(classify("作品 １０８０Ｐ"), [.fullHD], "width normalization")
expect(classify("作品.1080p.WEB-DL"), [.fullHD], "1080p")
expect(classify("作品 1920x1080"), [.fullHD], "1080 raster")
expect(classify("作品【720P】"), [.hd720], "720p")
expect(classify("作品 1280x720"), [.hd720], "720 raster")
expect(classify("作品 8K"), [.other], "8K is not silently downlabelled")
expect(classify("作品 1440p"), [.other], "2K")
expect(classify("作品 480p"), [.other], "SD")
for label in ["蓝光原画", "超高清", "高清", "HDR", "Dolby Vision", "2160", "1080", "720", "abc4k", "id1080p9", "1720p", "2160people", "4kids", "片名"] {
    expect(classify(label), [.unconfirmed], "not a resolution: \(label)")
}
expect(classify("作品 4K", remarks: "已更新1080P"), [.fullHD], "remark before title")
expect(classify("作品4K", remarks: "HDR", episodes: [.init(flag: "4K", name: "第1集.1080p")]), [.fullHD], "file before line and title")
expect(classify("作品", episodes: [.init(flag: "1080P", name: "第1集")]), [.fullHD], "line before fallback")
expect(classify("作品", episodes: [.init(flag: "", name: "第1集.2160p"), .init(flag: "", name: "第1集.720p")]), [.uhd4K, .hd720], "multi variant")
expect(classify("作品", episodes: [.init(flag: "", name: "第1集.2160p"), .init(flag: "", name: "第2集")]), [.uhd4K, .unconfirmed], "unknown variant stays visible")
expect(classify("作品", episodes: [.init(flag: "", name: "第1集", address: "https://example.invalid/2160p?token=4K")]), [.unconfirmed], "addresses never inspected")
expect(classify(String(repeating: "a", count: 600) + " 4K"), [.unconfirmed], "bounded display label")
var longList = Array(repeating: Episode(flag: "", name: "第1集.1080p"), count: 256)
longList.append(Episode(flag: "", name: "第257集.2160p"))
expect(classify("作品", episodes: longList), [.fullHD, .unconfirmed], "bounded list does not assert unseen resolution")

let inputs: [FilmResolutionIndex.Input] = [
    .init(id: "A#1", sourceID: "A", video: Video(name: "作品2160p")),
    .init(id: "B#1", sourceID: "B", video: Video(name: "作品2160p")),
    .init(id: "A#2", sourceID: "A", video: Video(name: "作品", episodes: [.init(flag: "1080P", name: "第1集"), .init(flag: "720P", name: "第1集")]))
]
let index = FilmResolutionIndex.build(inputs + [inputs[0]])
checks += 1; precondition(index.count(in: .all) == 3, "source-scoped distinct IDs, duplicate exact ID ignored")
checks += 1; precondition(index.sourceCount(in: .all) == 2)
checks += 1; precondition(index.resourceIDs[.all] == ["A#1", "B#1", "A#2"], "provider order stable")
checks += 1; precondition(index.count(in: .uhd4K) == 2)
checks += 1; precondition(index.count(in: .fullHD) == 1 && index.count(in: .hd720) == 1)
checks += 1; precondition(index.available == [.all, .uhd4K, .fullHD, .hd720])
checks += 1; precondition(index.visibleIDs(in: .fullHD) == ["A#2"])
checks += 1; precondition(FilmResolutionIndex.build([]).available == [.all])
checks += 1; precondition(inputs[0].id == "A#1" && inputs[0].video.name == "作品2160p", "input identity unchanged")
print("PASS: \(checks) production resolution/index checks; not a playback/device test")
