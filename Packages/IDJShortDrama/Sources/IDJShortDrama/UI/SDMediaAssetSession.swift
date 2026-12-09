// SPDX-License-Identifier: GPL-3.0-only
// Original independent Readcc checked-media resource adapter.
// No direct HTTPS AVURLAsset fallback. Requests are bound to an issued stream
// and go through the core's allowlisted, bounded, redirect-checked API.
import Foundation
import AVFoundation
import UniformTypeIdentifiers

@MainActor
final class SDMediaAssetSession: NSObject, AVAssetResourceLoaderDelegate {
    private struct Resource { let url: URL; let kind: SDMediaReferenceKind }
    private struct Representation {
        let length: Int64; let type: String; let whole: Bool
        let finalURL: URL; let validator: String?
    }
    private struct Pending { let request: AVAssetResourceLoadingRequest; let task: Task<Void, Never> }
    private weak var store: SDStore?
    private let stream: SDStream
    private let token = UUID().uuidString.lowercased()
    private var active = true
    private var resources: [String: Resource] = [:]
    private var aliases: [String: URL] = [:]
    private var addressBytes = 0
    private var metadata: [String: Representation] = [:]
    private var wholeData: [String: Data] = [:]
    private var cacheOrder: [String] = []
    private var cacheBytes = 0
    private var pending: [ObjectIdentifier: Pending] = [:]
    private var asset: AVURLAsset?

    init(store: SDStore, stream: SDStream) throws {
        try store.checkAuthority(stream)
        self.store = store; self.stream = stream; super.init()
    }

    func makeAsset() throws -> AVURLAsset {
        try validate()
        if let asset { return asset }
        let path = stream.url.pathExtension.lowercased()
        let kind: SDMediaReferenceKind = path == "m3u8" ? .playlist : .unknown
        let local = try register(stream.url, kind: kind)
        let result = AVURLAsset(url: local)
        // Delegate callbacks are delivered on main; never sync-dispatch to main.
        result.resourceLoader.setDelegate(self, queue: .main)
        asset = result
        return result
    }

    private func validate() throws {
        try Task.checkCancellation()
        guard active, let store else { throw SDError.stale }
        try store.checkAuthority(stream)
    }

    private func register(_ input: URL, kind: SDMediaReferenceKind) throws -> URL {
        try validate()
        let remote = try SDPolicy.publicURL(input.absoluteString)
        guard let source = store?.sources.first(where: { $0.id == stream.sourceID && $0.enabled }),
              let host = remote.host, SDPolicy(domains: source.mediaDomains).allows(host) else {
            throw SDError.permission("HLS子资源主机未声明")
        }
        let key = kind.rawValue + ":" + remote.absoluteString
        if let cached = aliases[key] { return cached }
        guard resources.count < 8192, addressBytes + key.utf8.count <= 4 << 20 else { throw SDError.limit }
        let ext: String
        switch kind {
        case .playlist: ext = "m3u8"
        case .key: ext = "key"
        case .bytes, .unknown:
            let original = remote.pathExtension.lowercased()
            ext = ["mp4","m4v","m4s","ts","aac","vtt","webvtt"].contains(original) ? original : "bin"
        }
        var c = URLComponents(); c.scheme = "readccsd"; c.host = token
        c.path = "/" + UUID().uuidString.lowercased() + "." + ext
        guard let local = c.url else { throw SDError.invalid("媒体资源标识无效") }
        resources[local.absoluteString] = Resource(url: remote, kind: kind)
        aliases[key] = local; addressBytes += key.utf8.count
        return local
    }

    func cancelAll() {
        guard active else { return }
        active = false
        let jobs = pending.values; pending.removeAll()
        for job in jobs {
            job.task.cancel()
            if !job.request.isFinished {
                job.request.finishLoading(with: NSError(domain: "Readcc.CheckedMedia", code: 10,
                    userInfo: [NSLocalizedDescriptionKey: "媒体权限已撤销"]))
            }
        }
        asset?.resourceLoader.setDelegate(nil, queue: nil)
        asset?.cancelLoading(); asset = nil
        resources.removeAll(); aliases.removeAll(); metadata.removeAll()
        wholeData.removeAll(); cacheOrder.removeAll(); cacheBytes = 0
    }

    nonisolated func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        MainActor.assumeIsolated { enqueue(request) }
    }
    nonisolated func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
        didCancel request: AVAssetResourceLoadingRequest) {
        MainActor.assumeIsolated { pending.removeValue(forKey: ObjectIdentifier(request))?.task.cancel() }
    }
    nonisolated func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
        shouldWaitForRenewalOfRequestedResource request: AVAssetResourceRenewalRequest) -> Bool {
        MainActor.assumeIsolated {
            request.finishLoading(with: NSError(domain: "Readcc.CheckedMedia", code: 11,
                userInfo: [NSLocalizedDescriptionKey: "续期及DRM请求不受支持"]))
            return true
        }
    }

    private func enqueue(_ request: AVAssetResourceLoadingRequest) -> Bool {
        do {
            try validate()
            guard let url = request.request.url, url.scheme == "readccsd", url.host == token,
                  resources[url.absoluteString] != nil,
                  request.request.httpMethod == nil || request.request.httpMethod == "GET",
                  pending.count < 8 else { throw SDError.permission("播放器提出未授权的资源请求") }
            let id = ObjectIdentifier(request)
            guard pending[id] == nil else { throw SDError.invalid("重复媒体请求") }
            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.serve(request, localURL: url.absoluteString)
                    try self.validate(request)
                    guard self.pending.removeValue(forKey: id) != nil else { return }
                    if !request.isFinished { request.finishLoading() }
                } catch {
                    guard self.pending.removeValue(forKey: id) != nil else { return }
                    if !request.isFinished {
                        request.finishLoading(with: NSError(domain: "Readcc.CheckedMedia", code: 12,
                            userInfo: [NSLocalizedDescriptionKey: "媒体请求失败、取消或权限已撤销"]))
                    }
                }
            }
            pending[id] = Pending(request: request, task: task)
        } catch {
            request.finishLoading(with: NSError(domain: "Readcc.CheckedMedia", code: 13,
                userInfo: [NSLocalizedDescriptionKey: "媒体请求没有有效授权"]))
        }
        return true
    }

    private func fetch(_ r: Resource, range: Range<Int64>? = nil) async throws -> SDMediaResource {
        try validate()
        guard let store else { throw SDError.stale }
        let result = try await store.mediaResource(for: stream, url: r.url, range: range)
        try validate()
        return result
    }

    private func remember(_ data: Data, localURL: String) throws {
        let cap = 8 << 20
        guard data.count <= cap else { throw SDError.limit }
        if let old = wholeData.removeValue(forKey: localURL) { cacheBytes -= old.count }
        cacheOrder.removeAll { $0 == localURL }
        while cacheBytes + data.count > cap, let first = cacheOrder.first {
            cacheOrder.removeFirst()
            if let old = wholeData.removeValue(forKey: first) { cacheBytes -= old.count }
        }
        wholeData[localURL] = data; cacheOrder.append(localURL); cacheBytes += data.count
    }

    private func validator(_ response: SDMediaResource) -> String? {
        if let tag = response.headers["etag"] { return "etag:" + tag }
        return response.headers["last-modified"].map { "modified:" + $0 }
    }

    private func type(_ response: SDMediaResource, resource: Resource) throws -> String {
        let value = response.headers["content-type"] ?? "application/octet-stream"
        let first = value.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first
        let mime = (first.map(String.init) ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        guard !mime.isEmpty, !mime.hasPrefix("text/"), !mime.contains("html"),
              !mime.contains("json"), !mime.contains("xml") else {
            throw SDError.invalid("媒体端点返回了文档或错误页")
        }
        if mime != "application/octet-stream", let t = UTType(mimeType: mime) { return t.identifier }
        if let t = UTType(filenameExtension: resource.url.pathExtension) { return t.identifier }
        return UTType.data.identifier
    }

    private func representation(_ r: Resource, localURL: String) async throws -> Representation {
        try validate()
        if let known = metadata[localURL], !known.whole || wholeData[localURL] != nil { return known }
        let probe = try SDMediaBytes.interval(offset: 0, length: SDMediaBytes.chunk)
        var response = try await fetch(r, range: r.kind == .playlist || r.kind == .key ? nil : probe)
        let output: Representation
        if r.kind == .playlist || SDMediaBytes.isManifest(response.data) {
            if response.status == 206 { response = try await fetch(r) }
            guard response.status == 200, SDMediaBytes.isManifest(response.data) else {
                throw SDError.invalid("HLS未返回完整播放列表")
            }
            let rewritten = try SDHLSManifest.rewrite(response.data, baseURL: response.finalURL) { [self] child, kind in
                try register(child, kind: kind)
            }
            try remember(rewritten, localURL: localURL)
            output = Representation(length: Int64(rewritten.count), type: "com.apple.m3u-playlist",
                whole: true, finalURL: response.finalURL, validator: validator(response))
        } else if r.kind == .key {
            guard response.status == 200, response.data.count == 16 else {
                throw SDError.unsupported("仅支持明文VOD或身份AES-128密钥，不支持DRM")
            }
            try remember(response.data, localURL: localURL)
            output = Representation(length: 16, type: UTType.data.identifier,
                whole: true, finalURL: response.finalURL, validator: validator(response))
        } else if response.status == 200 {
            guard !response.data.isEmpty, response.data.count <= SDMediaBytes.chunk,
                  response.headers["content-range"] == nil else {
                throw SDError.unsupported("上游忽略Range或返回了无界媒体")
            }
            let kind = try type(response, resource: r)
            try remember(response.data, localURL: localURL)
            output = Representation(length: Int64(response.data.count), type: kind,
                whole: true, finalURL: response.finalURL, validator: validator(response))
        } else {
            let total = try SDMediaBytes.total(response, requested: probe)
            output = Representation(length: total, type: try type(response, resource: r),
                whole: false, finalURL: response.finalURL, validator: validator(response))
        }
        try validate()
        if let old = metadata[localURL] {
            guard old.length == output.length, old.finalURL == output.finalURL,
                  old.validator == output.validator else { throw SDError.invalid("媒体版本在分段期间改变") }
        }
        metadata[localURL] = output
        return output
    }

    private func validate(_ request: AVAssetResourceLoadingRequest) throws {
        try validate()
        guard pending[ObjectIdentifier(request)] != nil,
              !request.isCancelled, !request.isFinished else { throw CancellationError() }
    }

    private func serve(_ request: AVAssetResourceLoadingRequest, localURL: String) async throws {
        try validate(request)
        guard let r = resources[localURL] else { throw SDError.stale }
        let info = try await representation(r, localURL: localURL)
        try validate(request)
        if let content = request.contentInformationRequest {
            content.contentType = info.type; content.contentLength = info.length
            content.isByteRangeAccessSupported = true
        }
        guard let dataRequest = request.dataRequest else { return }
        guard dataRequest.requestedOffset >= 0, dataRequest.requestedLength >= 0 else {
            throw SDError.invalid("播放器要求了负偏移")
        }
        let (askedEnd, overflow) = dataRequest.requestedOffset.addingReportingOverflow(Int64(dataRequest.requestedLength))
        guard !overflow else { throw SDError.limit }
        let end = dataRequest.requestsAllDataToEndOfResource ? info.length : min(askedEnd, info.length)
        var offset = max(dataRequest.requestedOffset, dataRequest.currentOffset)
        guard offset <= end, offset <= info.length else { throw SDError.invalid("播放器偏移超界") }
        while offset < end {
            try validate(request)
            let interval = try SDMediaBytes.interval(offset: offset, length: end - offset)
            let bytes: Data
            if info.whole {
                guard let full = wholeData[localURL], Int64(full.count) == info.length else { throw SDError.stale }
                bytes = full.subdata(in: Int(interval.lowerBound)..<Int(interval.upperBound))
            } else {
                let piece = try await fetch(r, range: interval)
                try validate(request)
                guard try SDMediaBytes.total(piece, requested: interval) == info.length,
                      piece.finalURL == info.finalURL, validator(piece) == info.validator,
                      try type(piece, resource: r) == info.type else {
                    throw SDError.invalid("媒体分块响应身份或长度变化")
                }
                bytes = piece.data
            }
            guard !bytes.isEmpty, Int64(bytes.count) == interval.upperBound - interval.lowerBound else {
                throw SDError.invalid("媒体分块不完整")
            }
            try validate(request)
            dataRequest.respond(with: bytes)
            offset = interval.upperBound
        }
    }
}
