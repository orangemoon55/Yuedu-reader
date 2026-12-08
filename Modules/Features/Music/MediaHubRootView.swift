import SwiftUI
import IDJShortDrama

/// Music destination; the root tab keeps ownership of its original reading stack.
struct MediaHubRootView: View {
    let kind: MediaHubKind
    let isLibrary: Bool
    let onClose: () -> Void
    let onReturnToBookshelf: (() -> Void)?
    let tabBarIconSize: CGFloat
    let tabBarHidesLabels: Bool
    private let embedsNavigationStack: Bool
    @Environment(\.rootTabMediaMenuContext) private var mediaMenuContext

    init(kind: MediaHubKind, isLibrary: Bool, onClose: @escaping () -> Void,
         onReturnToBookshelf: (() -> Void)? = nil,
         tabBarIconSize: CGFloat = 24, tabBarHidesLabels: Bool = false,
         embedsNavigationStack: Bool = true) {
        self.kind = kind
        self.isLibrary = isLibrary
        self.onClose = onClose
        self.onReturnToBookshelf = onReturnToBookshelf
        self.tabBarIconSize = tabBarIconSize
        self.tabBarHidesLabels = tabBarHidesLabels
        self.embedsNavigationStack = embedsNavigationStack
    }

    @ViewBuilder var body: some View {
        switch kind {
        case .music:
            // Preserve Coda's existing navigation owner and the exact Music installation.
            CodaMusicDestination(isLibrary: isLibrary, onClose: onClose,
                                 onReturnToBookshelf: onReturnToBookshelf,
                                 tabBarIconSize: tabBarIconSize, tabBarHidesLabels: tabBarHidesLabels)
        case .film:
            FilmHubRootView(isLibrary: isLibrary, onClose: onClose)
        case .shortDrama:
            IDJShortDramaView(onClose: onClose)
        }
    }
}
