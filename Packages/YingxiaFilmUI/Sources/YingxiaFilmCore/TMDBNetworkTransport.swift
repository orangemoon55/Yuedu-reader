import Foundation

extension TMDBServiceSettings {
    /// Direct requests retain the caller's cache/session. Only the explicitly
    /// configured TMDB proxy enters the embedded mobile HTTP/SOCKS transport.
    func data(for request: URLRequest, session: URLSession) async throws -> Data {
        #if os(iOS) || os(tvOS)
        if let proxy = try proxyConfiguration() {
            guard let url = request.url else { throw URLError(.badURL) }
            let response = try await MobileMediaServices.call("tmdb.fetch", [
                "url": .string(url.absoluteString),
                "proxy": .object(proxy.mapValues(JSONValue.string)),
                "headers": .object((request.allHTTPHeaderFields ?? [:]).mapValues(JSONValue.string)),
            ])
            guard let encoded = response.object?["data"]?.string, let data = Data(base64Encoded: encoded) else {
                throw URLError(.cannotDecodeContentData)
            }
            return data
        }
        #endif
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            throw TMDBMatch.Failure(code: "http", message: "HTTP \(http.statusCode)")
        }
        return data
    }

    public static func artworkData(for url: URL, headers: [String: String] = [:]) async throws -> Data {
        let settings = load()
        let official = ["image.tmdb.org", "images.tmdb.org"].contains(url.host?.lowercased() ?? "") && url.path.hasPrefix("/t/p/")
        var request = URLRequest(url: artworkURL(url, settings: settings), timeoutInterval: official ? 10 : 30)
        request.allHTTPHeaderFields = headers
        if official, headers.isEmpty, url.scheme == "https", url.query == nil, url.user == nil, url.password == nil, url.port == nil {
            do { return try await settings.data(for: request, session: .shared) }
            catch {
                // No private hosts, custom headers, query strings or credentials
                // are sent to an alternate CDN. Preserve the configured proxy.
                guard !settings.enabled, TMDBMatch.canUseAlternateRequest(error) || TMDBMatch.transient(error),
                      var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw error }
                try Task.checkCancellation()
                parts.host = url.host == "images.tmdb.org" ? "image.tmdb.org" : "images.tmdb.org"
                guard let alternative = parts.url else { throw error }
                return try await settings.data(for: URLRequest(url: alternative, timeoutInterval: 8), session: .shared)
            }
        }
        if settings.isArtwork(url) { return try await settings.data(for: request, session: .shared) }
        return try await HTTPClient().get(url, headers: headers).0
    }
}
