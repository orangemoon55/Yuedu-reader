import Foundation

enum YingxiaOfflineDownloadError: LocalizedError {
    case verifiedDownloadUnavailable
    var errorDescription: String? {
        "映匣当前音源未提供可验证的离线下载授权、摘要与文件描述，仅支持在线播放；已有下载和本地文件不受影响"
    }
}
