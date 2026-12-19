#if os(iOS)
import SwiftUI

/// An inline source detail borrows its metadata page's background and navigation;
/// the ordinary catalog destination retains its full-page chrome.
struct LocalFilmDetailChrome: ViewModifier {
    let embedded: Bool
    let dark: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if embedded {
            content
        } else {
            content.screenBackdrop()
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbarColorScheme(dark ? .dark : .light, for: .navigationBar)
        }
    }
}
#endif
