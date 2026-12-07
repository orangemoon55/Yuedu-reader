import Foundation
#if canImport(zlib)
import zlib
#endif

/// Script-only wrapper. Shared media framing still rejects all compression and
/// redirects. No cookies/credentials are stored, replayed or sourced from app state.
enum CodaScriptHTTPResponse {
    static let encodedLimit = 2 * 1024 * 1024
    static let decodedLimit = 2 * 1024 * 1024

    static func parse(_ data: Data, headOnly: Bool = false, binary: Bool = false) throws -> [String: Any] {
        var stream = Stream(headOnly: headOnly, binary: binary)
        guard let result = try stream.append(data, endOfStream: true) else { throw CodaDeviceMediaError.unsafeMetadata }
        return result
    }

    /// Buffered script representation with incremental strict framing. A copy of
    /// the shared parser may be finalized only for a self-delimited response;
    /// close-delimited bodies still require actual EOF. All supplied bytes are
    /// parsed, including bytes after a boundary (which remain errors).
    struct Stream {
        private var parser: CodaHTTPResponseFraming
        private var pendingHead = Data()
        private var body = Data()
        private var received = 0
        private var coding = "identity"
        private var hasHead = false
        private var finished = false
        private let headOnly: Bool
        private let binary: Bool

        init(headOnly: Bool = false, binary: Bool = false) {
            self.headOnly = headOnly; self.binary = binary
            parser = CodaHTTPResponseFraming(bodyLimit: CodaScriptHTTPResponse.encodedLimit, headOnly: headOnly)
        }

        mutating func append(_ bytes: Data, endOfStream: Bool = false) throws -> [String: Any]? {
            guard !finished else {
                guard bytes.isEmpty else { throw CodaDeviceMediaError.unsafeMetadata }
                return nil
            }
            let limit = CodaScriptHTTPResponse.encodedLimit + CodaHTTPResponseFraming.headerLimit
            guard bytes.count <= limit - received else { throw CodaDeviceMediaError.unsafeMetadata }
            received += bytes.count
            let framed: Data
            if !hasHead {
                pendingHead.append(bytes)
                guard let boundary = pendingHead.range(of: Data("\r\n\r\n".utf8)) else {
                    guard !endOfStream, pendingHead.count <= CodaHTTPResponseFraming.headerLimit else { throw CodaDeviceMediaError.unsafeMetadata }
                    return nil
                }
                guard boundary.lowerBound <= CodaHTTPResponseFraming.headerLimit,
                      let rawHead = String(data: pendingHead[..<boundary.lowerBound], encoding: .ascii) else { throw CodaDeviceMediaError.unsafeMetadata }
                var lines = rawHead.components(separatedBy: "\r\n")
                var codingValues: [String] = []
                for index in lines.indices.dropFirst() {
                    guard let colon = lines[index].firstIndex(of: ":") else { continue }
                    let name = String(lines[index][..<colon]).lowercased()
                    if name == "content-encoding" {
                        codingValues.append(String(lines[index][lines[index].index(after: colon)...]).trimmingCharacters(in: CharacterSet(charactersIn: " \t")).lowercased())
                        lines[index] = "content-encoding: identity"
                    }
                }
                guard codingValues.count <= 1 else { throw CodaDeviceMediaError.unsafeMetadata }
                coding = codingValues.first ?? "identity"
                guard ["identity", "gzip", "x-gzip", "deflate"].contains(coding) else { throw CodaDeviceMediaError.unsafeMetadata }
                var normalized = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
                normalized.append(pendingHead[boundary.upperBound...])
                pendingHead.removeAll(); hasHead = true; framed = normalized
            } else { framed = bytes }
            // Avoid capturing mutating self while parser has exclusive access.
            var emitted = Data()
            try parser.append(framed, endOfStream: endOfStream, emit: { emitted.append($0) })
            body.append(emitted)
            guard let head = parser.head else { return nil }
            if !endOfStream {
                let selfDelimited = headOnly || head.status == 204 || head.headers["content-length"] != nil || head.headers["transfer-encoding"] != nil
                guard selfDelimited else { return nil }
                var terminal = parser
                do { try terminal.append(Data(), endOfStream: true, emit: { _ in }) }
                catch CodaHTTPResponseFraming.Failure.truncated { return nil }
                parser = terminal
            }
            guard parser.isComplete else { throw CodaDeviceMediaError.unsafeMetadata }
            let result = try CodaScriptHTTPResponse.representation(head: head, body: body, coding: coding, headOnly: headOnly, binary: binary)
            finished = true
            return result
        }
    }

    private static func representation(head: CodaHTTPResponseFraming.Head, body encodedBody: Data,
                                       coding: String, headOnly: Bool, binary: Bool) throws -> [String: Any] {
        var body = encodedBody
        var headers = head.headers
        headers.removeValue(forKey: "set-cookie")
        headers.removeValue(forKey: "authorization")
        headers.removeValue(forKey: "proxy-authenticate")
        if !headOnly && head.status != 204 && coding != "identity" {
            body = try decode(body, coding: coding)
            // Return representation metadata, not stale compressed-byte length.
            headers.removeValue(forKey: "content-encoding")
            headers.removeValue(forKey: "content-length")
        } else if coding != "identity" { headers["content-encoding"] = coding }
        var result: [String: Any] = ["statusCode": head.status, "status": head.status, "headers": headers]
        if binary { result["bodyBase64"] = body.base64EncodedString() }
        else {
            guard let text = String(data: body, encoding: .utf8) else { throw CodaDeviceMediaError.unsafeMetadata }
            result["body"] = text
        }
        return result
    }

    static func decode(_ data: Data, coding: String) throws -> Data {
        guard data.count <= encodedLimit else { throw CodaDeviceMediaError.unsafeMetadata }
        if coding == "identity" { return data }
        #if canImport(zlib)
        if coding == "gzip" || coding == "x-gzip" { return try inflateBounded(data, windowBits: 31) }
        if coding == "deflate" {
            // RFC deflate is zlib-wrapped, but legacy source servers also send
            // raw DEFLATE. Select once by the RFC1950 header; never retry a
            // corrupt/oversize zlib stream as raw data.
            let bytes = Array(data.prefix(2))
            let wrapped = bytes.count == 2 && bytes[0] & 15 == 8 && bytes[0] >> 4 <= 7 && (Int(bytes[0]) * 256 + Int(bytes[1])) % 31 == 0
            return try inflateBounded(data, windowBits: wrapped ? 15 : -15)
        }
        #endif
        throw CodaDeviceMediaError.unsafeMetadata
    }

    #if canImport(zlib)
    private static func inflateBounded(_ data: Data, windowBits: Int32) throws -> Data {
        guard !data.isEmpty else { throw CodaDeviceMediaError.unsafeMetadata }
        var stream = z_stream()
        guard inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw CodaDeviceMediaError.unsafeMetadata }
        defer { inflateEnd(&stream) }
        return try data.withUnsafeBytes { input -> Data in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: input.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(input.count)
            var output = Data()
            var buffer = [UInt8](repeating: 0, count: 16384)
            while true {
                let previousInput = stream.avail_in
                let capacity = min(buffer.count, decodedLimit - output.count + 1)
                let status = buffer.withUnsafeMutableBytes { bytes -> Int32 in
                    stream.next_out = bytes.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(capacity)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = capacity - Int(stream.avail_out)
                guard produced <= decodedLimit - output.count else { throw CodaDeviceMediaError.unsafeMetadata }
                output.append(contentsOf: buffer.prefix(produced))
                if status == Z_STREAM_END {
                    // Reject trailing junk and concatenated members, not a
                    // successful prefix of an otherwise invalid response.
                    guard stream.avail_in == 0 else { throw CodaDeviceMediaError.unsafeMetadata }
                    return output
                }
                guard status == Z_OK, produced > 0 || stream.avail_in < previousInput else { throw CodaDeviceMediaError.unsafeMetadata }
            }
        }
    }
    #endif
}
