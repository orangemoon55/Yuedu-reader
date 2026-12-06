import Foundation

extension NeteaseMusicCatalog {
    public func nativeSongDetails(ids: [String]) async throws -> Data {
        guard !ids.isEmpty, ids.count <= 200,
              ids.allSatisfy({ Int($0).map { $0 > 0 } ?? false }) else {
            throw MusicProviderError.invalidResponse("Invalid NetEase song identity")
        }
        let url = MusicHTTP.url("https://music.163.com/api/song/detail/", [
            ("ids", "[" + ids.joined(separator: ",") + "]")
        ])
        let json = try await neteaseJSON(url)
        try Task.checkCancellation()
        return try JSONEncoder().encode(json)
    }
}

extension QQMusicCatalog {
    /// Read-only native metadata via the existing anonymous Yingxia transport.
    /// Endpoint/method/track_info shape also corroborated by retained Coda QQ API.
    public func nativeSongDetails(mid: String) async throws -> MusicTrack {
        guard !mid.isEmpty, mid.utf8.count <= 128,
              mid.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }) else {
            throw MusicProviderError.invalidResponse("Invalid QQ song MID")
        }
        let json = try await call(module: "music.pf_song_detail_svr", method: "get_song_detail_yqq",
                                  param: ["song_mid": mid])
        guard let raw = json[path: "req", "data", "track_info"],
              let track = Self.track(raw), track.ids[.qq] == mid,
              track.catalogPlaybackFee != nil else {
            throw MusicProviderError.invalidResponse("QQ native rights metadata unavailable")
        }
        return track
    }
}
