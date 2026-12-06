import Foundation

/// LX Music (洛雪音乐) custom sources: scripts a listener imports that turn a catalog song ID into an
/// audio address, as in LX Music's "custom source" setting. Yingxia ships none. Each runs on QuickJS
/// with the `lx` object of LX Music desktop's user API (ScriptAssets/lx/lx.js), and the enabled ones
/// are one more channel, `MusicProviderID.lx`, tried after the subscription's channels. Nothing runs until
/// a source is imported, and a source's runtime starts only when a song first needs it.

/// The comment LX Music reads at the top of a source: `@name`, `@description`, `@version`, `@author`, `@homepage`.
public struct LXSourceInfo: Codable, Hashable, Sendable {
    public var name: String
    public var description: String
    public var version: String
    public var author: String
    public var homepage: String

    public init(name: String, description: String = "", version: String = "", author: String = "", homepage: String = "") {
        self.name = name; self.description = description; self.version = version; self.author = author; self.homepage = homepage
    }

    /// Reads the header comment, which must open the script; LX Music's own length limits apply.
    public init(script: String) {
        var fields: [String: String] = [:]
        let text = script.drop { $0 == "\u{FEFF}" || $0.isWhitespace }
        if text.hasPrefix("/*"), let end = text.range(of: "*/") {
            for line in text[text.index(text.startIndex, offsetBy: 2)..<end.lowerBound].split(whereSeparator: \.isNewline) {
                let content = line.drop { $0 == " " || $0 == "\t" || $0 == "*" || $0 == "!" }
                guard content.hasPrefix("@") else { continue }
                let parts = content.dropFirst().split(maxSplits: 1, whereSeparator: \.isWhitespace)
                guard parts.count == 2 else { continue }
                let key = String(parts[0]), value = parts[1].trimmingCharacters(in: .whitespaces)
                if fields[key] == nil, !value.isEmpty { fields[key] = value }
            }
        }
        func field(_ key: String, _ limit: Int) -> String { String((fields[key] ?? "").prefix(limit)) }
        let name = field("name", 24)
        self.init(name: name.isEmpty ? L10n.text("LX Music Source") : name, description: field("description", 36), version: field("version", 36),
                  author: field("author", 56), homepage: field("homepage", 1024))
    }
}

/// LX Music's names for the catalogs. Kugou ("kg") has no catalog here, so its entries are ignored.
public enum LXSourceKey {
    public static func platform(_ key: String) -> MusicPlatform? {
        switch key {
        case "tx": .qq
        case "wy": .netease
        case "kw": .kuwo
        case "mg": .migu
        default: nil
        }
    }

    public static func key(_ platform: MusicPlatform) -> String {
        switch platform {
        case .qq: "tx"
        case .netease: "wy"
        case .kuwo: "kw"
        case .migu: "mg"
        case .ext: ""
        }
    }

    /// The quality a lookup asks for: lossless at CD quality first, as the other channels do; the
    /// stream is probed anyway. High and Standard ask only for a lossy tier the source declared,
    /// and a source with none is skipped rather than sent lossless audio the viewer chose to avoid.
    public static func quality(from declared: [String], for quality: MusicAudioQuality) -> String? {
        if declared.isEmpty {
            switch quality {
            case .lossless, .high: return "320k"
            case .standard: return "128k"
            }
        }
        switch quality {
        case .lossless: return ["flac", "flac24bit", "320k", "128k"].first(where: declared.contains) ?? "320k"
        case .high: return ["320k", "128k"].first(where: declared.contains)
        case .standard: return ["128k"].first(where: declared.contains)
        }
    }

    /// The `musicInfo` an LX source receives, in LX Music's format, from what the catalog listed.
    public static func musicInfo(songID: String, platform: MusicPlatform, track: MusicTrack?) -> [String: JSONValue] {
        var info: [String: JSONValue] = ["source": .string(key(platform)), "songmid": .string(songID)]
        switch platform {
        case .migu:
            // Yingxia's Migu ID is "contentId_copyrightId"; LX sources look songs up by the copyright ID.
            if let ids = MiguMusicCatalog.ids(songID) {
                info["songmid"] = .string(ids.copyright); info["copyrightId"] = .string(ids.copyright); info["contentId"] = .string(ids.content)
            }
        case .qq: info["strMediaMid"] = .string(songID)
        case .kuwo: info["rid"] = .string(songID)
        case .netease, .ext: break
        }
        info["name"] = .string(track?.title ?? "")
        info["singer"] = .string(track?.artists.joined(separator: "、") ?? "")
        info["albumName"] = .string(track?.album ?? "")
        info["img"] = .string(track?.artwork?.absoluteString ?? "")
        if let seconds = track?.duration, seconds > 0 {
            let whole = Int(seconds.rounded())
            info["interval"] = .string(String(format: "%02d:%02d", whole / 60, whole % 60))
        } else { info["interval"] = .string("") }
        info["types"] = .array([]); info["_types"] = .object([:]); info["typeUrl"] = .object([:])
        return info
    }
}

