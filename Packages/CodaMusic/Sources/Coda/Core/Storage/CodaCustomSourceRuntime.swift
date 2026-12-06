import Foundation
import CoreFoundation
import CryptoKit
@preconcurrency import WebKit

enum CodaSourceRuntimeError: LocalizedError {
    case unsupported, invalidScript, timeout, sourceFailed, invalidResponse, removed
    var errorDescription: String? {
        switch self {
        case .unsupported: return String(localized: "目前只接受 LX 格式的 JS 音源。")
        case .invalidScript: return String(localized: "音源无法初始化，请检查 JS 格式。")
        case .timeout: return String(localized: "音源执行逾时，请重试或切换音源。")
        case .sourceFailed: return String(localized: "音源请求失败，请重试或切换平台。")
        case .invalidResponse: return String(localized: "音源没有返回有效的歌曲或播放地址。")
        case .removed: return String(localized: "此 JS 音源已移除，请重新导入。")
        }
    }
}

/// Renewable per-second work allowance, not a lifetime cap after 64 songs.
/// Output is charged as well, so repeated small compressed bombs remain bounded.
struct CodaSourceCryptoBudget {
    static let maximumCalls = 512
    static let maximumBytes = 8 * 1024 * 1024
    private var windowStart: TimeInterval?
    private var calls = 0
    private var bytes = 0

    mutating func consume(inputBytes: Int, now: TimeInterval) -> Bool {
        guard now.isFinite, inputBytes >= 0 else { return false }
        if windowStart == nil || now < windowStart! || now - windowStart! >= 1 {
            windowStart = now; calls = 0; bytes = 0
        }
        guard calls < Self.maximumCalls, inputBytes <= Self.maximumBytes - bytes else { return false }
        calls += 1; bytes += inputBytes
        return true
    }

    mutating func chargeOutput(_ count: Int) -> Bool {
        guard count >= 0, count <= Self.maximumBytes - bytes else { return false }
        bytes += count
        return true
    }
}

@MainActor
private final class CodaSourceMessageProxy: NSObject, WKScriptMessageHandler {
    weak var owner: CodaCustomSourceRuntime?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String, text.utf8.count <= 3 * 1024 * 1024 else { return }
        owner?.receive(text)
    }
}

/// User JS runs in a separate, nonpersistent WebKit content process, never on the native UI
/// thread. CSP blocks script-controlled networking; only the explicit LX HTTP bridge is allowed.
@MainActor
final class CodaCustomSourceRuntime: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// Native-only injection for offline tests; JS cannot select a transport or
    /// bypass URL/header policy. Production always uses the pinned HTTPS client.
    typealias HTTPTransport = @MainActor (URL, String, [String: String], Data?, Bool, TimeInterval) async throws -> [String: Any]
    private var httpTransport: HTTPTransport = { url, method, headers, body, binary, timeout in
        try await CodaPinnedHTTP.perform(url: url, method: method, headers: headers, body: body, binary: binary, timeout: timeout)
    }
    private let webView: WKWebView
    private let bridge: CodaSourceMessageProxy
    private var script = ""
    private var bootstrap = ""
    private var pending: [String: CheckedContinuation<String, Error>] = [:]
    private var deadlines: [String: Task<Void, Never>] = [:]
    private struct HTTPRequest {
        let generation: UUID
        let task: Task<Void, Never>
    }
    private var http: [String: HTTPRequest] = [:]
    private var closed = false
    private var trustLease: CodaSourceLease?
    private var checkTrust: @MainActor () throws -> Void = {}
    private final class WeakRuntime {
        weak var value: CodaCustomSourceRuntime?
        init(_ value: CodaCustomSourceRuntime) { self.value = value }
    }
    private static var live: [UUID: WeakRuntime] = [:]
    private let runtimeID = UUID()
    static func revokeSource(_ sourceID: String) {
        let victims = live.values.compactMap(\.value).filter { $0.trustLease?.sourceID == sourceID }
        for runtime in victims { runtime.close() }
        live = live.filter { $0.value.value != nil }
    }
    var isUsable: Bool { !closed }
    var activeHTTPCount: Int { http.count }
    private var scriptEvaluated = false
    private var initializationPayload: String?
    private(set) var initializationJSON = "{}"
    private var permitsHTTP = false
    private var cryptoBudget = CodaSourceCryptoBudget()
    private(set) var updateNotice: String?

    private override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.processPool = WKProcessPool()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        bridge = CodaSourceMessageProxy()
        configuration.userContentController.add(bridge, name: "codaSource")
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        bridge.owner = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    static func load(script: String, name: String = "", lease: CodaSourceLease? = nil,
                     checkTrust: @escaping @MainActor () throws -> Void = {},
                     httpTransport: HTTPTransport? = nil) async throws -> CodaCustomSourceRuntime {
        try CodaMediaPolicy.validateScript(script)
        let bootstrap = try CodaSourceBootstrap.source(script: script, fallbackName: name)
        let runtime = CodaCustomSourceRuntime()
        runtime.trustLease = lease; runtime.checkTrust = checkTrust
        if let httpTransport { runtime.httpTransport = httpTransport }
        live[runtime.runtimeID] = WeakRuntime(runtime)
        try runtime.checkTrust()
        // load is reached only after approval or an existing verified lease.
        // LX scripts may request configuration before sending EVENT_NAMES.inited;
        // allow that same pinned, bounded HTTP bridge during initialization.
        runtime.permitsHTTP = true
        runtime.script = script
        runtime.bootstrap = bootstrap
        do {
            // WebKit independently blocks every script-originated subresource request,
            // even if imported code mutates its DOM/CSP. Only the native bridge can I/O.
            let rules: WKContentRuleList = try await withCheckedThrowingContinuation { continuation in
                WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "CodaCustomSourceDenyNetwork-v1",
                    encodedContentRuleList: #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}}]"#) { list, error in
                    if let list { continuation.resume(returning: list) }
                    else { continuation.resume(throwing: error ?? CodaSourceRuntimeError.invalidScript) }
                }
            }
            runtime.webView.configuration.userContentController.add(rules)
            runtime.initializationJSON = try await runtime.wait(id: "ready") {
                runtime.webView.loadHTMLString("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; connect-src 'none'; form-action 'none'; base-uri 'none'; frame-src 'none'\"><title>Music source</title>", baseURL: nil)
            }
            try Task.checkCancellation()
            guard runtime.isUsable else { throw CodaSourceRuntimeError.sourceFailed }
            return runtime
        } catch { runtime.close(); throw error }
    }

    func invoke(action: String, provider: String, infoJSON: String) async throws -> String {
        try checkTrust()
        if let trustLease, trustLease.provider != provider { throw CodaSourceRuntimeError.removed }
        guard !closed, let info = try? JSONSerialization.jsonObject(with: Data(infoJSON.utf8)),
              let payload = try? JSONSerialization.data(withJSONObject: ["action": action, "source": provider, "info": info]),
              let text = String(data: payload, encoding: .utf8) else { throw CodaSourceRuntimeError.invalidResponse }
        permitsHTTP = true
        let id = UUID().uuidString
        return try await wait(id: id) {
            self.evaluate("__codaSourceInvoke(\(Self.literal(id)),\(text))", requestID: id)
        }
    }

    private func wait(id: String, start: () -> Void) async throws -> String {
        try checkTrust()
        if Task.isCancelled { close(); throw CancellationError() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending[id] = continuation
                deadlines[id] = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    self?.finish(id, .failure(CodaSourceRuntimeError.timeout))
                    self?.close()
                }
                start()
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                self?.finish(id, .failure(CancellationError()))
                self?.close()
            }
        }
    }

    private func finish(_ id: String, _ result: Result<String, Error>) {
        deadlines.removeValue(forKey: id)?.cancel()
        pending.removeValue(forKey: id)?.resume(with: result)
    }

    private func evaluate(_ text: String, requestID: String?) {
        guard !closed else { return }
        webView.evaluateJavaScript(text) { [weak self] _, error in
            guard error != nil else { return }
            if let requestID { self?.finish(requestID, .failure(CodaSourceRuntimeError.invalidScript)) }
            self?.close()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !closed, pending["ready"] != nil else { return }
        webView.evaluateJavaScript(bootstrap) { [weak self] _, error in
            guard let self else { return }
            if error != nil { self.finish("ready", .failure(CodaSourceRuntimeError.invalidScript)); return }
            self.webView.evaluateJavaScript(self.script + "\n;__codaSourceDidEvaluate();void 0;") { [weak self] _, error in
                guard let self, !self.closed else { return }
                if error != nil {
                    self.finish("ready", .failure(CodaSourceRuntimeError.invalidScript)); self.close(); return
                }
                self.scriptEvaluated = true
                self.finishInitializationIfReady()
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(!scriptEvaluated && navigationAction.request.url?.scheme == "about" ? .allow : .cancel)
    }

    /// No JSContext/native objects are exposed. Prompt is an internal synchronous
    /// crypto-only message, never UI, HTTP, storage or arbitrary native execution.
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        do { try checkTrust() } catch { close(); completionHandler(nil); return }
        guard !closed, frame.isMainFrame, prompt == "coda.crypto",
              let text = defaultText, text.utf8.count <= 384 * 1024,
              cryptoBudget.consume(inputBytes: text.utf8.count, now: ProcessInfo.processInfo.systemUptime),
              let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let action = value["action"] as? String, let arguments = value["args"] as? [Any],
              arguments.count <= 4 else { completionHandler(nil); return }
        func reply(_ result: String?) {
            guard let result, cryptoBudget.chargeOutput(result.utf8.count) else { completionHandler(nil); return }
            completionHandler(result)
        }
        if action == "random" {
            // JSON booleans bridge through NSNumber too; never accept true as 1.
            guard arguments.count == 1, let count = arguments[0] as? NSNumber,
                  CFGetTypeID(count) != CFBooleanGetTypeID(), count.doubleValue.isFinite,
                  count.doubleValue >= 0, count.doubleValue <= Double(LXNativeCrypto.maximumInputBytes),
                  count.doubleValue.rounded(.towardZero) == count.doubleValue else { completionHandler(nil); return }
            reply(LXNativeCrypto.randomBytes(count: count.intValue)); return
        }
        guard let args = arguments as? [String], args.allSatisfy({ $0.utf8.count <= 350 * 1024 }) else { completionHandler(nil); return }
        switch action {
        case "md5" where args.count == 1 && args[0].utf8.count <= 256 * 1024:
            reply(Insecure.MD5.hash(data: Data(args[0].utf8)).map { String(format: "%02x", $0) }.joined())
        case "aes" where args.count == 4:
            reply(LXNativeCrypto.aesEncrypt(data: args[0], key: args[1], iv: args[2], mode: args[3]))
        case "rsa" where args.count == 2:
            guard args[0].utf8.count <= 2048, args[1].utf8.count <= 8192 else { completionHandler(nil); return }
            reply(LXNativeCrypto.rsaEncrypt(data: args[0], publicKey: args[1]))
        case "zlib" where args.count == 2:
            reply(LXNativeCrypto.zlib(data: args[0], operation: args[1]))
        default: completionHandler(nil)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { close() }

    func close() {
        guard !closed else { return }; closed = true
        Self.live[runtimeID] = nil
        for request in http.values { request.task.cancel() }; http.removeAll()
        for task in deadlines.values { task.cancel() }; deadlines.removeAll()
        let waiting = pending; pending.removeAll()
        for continuation in waiting.values { continuation.resume(throwing: CodaSourceRuntimeError.sourceFailed) }
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "codaSource")
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    nonisolated static func literal(_ string: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: string, options: [.fragmentsAllowed])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    fileprivate func receive(_ text: String) {
        do { try checkTrust() } catch { close(); return }
        guard !closed, text.utf8.count <= 4 * 1024 * 1024,
              let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let kind = value["kind"] as? String else { return }
        let id = value["id"] as? String ?? ""
        switch kind {
        case "inited", "result":
            guard let payload = value["data"],
                  let data = try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed, .sortedKeys]),
                  let json = String(data: data, encoding: .utf8) else {
                finish(kind == "inited" ? "ready" : id, .failure(CodaSourceRuntimeError.invalidResponse)); return
            }
            if kind == "inited" {
                guard initializationPayload == nil else { return }
                initializationPayload = json
                finishInitializationIfReady()
            } else { finish(id, .success(json)) }
        case "updateAlert":
            if updateNotice == nil, let notice = value["data"] as? [String: Any], let log = notice["log"] as? String {
                updateNotice = String(log.prefix(1024)) // deliberately no auto-open/update download
            }
        case "failure": finish(id, .failure(CodaSourceRuntimeError.sourceFailed))
        case "cancelHTTP":
            // Cancellation is not termination: keep this slot counted and its
            // handle reachable until that exact generation actually exits.
            http[id]?.task.cancel()
        case "http": startHTTP(id, value)
        default: break
        }
    }

    private func finishInitializationIfReady() {
        if scriptEvaluated, let initializationPayload {
            finish("ready", .success(initializationPayload))
        }
    }

    private func startHTTP(_ id: String, _ value: [String: Any]) {
        do { try checkTrust() } catch { close(); return }
        guard permitsHTTP, !id.isEmpty, id.utf8.count <= 100, http.count < 8, http[id] == nil,
              let address = value["url"] as? String, let url = URL(string: address),
              CodaSourceNetworkPolicy.allowedRequestURL(url) else {
            replyHTTP(id, error: "HTTP request rejected", response: nil); return
        }
        let options = value["options"] as? [String: Any] ?? [:]
        let method = (options["method"] as? String ?? "GET").uppercased()
        var headers = options["headers"] as? [String: String] ?? [:]
        func contentType(_ value: String) {
            if !headers.keys.contains(where: { $0.lowercased() == "content-type" }) { headers["Content-Type"] = value }
        }
        let body: Data?
        if let encoded = options["bodyBase64"] as? String {
            guard encoded.utf8.count <= 350 * 1024, let bytes = Data(base64Encoded: encoded) else {
                replyHTTP(id, error: "Invalid binary body", response: nil); return
            }
            body = bytes
        } else if options["hasBody"] as? Bool == true {
            if let string = options["body"] as? String { body = Data(string.utf8) }
            else {
                do {
                    body = try JSONSerialization.data(withJSONObject: options["body"] ?? NSNull(), options: [.fragmentsAllowed])
                    contentType("application/json")
                } catch { replyHTTP(id, error: "Invalid JSON request body", response: nil); return }
            }
        } else if let form = (options["form"] as? [String: Any]) ?? (options["formData"] as? [String: Any]) {
            var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
            let encoded = form.sorted(by: { $0.key < $1.key }).map { key, value in
                (key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "=" +
                (String(describing: value).addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
            }.joined(separator: "&")
            body = Data(encoded.utf8); contentType("application/x-www-form-urlencoded")
        } else if let form = options["formData"] as? String {
            body = Data(form.utf8); contentType("application/x-www-form-urlencoded")
        } else { body = nil }
        guard CodaSourceNetworkPolicy.allowedRequestMethod(method),
              (CodaSourceNetworkPolicy.requestMethodAllowsBody(method) || body == nil),
              (body?.count ?? 0) <= 256 * 1024 else {
            replyHTTP(id, error: "Request method or body rejected", response: nil); return
        }
        do { try CodaSourceNetworkPolicy.validateRequestHeaders(headers) }
        catch { replyHTTP(id, error: "Request headers rejected", response: nil); return }
        let generation = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.http[id]?.generation == generation { self.http.removeValue(forKey: id) }
            }
            do {
                try self.checkTrust()
                let requestedMS = options["timeout"] as? Double ?? 0
                let timeout = requestedMS.isFinite && requestedMS > 0 ? min(30, max(0.001, requestedMS / 1000)) : 20
                let response = try await self.httpTransport(url, method, headers, body, options["binary"] as? Bool == true, timeout)
                try self.checkTrust()
                // Preserve exact text here; the production preload parses JSON
                // (including null/number/bool/string) unless json:false. Binary
                // remains Base64 until the JS boundary creates Uint8Array.
                try Task.checkCancellation()
                self.replyHTTP(id, error: nil, response: response)
            } catch {
                if !Task.isCancelled { self.replyHTTP(id, error: "HTTP request rejected or failed", response: nil) }
            }
        }
        http[id] = HTTPRequest(generation: generation, task: task)
    }

    private func replyHTTP(_ id: String, error: String?, response: [String: Any]?) {
        guard !closed else { return }
        let json = response.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        evaluate("__codaSourceHTTP(\(Self.literal(id)),\(error.map(Self.literal) ?? "null"),\(json))", requestID: nil)
    }

}
