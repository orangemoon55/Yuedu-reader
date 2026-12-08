import Foundation
import KSPlayer

/// Parsed subtitle bytes are supplied by Readcc's bounded, public-host checked transport.
/// The provider never receives a URL session or credentials.
final class YingxiaReadccSubtitleInfo: SubtitleInfo {
    let subtitleID: String
    let name: String
    let language: String?
    var delay: TimeInterval = 0
    var isEnabled = false
    private let document: KSSubtitle

    init(id: String, name: String, language: String?, data: Data) throws {
        subtitleID = id
        self.name = name
        self.language = language
        let parsed = KSSubtitle()
        try parsed.parse(data: data)
        document = parsed
    }

    func search(for time: TimeInterval) -> [SubtitlePart] { document.search(for: time) }
}
