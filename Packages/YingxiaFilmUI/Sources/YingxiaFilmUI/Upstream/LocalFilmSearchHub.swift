#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// One entry for the bottom Search tab. Catalog discovery and imported-source
/// playback searches remain distinct; a catalog match is never a playable URL.
struct LocalFilmSearchHub: View {
    @Environment(Store.self) private var store
    @Environment(\.filmSearchOrigin) private var origin
    @State private var requestedSources = false

    private func returnToOrigin() {
        store.cancelResume()
        store.section = origin == .search ? .home : origin
    }

    var body: some View {
        WithPerceptionTracking {
            // These are sibling navigation owners, never a stack inside another
            // stack. A video started in either mode uses RootView's one cover.
            Group {
                if requestedSources || store.sourceSearchIntent != nil {
                    RouteStack {
                        GlobalSearchView()
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button {
                                        let openedFromCatalog = requestedSources
                                        store.sourceSearchIntent = nil
                                        requestedSources = false
                                        if !openedFromCatalog { returnToOrigin() }
                                    } label: {
                                        Label(requestedSources ? L10n.text("Search Catalog") : "返回原页面", systemImage: "chevron.left")
                                    }.accessibilityIdentifier("search.returnCatalog")
                                }
                            }
                    }
                } else {
                    DiscoverSearchView(
                        returnToTab: returnToOrigin,
                        chooseSources: { keyword in
                            requestedSources = true
                            if !keyword.isEmpty { store.searchVideos(keyword) }
                        }
                    )
                }
            }
            .appOnChange(of: store.section) { _, section in
                if section != .search { requestedSources = false }
            }
            .accessibilityIdentifier("search.catalogSourceHub")
        }
    }
}
#endif
