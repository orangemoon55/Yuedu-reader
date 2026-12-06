// Run without SwiftUI/AVFoundation/WebKit:
// swiftc CodaDeviceMediaStore.swift CodaSourceNetworkPolicy.swift scripts/CodaDeviceMediaFoundationChecks.swift -o /tmp/coda-foundation && /tmp/coda-foundation
import Foundation

@main
struct CodaDeviceMediaFoundationChecks {
    static func require(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try condition() else { throw NSError(domain: label, code: 1) }
        print("PASS \(label)")
    }
    static func rejects(_ label: String, _ action: () throws -> Void) throws {
        do { try action() } catch { print("PASS \(label)"); return }
        throw NSError(domain: "Expected rejection: " + label, code: 1)
    }
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("coda-foundation-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = "lx.on('request', () => ''); lx.send('inited', {});"
        let initialization = #"{"sources":{"kw":{"name":"Fixture","actions":["search","musicUrl"],"qualitys":["128k"]}}}"#
        try require(try CodaSourceManifest.providers(from: initialization).count == 1, "LX initialization")
        try rejects("invalid initialization") { _ = try CodaSourceManifest.providers(from: "{}") }
        try rejects("unknown quality") { _ = try CodaSourceManifest.providers(from: initialization.replacingOccurrences(of: "128k", with: "bad")) }
        try rejects("script credential") { try CodaMediaPolicy.validateScript(script + "; const token='fixture';") }
        try CodaMediaPolicy.validateScript(script + "/*" + String(repeating: "x", count: 1_048_577) + "*/") // Local LX has no byte ceiling.
        let owned = directory.appendingPathComponent("owned"), store = try CodaDeviceMediaStore(directory: owned)
        let source = try store.install(script: script, name: "Fixture", initializationJSON: initialization)
        try require(try store.script(for: source.id) == script, "atomic script install")
        try require(try CodaDeviceMediaStore(directory: owned).manifest.selectedSourceID == source.id, "source restart reload")
        let manifest = owned.appendingPathComponent("manifest-v1.json"), before = try Data(contentsOf: manifest)
        try rejects("bad source keeps manifest") { _ = try store.install(script: script, name: "Bad", initializationJSON: "{}") }
        try require(try Data(contentsOf: manifest) == before, "manifest unchanged on failure")
        try store.removeSource(source.id)
        try require(!FileManager.default.fileExists(atPath: owned.appendingPathComponent(source.id + ".js").path), "delete source file")
        let input = directory.appendingPathComponent("same.mp3"); try Data([1, 2, 3]).write(to: input)
        let a = try store.importAudio(from: input) { _ in CodaAudioMetadata(title: "Title", artist: "Artist", album: "Album", duration: 1.5) }
        let b = try store.importAudio(from: input) { _ in CodaAudioMetadata(title: "Other") }
        try require(a.filename != b.filename, "same name does not overwrite")
        try FileManager.default.removeItem(at: input)
        let reload = try CodaDeviceMediaStore(directory: owned)
        try require(try Data(contentsOf: reload.audioURL(id: a.id)) == Data([1, 2, 3]), "app-owned copy survives external deletion")
        try require(reload.manifest.audio.first?.duration == 1.5, "metadata persisted")
        let local = try reload.audioURL(id: a.id); try reload.removeAudio(a.id)
        try require(!FileManager.default.fileExists(atPath: local.path), "audio delete file")
        try require(try CodaDeviceMediaStore(directory: owned).manifest.audio.count == 1, "audio reload after delete")
        let failedRoot = directory.appendingPathComponent("atomic-failure"), failed = try CodaDeviceMediaStore(directory: failedRoot)
        try FileManager.default.createDirectory(at: failedRoot.appendingPathComponent("manifest-v1.json"), withIntermediateDirectories: true)
        try rejects("manifest write rollback") { _ = try failed.install(script: script, name: "Bad", initializationJSON: initialization) }
        try require(try FileManager.default.contentsOfDirectory(atPath: failedRoot.path) == ["manifest-v1.json"], "no orphan on failed install")
        let ref = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kw", musicInfoJSON: #"{"id":"42"}"#)
        let foreign = CodaCustomTrackReference(sourceID: UUID().uuidString.lowercased(), provider: "kw", musicInfoJSON: ref.musicInfoJSON)
        try require(ref.scopedIdentity != foreign.scopedIdentity, "source-scoped identity")
        try require(!CodaMediaPolicy.safeMetadata(#"{"token":"fixture"}"#), "no persisted credential metadata")
        for address in ["https://localhost/a", "https://127.0.0.1/a", "https://192.168.1.1/a", "https://user:pass@example.test/a", "https://[::1]/a"] {
            try require(!CodaSourceNetworkPolicy.allowedURL(URL(string: address)!), "reject \(address)")
        }
        try require(!CodaSourceNetworkPolicy.safeHeader("Authorization", "fixture"), "dangerous header rejected")
        print("ALL FOUNDATION OFFLINE CHECKS PASSED")
    }
}
