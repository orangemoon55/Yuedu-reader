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
            let transition = host.transitionCoordinator ?? navigationController.transitionCoordinator
            let action = CodaLocalCollectionNativeBackGesturePolicy.action(
                isEnabled: enabled,
                navigationStackDepth: navigationController.viewControllers.count,
                destinationIsTop: Self.isInTopDestination(host, of: navigationController),
                hasPresentedController: navigationController.presentedViewController != nil
                    || navigationController.topViewController?.presentedViewController != nil
                    || host.isBeingDismissed,
                isVisible: host.isVisible && host.viewIfLoaded?.window != nil,
                isTransitioning: !transitionCompleted && transition != nil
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
                owner: owner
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
    private final class State {
        weak var pop: UIGestureRecognizer?
        weak var previousDelegate: UIGestureRecognizerDelegate?
        let previousEnabled: Bool
        var owner: ObjectIdentifier
        init(_ pop: UIGestureRecognizer, owner: AnyObject) {
            self.pop = pop
            previousDelegate = pop.delegate
            previousEnabled = pop.isEnabled
            self.owner = ObjectIdentifier(owner)
        }
        func restore() {
            // Do not clobber a delegate installed by another owner after us.
            if let pop, pop.delegate == nil {
                pop.delegate = previousDelegate
                pop.isEnabled = previousEnabled
            }
        }
    }
    private static var states: [ObjectIdentifier: State] = [:]
    static func acquire(_ pop: UIGestureRecognizer, navigationController: UINavigationController, owner: AnyObject) {
        let key = ObjectIdentifier(navigationController)
        if let state = states[key], state.pop === pop {
            state.owner = ObjectIdentifier(owner)
        } else {
            states[key]?.restore()
            states[key] = State(pop, owner: owner)
        }
        pop.delegate = nil
        pop.isEnabled = true
    }
    static func release(_ nav: UINavigationController, owner: AnyObject) {
        let key = ObjectIdentifier(nav)
        guard let state = states[key], state.owner == ObjectIdentifier(owner) else { return }
        state.restore()
        states.removeValue(forKey: key)
    }
}
#endif
