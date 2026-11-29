import Foundation

/// Foundation-only, shared by buffered bridge HTTP and streaming media. This
/// deliberately accepts one response, not pipelining, 1xx, or chunk extensions.
/// Completion is only exposed at EOF, so bytes arriving after framing are errors.
struct CodaHTTPResponseFraming {
    enum Failure: Error { case malformed, limit, truncated }
    struct Head {
        let status: Int
        let headers: [String: String]
    }
    private enum State { case head, fixed(Int), closeDelimited, size, chunk(Int), chunkCRLF, trailers, done }
    private var state: State = .head
    private var buffer = Data()
    private let bodyLimit: Int
    private let headOnly: Bool
    private var trailerBytes = 0
    private var trailerCount = 0
    private var trailerNames = Set<String>()
    private(set) var head: Head?
    private(set) var bodyBytes = 0
    private(set) var isComplete = false
    static let headerLimit = 65536
    static let lineLimit = 1024
    static let trailerLimit = 8192
    static let trailerFieldLimit = 32

    init(bodyLimit: Int, headOnly: Bool = false) {
        self.bodyLimit = bodyLimit; self.headOnly = headOnly
    }

    mutating func append(_ bytes: Data, endOfStream: Bool = false,
                         onHead: (Head) throws -> Void = { _ in },
                         emit: (Data) throws -> Void) throws {
        guard !isComplete else {
            if !bytes.isEmpty { throw Failure.malformed }; return
        }
        buffer.append(bytes)
        parse: while true {
            switch state {
            case .head:
                guard let boundary = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                    guard buffer.count <= Self.headerLimit else { throw Failure.limit }
                    break parse
                }
                guard boundary.lowerBound <= Self.headerLimit,
                      let text = String(data: buffer[..<boundary.lowerBound], encoding: .ascii) else { throw Failure.malformed }
                let lines = text.components(separatedBy: "\r\n")
                let statusLine = (lines.first ?? "").split(separator: " ", omittingEmptySubsequences: false)
                guard statusLine.count >= 2, ["HTTP/1.0", "HTTP/1.1"].contains(String(statusLine[0])),
                      statusLine[1].utf8.count == 3, statusLine[1].utf8.allSatisfy({ (48...57).contains($0) }),
                      let status = Int(statusLine[1]), (200...599).contains(status), !(300...399).contains(status),
                      (lines.first ?? "").utf8.allSatisfy({ (32...126).contains($0) }) else { throw Failure.malformed }
                var fields: [String: String] = [:]
                for line in lines.dropFirst() {
                    let (name, value) = try Self.field(line)
                    guard fields[name] == nil else { throw Failure.malformed }
                    fields[name] = value
                }
                // Validate framing before any HEAD/no-body shortcut.
                let transfer = fields["transfer-encoding"]
                let rawLength = fields["content-length"]
                guard transfer == nil || rawLength == nil,
                      transfer == nil || transfer?.lowercased() == "chunked",
                      fields["content-encoding"] == nil || fields["content-encoding"]?.lowercased() == "identity" else { throw Failure.malformed }
                var length: Int?
                if let rawLength {
                    guard !rawLength.isEmpty, rawLength.utf8.allSatisfy({ (48...57).contains($0) }),
                          let n = Int(rawLength) else { throw Failure.malformed }
                    length = n
                }
                if headOnly { state = .fixed(0) }
                else if status == 204 {
                    guard transfer == nil, length == nil || length == 0 else { throw Failure.malformed }
                    state = .fixed(0)
                } else if transfer != nil { state = .size }
                else if let length {
                    guard length <= bodyLimit else { throw Failure.limit }; state = .fixed(length)
                } else { state = .closeDelimited }
                let parsed = Head(status: status, headers: fields)
                head = parsed; buffer = Data(buffer[boundary.upperBound...])
                try onHead(parsed)
            case .fixed(let remaining):
                if remaining == 0 { state = .done; continue }
                guard !buffer.isEmpty else { break parse }
                let count = min(remaining, buffer.count)
                try output(count, emit: emit); state = .fixed(remaining - count)
            case .closeDelimited:
                if !buffer.isEmpty { try output(buffer.count, emit: emit) }
                break parse
            case .size:
                guard let line = try takeLine(limit: Self.lineLimit) else { break parse }
                // No permissive Int parsing of signs, whitespace, or extensions.
                guard !line.isEmpty, line.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
                      let count = Int(line, radix: 16), count <= bodyLimit - bodyBytes else { throw Failure.malformed }
                state = count == 0 ? .trailers : .chunk(count)
            case .chunk(let remaining):
                guard !buffer.isEmpty else { break parse }
                let count = min(remaining, buffer.count)
                try output(count, emit: emit)
                state = remaining == count ? .chunkCRLF : .chunk(remaining - count)
            case .chunkCRLF:
                guard buffer.count >= 2 else { break parse }
                guard buffer[0] == 13, buffer[1] == 10 else { throw Failure.malformed }
                buffer = Data(buffer.dropFirst(2)); state = .size
            case .trailers:
                guard let line = try takeLine(limit: min(Self.lineLimit, Self.trailerLimit - trailerBytes)) else { break parse }
                trailerBytes += line.utf8.count + 2
                guard trailerBytes <= Self.trailerLimit else { throw Failure.limit }
                if line.isEmpty { state = .done; continue }
                trailerCount += 1
                let (name, _) = try Self.field(line)
                // Trailers never alter headers/framing or expose credentials.
                let forbidden: Set<String> = ["content-length", "transfer-encoding", "host", "connection", "trailer", "content-encoding", "authorization", "proxy-authorization", "cookie", "set-cookie"]
                guard trailerCount <= Self.trailerFieldLimit, !forbidden.contains(name),
                      trailerNames.insert(name).inserted else { throw Failure.malformed }
            case .done:
                guard buffer.isEmpty else { throw Failure.malformed }
                break parse
            }
        }
        if endOfStream {
            switch state {
            case .done, .closeDelimited: isComplete = true
            default: throw Failure.truncated
            }
        }
    }

    private mutating func output(_ count: Int, emit: (Data) throws -> Void) throws {
        guard count <= bodyLimit - bodyBytes else { throw Failure.limit }
        try emit(Data(buffer.prefix(count))); bodyBytes += count
        buffer = Data(buffer.dropFirst(count))
    }
    private mutating func takeLine(limit: Int) throws -> String? {
        guard limit >= 2 else { throw Failure.limit }
        guard let boundary = buffer.range(of: Data("\r\n".utf8)) else {
            guard buffer.count < limit else { throw Failure.limit }; return nil
        }
        guard boundary.lowerBound + 2 <= limit,
              let line = String(data: buffer[..<boundary.lowerBound], encoding: .ascii) else { throw Failure.malformed }
        buffer = Data(buffer[boundary.upperBound...]); return line
    }
    private static func field(_ line: String) throws -> (String, String) {
        guard let colon = line.firstIndex(of: ":") else { throw Failure.malformed }
        let name = String(line[..<colon]).lowercased()
        let token = Set("!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyz".utf8)
        let raw = line[line.index(after: colon)...]
        guard !name.isEmpty, name.utf8.allSatisfy({ token.contains($0) }),
              raw.utf8.allSatisfy({ $0 == 9 || (32...126).contains($0) }) else { throw Failure.malformed }
        return (name, raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t")))
    }
}
