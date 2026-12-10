import Foundation

/// Every media engine shares one process-level authority, including two video modules.
public enum MediaPlaybackOwner: String, Equatable, Sendable {
    case reading, coda, shortDrama, film
}

/// A generation is invalidated BEFORE an outgoing engine's synchronous stop callback.
/// Hold this token across awaits and system remote-command callbacks. Never infer
/// ownership from mediaType == video, view visibility, or an enum alone.
@MainActor public final class MediaPlaybackLease {
    public let owner: MediaPlaybackOwner
    fileprivate let generation: UUID
    private weak var broker: MediaPlaybackBroker?

    fileprivate init(owner: MediaPlaybackOwner, generation: UUID,
                     broker: MediaPlaybackBroker) {
        self.owner = owner
        self.generation = generation
        self.broker = broker
    }

    public var isCurrent: Bool { broker?.isCurrent(self) == true }

    /// Releasing an old item cannot clear a later item, including the same owner.
    public func release() { broker?.release(self) }
}

/// Main-actor, synchronous revocation is intentional: the outgoing player, PiP,
/// its remote tokens and asynchronous work must stop before a new engine starts.
/// Reentrant claims during outgoing cleanup are refused instead of stealing a
/// partially granted lease. Only engines holding the returned token may activate.
@MainActor public final class MediaPlaybackBroker {
    public static let shared = MediaPlaybackBroker()
    public private(set) var owner: MediaPlaybackOwner?
    private var generation: UUID?
    private var stopCurrent: (@MainActor () -> Void)?
    private var transitioning = false

    public init() {}

    @discardableResult
    public func claim(_ next: MediaPlaybackOwner,
                      onRevoke: @escaping @MainActor () -> Void) -> MediaPlaybackLease? {
        guard !transitioning else { return nil }
        transitioning = true
        let outgoing = stopCurrent
        // Clear authority before callbacks: stale completion cannot deactivate a
        // new engine, and cleanup never observes its outgoing token as current.
        generation = nil
        owner = nil
        stopCurrent = nil
        outgoing?()
        let newGeneration = UUID()
        generation = newGeneration
        owner = next
        stopCurrent = onRevoke
        transitioning = false
        return MediaPlaybackLease(owner: next, generation: newGeneration, broker: self)
    }

    /// Explicit host shutdown/interruption. Does not manufacture an owner/token.
    public func revokeAll() {
        guard !transitioning else { return }
        transitioning = true
        let outgoing = stopCurrent
        generation = nil
        owner = nil
        stopCurrent = nil
        outgoing?()
        transitioning = false
    }

    fileprivate func isCurrent(_ lease: MediaPlaybackLease) -> Bool {
        !transitioning && owner == lease.owner && generation == lease.generation
    }

    fileprivate func release(_ lease: MediaPlaybackLease) {
        guard isCurrent(lease) else { return }
        generation = nil
        owner = nil
        stopCurrent = nil
    }
}
