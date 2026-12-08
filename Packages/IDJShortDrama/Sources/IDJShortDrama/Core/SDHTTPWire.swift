// SPDX-License-Identifier: MPL-2.0
// New bounded HTTP/1 wire parser for the MPL Readcc pinned transport adaptation.
import Foundation

enum SDHTTPWire {
    static let separator = Data("\r\n\r\n".utf8), crlf = Data("\r\n".utf8)
    static func decode(_ data: Data, url: URL, limit: Int, head: Bool = false, eof: Bool) throws -> SDHTTPResponse? {
        guard let range = data.range(of: separator) else { if data.count > 65536 { throw SDError.limit }; return nil }
        guard range.lowerBound <= 65536, let header = String(data: data[..<range.lowerBound], encoding: .utf8) else { throw SDError.invalid("HTTP响应头") }
        let lines = header.components(separatedBy: "\r\n"), status = lines[0].split(separator: " ")
        guard status.count >= 2, ["HTTP/1.1", "HTTP/1.0"].contains(String(status[0])), let code = Int(status[1]), (200...599).contains(code) else { throw SDError.unsupported("HTTP响应状态/信息响应") }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" "), !line.hasPrefix("\t") else { throw SDError.invalid("HTTP折叠头") }
            let name = line[..<colon].lowercased(), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }), !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { throw SDError.invalid("HTTP头字段") }
            if headers[name] != nil, ["content-length", "transfer-encoding", "content-encoding", "location"].contains(name) { throw SDError.invalid("HTTP重复安全字段") }
            headers[name] = value
        }
        if let encoding = headers["content-encoding"], !["", "identity"].contains(encoding.lowercased()) { throw SDError.unsupported("服务端忽略identity压缩协商；压缩HTTP尚未移植") }
        if head || [204, 304].contains(code) { return SDHTTPResponse(status: code, url: url, headers: headers, body: Data()) }
        let body = Data(data[range.upperBound...])
        if let transfer = headers["transfer-encoding"] {
            guard transfer.lowercased() == "chunked", headers["content-length"] == nil else { throw SDError.invalid("HTTP分帧冲突") }
            guard let decoded = try chunks(body, limit: limit) else { return nil }
            return SDHTTPResponse(status: code, url: url, headers: headers, body: decoded)
        }
        if let raw = headers["content-length"] {
            guard let count = Int(raw), count >= 0, count <= limit else { throw SDError.limit }
            guard body.count >= count else { return nil }
            guard body.count == count else { throw SDError.invalid("HTTP尾随多余数据") }
            return SDHTTPResponse(status: code, url: url, headers: headers, body: body)
        }
        guard body.count <= limit else { throw SDError.limit }
        return eof ? SDHTTPResponse(status: code, url: url, headers: headers, body: body) : nil
    }
    private static func chunks(_ data: Data, limit: Int) throws -> Data? {
        var offset = 0, out = Data(), count = 0
        while offset < data.count {
            count += 1; guard count <= 10000 else { throw SDError.limit }
            guard let end = data.range(of: crlf, in: offset..<data.count) else { return nil }
            guard end.lowerBound - offset <= 128, let text = String(data: data[offset..<end.lowerBound], encoding: .ascii), let first = text.split(separator: ";").first, let size = Int(first, radix: 16), size >= 0 else { throw SDError.invalid("HTTP chunk长度") }
            offset = end.upperBound
            if size == 0 {
                guard data.count >= offset + 2 else { return nil }
                guard Data(data[offset..<(offset + 2)]) == crlf else { throw SDError.unsupported("HTTP trailers尚未移植") }
                guard data.count == offset + 2 else { throw SDError.invalid("chunk尾随数据") }; return out
            }
            guard size <= limit - out.count else { throw SDError.limit }
            guard size <= data.count - offset - 2 else { return nil }
            out.append(data[offset..<(offset + size)]); offset += size
            guard Data(data[offset..<(offset + 2)]) == crlf else { throw SDError.invalid("HTTP chunk分隔") }; offset += 2
        }
        return nil
    }
}
