#if os(iOS)
import SwiftUI
import UIKit

/// Passive viewport marker. Observes the window without replacing any
/// UIScrollView delegate or changing the scroll view's own recognizers.
@MainActor
struct CodaLocalCollectionBackSwipeObserver: UIViewRepresentable {
    let contextID: AnyHashable
    var enabled = true
    let onDismiss: @MainActor () -> Void

    final class Surface: UIView, UIGestureRecognizerDelegate {
        var contextID: AnyHashable = false
        var enabled = true
        var onDismiss: (@MainActor () -> Void)?

        private weak var observedWindow: UIWindow?
        private weak var startScroll: UIScrollView?
        private var startContext: AnyHashable?
        private var began = false

        lazy var pan: UIPanGestureRecognizer = {
            let recognizer = UIPanGestureRecognizer(
                target: self,
                action: #selector(panned(_:))
            )
            recognizer.minimumNumberOfTouches = 1
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        func cancelPendingGesture() {
            began = false
            startContext = nil
            startScroll = nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            if let window {
                window.addGestureRecognizer(pan)
                observedWindow = window
            }
        }

        func detach() {
            cancelPendingGesture()
            observedWindow?.removeGestureRecognizer(pan)
            observedWindow = nil
        }

        private func isVisible(_ view: UIView) -> Bool {
            var ancestor: UIView? = view
            while let current = ancestor {
                if current.isHidden || current.alpha <= 0.01 {
                    return false
                }
                ancestor = current.superview
            }
            return observedWindow != nil && view.window === observedWindow
        }

        /// Install the marker on the scroll VIEWPORT, not its moving content.
        /// Real scroll ownership additionally excludes floating player/footer
        /// siblings even when their frames overlap the viewport.
        func acceptsStart(at point: CGPoint, hitView: UIView?) -> UIScrollView? {
            guard enabled,
                  isVisible(self),
                  point.x.isFinite,
                  point.y.isFinite,
                  bounds.width > 0,
                  bounds.height > 0,
                  bounds.contains(point) else {
                return nil
            }

            var ancestor = hitView
            while let view = ancestor {
                // Precise native controls keep ownership. Do not inspect
                // SwiftUI's aggregated accessibility button traits.
                if view is UIControl {
                    return nil
                }
                if let scroll = view as? UIScrollView {
                    guard isVisible(scroll),
                          scroll.isScrollEnabled,
                          scroll.bounds.contains(convert(point, to: scroll)) else {
                        return nil
                    }
                    return scroll
                }
                ancestor = view.superview
            }
            return nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            cancelPendingGesture()
            guard gestureRecognizer === pan,
                  let scroll = acceptsStart(
                    at: touch.location(in: self),
                    hitView: touch.view
                  ) else {
                return false
            }
            startScroll = scroll
            startContext = contextID
            return true
        }

        override func gestureRecognizerShouldBegin(
            _ gestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard gestureRecognizer === pan,
                  enabled,
                  startContext == contextID,
                  let scroll = startScroll,
                  isVisible(self),
                  isVisible(scroll) else {
                return false
            }

            let travel = pan.translation(in: self)
            let velocity = pan.velocity(in: self)
            // UIKit may ask before there is meaningful translation.
            // Velocity is an early direction gate, not a finish shortcut.
            let direction = travel == .zero ? velocity : travel
            began = Self.isLeftward(direction)
            return began
        }

        static func isLeftward(_ travel: CGPoint) -> Bool {
            travel.x.isFinite
                && travel.y.isFinite
                && travel.x < 0
                && -travel.x > abs(travel.y) * 1.8
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .cancelled || recognizer.state == .failed {
                cancelPendingGesture()
                return
            }
            guard recognizer.state == .ended else {
                return
            }

            let travel = recognizer.translation(in: self)
            let valid = began
                && enabled
                && startContext == contextID
                && isVisible(self)
                && startScroll.map { isVisible($0) } == true
                && Self.isLeftward(travel)
                && CodaLocalCollectionBackGesture.shouldDismiss(
                    translation: CGSize(width: travel.x, height: travel.y)
                )

            // Consume BEFORE callback: duplicate terminal delivery and
            // reentrancy cannot dismiss twice for this gesture.
            cancelPendingGesture()
            if valid {
                onDismiss?()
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
        if view.contextID != contextID || view.enabled != enabled {
            view.cancelPendingGesture()
        }
        view.contextID = contextID
        view.enabled = enabled
        view.onDismiss = onDismiss
    }

    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        view.onDismiss = nil
        view.detach()
    }
}
#endif
