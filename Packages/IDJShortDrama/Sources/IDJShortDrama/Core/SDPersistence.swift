// SPDX-License-Identifier: GPL-3.0-only
// Independent persistence facade adapted from iDuanJu CMSStore/PluginStore; never touches their keys or directories.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import Foundation

public protocol SDPersistence: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
}
public struct SDFilePersistence: SDPersistence {
    public let url: URL
    public init(url: URL) { self.url = url }
    public static var standard: SDFilePersistence {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Readcc-IDJShortDrama", isDirectory: true)
        return Self(url: root.appendingPathComponent("approved-video-sources-v1.json"))
    }
    public func load() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let f = try FileHandle(forReadingFrom: url); defer { try? f.close() }
        let data = try f.read(upToCount: (8 << 20) + 1) ?? Data()
        guard data.count <= 8 << 20 else { throw SDError.limit }; return data
    }
    public func save(_ data: Data) throws {
        guard data.count <= 8 << 20 else { throw SDError.limit }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
struct SDEnvelope: Codable { let schema: Int; let records: [SDRecord] }
