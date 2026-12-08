// SPDX-License-Identifier: GPL-3.0-only
// Public synthetic media fixtures only. No provider or media network traffic.
import XCTest
@testable import IDJShortDrama

@MainActor
final class SDMediaLoaderTests: XCTestCase {
    private func fixture(_ text: String) throws -> Data {
        let d = try XCTUnwrap(text.data(using: .utf8))
        XCTAssertLessThanOrEqual(d.count, 1 << 20)
        return d
    }

    func testRewritesAllMasterAndMediaPlaylistURIFormsToLocalScheme() throws {
        let base = URL(string: "https://media.example.com/hls/master.m3u8")!
        let source = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=120000
        child/index.m3u8
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="English",URI="audio/en.m3u8"
        """
        var mapped: [(URL, SDMediaReferenceKind)] = []
        let output = try SDHLSManifest.rewrite(fixture(source), baseURL: base) { url, kind in
            mapped.append((url, kind))
            return URL(string: "readccsd://session/\(mapped.count).m3u8")!
        }
        let text = try XCTUnwrap(String(data: output, encoding: .utf8))
        XCTAssertTrue(text.contains("readccsd://session/1.m3u8"))
        XCTAssertTrue(text.contains("URI=\"readccsd://session/2.m3u8\""))
        XCTAssertEqual(mapped.map(\.0.absoluteString), [
            "https://media.example.com/hls/child/index.m3u8",
            "https://media.example.com/hls/audio/en.m3u8"
        ])
        XCTAssertEqual(mapped.map(\.1), [.playlist, .playlist])
    }

    func testRewritesAES128KeyMapAndByteRange() throws {
        let base = URL(string: "https://media.example.com/a/index.m3u8")!
        let source = """
        #EXTM3U
        #EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x1
        #EXT-X-MAP:URI="init.mp4",BYTERANGE="720@0"
        #EXT-X-BYTERANGE:1024@720
        seg.mp4
        #EXT-X-ENDLIST
        """
        var kinds: [SDMediaReferenceKind] = []
        let out = try SDHLSManifest.rewrite(fixture(source), baseURL: base) { _, kind in
            kinds.append(kind); return URL(string: "readccsd://session/\(kinds.count).bin")!
        }
        let text = try XCTUnwrap(String(data: out, encoding: .utf8))
        XCTAssertTrue(text.contains("URI=\"readccsd://session/1.bin\""))
        XCTAssertTrue(text.contains("URI=\"readccsd://session/2.bin\""))
        XCTAssertTrue(text.contains("readccsd://session/3.bin"))
        XCTAssertEqual(kinds, [.key, .bytes, .bytes])
    }

    func testRejectsDRMUnknownURIAndDangerousSchemes() throws {
        let base = URL(string: "https://media.example.com/a.m3u8")!
        for source in [
            "#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"key\"\n",
            "#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=AES-128,KEYFORMAT=\"com.example\",URI=\"key\"\n",
            "#EXTM3U\n#EXT-X-SESSION-DATA:DATA-ID=\"x\",URI=\"tel:123\"\n",
            "#EXTM3U\n#EXT-X-UNKNOWN:URI=\"https://outside.example/a\"\n",
            "#EXTM3U\n#EXT-X-PART:DURATION=1,URI=\"part.m4s\"\n"
        ] {
            XCTAssertThrowsError(try SDHLSManifest.rewrite(fixture(source), baseURL: base) { url, _ in url })
        }
    }

    func testContentRangeMustMatchExactRequestedInterval() throws {
        let data = Data(repeating: 1, count: 10)
        let wanted = Int64(20)..<Int64(30)
        let correct = SDMediaResource(status: 206,
            finalURL: URL(string: "https://media.example.com/a")!,
            headers: ["content-range": "bytes 20-29/100"], data: data)
        XCTAssertEqual(try SDMediaBytes.total(correct, requested: wanted), 100)
        let outside = SDMediaResource(status: 206, finalURL: correct.finalURL,
            headers: ["content-range": "bytes 19-28/100"], data: data)
        XCTAssertThrowsError(try SDMediaBytes.total(outside, requested: wanted))
        let truncated = SDMediaResource(status: 206, finalURL: correct.finalURL,
            headers: ["content-range": "bytes 20-25/100"], data: data)
        XCTAssertThrowsError(try SDMediaBytes.total(truncated, requested: wanted))
    }

    func testRangeChunksStayWithinTheCoreFourMiBBound() throws {
        let first = try SDMediaBytes.interval(offset: 0, length: 10 << 20)
        XCTAssertEqual(first, Int64(0)..<Int64(1 << 20))
        let later = try SDMediaBytes.interval(offset: Int64(1 << 20), length: 9 << 20)
        XCTAssertEqual(later, Int64(1 << 20)..<Int64(2 << 20))
        XCTAssertThrowsError(try SDMediaBytes.interval(offset: Int64.max - 1, length: 8))
        XCTAssertThrowsError(try SDMediaBytes.interval(offset: -1, length: 8))
    }

    func testManifestBoundsAndUnknownExternalResourceFailClosed() throws {
        let base = URL(string: "https://media.example.com/a.m3u8")!
        XCTAssertThrowsError(try SDHLSManifest.rewrite(
            Data(repeating: 65, count: (1 << 20) + 1), baseURL: base) { url, _ in url })
        let unknown = "#EXTM3U\n#EXT-X-UNKNOWN:URL=\"https://media.example.com/a\"\n"
        XCTAssertThrowsError(try SDHLSManifest.rewrite(fixture(unknown), baseURL: base) { url, _ in url })
    }
}
