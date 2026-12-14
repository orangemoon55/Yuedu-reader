import SwiftUI
import IDJNativeUI
import YingxiaFilmUI
import ReadccMediaChrome
@preconcurrency import CodaCore

/// Content switches stay inside the existing full-screen host; the reading stack remains mounted.
@MainActor
struct MediaHubRootView: View {
    let kind: MediaHubKind
    @State private var selectedKind: MediaHubKind
    @Bindable private var settings = GlobalSettings.shared
    private let categoryActionCoordinator = RootTabMediaActionCoordinator()
    let isLibrary: Bool
    let onClose: () -> Void
    let onReturnToBookshelf: (() -> Void)?
    let tabBarIconSize: CGFloat
    let tabBarHidesLabels: Bool
    private let embedsNavigationStack: Bool
    @Environment(\.rootTabMediaMenuContext) private var mediaMenuContext

    // Film and short drama both link the single ReadccPythonHost broker. Each
    // validation, request and cancellation needs access to that same interpreter.
    private static let installFilmPython: Void = {
        YingxiaFilmLifecycle.installPythonOwnership {
            guard let framework = Bundle.main.privateFrameworksURL,
                  let root = Bundle.main.resourceURL else { return false }
            let files = FileManager.default
            return files.isReadableFile(atPath: framework.appendingPathComponent("Python.framework/Python").path)
                && files.isReadableFile(atPath: root.appendingPathComponent("BundledPython/lib/python3.14").path)
        }
    }()

    init(kind: MediaHubKind, isLibrary: Bool, onClose: @escaping () -> Void,
         onReturnToBookshelf: (() -> Void)? = nil,
         tabBarIconSize: CGFloat = 24, tabBarHidesLabels: Bool = false,
         embedsNavigationStack: Bool = true) {
        _ = Self.installFilmPython
        self.kind = kind
        _selectedKind = State(initialValue: kind)
        self.isLibrary = isLibrary
        self.onClose = onClose
        self.onReturnToBookshelf = onReturnToBookshelf
        self.tabBarIconSize = tabBarIconSize
        self.tabBarHidesLabels = tabBarHidesLabels
        self.embedsNavigationStack = embedsNavigationStack
    }

    @ViewBuilder var body: some View {
        switch selectedKind {
        case .music:
            // Coda keeps its own navigation and tap actions; the host supplies only menu content.
            CodaMusicDestination(isLibrary: isLibrary, onClose: onClose,
                                 onReturnToBookshelf: onReturnToBookshelf,
                                 tabBarIconSize: tabBarIconSize, tabBarHidesLabels: tabBarHidesLabels)
                .environment(\.readccCategoryMenu, AnyView(categoryMenu))
                .onAppear { ReadccMediaLifecycleHost.show(.music) }
                .onDisappear { ReadccMediaLifecycleHost.hide(.music) }
        case .film:
            YingxiaFilmDestination(isLibrary: isLibrary, onClose: onClose, categoryMenu: AnyView(categoryMenu))
                .environment(\.readccMediaGlassEnabled, settings.interfaceFrostedGlass)
                .onAppear { ReadccMediaLifecycleHost.show(.film) }
                .onDisappear { ReadccMediaLifecycleHost.hide(.film) }
        case .shortDrama:
            IDJNativeDestination(isLibrary: isLibrary, onClose: onClose, categoryMenu: AnyView(categoryMenu))
                .environment(\.readccMediaGlassEnabled, settings.interfaceFrostedGlass)
                .onAppear { ReadccMediaLifecycleHost.show(.shortDrama) }
                .onDisappear { ReadccMediaLifecycleHost.hide(.shortDrama) }
        }
    }

    private var categoryMenu: some View {
        RootTabMediaMenuItems(
            tab: isLibrary ? .bookshelf : .explore,
            onSelect: { next, _ in
                // Do not dismiss/re-present the fullScreenCover or the reading NavigationStack.
                categoryActionCoordinator.perform { selectedKind = next }
            },
            onDefault: { _ in
                if selectedKind == .music, let onReturnToBookshelf {
                    onReturnToBookshelf()
                } else {
                    onClose()
                }
            },
            currentKind: selectedKind
        )
    }
}
