#if os(iOS)
import SwiftUI
import UIKit

/// The progress track alone owns this catcher, never a full-screen overlay.
/// A vertical start fails early for enclosing scroll/pager gestures; cancellation never commits.
struct MediaSeekTrackGestures: UIViewRepresentable {
    struct Value { let startLocation: CGPoint; let location: CGPoint }
    let enabled: Bool
    let resetID: String
    let changed: (Value) -> Void
    let ended: (Value?) -> Void
    let tapped: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.accessibilityElementsHidden = true
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.resetID = resetID
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.panned(_:)))
        pan.minimumNumberOfTouches = 1; pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.require(toFail: pan)
        for recognizer in [pan, tap] as [UIGestureRecognizer] {
            recognizer.isEnabled = enabled
            view.addGestureRecognizer(recognizer)
        }
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if coordinator.resetID != resetID || !enabled {
            coordinator.cancel()
            for recognizer in view.gestureRecognizers ?? [] { recognizer.isEnabled = false }
            coordinator.resetID = resetID
        }
        for recognizer in view.gestureRecognizers ?? [] { recognizer.isEnabled = enabled }
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.cancel()
        for recognizer in view.gestureRecognizers ?? [] { recognizer.isEnabled = false }
        coordinator.parent = nil
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: MediaSeekTrackGestures?
        var resetID = ""
        private var start: CGPoint?
        @objc func panned(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let location = pan.location(in: view)
            switch pan.state {
            case .began:
                let delta = pan.translation(in: view)
                start = CGPoint(x: location.x - delta.x, y: location.y - delta.y)
                if let start { parent?.changed(Value(startLocation: start, location: location)) }
            case .changed:
                if let start { parent?.changed(Value(startLocation: start, location: location)) }
            case .ended:
                guard let start else { return }
                self.start = nil
                parent?.ended(Value(startLocation: start, location: location))
            case .cancelled, .failed: cancel()
            default: break
            }
        }
        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended, let view = tap.view, parent?.enabled == true else { return }
            parent?.tapped(tap.location(in: view))
        }
        func cancel() {
            guard start != nil else { return }
            start = nil
            parent?.ended(nil)
        }
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard parent?.enabled == true else { return false }
            guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
            let delta = pan.translation(in: view)
            return delta.x.isFinite && delta.y.isFinite &&
                abs(delta.x) > abs(delta.y) * CGFloat(MediaSeekPolicy.trackDirectionRatio)
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }
    }
}
#endif
