import Foundation

/// A resolved URL and its headers are one capability: no CDN rewriting,
/// redirects, cookie jar or URL cache may silently change its recipient.
enum YingxiaStreamDownload {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func download(_ request: URLRequest) async throws -> (URL, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var exact = request
        exact.httpShouldHandleCookies = false
        let (file, response) = try await session.download(for: exact)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              response.url == request.url else {
            try? FileManager.default.removeItem(at: file)
            throw URLError(.badServerResponse)
        }
        return (file, response)
    }
}
