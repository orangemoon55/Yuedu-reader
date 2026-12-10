import Foundation

/// Media destination identifiers. Menu visibility is controlled separately per root tab.
enum MediaHubKind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case music
    case film
    case shortDrama

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .film: return "影视"
        case .music: return "音乐"
        case .shortDrama: return "短剧"
        }
    }

    var libraryTitleKey: String {
        switch self {
        case .film: return "影视库"
        case .music: return "音乐库"
        case .shortDrama: return "短剧库"
        }
    }

    var systemImage: String {
        switch self {
        case .film: return "film"
        case .music: return "music.note"
        case .shortDrama: return "play.rectangle"
        }
    }

    static let discoveryMenuKinds: [MediaHubKind] = [.music, .shortDrama, .film]
    static let libraryMenuKinds: [MediaHubKind] = discoveryMenuKinds

    /// Every content category offers all other categories; nil is the reading root.
    /// Settings, Search and the unrelated resource-library tabs stay unchanged.
    static func quickActionKinds(for tab: RootTabItem, excluding current: MediaHubKind? = nil) -> [MediaHubKind] {
        switch tab {
        case .explore: return discoveryMenuKinds.filter { $0 != current }
        case .bookshelf: return libraryMenuKinds.filter { $0 != current }
        default: return []
        }
    }
}

struct MediaHubRoute: Identifiable, Hashable {
    let kind: MediaHubKind
    let isLibrary: Bool

    var id: String { "\(kind.rawValue).\(isLibrary ? "library" : "hub")" }
}
