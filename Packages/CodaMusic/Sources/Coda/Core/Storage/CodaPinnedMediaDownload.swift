import Foundation
import Network
import Dispatch

/// Custom-source media never enters account downloads or provider URL caches.
/// Public, DNS-pinned HTTPS -> bounded transient app-owned file -> existing local
/// player. No redirect, cookies, auth headers, playlist expansion or signed URL on disk.
enum CodaPinnedMediaDownload {
    static func download(_ url: URL) async throws -> CodaEphemeralAudio {
        let deadline = DispatchTime.now() + 180
        let connection = try await CodaPinnedHTTP.connection(for: url, deadline: deadline)
        guard let host = url.host else { throw CodaDeviceMediaError.unsafeMetadata }
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var path = parts?.percentEncodedPath ?? "/"; if path.isEmpty { path = "/" }
        if let query = parts?.percentEncodedQuery { path += "?" + query }
        guard !path.contains("\r"), !path.contains("\n") else { throw CodaDeviceMediaError.unsafeMetadata }
        let request = Data("GET \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nAccept-Encoding: identity\r\nAccept: audio/*, application/octet-stream\r\n\r\n".utf8)
        return try await CodaMediaExchange(connection).run(request, suggestedExtension: url.pathExtension, deadline: deadline)
    }
}

final class CodaEphemeralAudio: @unchecked Sendable {
    let url: URL
    init(url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at: url) }
}

private final class CodaMediaExchange: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "Coda.custom-source.media")
    private var continuation: CheckedContinuation<CodaEphemeralAudio, Error>?
    private var ended = false
    private var deadline = DispatchTime.now()
    private var parser = CodaHTTPResponseFraming(bodyLimit: 256 * 1024 * 1024)
    private var handle: FileHandle?
    private var temporary: URL?
    init(_ connection: NWConnection) { self.connection = connection }
    func run(_ request: Data, suggestedExtension: String, deadline: DispatchTime) async throws -> CodaEphemeralAudio {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.ended else { continuation.resume(throwing: CancellationError()); return }
                    self.continuation = continuation
                    self.deadline = deadline
                    guard DispatchTime.now().uptimeNanoseconds < deadline.uptimeNanoseconds else { self.finish(.failure(CodaDeviceMediaError.unavailable)); return }
                    self.connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            self.connection.send(content: request, completion: .contentProcessed { error in
                                if let error { self.finish(.failure(error)) }
                                else { self.receive(suggestedExtension) }
                            })
                        case .failed(let error): self.finish(.failure(error))
                        case .cancelled: self.finish(.failure(CancellationError()))
                        default: break
                        }
                    }
                    self.connection.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: deadline) { self.finish(.failure(CodaDeviceMediaError.unavailable)) }
                }
            }
        } onCancel: { self.queue.async { self.finish(.failure(CancellationError())) } }
    }
    private func receive(_ ext: String) {
        guard !ended else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, complete, error in
            guard !self.ended else { return }
            guard DispatchTime.now().uptimeNanoseconds < self.deadline.uptimeNanoseconds else { self.finish(.failure(CodaDeviceMediaError.unavailable)); return }
            if let error { self.finish(.failure(error)); return }
            do {
                var framing = self.parser
                try framing.append(data ?? Data(), endOfStream: complete,
                    onHead: { try self.prepareFile($0, ext: ext) },
                    emit: { bytes in
                        guard let handle = self.handle else { throw CodaDeviceMediaError.invalidFile }
                        try handle.write(contentsOf: bytes)
                    })
                self.parser = framing
                // Wait for EOF even after the terminal CRLF/fixed length: detect
                // extra bytes in a later receive instead of accepting early.
                if complete {
                    guard self.parser.isComplete, self.parser.bodyBytes > 0,
                          let file = self.temporary else { throw CodaDeviceMediaError.unsafeMetadata }
                    try self.handle?.close(); self.handle = nil
                    let owned = CodaEphemeralAudio(url: file); self.temporary = nil
                    self.finish(.success(owned))
                } else { self.receive(ext) }
            } catch { self.finish(.failure(error)) }
        }
    }
    private func prepareFile(_ head: CodaHTTPResponseFraming.Head, ext: String) throws {
        guard head.status == 200 else { throw CodaDeviceMediaError.unsafeMetadata }
        let headers = head.headers
        let type = (headers["content-type"] ?? "").lowercased().split(separator: ";").first.map(String.init) ?? ""
        let extensions = ["audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/aac": "aac", "audio/flac": "flac", "audio/x-flac": "flac", "audio/wav": "wav", "audio/x-wav": "wav", "audio/aiff": "aiff", "audio/x-aiff": "aiff", "audio/x-caf": "caf"]
        let chosen = extensions[type] ?? (CodaMediaPolicy.audioExtensions.contains(ext.lowercased()) ? ext.lowercased() : "")
        guard !chosen.isEmpty, !type.contains("mpegurl"), !type.contains("dash"),
              type.hasPrefix("audio/") || type == "application/octet-stream" || type.isEmpty,
              headers["content-encoding"] == nil || headers["content-encoding"] == "identity" else { throw CodaDeviceMediaError.unsafeMetadata }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CodaCustomMedia", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // A crash may leave orphaned OS-temporary audio; never URLs or headers.
        let file = directory.appendingPathComponent(UUID().uuidString + "." + chosen)
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CodaDeviceMediaError.invalidFile }
        temporary = file; handle = try FileHandle(forWritingTo: file)
    }
    private func finish(_ result: Result<CodaEphemeralAudio, Error>) {
        guard !ended else { return }; ended = true
        let pending = continuation; continuation = nil
        connection.stateUpdateHandler = nil; connection.cancel()
        try? handle?.close(); handle = nil
        if let temporary { try? FileManager.default.removeItem(at: temporary) }; temporary = nil
        pending?.resume(with: result)
    }
}
