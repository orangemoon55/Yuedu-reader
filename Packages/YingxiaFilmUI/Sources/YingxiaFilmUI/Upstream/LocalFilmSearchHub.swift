#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// One entry for the bottom Search tab. Catalog discovery and imported-source
/// playback searches remain distinct; a catalog match is never a playable URL.
struct LocalFilmSearchHub: View {
    @Environment(Store.self) private var store
    @State private var showsCatalog = false
    @State private var activated = false

    var body: some View {
        WithPerceptionTracking {
            GlobalSearchView()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { store.sourceSearchIntent = nil; showsCatalog = true } label: {
                            Label(L10n.text("Search Catalog"), systemImage: "chevron.left")
                        }.accessibilityIdentifier("search.returnCatalog")
                    }
                }
                // A full-screen owner keeps the normal tab dock behind the search
                // dock, including while navigating from results to poster details.
                .fullScreenCover(isPresented: $showsCatalog) {
                    DiscoverSearchView(
                        returnToTab: { showsCatalog = false; store.section = .home },
                        chooseSources: { keyword in
                            showsCatalog = false
                            if !keyword.isEmpty { store.searchVideos(keyword) }
                        }
                    ).environment(store)
                }
                .onAppear {
                    guard !activated else { return }
                    activated = true
                    activateSearch()
                }
                .appOnChange(of: store.section) { _, section in
                    if section == .search { activateSearch() }
                    else { showsCatalog = false }
                }
                .appOnChange(of: store.sourceSearchIntent) { _, intent in
                    if intent != nil { consumeSourceIntent() }
                }
                .accessibilityIdentifier("search.catalogSourceHub")
        }
    }

    private func activateSearch() {
        guard store.section == .search else { return }
        if store.sourceSearchIntent != nil { consumeSourceIntent() }
        else { showsCatalog = true }
    }

    private func consumeSourceIntent() {
        // Keep this marker until the viewer explicitly re-enters catalog mode.
        // section and intent may publish in either order in the same transaction.
        showsCatalog = false
    }
}
#endif
