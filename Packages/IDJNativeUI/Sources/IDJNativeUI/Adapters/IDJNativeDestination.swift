// SPDX-License-Identifier: GPL-3.0-only
// Host boundary for native iDuanJu. No Readcc app-module import; no replacement App/delegate.
import SwiftUI
import UIKit
import ReadccMediaChrome

@MainActor
public struct IDJNativeDestination: View {
    private let isLibrary: Bool
    private let onClose: () -> Void
    private let categoryMenu: AnyView?
    @ObservedObject private var theme = AppThemeStore.shared
    @ObservedObject private var statusBar = StatusBarGate.shared
    @Environment(\.scenePhase) private var scenePhase
    public init(isLibrary: Bool, onClose: @escaping () -> Void, categoryMenu: AnyView? = nil) {
        self.isLibrary = isLibrary
        self.onClose = onClose
        self.categoryMenu = categoryMenu
        IDJNativeLifecycle.prepareLocalState()
    }
    public var body: some View {
        RootTabView(isLibrary: isLibrary)
            .defaultAppStorage(IDJNativeStorage.defaults)
            .environment(\.appVisualTheme, theme.visualTheme)
            .preferredColorScheme(theme.appearance.colorScheme)
            .statusBarHidden(statusBar.hidden)
            .task { await CFCookies.restoreFromWebKit() }
            .onChange(of: scenePhase) { phase in
                if phase == .background { IDJNativeLifecycle.didEnterBackground() }
                if phase == .active { IDJNativeLifecycle.didBecomeActive() }
            }
            .environment(\.dramaCategoryMenu, categoryMenu)
            .overlay(alignment: .topLeading) {
                if categoryMenu == nil {
                    Button(action: onClose) {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                            .readccMediaGlass(cornerRadius: 22)
                    }
                    .accessibilityLabel("返回书架")
                    .accessibilityIdentifier("idj.host.close")
                }
            }
    }
}

/// Single namespace for manual defaults, @AppStorage and all native local files.
/// No credential or legacy defaults are read/imported automatically.
enum IDJNativeStorage {
    static let namespace = "org.readcc.IDJNativeUI"
    static let defaults = UserDefaults(suiteName: namespace)!
    // Memory-isolated HTTP cookies; persisted site state is restored from this module's WebKit store.
    static let cookies: HTTPCookieStorage = URLSessionConfiguration.ephemeral.httpCookieStorage!
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = cookies
        c.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 64 << 20,
                              directory: urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("URLCache"))
        return URLSession(configuration: c)
    }()
    static func urls(for directory: FileManager.SearchPathDirectory,
                     in domain: FileManager.SearchPathDomainMask) -> [URL] {
        FileManager.default.urls(for: directory, in: domain).map { base in
            let url = base.appendingPathComponent(namespace, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
    }
    static var temporaryDirectory: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(namespace, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
