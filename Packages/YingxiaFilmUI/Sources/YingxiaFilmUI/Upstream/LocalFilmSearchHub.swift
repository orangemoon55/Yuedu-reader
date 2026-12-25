#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// The bottom tab and incoming text requests share one catalog and one path.
struct LocalFilmSearchHub: View {
    @Environment(Store.self) private var store
    @Environment(\.filmSearchOrigin) private var origin

    private func returnToOrigin() {
        store.cancelResume()
        store.section = origin == .search ? .home : origin
    }

    var body: some View {
        WithPerceptionTracking {
            DiscoverSearchView(returnToTab: returnToOrigin, initialQuery: store.catalogSearchText)
                .id(store.catalogSearchText)
                .accessibilityIdentifier("search.catalog")
        }
    }
}
#endif
