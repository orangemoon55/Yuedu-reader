import Foundation

// Standalone UI-policy fixture. Compile WITH PlayerTransportPolicy.swift on an Apple toolchain.
// Deliberately outside the app/SwiftPM targets; not executed by the Python source checks.
@main
struct ShortDramaPlayerUIFixtures {
    static func main() {
        assert(PlayerTransportPolicy.seekTarget(time: 3, delta: -15, duration: 60) == 0)
        assert(PlayerTransportPolicy.seekTarget(time: 58, delta: 15, duration: 60) == 59.5)
        assert(PlayerTransportPolicy.seekTarget(time: 0, delta: 15, duration: 0.2) == 0)
        assert(PlayerTransportPolicy.seekTarget(time: .nan, delta: 15, duration: 60) == nil)
        assert(PlayerTransportPolicy.seekTarget(time: 4, delta: .infinity, duration: 60) == nil)
        assert(PlayerTransportPolicy.seekTarget(time: 4, delta: 15, duration: .infinity) == nil)
        assert(PlayerTransportPolicy.seekFraction(time: 4, delta: 15, duration: 0) == nil)
        assert(PlayerTransportPolicy.seekFraction(time: 15, delta: 15, duration: 60) == 0.5)
        assert(PlayerTransportPolicy.transportSeconds == 15)
        assert(PlayerTransportPolicy.doubleTapSeconds == 10)
        assert(PlayerTransportLayout.skipVisibleSide == 54 && PlayerTransportLayout.skipHitSide == 72)
        assert(PlayerTransportLayout.primaryVisibleSide == 54 && PlayerTransportLayout.primaryHitSide == 76)
        assert(PlayerTransportLayout.skipHitSide * 2 + PlayerTransportLayout.primaryHitSide + PlayerTransportLayout.spacing * 2 <= 320)
        assert(PlayerTransportPolicy.canOperate(ready: true, firstFrame: true, buffering: false, failed: false))
        assert(!PlayerTransportPolicy.canOperate(ready: false, firstFrame: true, buffering: false, failed: false))
        assert(!PlayerTransportPolicy.canOperate(ready: true, firstFrame: false, buffering: false, failed: false))
        assert(!PlayerTransportPolicy.canOperate(ready: true, firstFrame: true, buffering: true, failed: false))
        assert(!PlayerTransportPolicy.canOperate(ready: true, firstFrame: true, buffering: false, failed: true))
        assert(intent(20, 160) == .page)
        assert(intent(160, 20) == .seek)
        assert(intent(160, 20, canSeek: false) == .none)
        assert(intent(10, 160, adjustmentZone: true) == .adjust)
        assert(intent(160, 20, edge: true) == .none)
        assert(intent(160, 20, speedMode: true) == .none)
        assert(intent(100, 100) == .none)
        assert(PlayerTransportPolicy.pageStep(dy: -100, pageHeight: 800) == 1)
        assert(PlayerTransportPolicy.pageStep(dy: 100, pageHeight: 800) == -1)
        assert(PlayerTransportPolicy.pageStep(dy: 40, pageHeight: 800) == 0)
        print("ShortDramaPlayerUIFixtures: 28 assertions passed")
    }

    private static func intent(_ dx: Double, _ dy: Double, edge: Bool = false,
                               adjustmentZone: Bool = false, canSeek: Bool = true,
                               speedMode: Bool = false) -> PlayerTransportPolicy.PanIntent {
        PlayerTransportPolicy.panIntent(dx: dx, dy: dy, edge: edge, adjustmentZone: adjustmentZone,
                                        canSeek: canSeek, speedMode: speedMode)
    }
}
