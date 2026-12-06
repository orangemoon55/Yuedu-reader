import Foundation
import XCTest
@testable import YingxiaMusic

/// SOURCE PROVIDED ONLY: run with the Apple SDK test target, not a Python substitute.
final class YingxiaWAVHeaderTests: XCTestCase {
    private func wave(tag: UInt16 = 1, channels: UInt16 = 1,
                      depth: UInt16 = 16, fmtSize: UInt32 = 16,
                      byteRateOverride: UInt32? = nil) -> Data {
        let rate: UInt32 = 8_000
        let alignment = channels * depth / 8
        let byteRate = byteRateOverride ?? rate * UInt32(alignment)
        var b = [UInt8]("RIFF".utf8)
        func u16(_ n: UInt16) { b += [UInt8(truncatingIfNeeded: n), UInt8(truncatingIfNeeded: n >> 8)] }
        func u32(_ n: UInt32) { for shift in stride(from: 0, to: 32, by: 8) { b.append(UInt8(truncatingIfNeeded: n >> shift)) } }
        u32(3_200_036); b += Array("WAVEfmt ".utf8); u32(fmtSize)
        u16(tag); u16(channels); u32(rate); u32(byteRate); u16(alignment); u16(depth)
        b += Array("data".utf8); u32(3_200_000)
        return Data(b)
    }

    func testPCMIsMeasuredRatherThanClaimed() throws {
        let result = try XCTUnwrap(MusicProber.sniff(wave(), totalLength: 3_200_044))
        XCTAssertEqual(result.format.codec, .wav)
        XCTAssertTrue(result.format.isLossless)
        XCTAssertEqual(try XCTUnwrap(result.duration), 200, accuracy: 0.001)
    }

    func testCompressedFloatAndUnverifiedExtensibleAreNotProvedLosslessByHeader() {
        for tag in [UInt16(2), 3, 6, 7, 0x55, 0xfffe] {
            XCTAssertNil(MusicProber.sniff(wave(tag: tag), totalLength: 3_200_044), "tag=\(tag)")
        }
    }

    func testMalformedPCMDoesNotAcquireLosslessEvidence() {
        for data in [wave(channels: 0), wave(depth: 7), wave(fmtSize: 12),
                     wave(fmtSize: 64), wave(byteRateOverride: 1)] {
            XCTAssertNil(MusicProber.sniff(data, totalLength: 3_200_044))
        }
    }
}
