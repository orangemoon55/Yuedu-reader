// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu QuickJSEngine.swift, ScriptSpiders.swift and HOST_ABI.md.
// Single pinned ES-module VOD spiders only. Foreign modules/drpy native HTML ABI/unsafe proxying fail explicitly.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation
import CQuickJS
import Darwin

final class SDTVPointer: @unchecked Sendable {
    private let lock = NSLock()
    private var pointer: OpaquePointer?
    private var serial = 0
    func install(_ p: OpaquePointer) { lock.lock(); pointer = p; lock.unlock() }
    func arm() -> Int { lock.lock(); defer { lock.unlock() }; serial += 1; return serial }
    func interrupt(_ token: Int? = nil) { lock.lock(); defer { lock.unlock() }; if token == nil || token == serial, let p = pointer { idj_tv_interrupt(p) } }
    func disarm() { lock.lock(); serial += 1; lock.unlock() }
    func close() { lock.lock(); let p = pointer; pointer = nil; serial += 1; lock.unlock(); if let p { idj_tv_free(p) } }
}
final class SDTVBoxEngine: @unchecked Sendable {
    private let worker: SDPluginThread
    private let host: SDPluginHost
    private let record: SDRecord
    private let pointer = SDTVPointer()
    private var tv: OpaquePointer?
    init(record: SDRecord, client: SDClient, revision: Int) {
        self.record = record; self.host = SDPluginHost(record: record, client: client, revision: revision, storageURL: nil)
        worker = SDPluginThread(id: record.source.id); worker.start()
    }
    deinit { let p = pointer; worker.enqueue { p.close() }; worker.stop() }
    func cancel() { pointer.interrupt() }
    func call(_ method: String, _ args: [Any]) async throws -> [String: Any] {
        try Task.checkCancellation()
        let value: [String: Any] = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                worker.enqueue { [self] in
                    let token = pointer.arm()
                    let timer = DispatchWorkItem { [pointer] in pointer.interrupt(token) }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5, execute: timer)
                    defer { timer.cancel(); pointer.disarm() }
                    do {
                        try host.check(); host.begin(budget: 5)
                        if tv == nil { try load() }
                        if let tv { idj_tv_resume(tv) }
                        let result = try invoke(method, args)
                        try host.check(); continuation.resume(returning: result)
                    } catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: { self.pointer.interrupt() }
        try Task.checkCancellation(); return value
    }
    private func load() throws {
        guard let script = record.script, SDVideoManifest.fileHash(Data(script.utf8)) == record.scriptHash else { throw SDError.invalid("TVBox脚本哈希变化") }
        let b = idj_tv_new(32 << 20, 1 << 20, { opaque, name, args in
            guard let opaque, let name, let args else { return nil }
            let engine = Unmanaged<SDTVBoxEngine>.fromOpaque(opaque).takeUnretainedValue()
            return strdup(engine.hostTV(String(cString: name), String(cString: args)))
        }, { _, _, name, error in
            guard let name, String(cString: name) == "idj-entry.js" else { error?.pointee = strdup("仅允许预览中已固定的单文件TVBox模块；外部模块未获授权"); return nil }
            return strdup("idj-entry.js")
        }, { opaque, name, error in
            guard let opaque, let name, String(cString: name) == "idj-entry.js" else { error?.pointee = strdup("模块未固定"); return nil }
            let engine = Unmanaged<SDTVBoxEngine>.fromOpaque(opaque).takeUnretainedValue()
            return engine.record.script.flatMap { strdup($0) }
        }, Unmanaged.passUnretained(self).toOpaque())
        guard let b else { throw SDError.limit }; tv = b; pointer.install(b)
        _ = try scriptRun(SDTVBoxBootstrap.source)
        var error: UnsafeMutablePointer<CChar>?
        let module = "import * as m from 'idj-entry.js'; __idj.attach(m);"
        let rc = module.withCString { idj_tv_module(b, $0, strlen($0), "attach.js", &error) }
        guard rc == 0 else { throw failure(error) }
        let status = try SDValue.object(Data((try scriptRun("__idj.status()") ?? "{}").utf8))
        guard status["ok"] as? Bool == true else { throw SDError.invalid(SDValue.string(status["e"])) }
        _ = try invoke("init", [record.scriptExtension ?? "", record.source.id, 3])
    }
    private func invoke(_ method: String, _ args: [Any]) throws -> [String: Any] {
        let argsJSON = String(decoding: try SDValue.json(args), as: UTF8.self)
        let m = String(decoding: try SDValue.json(method), as: UTF8.self), a = String(decoding: try SDValue.json(argsJSON), as: UTF8.self)
        _ = try scriptRun("__idj.start(\(m),\(a))")
        while true {
            try host.check()
            guard ProcessInfo.processInfo.systemUptime < host.deadline else { throw SDError.network("TVBox总执行预算已中断") }
            let state = try SDValue.object(Data((try scriptRun("__idj.poll()") ?? "{}").utf8))
            if state["done"] as? Bool == true {
                if state["e"] != nil { throw SDError.network(SDValue.string(state["e"], max: 1000)) }
                let text = state["v"] as? String ?? ""
                if text.isEmpty { return [:] }
                guard text.utf8.count <= 8 << 20 else { throw SDError.limit }
                return try SDValue.object(Data(text.utf8))
            }
            let wait = min(max(state["wait"] as? Int ?? 0, 1), 20)
            Thread.sleep(forTimeInterval: Double(wait) / 1000)
        }
    }
    private func scriptRun(_ text: String) throws -> String? {
        guard let tv else { throw SDError.stale }
        var out: UnsafeMutablePointer<CChar>?, error: UnsafeMutablePointer<CChar>?
        let rc = text.withCString { idj_tv_script(tv, $0, strlen($0), "readcc-driver.js", &out, &error) }
        defer { if let out { idj_str_free(out) } }
        guard rc == 0 else { throw failure(error) }; return out.map { String(cString: $0) }
    }
    private func failure(_ pointer: UnsafeMutablePointer<CChar>?) -> SDError {
        guard let pointer else { return .network("TVBox脚本已中断") }; defer { idj_str_free(pointer) }
        return .network(String(String(cString: pointer).prefix(1000)))
    }
    private func hostTV(_ name: String, _ text: String) -> String {
        do {
            try host.check(); guard text.utf8.count <= 2 << 20 else { throw SDError.limit }
            let a = try SDValue.object(Data(text.utf8)); var value: Any = NSNull()
            switch name {
            case "http":
                guard a["verify"] as? Bool != false, a["redirect"] as? Bool != false else { throw SDError.unsupported("关闭TLS验证或手动跳转") }
                var request = a; request["redirect"] = "follow"; request["responseType"] = a["out"] as? String == "b64" ? "base64" : "text"
                if let b64 = a["bodyB64"] { request["body"] = b64; request["bodyType"] = "base64" }
                let r = try host.request(request)
                let headers = (r["headers"] as? [String: String] ?? [:]).mapValues { [$0] }
                value = ["code": r["status"] ?? 0, "url": r["url"] ?? "", "headers": headers, "body": r["body"] ?? ""]
            case "joinUrl": value = URL(string: SDValue.string(a["ref"], max: 8192), relativeTo: URL(string: SDValue.string(a["base"], max: 8192)))?.absoluteString ?? ""
            case "hash":
                let data = try SDHostCodec.decode(SDValue.string(a["b64"], max: 2 << 20), encoding: "base64"), alg = SDValue.string(a["alg"])
                if let key = a["hmacB64"] as? String { value = try SDHostCodec.hmac(algorithm: alg, key: SDHostCodec.decode(key, encoding: "base64"), data: data, output: "hex") }
                else { value = try SDHostCodec.hash(algorithm: alg, data: data, output: "hex") }
            case "json5": value = try JSONSerialization.jsonObject(with: Data(SDValue.string(a["s"], max: 2 << 20).utf8), options: [.fragmentsAllowed])
            case "log": break
            default: throw SDError.unsupported("TVBox宿主ABI \(name) 未移植；不提供文件、代理、登录或其他模块数据")
            }
            return String(decoding: try SDValue.json(["v": value]), as: UTF8.self)
        } catch { return String(decoding: (try? SDValue.json(["e": error.localizedDescription])) ?? Data("{}".utf8), as: UTF8.self) }
    }
}
