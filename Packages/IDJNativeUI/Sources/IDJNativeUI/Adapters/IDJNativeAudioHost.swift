// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import MediaPlayer
import ReadccMediaChrome

/// Host installs once. The injected broker, not this module, arbitrates Reading/Coda/film.
@MainActor
public enum IDJNativeAudioHost {
    public typealias LeaseRequest = @MainActor (_ onRevoke: @escaping @MainActor () -> Void) -> MediaPlaybackLease?
    private static var request: LeaseRequest = { onRevoke in
        MediaPlaybackBroker.shared.claim(.shortDrama, onRevoke: onRevoke)
    }
    private final class WeakPlayer { weak var value: PlaybackCoordinator?; init(_ v: PlaybackCoordinator) { value = v } }
    private static var players: [ObjectIdentifier: WeakPlayer] = [:]
    /// Synchronous callbacks; never replace an owner in a callback (the broker rejects reentry).
    public static var onActivationChanged: (@MainActor (_ active: Bool) -> Void)?
    public static var onRevoked: (@MainActor () -> Void)?

    public static func configure(requestLease: @escaping LeaseRequest) { request = requestLease }
    static func acquire(for player: PlaybackCoordinator) -> MediaPlaybackLease? {
        let lease = request { [weak player] in
            player?.revokeForHost()
            onRevoked?()
        }
        guard let lease, lease.isCurrent, lease.owner == .shortDrama else { lease?.release(); return nil }
        players[ObjectIdentifier(player)] = WeakPlayer(player)
        onActivationChanged?(true)
        return lease
    }
    static func finished(_ player: PlaybackCoordinator) {
        players.removeValue(forKey: ObjectIdentifier(player))
        players = players.filter { $0.value.value != nil }
        if players.isEmpty { onActivationChanged?(false) }
    }
    /// Explicit user stop/category handoff. Mere destination disappearance is NOT a revoke.
    public static func revoke() {
        let live = players.values.compactMap(\.value)
        live.forEach { $0.revokeForHost() }
    }
    /// MPRemoteCommand callbacks are serialized onto main before checking the generation.
    nonisolated static func remote(_ action: @escaping @MainActor () -> MPRemoteCommandHandlerStatus) -> MPRemoteCommandHandlerStatus {
        if Thread.isMainThread { return MainActor.assumeIsolated { action() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { action() } }
    }
}

@MainActor
extension PlaybackCoordinator {
    var ownsHostLease: Bool { hostLease?.isCurrent == true && !teardownCompleted }
    func requireHostLease() throws {
        guard ownsHostLease, !Task.isCancelled else { throw CancellationError() }
    }
    func revokeForHost() {
        // Runs synchronously in broker.claim BEFORE another owner may start.
        wantsPlayback = false
        transportPaused = true
        activationTask?.cancel()
        teardown()
    }
}
