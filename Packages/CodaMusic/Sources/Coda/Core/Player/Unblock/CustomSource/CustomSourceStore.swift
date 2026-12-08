import Foundation

/// Adapted from Wow-CaiCai/Coda 22bc58e6 CustomSourceStore. The existing
/// DeviceMedia manifest remains the single authority; imports NEVER execute JS.
/// Pinned donor paths, blob hashes and explicit capability deltas are retained
/// in UPSTREAM-PROVENANCE.json; the unchanged license is Packages/CodaMusic/LICENSE
/// and is also bundled as Resources/CodaLegal/LICENSE.
enum CustomSourceStore {
    struct Export: Codable {
        struct Item: Codable {
            let name: String?
            let script: String
            let sourceURL: String?
            let isEnabled: Bool
        }
        var format = "coda.custom-sources"
        var version = 1
        let sources: [Item]
    }
    enum ImportError: LocalizedError {
        case empty, invalidURL, invalidExport, download
        var errorDescription: String? {
            switch self {
            case .empty: return "剪贴板里没有音源。"
            case .invalidURL: return "只接受无凭据的公共 HTTPS 链接（443 端口）；不允许重定向。"
            case .invalidExport: return "不是受支持的 Coda 音源导出文件。"
            case .download: return "音源下载失败或超过 512 KiB。"
            }
        }
    }
    static let maximumClipboardSize = 32 * 1024 * 1024
    /// Canonical public script address only; never download here. Queries are not
    /// persisted because they may contain a bearer credential or signed URL.
    static func scriptURL(_ address: String) throws -> URL {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 2048, var parts = URLComponents(string: text),
              let original = parts.url, CodaSourceNetworkPolicy.allowedURL(original) else { throw ImportError.invalidURL }
        if parts.host?.lowercased() == "github.com" {
            let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
            guard path.count >= 6, path[0].isEmpty, path[3] == "blob",
                  !path[1].isEmpty, !path[2].isEmpty, !path[4].isEmpty,
                  parts.query == nil || parts.query == "raw=true" else { throw ImportError.invalidURL }
            parts.host = "raw.githubusercontent.com"
            parts.percentEncodedPath = "/" + ([path[1], path[2]] + Array(path.dropFirst(4))).joined(separator: "/")
            parts.query = nil
        }
        guard parts.query == nil, let url = parts.url, CodaSourceNetworkPolicy.allowedURL(url),
              url.pathExtension.lowercased() == "js" else { throw ImportError.invalidURL }
        return url
    }
    /// Only the leading comment is metadata; never evaluates a script.
    nonisolated static func header(of script: String) -> [String: String] {
        guard let start = script.range(of: "/*"), let end = script.range(of: "*/", range: start.upperBound..<script.endIndex),
              script[script.startIndex..<start.lowerBound].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))).isEmpty
        else { return [:] }
        var fields: [String: String] = [:]
        for line in script[start.upperBound..<end.lowerBound].split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "* \t!"))
            guard trimmed.hasPrefix("@") else { continue }
            let parts = trimmed.dropFirst().split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let key = parts.first, fields[String(key)] == nil else { continue }
            fields[String(key)] = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        }
        return fields
    }
    static func decodeClipboard(_ text: String) throws -> [Export.Item]? {
        guard !text.isEmpty, text.utf8.count <= maximumClipboardSize else { throw ImportError.invalidExport }
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") else { return nil }
        guard let data = text.data(using: .utf8), let export = try? JSONDecoder().decode(Export.self, from: data),
              export.format == "coda.custom-sources", export.version == 1,
              !export.sources.isEmpty, export.sources.count <= 50 else { throw ImportError.invalidExport }
        // Validate the entire batch before writing any file.
        for item in export.sources {
            try CodaMediaPolicy.validateScript(item.script)
            if let address = item.sourceURL {
                guard let url = URL(string: address), CodaSourceNetworkPolicy.allowedURL(url) else { throw ImportError.invalidURL }
            }
        }
        return export.sources
    }
}

extension CodaSourceManifest {
    var capabilitySummary: String? {
        guard !providers.isEmpty else { return nil }
        return providers.map { "\($0.name) · \($0.qualities.joined(separator: "/"))" }.joined(separator: "、")
    }
    var detail: String? {
        let value = (version ?? "").trimmingCharacters(in: .whitespaces)
        let label = value.isEmpty ? nil : (value.lowercased().hasPrefix("v") ? value : "v" + value)
        let parts = [label, author.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
