import SwiftUI
import UIKit

/// Reports only a software keyboard that belongs to the hosting navigation root.
/// Presented sheets and other scenes cannot hide an underlying feature's tabs.
public struct MediaFloatingKeyboardObserver: UIViewRepresentable {
    @Binding private var isVisible: Bool

    public init(isVisible: Binding<Bool>) { self._isVisible = isVisible }

    public func makeUIView(context: Context) -> KeyboardView {
        let view = KeyboardView()
        view.isUserInteractionEnabled = false
        view.report = { isVisible = $0 }
        return view
    }

    public func updateUIView(_ view: KeyboardView, context: Context) {
        view.report = { isVisible = $0 }
    }

    public static func dismantleUIView(_ view: KeyboardView, coordinator: ()) {
        view.stopObserving()
    }

    @MainActor
    public final class KeyboardView: UIView {
        var report: ((Bool) -> Void)?
        private var observing = false
        private var lastVisible = false

        public override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { stopObserving(); return }
            guard !observing else { return }
            observing = true
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardHidden(_:)),
                name: UIResponder.keyboardWillHideNotification, object: nil)
        }

        func stopObserving() {
            NotificationCenter.default.removeObserver(self)
            observing = false
            publish(false)
        }

        @objc private func keyboardChanged(_ notification: Notification) {
            guard let window, window.isKeyWindow,
                  window.windowScene?.activationState == .foregroundActive else { publish(false); return }
            guard let responder = firstResponder(in: window), belongsToRoot(responder, observer: self) else { return }
            guard notification.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool != false,
                  let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            else { return }
            let localFrame = window.convert(frame, from: window.screen.coordinateSpace)
            let intersection = window.bounds.intersection(localFrame)
            let visible = !intersection.isNull && intersection.width > 0
                && intersection.height > max(0, window.safeAreaInsets.bottom) + 1
            publish(visible)
        }

        @objc private func keyboardHidden(_ notification: Notification) {
            guard let window, window.isKeyWindow else { return }
            publish(false)
        }

        private func firstResponder(in view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for child in view.subviews {
                if let found = firstResponder(in: child) { return found }
            }
            return nil
        }

        private func belongsToRoot(_ responder: UIView, observer: UIView) -> Bool {
            func owner(of view: UIView) -> UIViewController? {
                var current: UIResponder? = view
                while let value = current {
                    if let controller = value as? UIViewController { return controller }
                    current = value.next
                }
                return nil
            }
            guard let root = owner(of: observer) else { return false }
            var current = owner(of: responder)
            while let controller = current {
                if controller === root { return true }
                current = controller.parent
            }
            return false
        }

        private func publish(_ visible: Bool) {
            guard lastVisible != visible else { return }
            lastVisible = visible
            Task { @MainActor [weak self] in
                guard let self, self.lastVisible == visible else { return }
                self.report?(visible)
            }
        }
    }
}
