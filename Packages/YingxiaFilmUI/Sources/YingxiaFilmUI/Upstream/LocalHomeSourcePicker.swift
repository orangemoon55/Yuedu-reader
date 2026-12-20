#if os(iOS)
import Observation
import SwiftUI
import YingxiaFilmCore

/// Owned by LocalAppNavigation, never by a source-keyed RouteStack or a picker row.
/// Rows request one dismissal; only its completion is allowed to replace a stack.
@MainActor @Observable final class LocalHomeSourcePicker {
    enum Choice {
        case site(Site)
        case home
        case discoverRuntime(LocalDiscoverRuntime)
        case manageDiscover(LocalDiscoverRuntime)
    }

    var presented: LocalHomeSourceKind?
    private(set) var blocksInput = false
    private var pendingChoice: Choice?

    func present(_ kind: LocalHomeSourceKind) {
        guard !blocksInput else { return }
        pendingChoice = nil
        blocksInput = true
        presented = kind
    }

    func choose(_ choice: Choice) {
        guard presented != nil, pendingChoice == nil else { return }
        pendingChoice = choice
        presented = nil
    }

    func close() { presented = nil }

    func didDismiss() -> Choice? {
        let choice = pendingChoice
        pendingChoice = nil
        blocksInput = false
        return choice
    }
}

/// Applied inside each retained RouteStack so the action belongs to its native bar.
struct LocalHomeSourceToolbar: ViewModifier {
    let enabled: Bool
    @Environment(\.openLocalHomeSources) private var openSources

    func body(content: Content) -> some View {
        content
            .toolbar {
                if enabled {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { openSources?() } label: {
                            Image(systemName: "list.bullet")
                        }
                        .accessibilityLabel(L10n.text("Sources"))
                        .accessibilityIdentifier("home.source.list")
                    }
                }
            }
            // HTML home normally hides the bar. A visible native source action
            // must not depend on the floating dock or a web-page control.
            .toolbar(enabled ? .visible : .automatic, for: .navigationBar)
    }
}
#endif
