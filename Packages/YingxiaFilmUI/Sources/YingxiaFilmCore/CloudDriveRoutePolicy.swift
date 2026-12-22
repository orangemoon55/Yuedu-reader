import Foundation

/// Keeps episode pickers focused on routes that can start now. No-login drives remain visible;
/// authenticated drives require the matching saved account before their line is offered. A
/// CatPawOpen source can own its sign-in flow, so its routes must stay selectable.
public enum CloudDriveRoutePolicy {
    public static func isAvailable(flag: String, accounts: CloudDriveAccounts, allowSourceSignIn: Bool = false) -> Bool {
        if allowSourceSignIn { return true }
        let text = flag.lowercased()
        if contains(text, ["百度", "度盘", "嘟嘟", "baidu"]) {
            return nonempty(accounts.baiduCookie)
        }
        if contains(text, ["阿狸", "阿里", "aliyun"]) {
            return !accounts.token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if contains(text, ["115", "一一五"]) {
            return nonempty(accounts.pan115Cookie)
        }
        if contains(text, ["夸克", "夸父", "quark"]) {
            return nonempty(accounts.quarkCookie)
        }
        if text.hasPrefix("uc") || text.contains("uc网盘") || text.contains("优汐") {
            return !accounts.ucCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !accounts.ucToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if text.contains("迅雷") || text.contains("xunlei") {
            return accounts.xunlei.map { !$0.deviceId.isEmpty && !$0.deviceSign.isEmpty && !$0.peerId.isEmpty } ?? false
        }
        // Wex-family sources commonly expose a source-defined label. If the app has
        // adopted their sign-in preferences, allow it; otherwise keep the route hidden.
        if text.contains("wex") || text.contains("微云") {
            return !(accounts.wexPreferences ?? [:]).isEmpty
        }
        // Other source-defined routes may be genuinely public; leave those available.
        return true
    }

    private static func contains(_ text: String, _ needles: [String]) -> Bool {
        needles.contains(where: { text.contains($0) })
    }

    private static func nonempty(_ value: String?) -> Bool {
        !(value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
