import Foundation

/// Compile together with the production Foundation-only helper (see Python runner).
/// No copied parser, app dependencies, network, or test-only replacement implementation.
@main
struct LocalCatalogPresentationFixtures {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }
    static func sendable<T: Sendable>(_: T) {}
    static func bounded(_ source: LocalCatalogSourceMetadata) {
        expect(source.title.utf16.count <= 256, "title bound")
        expect(source.overview.utf16.count <= 4096, "overview bound")
        for (value, limit) in [(source.year, 32), (source.area, 80), (source.type, 80), (source.remarks, 80),
                               (source.director, 1024), (source.actor, 2048)] {
            expect((value?.utf16.count ?? 0) <= limit, "field bound")
        }
    }

    static func main() async {
        let empty = LocalCatalogSourceMetadata()
        expect(empty.overview.isEmpty && empty.year == nil && empty.actor == nil && !empty.isTruncated, "empty")
        let ordinary = LocalCatalogSourceMetadata(name: "太阳与月亮", synopsis: "<p>第一段&amp;nbsp;故事。</p><p>第二段<br />继续。</p>",
            year: "年份：2026", area: "制片国家／地区：中国大陆", category: "类型：剧情 / 悬疑", remarks: "备注：更新至第8集",
            director: "导演：张三 / 李四", actor: "主演：王五、赵六，Alice Smith / 周七")
        expect(ordinary.title == "太阳与月亮", "Chinese title")
        expect(ordinary.year == "2026" && ordinary.area == "中国大陆" && ordinary.type == "剧情 / 悬疑", "Chinese labels")
        expect(ordinary.remarks == "更新至第8集", "remarks")
        expect(ordinary.director == "张三 / 李四" && ordinary.actor == "王五、赵六，Alice Smith / 周七", "normal credits")
        expect(ordinary.overview.contains("第一段 故事。") && ordinary.overview.contains("第二段\n继续。"), "HTML paragraphs and entities")
        expect(!ordinary.overview.contains("<p>") && !ordinary.isTruncated, "normal text preserved")
        bounded(ordinary)

        let entities = LocalCatalogSourceMetadata(synopsis: "&amp;lt;p&amp;gt;中文&#x1F600;&#20013;&amp;lt;/p&amp;gt; <3 &unknown;")
        expect(entities.overview == "中文😀中\n <3 &unknown;".replacingOccurrences(of: "\n ", with: "\n"), "triple escaped HTML, numeric, literal angle and unknown entity")
        let controls = LocalCatalogSourceMetadata(synopsis: "  第一段\t  中\r\n第二段\u{0}结束  ")
        expect(controls.overview == "第一段 中\n\n第二段结束", "whitespace and controls")
        let newlineCredits = LocalCatalogSourceMetadata(actor: "演员：张三\n李四\n王五")
        expect(newlineCredits.actor == "张三 / 李四 / 王五", "multiline credits")
        let pasted = LocalCatalogSourceMetadata(synopsis: "正常剧情", director: "导演：张三 主演：李四 类型：剧情")
        expect(pasted.director == "张三", "pasted block first field")
        expect(pasted.overview.contains("主演：李四\n类型：剧情"), "pasted remainder in bounded overview")
        expect(!pasted.isTruncated, "pasted block is not lost")
        let repeated = LocalCatalogSourceMetadata(synopsis: "导演：张三\n主演：李四", director: "导演：张三 主演：李四")
        expect(repeated.overview == "导演：张三\n主演：李四", "do not append duplicate block")

        let exact = LocalCatalogSourceMetadata(synopsis: String(repeating: "中", count: 4096))
        expect(exact.overview.utf16.count == 4096 && !exact.isTruncated, "exact display bound")
        let over = LocalCatalogSourceMetadata(synopsis: String(repeating: "中", count: 4097))
        expect(over.isTruncated && over.overview.hasSuffix(LocalCatalogPresentationLimits.truncation), "visible display truncation")
        bounded(over)
        let raw = LocalCatalogBoundedText.normalized(String(repeating: "中", count: 32768) + "不可见尾部")
        expect(raw.truncated && raw.text.utf16.count == 32768 && !raw.text.contains("不可见尾部"), "raw bound before normalization")
        let beforeHTML = LocalCatalogSourceMetadata(synopsis: String(repeating: " ", count: 32768) + "<p>不可读尾部</p>")
        expect(beforeHTML.isTruncated && !beforeHTML.overview.contains("不可读尾部"), "cut before whitespace/HTML")
        let longFields = LocalCatalogSourceMetadata(name: String(repeating: "名", count: 10000), synopsis: "剧情",
            year: String(repeating: "年", count: 33), area: String(repeating: "区", count: 81), category: String(repeating: "类", count: 81),
            remarks: String(repeating: "更", count: 81), director: String(repeating: "长", count: 100000), actor: String(repeating: "演", count: 100000))
        expect(longFields.year == nil && longFields.area == nil && longFields.type == nil && longFields.remarks == nil, "oversized pill hidden")
        expect(longFields.director == nil && longFields.actor == nil && longFields.isTruncated, "oversized credit hidden")
        expect(longFields.overview.hasSuffix(LocalCatalogPresentationLimits.truncation), "overflow append remains bounded and visible")
        bounded(longFields)
        let person = LocalCatalogSourceMetadata(actor: String(repeating: "张", count: 97))
        expect(person.actor == nil && person.overview.contains("主演："), "per-person bound")
        let manyPeople = LocalCatalogSourceMetadata(actor: Array(repeating: "张三", count: 32).joined(separator: " / "))
        expect(manyPeople.actor != nil, "ordinary credit list retained")

        // A million combining marks is one Character. Character-prefixing alone is not a security bound.
        let combining = LocalCatalogSourceMetadata(synopsis: "a" + String(repeating: "\u{0301}", count: 1000000))
        expect(combining.isTruncated, "pathological grapheme clipped")
        bounded(combining)
        let surrogate = LocalCatalogBoundedText.cut(String(repeating: "a", count: 32767) + "😀tail", limit: 32768)
        expect(surrogate.truncated && surrogate.text.utf16.count == 32767 && !surrogate.text.contains("�"), "surrogate boundary")
        let malformed = LocalCatalogSourceMetadata(synopsis: String(repeating: "<", count: 1000000))
        bounded(malformed)
        expect(malformed.isTruncated, "malformed HTML bounded without backtracking")
        let hidden = LocalCatalogSourceMetadata(synopsis: "<style>p { color: red }</style><script>alert(1)</script><p>故事</p>")
        expect(hidden.overview == "故事", "hidden script/style not rendered")
        let quoted = LocalCatalogSourceMetadata(synopsis: "<p title=\"a > b\">普通中文 <b>加粗</b></p>")
        expect(quoted.overview == "普通中文 加粗", "quoted HTML attributes")

        let rawVideo = fixtureVideo()
        let bridged = LocalCatalogDetailPresentation(video: rawVideo)
        expect(bridged.title == "桥接标题" && bridged.metadata.year == "2026" && bridged.metadata.actor == "甲 / 乙", "actual Video adapter")
        expect(bridged.boundedSynopsis == "桥接剧情" && rawVideo.synopsis == "<p>桥接剧情</p>", "raw Video never mutated")
        let detail = TMDBMatch.Details(name: "匹配标题", originalName: "Matched", overview: "<p>匹配剧情</p>")
        expect(bridged.merging(details: detail).boundedSynopsis == "匹配剧情", "actual TMDB adapter")
        expect(bridged.merging(details: nil).boundedSynopsis == bridged.boundedSynopsis, "TMDB nil adapter")

        let source = LocalCatalogDetailPresentation(metadata: ordinary)
        sendable(source); sendable(ordinary)
        expect(source.metadata == ordinary && source.boundedSynopsis == ordinary.overview, "cache contract")
        let same = source.merging(overview: ordinary.overview)
        expect(same.sourceSynopsis.isEmpty, "same source/TMDB synopsis dedup")
        let matched = source.merging(matchedTitle: "匹配名", originalTitle: "Original Name", overview: "<p>TMDB 简介</p>" + String(repeating: "中", count: 100000))
        sendable(matched)
        expect(matched.title == "匹配名" && matched.originalTitle == "Original Name", "bounded matched names")
        expect(matched.boundedSynopsis.utf16.count <= 4096 && matched.isTruncated, "TMDB synopsis bound")
        expect(matched.sourceSynopsis == ordinary.overview, "independent bounded source synopsis")
        let fallback = source.merging(overview: "<p> </p>")
        expect(fallback.boundedSynopsis == source.boundedSynopsis && fallback.sourceSynopsis.isEmpty, "blank TMDB fallback")
        let detached = await Task.detached(priority: .utility) {
            LocalCatalogDetailPresentation(metadata: LocalCatalogSourceMetadata(name: "离线程", synopsis: "<p>剧情</p>", actor: "甲 / 乙"))
        }.value
        expect(detached.boundedSynopsis == "剧情" && detached.metadata.actor == "甲 / 乙", "Sendable detached transfer")

        let invalidRuntimes: [Double?] = [nil, .nan, .infinity, -.infinity, -1, 0, 1e30, -1e30, Double.greatestFiniteMagnitude, Double(Int.max)]
        for runtime in invalidRuntimes {
            expect(LocalCatalogBoundedText.runtimeMinutes(runtime) == nil, "invalid/out-of-range runtime")
        }
        expect(LocalCatalogBoundedText.runtimeMinutes(42.9) == 42, "runtime rounds toward zero")
        expect(LocalCatalogBoundedText.runtimeMinutes(1) == 1, "runtime normal")
        expect(LocalCatalogBoundedText.runtimeMinutes(0.5) == 0, "positive fractional runtime matches previous Int behavior")
        if let largest = Int(exactly: Double(Int.max).nextDown) {
            expect(LocalCatalogBoundedText.runtimeMinutes(Double(Int.max).nextDown) == largest, "largest representable safe runtime")
        }
        print("PASS: LocalCatalog presentation Swift fixtures (normal/HTML/credits/raw/display/Unicode/TMDB/Sendable/runtime)")
    }
}
