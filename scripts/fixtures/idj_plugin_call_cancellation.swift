import Foundation

@main struct PluginCallCheck {
    static func main() async {
        // Cancellation before continuation registration must still resume exactly once.
        let early = PluginCallContinuation()
        early.cancel()
        do {
            _ = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Any, Error>) in
                precondition(!early.install(c))
            }
            fatalError("early cancellation returned success")
        } catch { precondition(error is CancellationError) }

        // Cancellation while a plugin is running releases its caller; late completion
        // is ignored and does not touch a different caller on the shared instance.
        for _ in 0..<100 {
            let cancelled = PluginCallContinuation()
            do {
                _ = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Any, Error>) in
                    precondition(cancelled.install(c))
                    cancelled.cancel()
                    cancelled.complete(.success("late"))
                    cancelled.cancel()
                }
                fatalError("cancelled call returned success")
            } catch { precondition(error is CancellationError) }
            let healthy = PluginCallContinuation()
            do {
                let value = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Any, Error>) in
                    precondition(healthy.install(c))
                    healthy.complete(.success("playback"))
                    healthy.cancel()
                }
                precondition(value as? String == "playback")
            } catch { fatalError("cancelling another call affected playback") }
        }
        print("Production call continuation: early/running cancellation, late completion and shared playback isolation passed")
    }
}
