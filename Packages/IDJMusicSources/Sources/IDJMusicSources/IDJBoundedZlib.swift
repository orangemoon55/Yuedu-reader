import Foundation
import zlib

// Retained Readcc/LX bounded bridge. See bundled third-party notices.
enum IDJBoundedZlib {
    static let maximumInputBytes = 256 * 1024
    static let maximumOutputBytes = 2 * 1024 * 1024
    static let maximumZlibSeconds: TimeInterval = 0.05
    static func zlib(data encoded: String, operation: String) -> String? {
        guard encoded.utf8.count <= ((maximumInputBytes + 2) / 3) * 4,
              let input = Data(base64Encoded: encoded), input.count <= maximumInputBytes else { return nil }
        #if canImport(zlib)
        let compress: Bool
        let windowBits: Int32
        switch operation {
        case "gzip": compress = true; windowBits = 31
        case "gunzip": compress = false; windowBits = 31
        case "deflate": compress = true; windowBits = 15
        case "inflate": compress = false; windowBits = 15
        case "deflateRaw": compress = true; windowBits = -15
        case "inflateRaw": compress = false; windowBits = -15
        default: return nil
        }
        guard compress || !input.isEmpty else { return nil }
        var stream = z_stream()
        let initialized = compress
            ? deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
            : inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initialized == Z_OK else { return nil }
        defer { if compress { _ = deflateEnd(&stream) } else { _ = inflateEnd(&stream) } }
        let deadline = ProcessInfo.processInfo.systemUptime + maximumZlibSeconds
        return input.withUnsafeBytes { bytes -> String? in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: bytes.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(bytes.count)
            var output = Data()
            var buffer = [UInt8](repeating: 0, count: 16384)
            while ProcessInfo.processInfo.systemUptime <= deadline {
                let previousInput = stream.avail_in
                let capacity = min(buffer.count, maximumOutputBytes - output.count + 1)
                let status = buffer.withUnsafeMutableBytes { destination -> Int32 in
                    stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(capacity)
                    return compress ? deflate(&stream, Z_FINISH) : inflate(&stream, Z_NO_FLUSH)
                }
                let produced = capacity - Int(stream.avail_out)
                guard produced <= maximumOutputBytes - output.count,
                      ProcessInfo.processInfo.systemUptime <= deadline else { return nil }
                output.append(contentsOf: buffer.prefix(produced))
                if status == Z_STREAM_END {
                    guard stream.avail_in == 0 else { return nil }
                    return output.base64EncodedString()
                }
                guard status == Z_OK, produced > 0 || stream.avail_in < previousInput else { return nil }
            }
            return nil
        }
        #else
        return nil
        #endif
    }

}
