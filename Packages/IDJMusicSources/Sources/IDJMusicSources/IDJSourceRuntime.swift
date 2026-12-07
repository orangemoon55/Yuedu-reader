// Readcc adaptation of iDuanJu LXMusicRuntime (GPL-3.0), pinned 8c7bea88.
import Foundation

/// Native failures retain the upstream QuickJS error code and raw JSON for diagnostics.
/// Do not persist rawJSON: imported scripts may put sensitive values in their own errors.
public struct IDJRuntimeError: LocalizedError, Sendable {
    public let code: String
    public let message: String
    public let stage: String
    public let rawJSON: String?
    public init(code: String, message: String, stage: String, rawJSON: String? = nil) {
        self.code = code; self.message = message; self.stage = stage; self.rawJSON = rawJSON
    }
    public var errorDescription: String? { "[\(code)] \(stage): \(message)" }
}

/// One owned QuickJS session. No WebKit, JavaScriptCore, STV app models or ambient network.
/// The caller must approve script trust before load. Production must supply its existing
/// bounded, DNS-pinned HTTP transport; absence of a transport deliberately denies HTTP.
@MainActor
public final class IDJSourceRuntime {
    public typealias HTTPTransport = @MainActor (URL, String, [String: String], Data?, Bool, TimeInterval) async throws -> [String: Any]
    public private(set) var initializationJSON = "{}"
    public private(set) var updateNotice: String?
    public var isUsable: Bool { engine.session.failure == nil }
    public var activeHTTPCount: Int { engine.session.hasHTTP ? 1 : 0 }
    private var declaredSources: [String: Any] = [:]
    private let engine: IDJEngine
    private init(httpTransport: HTTPTransport?) { engine = IDJEngine(transport: httpTransport) }

    public static func load(script: String, name: String = "", httpTransport: HTTPTransport? = nil,
                            sessionOwner: (@MainActor (IDJSourceRuntime) -> Void)? = nil) async throws -> IDJSourceRuntime {
        guard !script.isEmpty, script.utf8.count <= 3 * 1024 * 1024, !script.contains("\0"), name.utf8.count <= 1024 else {
            throw IDJRuntimeError(code: "E_SCRIPT", message: "invalid script size or NUL", stage: "load")
        }
        try Task.checkCancellation()
        guard let url = Bundle.module.url(forResource: "LXBootstrap", withExtension: "js") else {
            throw IDJRuntimeError(code: "E_RESOURCE", message: "LXBootstrap.js missing", stage: "load")
        }
        let resource = try String(contentsOf: url, encoding: .utf8)
        var info: [String: String] = ["name": name, "description": "", "version": "", "author": "", "homepage": "", "rawScript": script]
        // Metadata only; never fetch or open author/homepage/update URLs.
        for key in ["name", "description", "version", "author", "homepage"] {
            let regex = try NSRegularExpression(pattern: "(?m)^\\s*(?:/\\*+|\\*|//)?\\s*@" + key + "[ \\t]+([^\\r\\n]*)")
            let range = NSRange(script.startIndex..., in: script)
            if let match = regex.firstMatch(in: script, range: range), let r = Range(match.range(at: 1), in: script) {
                info[key] = String(script[r].prefix(1024)).trimmingCharacters(in: .whitespaces)
            }
        }
        guard let compatibilityURL = Bundle.module.url(forResource: "CodaCompatibility", withExtension: "js") else {
            throw IDJRuntimeError(code: "E_RESOURCE", message: "CodaCompatibility.js missing", stage: "load")
        }
        let compatibility = try String(contentsOf: compatibilityURL, encoding: .utf8)
        let prelude = resource.replacingOccurrences(of: "__IDJ_SCRIPT_INFO__", with: try IDJJSON.encode(info))
        let runtime = IDJSourceRuntime(httpTransport: httpTransport)
        sessionOwner?(runtime) // Bind ownership before any imported script executes.
        do {
            let raw = try await runtime.engine.initialize(prelude: prelude + "\n" + compatibility, script: script)
            guard let root = try IDJJSON.parse(raw) as? [String: Any], root["hasHandler"] as? Bool == true,
                  let inited = root["inited"] as? [String: Any],
                  let sources = inited["sources"] as? [String: Any], !sources.isEmpty, sources.count <= 64 else {
                throw IDJRuntimeError(code: "E_INIT", message: "lx.on(request) and lx.send(inited,{sources}) required", stage: "load")
            }
            runtime.declaredSources = sources
            runtime.initializationJSON = try IDJJSON.encode(inited)
            if let notice = root["updateAlert"] as? [String: Any], let log = notice["log"] as? String {
                runtime.updateNotice = String(log.prefix(1024))
            }
            try Task.checkCancellation()
            guard runtime.isUsable else { throw runtime.engine.session.failure! }
            return runtime
        } catch { runtime.close(); throw error }
    }

    /// Required facade: takes bare musicInfo, wraps it once as LX info.type/musicInfo.
    public func invoke(source: String, action: String, musicInfoJSON: String, quality: String = "128k") async throws -> String {
        let musicInfo = try IDJJSON.parse(musicInfoJSON)
        guard musicInfo is [String: Any] else { throw IDJRuntimeError(code: "E_INPUT", message: "musicInfo must be an object", stage: "invoke") }
        return try await invoke(action: action, provider: source,
                                infoJSON: IDJJSON.encode(["type": quality, "musicInfo": musicInfo]))
    }

    /// Production Coda seam: infoJSON is ALREADY the full LX info object (including
    /// search keyword/limit or musicUrl type/musicInfo). Preserve it without wrapping.
    public func invoke(action: String, provider: String, infoJSON: String) async throws -> String {
        guard isUsable else { throw engine.session.failure! }
        guard !action.isEmpty, action.utf8.count <= 128, !provider.isEmpty, provider.utf8.count <= 128,
              infoJSON.utf8.count <= 384 * 1024,
              let info = try IDJJSON.parse(infoJSON) as? [String: Any] else {
            throw IDJRuntimeError(code: "E_INPUT", message: "invalid LX invocation", stage: "invoke")
        }
        guard let declared = declaredSources[provider] as? [String: Any],
              let actions = declared["actions"] as? [String], actions.contains(action) else {
            throw IDJRuntimeError(code: "E_UNSUPPORTED", message: "source/action not declared by initialized script", stage: "invoke")
        }
        if action == "musicUrl", let quality = info["type"] as? String,
           let qualities = declared["qualitys"] as? [String] ?? declared["qualities"] as? [String], !qualities.contains(quality) {
            throw IDJRuntimeError(code: "E_UNSUPPORTED", message: "quality not declared", stage: "invoke")
        }
        let payload = try IDJJSON.encode(["source": provider, "action": action, "info": info])
        do { return try await engine.invoke(expression: "globalThis.__lxDispatch(\(payload))") }
        catch { close(); throw error }
    }
    /// Idempotent, cancels native HTTP and atomically interrupts JS. The worker alone
    /// destroys the box after evaluation unwinds; close never frees a running VM.
    public func close() { engine.close() }
    deinit { engine.close() }
}

internal enum IDJJSON {
    static func parse(_ text: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
    }
    static func encode(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        guard data.count <= 4 * 1024 * 1024 else {
            throw IDJRuntimeError(code: "E_LIMIT", message: "JSON exceeds host boundary", stage: "serialize")
        }
        return String(decoding: data, as: UTF8.self)
    }
}
