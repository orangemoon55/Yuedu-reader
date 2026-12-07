// SPDX-License-Identifier: GPL-3.0-only
// Original checked-media policy for Readcc; not an upstream proxy/DRM port.
import Foundation

enum SDMediaReferenceKind: String { case unknown, playlist, bytes, key }

/// Finite representation metadata. Unknown total sizes cannot be advertised as seekable.
enum SDMediaBytes {
    static let chunk: Int64 = 1 << 20
    static func interval(offset: Int64, length: Int64) throws -> Range<Int64> {
        guard offset >= 0, length > 0 else { throw SDError.invalid("媒体范围无效") }
        let size = min(length, chunk)
        let (end, overflow) = offset.addingReportingOverflow(size)
        guard !overflow else { throw SDError.limit }
        return offset..<end
    }
    static func total(_ response: SDMediaResource, requested: Range<Int64>) throws -> Int64 {
        guard response.status == 206,
              let value = response.headers["content-range"] else {
            throw SDError.unsupported("媒体服务未兑现字节范围请求")
        }
        let parts = value.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "/" })
        guard parts.count == 4, parts[0] == "bytes",
              let start = Int64(parts[1]), let end = Int64(parts[2]),
              let total = Int64(parts[3]), start == requested.lowerBound,
              end >= start, end < requested.upperBound, end < total,
              end - start < chunk, end - start + 1 == Int64(response.data.count),
              end + 1 == min(requested.upperBound, total) else {
            throw SDError.invalid("媒体范围响应不完整或总长度未知")
        }
        return total
    }
    static func isManifest(_ data: Data) -> Bool {
        data.starts(with: Data("#EXTM3U".utf8))
    }
}

/// Rewrites every supported network-bearing HLS reference to a session-local URL.
/// Unsupported LL-HLS, variables, content steering and DRM fail closed.
enum SDHLSManifest {
    private struct Attribute {
        let key: String
        var value: String
        let quoted: Bool
        var wire: String { key + "=" + (quoted ? "\"" + value + "\"" : value) }
    }
    private static func attributes(_ text: String) throws -> [Attribute] {
        guard !text.contains("\\") else { throw SDError.unsupported("HLS转义属性") }
        var pieces: [String] = [], piece = "", quoted = false
        for character in text {
            if character == "\"" { quoted.toggle() }
            if character == ",", !quoted { pieces.append(piece); piece = "" }
            else { piece.append(character) }
        }
        guard !quoted else { throw SDError.invalid("HLS属性引号未闭合") }
        pieces.append(piece)
        var seen = Set<String>()
        return try pieces.map { raw in
            let item = raw.trimmingCharacters(in: .whitespaces)
            guard let equal = item.firstIndex(of: "=") else { throw SDError.invalid("HLS属性缺值") }
            let key = String(item[..<equal])
            let wire = String(item[item.index(after: equal)...])
            guard !key.isEmpty, key.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) || $0 == 45 }),
                  seen.insert(key).inserted, !wire.isEmpty else { throw SDError.invalid("HLS属性重复或格式错误") }
            let q = wire.hasPrefix("\"")
            let value: String
            if q {
                guard wire.count >= 2, wire.hasSuffix("\"") else { throw SDError.invalid("HLS属性引号无效") }
                value = String(wire.dropFirst().dropLast())
                guard !value.contains("\"") else { throw SDError.invalid("HLS属性嵌套引号") }
            } else {
                guard !wire.contains("\""), !wire.contains(where: { $0.isWhitespace }) else { throw SDError.invalid("HLS非引用属性无效") }
                value = wire
            }
            return Attribute(key: key, value: value, quoted: q)
        }
    }
    static func rewrite(_ data: Data, baseURL: URL,
                        reference: (URL, SDMediaReferenceKind) throws -> URL) throws -> Data {
        guard data.count <= 1 << 20, let text = String(data: data, encoding: .utf8),
              !text.contains("\0"), !text.contains("{$") else { throw SDError.invalid("HLS内容超限或使用未支持变量") }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count <= 16384, lines.first == "#EXTM3U" else { throw SDError.invalid("HLS头无效") }
        let uriTags: [String: SDMediaReferenceKind] = [
            "#EXT-X-KEY": .key, "#EXT-X-SESSION-KEY": .key,
            "#EXT-X-MAP": .bytes, "#EXT-X-MEDIA": .playlist,
            "#EXT-X-I-FRAME-STREAM-INF": .playlist, "#EXT-X-SESSION-DATA": .bytes
        ]
        let blocked = ["#EXT-X-DEFINE", "#EXT-X-CONTENT-STEERING", "#EXT-X-PART", "#EXT-X-PRELOAD-HINT", "#EXT-X-SERVER-CONTROL", "#EXT-X-RENDITION-REPORT"]
        var output: [String] = [], nextVariant = false, master = false, ended = false
        func local(_ value: String, _ kind: SDMediaReferenceKind) throws -> String {
            guard !value.isEmpty, value.utf8.count <= 8192,
                  !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
                  let url = URL(string: value, relativeTo: baseURL)?.absoluteURL else { throw SDError.invalid("HLS资源地址无效") }
            // Domain/DNS/redirect policy is checked again on each actual core fetch.
            let safe = try SDPolicy.publicURL(url.absoluteString)
            return try reference(safe, kind).absoluteString
        }
        for raw in lines {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            guard line.utf8.count <= 16384, !line.contains("\r") else { throw SDError.limit }
            if line.isEmpty { output.append(""); continue }
            if !line.hasPrefix("#") {
                output.append(try local(line, nextVariant ? .playlist : .bytes))
                nextVariant = false; continue
            }
            let tag = String(line.split(separator: ":", maxSplits: 1)[0])
            guard !blocked.contains(tag) else { throw SDError.unsupported("HLS扩展：" + tag) }
            if tag == "#EXT-X-ENDLIST" { ended = true }
            if tag == "#EXT-X-STREAM-INF" { nextVariant = true; master = true }
            if let kind = uriTags[tag] {
                guard let colon = line.firstIndex(of: ":") else { throw SDError.invalid("HLS资源属性缺失") }
                var values = try attributes(String(line[line.index(after: colon)...]))
                if kind == .key {
                    let method = values.first { $0.key == "METHOD" }?.value
                    let format = values.first { $0.key == "KEYFORMAT" }?.value ?? "identity"
                    guard method == "NONE" || (method == "AES-128" && format == "identity") else { throw SDError.unsupported("HLS DRM或非标准密钥格式") }
                    if method == "AES-128", !values.contains(where: { $0.key == "URI" }) { throw SDError.invalid("HLS密钥URI缺失") }
                    if method == "NONE", values.contains(where: { $0.key == "URI" }) { throw SDError.invalid("HLS无密钥模式含URI") }
                }
                for index in values.indices {
                    let key = values[index].key
                    if key == "URI" {
                        guard values[index].quoted else { throw SDError.invalid("HLS URI必须带引号") }
                        values[index].value = try local(values[index].value, kind)
                        if kind == .playlist { master = true }
                    } else if key.contains("URI") || key.contains("URL") {
                        throw SDError.unsupported("未知HLS外部资源属性")
                    }
                }
                output.append(tag + ":" + values.map(\.wire).joined(separator: ","))
            } else {
                guard !line.uppercased().contains("URI="), !line.uppercased().contains("URL="),
                      !line.lowercased().contains("https://"), !line.lowercased().contains("http://") else { throw SDError.unsupported("未知HLS外部资源结构") }
                output.append(line)
            }
        }
        // A master VOD manifest may point to a complete media playlist, and a
        // media playlist may omit ENDLIST temporarily while loading. This loader
        // still rejects live/partial-only constructs, but accepts finite URI lists.
        guard !nextVariant else { throw SDError.invalid("变体线路缺少媒体列表URI") }
        let hasMedia = lines.contains { !$0.isEmpty && !$0.hasPrefix("#") }
        guard hasMedia || master || ended else { throw SDError.invalid("HLS媒体列表为空") }
        let result = Data(output.joined(separator: "\n").utf8)
        guard result.count <= 2 << 20 else { throw SDError.limit }
        return result
    }
}
