#if os(iOS)
import SwiftUI
import UIKit

/// Installs UIKit's own edge-driven, rightward interactive-pop gesture only
/// while this playlist destination is the visible pushed page.
@MainActor
struct CodaLocalCollectionNativeBackGesture: UIViewControllerRepresentable {
    let enabled: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> ProbeController {
        let controller = ProbeController()
        let coordinator = context.coordinator
        controller.willChangeVisibility = { [weak coordinator, weak controller] in
            guard let controller else { return }
            coordinator?.refresh(from: controller)
        }
        controller.didChangeVisibility = { [weak coordinator, weak controller] in
            guard let controller else { return }
            coordinator?.refresh(from: controller, transitionCompleted: true)
        }
        return controller
    }

    func updateUIViewController(_ controller: ProbeController, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.refresh(from: controller)
    }

    static func dismantleUIViewController(_ controller: ProbeController, coordinator: Coordinator) {
        controller.willChangeVisibility = nil
        controller.didChangeVisibility = nil
        coordinator.dismantle()
    }

    @MainActor
    final class Coordinator {
        var enabled = false
        private let owner = NSObject()
        private weak var attachedNavigationController: UINavigationController?
        private var observedTransition: ObjectIdentifier?
        private var isDismantled = false

        func refresh(from host: ProbeController, transitionCompleted: Bool = false) {
            guard !isDismantled else { return }
            guard let navigationController = host.navigationController else {
                restore()
                return
            }
            // Final callbacks can belong to an older transition. Always inspect
            // the current coordinator; defer a fresh read until this callback exits.
            if transitionCompleted {
                DispatchQueue.main.async { [weak self, weak host] in
                    guard let host else { return }
                    self?.refresh(from: host)
                }
            }
            let transition = host.transitionCoordinator ?? navigationController.transitionCoordinator
            let action = CodaLocalCollectionNativeBackGesturePolicy.action(
                isEnabled: enabled,
                navigationStackDepth: navigationController.viewControllers.count,
                destinationIsTop: Self.isInTopDestination(host, of: navigationController),
                hasPresentedController: navigationController.presentedViewController != nil
                    || navigationController.topViewController?.presentedViewController != nil
                    || host.isBeingDismissed,
                isVisible: host.isVisible && host.viewIfLoaded?.window != nil,
                isTransitioning: transition != nil
            )
            switch action {
            case .waitForTransition:
                // Never toggle isEnabled mid-interactive-pop: doing so cancels UIKit's gesture.
                // Re-read the actual top/visibility after BOTH completion and cancellation.
                if let transition {
                    let identifier = ObjectIdentifier(transition as AnyObject)
                    guard observedTransition != identifier else { return }
                    observedTransition = identifier
                    let registered = transition.animate(alongsideTransition: nil) { [weak self, weak host] _ in
                        guard let self, let host, self.observedTransition == identifier else { return }
                        self.observedTransition = nil
                        self.refresh(from: host, transitionCompleted: true)
                    }
                    // Final appearance callbacks also settle transitions if registration is too late.
                    if !registered { observedTransition = nil }
                }
                return
            case .restore:
                restore()
                return
            case .acquire:
                break
            }
            guard let pop = navigationController.interactivePopGestureRecognizer else {
                restore()
                return
            }

            if attachedNavigationController !== navigationController {
                restore()
                attachedNavigationController = navigationController
            }
            CodaLocalCollectionPopOverride.acquire(
                pop,
                navigationController: navigationController,
                owner: owner,
                shouldBegin: { [weak self, weak host] in
                    guard let self, let host, !self.isDismantled,
                          let nav = host.navigationController else { return false }
                    return CodaLocalCollectionNativeBackGesturePolicy.action(
                        isEnabled: self.enabled,
                        navigationStackDepth: nav.viewControllers.count,
                        destinationIsTop: Self.isInTopDestination(host, of: nav),
                        hasPresentedController: nav.presentedViewController != nil
                            || nav.topViewController?.presentedViewController != nil
                            || host.isBeingDismissed,
                        isVisible: host.isVisible && host.viewIfLoaded?.window != nil,
                        isTransitioning: (host.transitionCoordinator ?? nav.transitionCoordinator) != nil
                    ) == .acquire
                }
            )
        }

        func dismantle() {
            isDismantled = true
            observedTransition = nil
            restore()
        }

        func restore() {
            guard let navigationController = attachedNavigationController else { return }
            CodaLocalCollectionPopOverride.release(navigationController, owner: owner)
            attachedNavigationController = nil
        }

        private static func isInTopDestination(
            _ host: UIViewController,
            of navigationController: UINavigationController
        ) -> Bool {
            // The representable is a child inside SwiftUI's destination host.
            // Compare the highest child directly contained by the UINavigationController.
            var destination = host
            while let parent = destination.parent, parent !== navigationController {
                destination = parent
            }
            return destination.parent === navigationController
                && navigationController.topViewController === destination
        }
    }

    @MainActor
    final class ProbeController: UIViewController {
        private(set) var isVisible = false
        var willChangeVisibility: (() -> Void)?
        var didChangeVisibility: (() -> Void)?

        override func loadView() {
            let marker = UIView(frame: .zero)
            marker.backgroundColor = .clear
            marker.isUserInteractionEnabled = false
            marker.isAccessibilityElement = false
            marker.accessibilityElementsHidden = true
            view = marker
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            willChangeVisibility?()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            willChangeVisibility?()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isVisible = true
            didChangeVisibility?()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            isVisible = false
            didChangeVisibility?()
        }
    }
}
#endif

/// The native recognizer is left attached to UIKit's navigation controller;
/// this gate prevents enabling it for roots, covered destinations, or sheets.
enum CodaLocalCollectionNativeBackGesturePolicy {
    enum Action: Equatable {
        case waitForTransition, acquire, restore
    }

    static func action(
        isEnabled: Bool,
        navigationStackDepth: Int,
        destinationIsTop: Bool,
        hasPresentedController: Bool,
        isVisible: Bool,
        isTransitioning: Bool
    ) -> Action {
        if isTransitioning { return .waitForTransition }
        guard isVisible && shouldEnable(
            isEnabled: isEnabled,
            navigationStackDepth: navigationStackDepth,
            destinationIsTop: destinationIsTop,
            hasPresentedController: hasPresentedController
        ) else { return .restore }
        return .acquire
    }

    static func shouldEnable(
        isEnabled: Bool,
        navigationStackDepth: Int,
        destinationIsTop: Bool = true,
        hasPresentedController: Bool = false
    ) -> Bool {
        isEnabled && navigationStackDepth > 1 && destinationIsTop && !hasPresentedController
    }
}

#if os(iOS)
@MainActor
// Internal for @testable iOS owner-handoff tests; no navigation delegate is replaced.
enum CodaLocalCollectionPopOverride {
    /// A retained delegate gate, NOT a nil delegate. Lifecycle snapshots alone
    /// cannot stop a second edge pan after the stack has already popped to root.
    private final class State: NSObject, UIGestureRecognizerDelegate {
        weak var pop: UIGestureRecognizer?
        weak var navigationController: UINavigationController?
        weak var previousDelegate: UIGestureRecognizerDelegate?
        let previousEnabled: Bool
        let key: ObjectIdentifier
        var owner: ObjectIdentifier?
        var shouldBegin: () -> Bool
        private var observingTransition: ObjectIdentifier?

        init(_ pop: UIGestureRecognizer, navigationController: UINavigationController,
             owner: AnyObject, shouldBegin: @escaping () -> Bool) {
            self.pop = pop
            self.navigationController = navigationController
            key = ObjectIdentifier(navigationController)
            previousDelegate = pop.delegate
            previousEnabled = pop.isEnabled
            self.owner = ObjectIdentifier(owner)
            self.shouldBegin = shouldBegin
            super.init()
            pop.addTarget(self, action: #selector(gestureDidChange(_:)))
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard owner != nil, gestureRecognizer === pop,
                  let nav = navigationController,
                  nav.viewControllers.count > 1,
                  nav.transitionCoordinator == nil,
                  nav.presentedViewController == nil,
                  nav.topViewController?.presentedViewController == nil else { return false }
            return shouldBegin()
        }

        // Preserve the other public UIKit delegate decisions without overriding
        // NSObject's nonisolated Objective-C forwarding hooks.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            previousDelegate?.gestureRecognizer?(gestureRecognizer, shouldRecognizeSimultaneouslyWith: other) ?? false
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
            previousDelegate?.gestureRecognizer?(gestureRecognizer, shouldRequireFailureOf: other) ?? false
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            previousDelegate?.gestureRecognizer?(gestureRecognizer, shouldBeRequiredToFailBy: other) ?? false
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            previousDelegate?.gestureRecognizer?(gestureRecognizer, shouldReceive: touch) ?? true
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            previousDelegate?.gestureRecognizer?(gestureRecognizer, shouldReceive: press) ?? true
        }
        @available(iOS 13.4, *)
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            previousDelegate?.gestureRecognizer?(gestureRecognizer, shouldReceive: event) ?? true
        }

        @objc private func gestureDidChange(_ recognizer: UIGestureRecognizer) {
            guard recognizer.state == .ended || recognizer.state == .cancelled
                    || recognizer.state == .failed else { return }
            DispatchQueue.main.async { CodaLocalCollectionPopOverride.finishRelease(self) }
        }

        func observeCompletionIfNeeded() {
            guard let transition = navigationController?.transitionCoordinator else { return }
            let identifier = ObjectIdentifier(transition as AnyObject)
            guard observingTransition != identifier else { return }
            observingTransition = identifier
            // A late completion must never settle a different, newer transition.
            _ = transition.animate(alongsideTransition: nil) { [self] _ in
                DispatchQueue.main.async {
                    if self.observingTransition == identifier { self.observingTransition = nil }
                    CodaLocalCollectionPopOverride.finishRelease(self, completedTransition: identifier)
                }
            }
        }

        func restore() {
            guard let pop else { return }
            pop.removeTarget(self, action: #selector(gestureDidChange(_:)))
            // Never overwrite another owner's later delegate.
            if pop.delegate === self {
                pop.delegate = previousDelegate
                pop.isEnabled = previousEnabled && (navigationController?.viewControllers.count ?? 0) > 1
            }
        }
    }
    private static var states: [ObjectIdentifier: State] = [:]

    static func acquire(_ pop: UIGestureRecognizer, navigationController: UINavigationController,
                        owner: AnyObject, shouldBegin: @escaping () -> Bool = { true }) {
        let key = ObjectIdentifier(navigationController)
        let state: State
        if let existing = states[key], existing.pop === pop, pop.delegate === existing {
            state = existing
            state.owner = ObjectIdentifier(owner)
            state.shouldBegin = shouldBegin
        } else {
            if let old = states[key] {
                old.owner = nil
                finishRelease(old)
            }
            state = State(pop, navigationController: navigationController, owner: owner, shouldBegin: shouldBegin)
            states[key] = state
        }
        pop.delegate = state
        pop.isEnabled = true
    }

    static func release(_ nav: UINavigationController, owner: AnyObject) {
        let key = ObjectIdentifier(nav)
        guard let state = states[key], state.owner == ObjectIdentifier(owner) else { return }
        state.owner = nil // Immediately reject another start, even if restoration must wait.
        finishRelease(state)
    }

    private static func finishRelease(_ state: State, completedTransition: ObjectIdentifier? = nil) {
        guard state.owner == nil else { return } // A newer owner has acquired the same gate.
        let active = state.pop?.state == .began || state.pop?.state == .changed
        let currentTransition = state.navigationController?.transitionCoordinator.map { ObjectIdentifier($0 as AnyObject) }
        if active || (currentTransition != nil && currentTransition != completedTransition) {
            // Dismantle can run during a native pop. Toggling isEnabled here
            // cancels the recognizer mid-transition and can strand navigation.
            state.observeCompletionIfNeeded()
            return
        }
        state.restore()
        if states[state.key] === state { states.removeValue(forKey: state.key) }
    }
}
#endif
