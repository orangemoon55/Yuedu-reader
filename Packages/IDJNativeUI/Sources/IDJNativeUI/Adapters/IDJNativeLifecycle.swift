// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import SwiftUI
import UIKit
import WebKit

@MainActor enum IDJNativeWebStorage {
    static let shared = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "613E50D2-B7A6-5333-A39A-1566D21817D4")!)
}

/// Host may expose this mask from its existing application delegate. No extra delegate is installed.
@MainActor public enum IDJNativeLifecycle {
    public static var requestedOrientationMask: UIInterfaceOrientationMask { OrientationGate.mask }
    public static var onOrientationMaskChanged: (@MainActor (UIInterfaceOrientationMask) -> Void)?
    public static var allowsAutomaticWebDAVSync = false
    static var prepared = false
    public static func prepareLocalState() {
        guard !prepared else { return }
        prepared = true
        CFSolver.install()
        _ = AppThemeStore.shared
        _ = CMSStore.shared
        _ = PluginStore.shared
    }
    public static func didEnterBackground() {
        Task {
            await AppBackup.writeAutoBackupIfNeeded()
            if allowsAutomaticWebDAVSync { await WebDAVSync.shared.autoSyncIfNeeded() }
        }
    }
    public static func didBecomeActive() {
        if allowsAutomaticWebDAVSync {
            Task { await WebDAVSync.shared.autoSyncIfNeeded() }
        }
    }
}

public struct IDJNativePythonStatus: Sendable {
    public let filesAvailable: Bool
    public let version: String?
    public let liveThreads: Int
    public let message: String
}

/// Optional Python remains a real dlopen/C API adapter, not a fake success provider.
public enum IDJNativeRuntimeStatus {
    public static var python: IDJNativePythonStatus {
        IDJNativePythonStatus(filesAvailable: PythonRuntime.isAvailable,
                              version: PythonRuntime.shared.version,
                              liveThreads: PythonRuntime.liveThreads,
                              message: PythonRuntime.shared.statusMessage)
    }
}

@MainActor struct IDJRuntimeStatusView: View {
    @State private var status = IDJNativeRuntimeStatus.python
    var body: some View {
        ScrollView {
            DSSection("Python 脚本运行时", footer: "Python 为原上游可选组件；未嵌入时 Python 站点会显示真实缺件状态，不会伪装执行成功。") {
                DSRow("文件", value: status.filesAvailable ? "存在" : "未嵌入")
                DSRow("解释器", value: status.version ?? "尚未启动")
                DSRow("活动线程", value: "\(status.liveThreads)")
                Text(status.message).padding(16).textSelection(.enabled)
                DSRow("刷新状态", icon: "arrow.clockwise") { status = IDJNativeRuntimeStatus.python }
            }
        }
        .dsNavigation("运行时状态")
    }
}
