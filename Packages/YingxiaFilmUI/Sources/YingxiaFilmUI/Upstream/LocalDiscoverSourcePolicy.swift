import Foundation

/// Discover's supported runtime groups; these are not individual site names.
/// Retired HTML preferences are read as the native catalog, without deleting data.
enum LocalDiscoverRuntime: String, CaseIterable, Identifiable, Sendable {
    case subscription, python
    var id: String { rawValue }
    var title: String {
        switch self {
        case .subscription: "猫源"
        case .python: "Py"
        }
    }
    static let storageKey = "local.discover.sourceGroup"
}

enum LocalDiscoverSourcePolicy {
    static func restoredRuntime(saved: String?, preference: String) -> LocalDiscoverRuntime {
        saved.flatMap(LocalDiscoverRuntime.init(rawValue:)) ?? (preference == "lastPython" ? .python : .subscription)
    }

    /// An explicitly chosen empty group stays chosen so its import/management entry remains reachable.
    static func fallbackRuntime(current: LocalDiscoverRuntime, hasSavedRuntime: Bool,
                                hasSubscription: Bool, hasPython: Bool) -> LocalDiscoverRuntime {
        guard !hasSavedRuntime else { return current }
        if current == .python && hasPython || current == .subscription && hasSubscription { return current }
        return hasSubscription ? .subscription : hasPython ? .python : current
    }

    static func matches(query: String, name: String, key: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || name.localizedStandardContains(term) || key.localizedStandardContains(term)
    }
}
