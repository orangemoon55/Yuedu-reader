import SwiftUI
#if os(iOS)
import UIKit

/// A real window recognizer bounded by this full-width upper player surface.
/// Its backing view is passive: it cannot cover buttons or eat scroll touches.
struct NowPlayingPlayerGestureObserver: UIViewRepresentable {
    let expanded: Bool
    let contextID: AnyHashable
    let onLyrics: (Bool) -> Void
    let onDismiss: () -> Void

    final class Surface: UIView, UIGestureRecognizerDelegate {
        var expanded = false
        var contextID: AnyHashable = false
        var onLyrics: ((Bool) -> Void)?
        var onDismiss: (() -> Void)?
        private var startContext: AnyHashable?
        private var startExpanded = false
        private var startAxis: NowPlayingPlayerGesturePolicy.Axis?

        func cancelPendingGesture() {
            startContext = nil
            startScroll = nil
            startAxis = nil
        }
        private var startAtTop = true
        private weak var startScroll: UIScrollView?
        private weak var observedWindow: UIWindow?
        lazy var pan: UIPanGestureRecognizer = {
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            if let window { window.addGestureRecognizer(pan); observedWindow = window }
        }
        func detach() {
            observedWindow?.removeGestureRecognizer(pan)
            observedWindow = nil
            cancelPendingGesture()
        }
        /// Testable native boundary, also used verbatim by shouldReceive.
        func acceptsStart(at point: CGPoint, hitView: UIView?) -> Bool {
            guard !isHidden, alpha > 0.01, window != nil,
                  NowPlayingPlayerGesturePolicy.contains(point, in: bounds) else { return false }
            var ancestor = hitView
            while let view = ancestor {
                // SwiftUI can aggregate .button onto the whole hosting view.
                // Only real controls / precise markers prove control ownership.
                if view is UIControl || view is NowPlayingPlayerGestureExclusion.Marker { return false }
                ancestor = view.superview
            }
            // SwiftUI buttons are not always UIControls. Explicit marker regions
            // additionally exclude metadata links without relying on UIKit internals.
            if let window, containsExcludedRegion(in: window, at: convert(point, to: window)) { return false }
            return true
        }
        private func containsExcludedRegion(in view: UIView, at point: CGPoint) -> Bool {
            if view.isHidden || view.alpha <= 0.01 { return false }
            if let marker = view as? NowPlayingPlayerGestureExclusion.Marker,
               marker.bounds.contains(marker.convert(point, from: window)) { return true }
            return view.subviews.contains { containsExcludedRegion(in: $0, at: point) }
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            cancelPendingGesture()
            guard acceptsStart(at: touch.location(in: self), hitView: touch.view) else { return false }
            var ancestor = touch.view
            startScroll = nil
            while let view = ancestor {
                if let scroll = view as? UIScrollView { startScroll = scroll; break }
                ancestor = view.superview
            }
            startAtTop = startScroll.map {
                !$0.isDecelerating && $0.contentOffset.y <= -$0.adjustedContentInset.top
                    + NowPlayingPlayerGesturePolicy.scrollTopTolerance
            } ?? true
            startContext = contextID
            startExpanded = expanded
            return true
        }
        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan, startContext == contextID, startExpanded == expanded,
                  !isHidden, alpha > 0.01, window != nil else { return false }
            let travel = pan.translation(in: self), velocity = pan.velocity(in: self)
            startAxis = NowPlayingPlayerGesturePolicy.beginAxis(
                translation: CGSize(width: travel.x, height: travel.y),
                velocity: CGSize(width: velocity.x, height: velocity.y), expanded: startExpanded,
                scrollAtTop: startAtTop)
            return startAxis != nil
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
        @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .cancelled || recognizer.state == .failed {
                cancelPendingGesture()
                return
            }
            guard recognizer.state == .ended else { return }
            defer { cancelPendingGesture() }
            guard let startAxis, !isHidden, alpha > 0.01, window != nil else { return }
            let travel = recognizer.translation(in: self)
            switch NowPlayingPlayerGesturePolicy.finish(
                translation: CGSize(width: travel.x, height: travel.y), expanded: startExpanded,
                scrollAtTop: startAtTop, contextUnchanged: startContext == contextID && startExpanded == expanded,
                beganOn: startAxis) {
            case .lyrics(let shown): onLyrics?(shown)
            case .dismiss: onDismiss?()
            case nil: break
            }
        }
    }
    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        updateUIView(view, context: context)
        return view
    }
    func updateUIView(_ view: Surface, context: Context) {
        if view.expanded != expanded || view.contextID != contextID {
            // Invalidate on every transition, even if the old context later returns.
            view.cancelPendingGesture()
        }
        view.expanded = expanded; view.contextID = contextID
        view.onLyrics = onLyrics; view.onDismiss = onDismiss
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        view.onLyrics = nil; view.onDismiss = nil; view.detach()
    }
}

struct NowPlayingPlayerGestureExclusion: UIViewRepresentable {
    final class Marker: UIView {}
    func makeUIView(context: Context) -> Marker {
        let view = Marker(); view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false; view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: Marker, context: Context) {}
}
#endif
