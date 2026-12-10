import Foundation
import YingxiaFilmCore

/// The sole native Node owner is EmbeddedNodeHost.shared. No new node_start path.
public enum YingxiaCanonicalNode {
    private static let installation: Void = {
        YingxiaFilmRuntimeOwnership.installNodeClaim { CanonicalLaunchLease.claim() }
    }()
    public static func install() { _ = installation }
    public static var available: Bool { EmbeddedNodeHost.available }
    public static func legacyEndpoint(recovering: Bool = false) async throws -> (Int, String) {
        install()
        return try await EmbeddedNodeHost.shared.legacyEndpoint(recovering: recovering)
    }
}

private enum CanonicalLaunchLease {
    static let lock = NSLock()
    static var claimed = false
    static func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true; return true
    }
}
