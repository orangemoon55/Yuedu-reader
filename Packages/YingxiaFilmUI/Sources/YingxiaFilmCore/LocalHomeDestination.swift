import Foundation

public enum LocalHomeDestination: String, CaseIterable, Identifiable, Sendable {
    public static let key = "local.home.defaultDestination"
    case home, lastSite, lastPython, lastHTML

    // Keep the legacy case for stored DTO/source compatibility, never as a choice.
    public static let allCases: [Self] = [.home, .lastSite, .lastPython]

    public init?(rawValue: String) {
        switch rawValue {
        case "home", "lastHTML": self = .home
        case "lastSite": self = .lastSite
        case "lastPython": self = .lastPython
        default: return nil
        }
    }

    public var id: String { rawValue }
    public var title: String {
        switch self { case .home, .lastHTML: "首页"; case .lastSite: "上次站点"; case .lastPython: "上次python" }
    }
}
