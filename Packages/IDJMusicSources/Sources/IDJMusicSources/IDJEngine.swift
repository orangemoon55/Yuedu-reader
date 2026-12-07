// Readcc session ownership around the real iDuanJu QuickJS C ABI (GPL-3.0).
import Foundation
import CQuickJS

internal final class IDJSession: @unchecked Sendable {
    private let condition = NSCondition()
    private var box: OpaquePointer?
    private var stopped: IDJRuntimeError?
    private var cancelHTTP: (() -> Void)?
    var failure: IDJRuntimeError? { condition.lock(); defer { condition.unlock() }; return stopped }
    var hasHTTP: Bool { condition.lock(); defer { condition.unlock() }; return cancelHTTP != nil }
    func install(_ box: OpaquePointer) {
        condition.lock(); self.box = box
        if stopped != nil { idj_interrupt(box) }
        condition.unlock()
    }
    func detach() { condition.lock(); box = nil; condition.unlock() }
    func setHTTP(_ cancel: (() -> Void)?) {
        condition.lock(); cancelHTTP = cancel; let closed = stopped != nil; condition.unlock()
        if closed { cancel?() }
    }
    func stop(_ error: IDJRuntimeError) {
        condition.lock()
        if stopped == nil { stopped = error }
        if let box { idj_interrupt(box) }
        let cancel = cancelHTTP
        condition.broadcast(); condition.unlock()
        cancel?()
    }
    func check() throws { if let error = failure { throw error } }
    func wait(milliseconds: Double) throws {
        guard milliseconds.isFinite, milliseconds >= 0, milliseconds <= 600000 else {
            throw IDJRuntimeError(code: "E_TIMER", message: "invalid timer delay", stage: "timer.wait")
        }
        let end = Date(timeIntervalSinceNow: milliseconds / 1000)
        condition.lock(); defer { condition.unlock() }
        while stopped == nil, Date() < end { _ = condition.wait(until: end) }
        if let stopped { throw stopped }
    }
}

/// A single dedicated 8 MiB native thread owns the VM for its entire lifetime.
/// MainActor and cancellation callbacks never touch JS state, only the atomic stop bit.
internal final class IDJEngine: @unchecked Sendable {
    let session = IDJSession()
    private let jobs = NSCondition()
    private var pending: [() -> Void] = []
    private var shuttingDown = false
    private var thread: Thread?
    private var box: OpaquePointer?
    private var host: IDJHostBridge!
    init(transport: IDJSourceRuntime.HTTPTransport?) {
        host = IDJHostBridge(session: session, transport: transport)
        let thread = Thread { [weak self] in self?.run() }
        thread.name = "Readcc.iDuanJu.LX.QuickJS"
        thread.stackSize = 8 << 20
        thread.qualityOfService = .userInitiated
        self.thread = thread
        thread.start()
    }
    private func run() {
        defer {
            session.detach()
            if let box { idj_free(box) }
            box = nil
        }
        while true {
            jobs.lock()
            while pending.isEmpty && !shuttingDown { jobs.wait() }
            if pending.isEmpty && shuttingDown { jobs.unlock(); return }
            let next = pending.removeFirst(); jobs.unlock()
            autoreleasepool { next() }
        }
    }
    func close() {
        session.stop(IDJRuntimeError(code: "E_CANCELLED", message: "source session closed", stage: "session"))
        jobs.lock(); shuttingDown = true; jobs.broadcast(); jobs.unlock()
    }
    private func enqueue(_ action: @escaping () -> Void) {
        jobs.lock()
        if shuttingDown { jobs.unlock(); action(); return }
        pending.append(action); jobs.signal(); jobs.unlock()
    }
    private func operation(_ work: @escaping () throws -> String) async throws -> String {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Includes queueing, bootstrap, host HTTP and timers, not just JS CPU.
                let timeout = DispatchWorkItem { [weak self] in
                    self?.session.stop(IDJRuntimeError(code: "E_TIMEOUT", message: "30 second operation deadline", stage: "wall-clock"))
                }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 30, execute: timeout)
                enqueue { [self] in
                    defer { timeout.cancel() }
                    do {
                        try session.check(); host.resetOperation()
                        let result = try work()
                        try session.check()
                        continuation.resume(returning: result)
                    } catch {
                        close()
                        continuation.resume(throwing: session.failure?.code == "E_TIMEOUT" ? session.failure! : error)
                    }
                }
            }
        } onCancel: { self.close() }
    }
    func initialize(prelude: String, script: String) async throws -> String {
        try await operation { [self] in
            guard box == nil else { throw IDJRuntimeError(code: "E_STATE", message: "already initialized", stage: "load") }
            guard let created = idj_new_with_eval(64 << 20, 4 << 20, Self.callback, Unmanaged.passUnretained(host).toOpaque()) else {
                throw IDJRuntimeError(code: "E_MEMORY", message: "QuickJS allocation failed", stage: "create")
            }
            box = created; session.install(created)
            _ = try evaluate(prelude, budget: 5, stage: "bootstrap")
            // Script completion may be a Promise or a primitive. Follow it with the
            // real initialization promise; C drains microtasks/timers until inited.
            return try evaluate(script + "\n;globalThis.__codaSourceDidEvaluate();globalThis.__idjWaitInit()", budget: 15, stage: "script/init")
        }
    }
    func invoke(expression: String) async throws -> String {
        try await operation { [self] in try evaluate(expression, budget: 22, stage: "invoke") }
    }
    private func evaluate(_ source: String, budget: Double, stage: String) throws -> String {
        try session.check()
        guard let box else { throw IDJRuntimeError(code: "E_STATE", message: "VM unavailable", stage: stage) }
        var error: UnsafeMutablePointer<CChar>?
        let result = idj_eval_sloppy(box, source, budget, &error)
        defer { if let error { idj_str_free(error) }; if let result { idj_str_free(result) } }
        guard let result else {
            if let stopped = session.failure { throw stopped }
            let raw = error.map { String(cString: $0) } ?? "{}"
            let value = (try? IDJJSON.parse(raw)) as? [String: Any]
            throw IDJRuntimeError(code: value?["code"] as? String ?? "E_INTERNAL",
                                  message: value?["message"] as? String ?? "QuickJS execution failed", stage: stage, rawJSON: raw)
        }
        // Check length before constructing a Swift copy.
        guard strnlen(result, 3 * 1024 * 1024 + 1) <= 3 * 1024 * 1024 else {
            throw IDJRuntimeError(code: "E_LIMIT", message: "JS result exceeds 3 MiB", stage: stage)
        }
        return String(cString: result)
    }
    private static let callback: idj_host_fn = { opaque, name, args, isError in
        guard let opaque, let name else { return nil }
        let host = Unmanaged<IDJHostBridge>.fromOpaque(opaque).takeUnretainedValue()
        do {
            guard let args, strnlen(args, 384 * 1024 + 1) <= 384 * 1024 else {
                throw IDJRuntimeError(code: "E_LIMIT", message: "host arguments exceed 384 KiB", stage: "host")
            }
            return strdup(try host.handle(String(cString: name), String(cString: args)))
        } catch {
            isError?.pointee = 1
            let error = error as? IDJRuntimeError ?? IDJRuntimeError(code: "E_HOST", message: error.localizedDescription, stage: "host")
            let text = (try? IDJJSON.encode(["code": error.code, "message": error.message])) ?? #"{"code":"E_HOST","message":"host failed"}"#
            return strdup(text)
        }
    }
}
