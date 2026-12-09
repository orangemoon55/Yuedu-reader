// SPDX-License-Identifier: GPL-3.0-only
// Original Readcc audio-ownership bridge; no Coda/Music86 source copied or modified.
import Foundation

/// The app supplies the existing Readcc/Coda arbitration callback. No Coda dependency
/// is introduced into this GPL video package. Install configuration on MainActor.
@MainActor
public enum IDJShortDramaAudioHost {
    private struct Owner {
        let token: UUID
        let stop: @MainActor () -> Void
    }
    private static var claimAudio: (@MainActor () -> Void)?
    private static var owner: Owner?

    public static func configure(claimAudio: @escaping @MainActor () -> Void) {
        self.claimAudio = claimAudio
    }

    /// Called synchronously by the existing Readcc stop hook BEFORE music takes audio.
    /// Stop removes the AVPlayerItem, not merely its rate, so native controls cannot resume it.
    public static func yieldToMusic() {
        guard let current = owner else { return }
        current.stop()
        if owner?.token == current.token { owner = nil }
    }

    static func register(stop: @escaping @MainActor () -> Void) -> UUID {
        yieldToMusic()
        let token = UUID(); owner = Owner(token: token, stop: stop)
        return token
    }

    static func claim(_ token: UUID) -> Bool {
        guard owner?.token == token else { return false }
        claimAudio?()
        // A host callback may synchronously stop or replace the owner.
        return owner?.token == token
    }

    @discardableResult
    static func release(_ token: UUID) -> Bool {
        guard owner?.token == token else { return false }
        owner = nil; return true
    }
}
