// STAGED REPLACEMENT ONLY: Coda/Core/Storage/CodaCustomSourceRuntime.swift
// Imports the pinned GPL-3.0 iDuanJu QuickJS implementation, not the old WebKit host.
import Foundation
import IDJMusicSources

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


/// Trust and media policy remain Coda-owned. This adapter has no alternate network
/// path: every host HTTP call uses exactly the existing pinned and cancellable client.
@MainActor
final class CodaCustomSourceRuntime {
    typealias HTTPTransport = IDJSourceRuntime.HTTPTransport
    private var engine: IDJSourceRuntime?
    private var closed = false
    private var lease: CodaSourceLease?
    private var checkTrust: @MainActor () throws -> Void = {}
    private let runtimeID = UUID()
    private final class Weak {
        weak var value: CodaCustomSourceRuntime?
        init(_ value: CodaCustomSourceRuntime) { self.value = value }
    }
    private static var live: [UUID: Weak] = [:]
    var isUsable: Bool { !closed && engine?.isUsable == true }
    var activeHTTPCount: Int { engine?.activeHTTPCount ?? 0 }
    var initializationJSON: String { engine?.initializationJSON ?? "{}" }
    var updateNotice: String? { engine?.updateNotice }

    static func revokeSource(_ sourceID: String) {
        for runtime in live.values.compactMap(\.value) where runtime.lease?.sourceID == sourceID { runtime.close() }
        live = live.filter { $0.value.value != nil }
    }
    static func load(script: String, name: String = "", lease: CodaSourceLease? = nil,
                     checkTrust: @escaping @MainActor () throws -> Void = {},
                     httpTransport: HTTPTransport? = nil) async throws -> CodaCustomSourceRuntime {
        try CodaMediaPolicy.validateScript(script)
        try checkTrust() // BEFORE evaluating imported code, not after inited.
        let runtime = CodaCustomSourceRuntime()
        runtime.lease = lease; runtime.checkTrust = checkTrust
        live[runtime.runtimeID] = Weak(runtime)
        let transport: HTTPTransport = httpTransport ?? { url, method, headers, body, binary, timeout in
            try await CodaPinnedHTTP.perform(url: url, method: method, headers: headers, body: body, binary: binary, timeout: timeout)
        }
        do {
            let engine = try await IDJSourceRuntime.load(script: script, name: name, httpTransport: { [weak runtime] url, method, headers, body, binary, timeout in
                guard let runtime, !runtime.closed else { throw CodaSourceRuntimeError.removed }
                try runtime.checkTrust()
                let result = try await transport(url, method, headers, body, binary, timeout)
                try Task.checkCancellation()
                guard !runtime.closed else { throw CodaSourceRuntimeError.removed }
                try runtime.checkTrust()
                return result
            }, sessionOwner: { [weak runtime] engine in
                guard let runtime, !runtime.closed else { engine.close(); return }
                runtime.engine = engine
            })
            // A revoke during initialization must not attach a now-untrusted session.
            guard !runtime.closed else { engine.close(); throw CodaSourceRuntimeError.removed }
            runtime.engine = engine
            try runtime.checkTrust(); try Task.checkCancellation()
            return runtime
        } catch { runtime.close(); throw error }
    }
    func invoke(action: String, provider: String, infoJSON: String) async throws -> String {
        try checkTrust()
        if let lease, lease.provider != provider { throw CodaSourceRuntimeError.removed }
        guard !closed, let engine else { throw CodaSourceRuntimeError.removed }
        do {
            var result = try await engine.invoke(action: action, provider: provider, infoJSON: infoJSON)
            if action == "musicUrl",
               let object = try? JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any],
               object["headers"] == nil, object["header"] == nil, let url = object["url"] as? String {
                result = String(decoding: try JSONSerialization.data(withJSONObject: url, options: [.fragmentsAllowed]), as: UTF8.self)
            }
            try Task.checkCancellation(); try checkTrust()
            guard !closed else { throw CodaSourceRuntimeError.removed }
            return result
        } catch { close(); throw error } // Preserve IDJRuntimeError detail; don't erase it.
    }
    func close() {
        guard !closed else { return }; closed = true
        engine?.close(); Self.live[runtimeID] = nil
    }
}
