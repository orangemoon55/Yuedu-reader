import Foundation
import AVFAudio
import MediaPlayer
import ReadccMediaChrome
import YingxiaFilmCore

/// Installed once by the host, which maps requests to MediaPlaybackBroker .film.
@MainActor public enum YingxiaFilmAudioHost {
    public static func configure(requestLease: @escaping @MainActor (_ onRevoke: @escaping @MainActor () -> Void) -> MediaPlaybackLease?) {
        YingxiaFilmAudio.configure(requestLease: requestLease)
    }
}

/// A Film playback epoch, not a category flag. Never reuse a lease across players.
public struct YingxiaFilmAudioLease: Hashable, Sendable {
    public let id: UUID
    public init(id: UUID = UUID()) { self.id = id }
}

/// Host owns the process-wide reading/Coda/IDJ/Film arbiter. All callbacks and
/// revocation are synchronous on MainActor: revoke the old owner BEFORE granting
/// the next one. Leaving a view for PiP does not surrender this lease.
@MainActor public enum YingxiaFilmAudio {
    private static var requestLease: (@MainActor (_ onRevoke: @escaping @MainActor () -> Void) -> MediaPlaybackLease?)?
    private static var hostLease: MediaPlaybackLease?
    private(set) static var active: YingxiaFilmAudioLease?
    private static var cleanups: [UUID: @MainActor () -> Void] = [:]
    private static var tearingDown = false
    private static var claiming = false
    static let nowPlayingLeaseKey = "readcc.yingxia.film.audioLease"

    public static var currentLease: YingxiaFilmAudioLease? { active }
    static func configure(requestLease: @escaping @MainActor (_ onRevoke: @escaping @MainActor () -> Void) -> MediaPlaybackLease?) {
        if let active { revoke(active) }
        self.requestLease = requestLease
    }
    public static func isCurrent(_ lease: YingxiaFilmAudioLease) -> Bool {
        active == lease && (hostLease?.isCurrent ?? false)
    }
    static func acquire() -> YingxiaFilmAudioLease? {
        guard !tearingDown, !claiming, active == nil, let requestLease else { return nil }
        claiming = true
        defer { claiming = false }
        let lease = YingxiaFilmAudioLease()
        guard let grant = requestLease({ revoke(lease) }) else { return nil }
        guard grant.owner == .film, grant.isCurrent else { grant.release(); return nil }
        hostLease = grant
        active = lease
        return lease
    }
    static func addCleanup(_ id: UUID, lease: YingxiaFilmAudioLease,
                           _ action: @escaping @MainActor () -> Void) {
        guard isCurrent(lease) else { action(); return }
        cleanups[id] = action
    }
    static func removeCleanup(_ id: UUID) { cleanups[id] = nil }
    static func configureSession(_ lease: YingxiaFilmAudioLease) throws {
        guard isCurrent(lease), !tearingDown else { throw OwnershipError.revoked }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback)
        guard isCurrent(lease) else { throw OwnershipError.revoked }
        try session.setActive(true)
    }
    static func clearNowPlaying(_ lease: YingxiaFilmAudioLease) {
        guard isCurrent(lease) else { return }
        let center = MPNowPlayingInfoCenter.default()
        guard center.nowPlayingInfo?[nowPlayingLeaseKey] as? String == lease.id.uuidString else { return }
        center.nowPlayingInfo = nil; center.playbackState = .stopped
    }
    static func relinquish(_ lease: YingxiaFilmAudioLease) {
        guard active == lease else { return }
        let actions = Array(cleanups.values); cleanups.removeAll()
        for action in actions { action() }
        clearNowPlaying(lease)
        // Never deactivate the session after another owner has taken it.
        if isCurrent(lease) {
            do { try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            catch { Diagnostics.shared.failure("player", "Film audio release", error) }
        }
        let grant = hostLease
        active = nil; hostLease = nil
        grant?.release()
    }
    /// An exact stale token is a no-op. This stops parsing/preparation/prefetch,
    /// native decode, PiP, ASR, artwork and our own remote target tokens first.
    /// Broker may invalidate the token before this callback; cleanup still stops
    /// our objects, but stale ownership never clears/deactivates system media.
    public static func revoke(_ lease: YingxiaFilmAudioLease) {
        guard active == lease, !tearingDown else { return }
        tearingDown = true
        defer { tearingDown = false }
        Store.shared.cancelResume()
        Store.shared.playing = nil
        PictureInPicture.shared.stop()
        PlaybackSession.current?.stop()
        PlaybackSession.sharedLocal.stop()
        // Covers revocation before the session has attached the acquired token.
        relinquish(lease)
    }
    enum OwnershipError: LocalizedError {
        case revoked
        var errorDescription: String? { "影视音频租约已撤销，请重新播放。" }
    }
}

/// Native decoder/output callbacks run off MainActor. Revocation closes this
/// fence synchronously before shutdown; late KS work cannot reactivate audio.
final class FilmAudioLeaseFence: @unchecked Sendable {
    private let lock = NSLock()
    private var valid = true
    var isCurrent: Bool { lock.lock(); defer { lock.unlock() }; return valid }
    /// Serialize only system-session mutations against invalidation. A check alone
    /// can race a decoder callback after the host has granted another owner.
    func performSessionMutation(_ action: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard valid else { return }
        action()
    }
    func invalidate() { lock.lock(); valid = false; lock.unlock() }
}
