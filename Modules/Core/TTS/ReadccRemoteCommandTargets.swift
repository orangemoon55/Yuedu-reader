import MediaPlayer

/// Engine-owned tokens, never removeTarget(nil) on the process shared center.
/// Removing our tokens is safe after lease invalidation and cannot erase the
/// newly active music/video owner's handlers.
@MainActor final class ReadccRemoteCommandTargets {
    private var targets: [(MPRemoteCommand, Any)] = []

    func add(_ command: MPRemoteCommand,
             handler: @escaping @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
        targets.append((command, command.addTarget(handler: handler)))
    }

    func removeAll() {
        for (command, token) in targets { command.removeTarget(token) }
        targets.removeAll()
    }
}
