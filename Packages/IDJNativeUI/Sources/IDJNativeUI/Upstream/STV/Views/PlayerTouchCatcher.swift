import SwiftUI
import UIKit

// MARK: - Player touch catcher (UIKit)

/// Direction-locked video gestures: edge-back > vertical episode paging / edge adjustment >
/// horizontal seeking > speed hold > double/single tap. UIKit failure relationships preserve
/// ScrollView paging without letting one touch sequence both seek and change an episode.
/// The left edge passes through; window-level pinch ignores controls and panels.
struct PlayerTouchCatcher: UIViewRepresentable {
    var playbackReady = true
    var edgeBackWidth: CGFloat
    var speedMode: Bool
    var locked: Bool = false
    /// Long-press speed (off for live).
    var speedEnabled = true
    var seekEnabled = false
    /// x as a fraction of the picture width; every tap is delivered immediately on release.
    var onPictureTap: (CGFloat) -> Void
    var onSpeedBegan: () -> Void
    var onSpeedChanged: (CGSize) -> Void
    var onSpeedEnded: (Bool) -> Void
    /// iOS 17 only. iOS 18 forwards a centre drag to the native paging scroll view.
    var onPage: ((CGFloat, CGFloat, Bool?) -> Void)?
    var onAdjustBegan: (AdjustSide) -> Void = { _ in }
    var onAdjustChanged: (AdjustSide, Double) -> Void = { _, _ in }
    var onAdjustEnded: () -> Void = {}
    var onSeekBegan: () -> Void = {}
    var onSeekChanged: (Double) -> Void = { _ in }
    var onSeekEnded: (Bool) -> Void = { _ in }
    /// Pinch out → fill the screen, pinch in → fit (true = fill).
    var onPinchFill: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> CatcherView {
        let v = CatcherView()
        v.isMultipleTouchEnabled = true   // pinch to fill / fit
        v.backgroundColor = .clear
        context.coordinator.bind(to: v)
        v.onWindowChanged = { [weak c = context.coordinator] window in c?.mountPinch(in: window) }
        return v
    }

    func updateUIView(_ uiView: CatcherView, context: Context) {
        uiView.edgeBackWidth = edgeBackWidth
        let c = context.coordinator
        c.onPictureTap = onPictureTap
        c.onSpeedBegan = onSpeedBegan
        c.onSpeedChanged = onSpeedChanged
        c.onSpeedEnded = onSpeedEnded
        c.onPage = onPage
        c.speedMode = speedMode
        c.onAdjustBegan = onAdjustBegan
        c.onAdjustChanged = onAdjustChanged
        c.onAdjustEnded = onAdjustEnded
        c.onSeekBegan = onSeekBegan
        c.onSeekChanged = onSeekChanged
        c.onSeekEnded = onSeekEnded
        c.seekEnabled = seekEnabled
        c.onPinchFill = onPinchFill
        c.pinch.isEnabled = playbackReady && !locked && !speedMode
        // While speed HUD is up, keep catcher receiving the finger; chrome is hit-disabled.
        uiView.isUserInteractionEnabled = true
        c.longPress.isEnabled = !locked && (speedMode || (playbackReady && speedEnabled))
        c.adjustPan.isEnabled = !locked
        c.tap.isEnabled = !speedMode
    }

    static func dismantleUIView(_ uiView: CatcherView, coordinator: Coordinator) {
        uiView.onWindowChanged = nil
        coordinator.mountPinch(in: nil)
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onPictureTap: (CGFloat) -> Void = { _ in }
        var onSpeedBegan: () -> Void = {}
        var onSpeedChanged: (CGSize) -> Void = { _ in }
        var onSpeedEnded: (Bool) -> Void = { _ in }
        var onPage: ((CGFloat, CGFloat, Bool?) -> Void)?
        private var panStart = CGPoint.zero
        var speedMode = false
        var onAdjustBegan: (AdjustSide) -> Void = { _ in }
        var onAdjustChanged: (AdjustSide, Double) -> Void = { _, _ in }
        var onAdjustEnded: () -> Void = {}
        var onSeekBegan: () -> Void = {}
        var onSeekChanged: (Double) -> Void = { _ in }
        var onSeekEnded: (Bool) -> Void = { _ in }
        var seekEnabled = false
        var onPinchFill: (Bool) -> Void = { _ in }
        let pinch = UIPinchGestureRecognizer()
        let tap = UITapGestureRecognizer()
        let longPress = UILongPressGestureRecognizer()
        /// One direction-locked pan owns horizontal seeking or the existing edge adjustments.
        let adjustPan = UIPanGestureRecognizer()
        private var panIntent: PlayerTransportPolicy.PanIntent = .none
        private var adjustSide: AdjustSide?
        private var speedOrigin: CGPoint = .zero
        private var speedArmed = false
        private weak var view: CatcherView?

        func bind(to view: CatcherView) {
            self.view = view
            tap.addTarget(self, action: #selector(handleTap))
            tap.delegate = self
            tap.cancelsTouchesInView = false
            longPress.addTarget(self, action: #selector(handleLongPress))
            longPress.delegate = self
            longPress.minimumPressDuration = 0.35
            // Small movement tolerance so a vertical page flick cancels speed long-press quickly.
            longPress.allowableMovement = 10
            longPress.cancelsTouchesInView = false
            adjustPan.addTarget(self, action: #selector(handleAdjust))
            adjustPan.delegate = self
            adjustPan.maximumNumberOfTouches = 1
            adjustPan.cancelsTouchesInView = false
            view.addGestureRecognizer(tap)
            view.addGestureRecognizer(longPress)
            view.addGestureRecognizer(adjustPan)
            pinch.addTarget(self, action: #selector(handlePinch))
            pinch.delegate = self
            pinch.cancelsTouchesInView = false
            // One direction-locked pan owns seeking/adjusting; a short tap is routed immediately.
            tap.require(toFail: longPress)
            tap.require(toFail: adjustPan)
        }

        private weak var pinchWindow: UIWindow?
        func mountPinch(in window: UIWindow?) {
            guard pinchWindow !== window else { return }
            pinchWindow?.removeGestureRecognizer(pinch)
            pinchWindow = window
            window?.addGestureRecognizer(pinch)
        }

        @objc private func handleTap(_ g: UITapGestureRecognizer) {
            guard g.state == .ended, let view else { return }
            onPictureTap(g.location(in: view).x / max(1, view.bounds.width))
        }

        @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
            guard let view else { return }
            let loc = g.location(in: view)
            switch g.state {
            case .began:
                speedArmed = true
                speedOrigin = loc
                onSpeedBegan()
            case .changed:
                guard speedArmed else { return }
                let t = CGSize(width: loc.x - speedOrigin.x, height: loc.y - speedOrigin.y)
                onSpeedChanged(t)
            case .ended, .cancelled, .failed:
                // Only end if we actually entered speed mode — a cancelled/failed press
                // (vertical flick) must not call restoreLockedOrNormal().
                if speedArmed {
                    speedArmed = false
                    onSpeedEnded(g.state == .ended)
                }
            default:
                break
            }
        }

        @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
            guard g.state == .ended, abs(g.scale - 1) > 0.1 else { return }
            onPinchFill(g.scale > 1)
        }

        @objc private func handleAdjust(_ g: UIPanGestureRecognizer) {
            guard let view else { return }
            switch g.state {
            case .began:
                if panIntent == .seek { onSeekBegan() }
                else if panIntent == .adjust {
                    adjustSide = side(in: view)
                    if let s = adjustSide { onAdjustBegan(s) }
                }
            case .changed:
                if panIntent == .seek {
                    onSeekChanged(Double(g.translation(in: view).x / max(1, view.bounds.width)))
                } else if panIntent == .page {
                    onPage?(g.translation(in: view).y, view.bounds.height, nil)
                } else if let s = adjustSide {
                    let usable = max(1, view.bounds.height * 0.75)
                    onAdjustChanged(s, Double(-g.translation(in: view).y / usable))
                }
            case .ended, .cancelled, .failed:
                if panIntent == .seek { onSeekEnded(g.state == .ended) }
                if panIntent == .page { onPage?(g.translation(in: view).y, view.bounds.height, g.state == .ended) }
                if adjustSide != nil { onAdjustEnded() }
                panIntent = .none
                adjustSide = nil
            default: break
            }
        }

        private func side(in view: CatcherView) -> AdjustSide? {
            PlayerTransportPolicy.adjustmentSide(x: panStart.x, width: view.bounds.width, edge: view.edgeBackWidth)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // A recognised local gesture never co-fires with a page pan, tap or speed hold.
            // Failure dependencies below let vertical paging win before a hold can start.
            return false
        }

        /// The feed waits only for a direction decision; a vertical centre drag fails our pan immediately.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard gestureRecognizer === adjustPan, otherGestureRecognizer !== adjustPan else { return false }
            guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
            return otherGestureRecognizer === scroll.panGestureRecognizer
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === adjustPan, let view { panStart = touch.location(in: view) }
            // Pinch lives on the window so two fingers can span the video, but never claim chrome/panels.
            guard gestureRecognizer === pinch, let view else { return true }
            guard let touched = touch.view else { return false }
            return touched === view || touched.isDescendant(of: view)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view else { return true }
            if gestureRecognizer === adjustPan, let pan = gestureRecognizer as? UIPanGestureRecognizer {
                guard panStart.x >= view.edgeBackWidth else { return false }
                let v = pan.velocity(in: view)
                panIntent = PlayerTransportPolicy.panIntent(dx: Double(v.x), dy: Double(v.y),
                    edge: false, adjustmentZone: side(in: view) != nil, canSeek: seekEnabled,
                    speedMode: speedMode || speedArmed, startY: panStart.y, height: view.bounds.height)
                // Only a deliberate centre page may pass through to EpisodeFeed18. Consume
                // rejected diagonals / non-seekable horizontal drags without selecting an episode.
                return panIntent != .page || onPage != nil
            }
            return true
        }
    }

    final class CatcherView: UIView {
        var onWindowChanged: ((UIWindow?) -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); onWindowChanged?(window) }
        var edgeBackWidth: CGFloat = 36

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // Pass left-edge touches through so nav interactivePop can begin.
            if point.x < edgeBackWidth { return nil }
            guard self.point(inside: point, with: event) else { return nil }
            return self
        }
    }
}

