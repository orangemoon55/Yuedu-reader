import Foundation
// Exact shared redirect guard from STV/Music/MusicLoginViews.swift; no music UI/runtime.
enum IDJPluginLoginRedirectPolicy {
    private static let allowedSchemes: Set<String> = ["http", "https", "about", "data", "blob", "javascript"]

    private static let blockedHosts: Set<String> = [
        "a.app.qq.com",
        "apps.apple.com",
        "itunes.apple.com",
        "android.myapp.com",
        "sj.qq.com",
        "durl.kugou.com",
        "dl.kugou.com",
        "down.kugou.com",
        "download.kugou.com",
        "t.kugou.com",
        "m.kugou.com",
        "lf-luna.douyin.com",
        "d.douyin.com",
        "v.douyin.com",
        "zlink.fqnovel.com"
    ]

    private static let blockedPathFragments: [String] = [
        "/m/applink",
        "/applink",
        "/openapp",
        "/appdownload",
        "/download/app",
        "/download_app",
        "/luna/download",
        "/qishui/download",
        "/store/app",
        "/m/down",
        "/r/redirect",
        "/client/download",
        "openinapp"
    ]

    static func shouldBlock(url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return false }
        if !allowedSchemes.contains(scheme) { return true }
        guard scheme == "http" || scheme == "https" else { return false }
        let host = (url.host ?? "").lowercased()
        if blockedHosts.contains(host) { return true }
        let lowerAbs = url.absoluteString.lowercased()
        if blockedPathFragments.contains(where: { lowerAbs.contains($0) }) { return true }
        return false
    }

}
