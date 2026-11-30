import SwiftUI

#if os(iOS)
import UIKit
/// Shared geometry and interaction constants for the iPhone Now Playing
/// presentation. Keeping these values together makes the relationship between
/// the drag indicator and the track header explicit and regression-testable.
enum NowPlayingPresentationMetrics {
    static let indicatorTopSpacing: CGFloat = 8
    static let indicatorWidth: CGFloat = 60
    static let indicatorHeight: CGFloat = 5
    static let indicatorHitWidth: CGFloat = 180
    static let indicatorHitHeight: CGFloat = 82

    static let dismissDistance: CGFloat = 110
    static let dismissPrediction: CGFloat = 190
    static let miniPlayerExpandDistance: CGFloat = 28
    static let miniPlayerExpandPrediction: CGFloat = 72
    // A full-height spring overshoots above its final position and briefly
    // exposes the browsing page below the player's bottom edge. Keep the
    // entrance monotonic so the backdrop always covers that edge as it settles.
    static let presentationAnimation = Animation.timingCurve(
        0.16, 1, 0.3, 1,
        duration: 0.52
    )

    static func shouldDismiss(
        translation: CGFloat,
        predictedTranslation: CGFloat
    ) -> Bool {
        translation > dismissDistance || predictedTranslation > dismissPrediction
    }

    static func shouldExpandFromMiniPlayer(
        translation: CGFloat,
        predictedTranslation: CGFloat
    ) -> Bool {
        translation < -miniPlayerExpandDistance
            || predictedTranslation < -miniPlayerExpandPrediction
    }

    /// The system can briefly report no accessory placement while it reparents
    /// the view between the expanded and inline tab-bar containers. Prefer the
    /// compact layout during that undefined interval so a full-width player
    /// cannot be laid out inside the inline container for a transient frame.
    static func shouldUseInlineMiniPlayerLayout(
        placementIsInline: Bool?
    ) -> Bool {
        placementIsInline ?? true
    }
}

private struct NowPlayingExternalBackgroundKey: EnvironmentKey {
    static let defaultValue = false
}

private struct DismissNowPlayingActionKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

struct NowPlayingDismissThenAction {
    let perform: (@escaping () -> Void) -> Void
}

private struct NowPlayingDismissThenActionKey: EnvironmentKey {
    static let defaultValue: NowPlayingDismissThenAction? = nil
}

extension EnvironmentValues {
    var nowPlayingBackgroundIsExternal: Bool {
        get { self[NowPlayingExternalBackgroundKey.self] }
        set { self[NowPlayingExternalBackgroundKey.self] = newValue }
    }

    var dismissNowPlayingAction: (() -> Void)? {
        get { self[DismissNowPlayingActionKey.self] }
        set { self[DismissNowPlayingActionKey.self] = newValue }
    }

    var dismissNowPlayingThenAction: NowPlayingDismissThenAction? {
        get { self[NowPlayingDismissThenActionKey.self] }
        set { self[NowPlayingDismissThenActionKey.self] = newValue }
    }
}

/// Only an editing viewport avoids the keyboard. The full-screen player keeps
/// its existing geometry, so bringing up an editor cannot switch portrait/split
/// layout or rebuild the presentation. Already keyboard-sized sheets intersect
/// by zero and therefore do not receive a second inset.
enum NowPlayingKeyboardGeometry {
    static func bottomInset(viewport: CGRect, keyboard: CGRect) -> CGFloat {
        let values = [viewport.minX, viewport.minY, viewport.width, viewport.height,
                      keyboard.minX, keyboard.minY, keyboard.width, keyboard.height]
        guard values.allSatisfy({ $0.isFinite }), viewport.width > 0, viewport.height > 0,
              keyboard.width > 0, keyboard.height > 0 else { return 0 }
        let overlap = viewport.intersection(keyboard)
        guard !overlap.isNull, !overlap.isEmpty,
              keyboard.maxY >= viewport.maxY - 1,
              overlap.width >= viewport.width * 0.8 else { return 0 }
        return min(viewport.height, max(0, viewport.maxY - overlap.minY))
    }
}

/// The UIKit probe converts the notification's screen rect through its actual
/// window into local viewport coordinates. Floating keyboards never collapse
/// the whole editor, and unrelated windows cannot alter this viewport.
private struct NowPlayingKeyboardViewportProbe: UIViewRepresentable {
    let onInset: (CGFloat, TimeInterval, Int) -> Void
    final class ProbeView: UIView {
        var onInset: ((CGFloat, TimeInterval, Int) -> Void)?
        private var keyboardFrame: CGRect?
        private var duration: TimeInterval = 0
        private var curve = 0
        private var revision = 0
        private var lastInset: CGFloat = -1
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(keyboardChanged(_:)),
                name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
            center.addObserver(self, selector: #selector(keyboardChanged(_:)),
                name: UIResponder.keyboardWillHideNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        deinit { NotificationCenter.default.removeObserver(self) }
        private func containsResponder(_ view: UIView) -> Bool {
            view.isFirstResponder || view.subviews.contains(where: containsResponder)
        }
        @objc private func keyboardChanged(_ note: Notification) {
            guard let window, window.isKeyWindow,
                  window.windowScene?.activationState == .foregroundActive else { return }
            let hiding = note.name == UIResponder.keyboardWillHideNotification
            guard hiding || containsResponder(window) else { return }
            keyboardFrame = hiding ? nil : note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            let seconds = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0
            duration = seconds.isFinite ? min(1, max(0, seconds)) : 0
            curve = (note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 0
            publishInset()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { keyboardFrame = nil }
            publishInset()
        }
        override func layoutSubviews() { super.layoutSubviews(); publishInset() }
        func detach() {
            NotificationCenter.default.removeObserver(self)
            revision &+= 1; onInset = nil; keyboardFrame = nil
        }
        private func publishInset() {
            let inset: CGFloat
            if let window, let keyboardFrame {
                let inWindow = window.convert(keyboardFrame, from: window.screen.coordinateSpace)
                let local = convert(inWindow, from: window)
                inset = NowPlayingKeyboardGeometry.bottomInset(viewport: bounds, keyboard: local)
            } else { inset = 0 }
            guard inset != lastInset else { return }
            lastInset = inset; revision &+= 1
            let expected = revision, seconds = duration, animationCurve = curve
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == expected else { return }
                self.onInset?(inset, seconds, animationCurve)
            }
        }
    }
    func makeUIView(context: Context) -> ProbeView { ProbeView() }
    func updateUIView(_ view: ProbeView, context: Context) { view.onInset = onInset }
    static func dismantleUIView(_ view: ProbeView, coordinator: ()) { view.detach() }
}

struct NowPlayingKeyboardSafeViewport: ViewModifier {
    @State private var bottomInset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        GeometryReader { viewport in
            content
                .padding(.bottom, bottomInset)
                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                .background {
                    NowPlayingKeyboardViewportProbe { inset, duration, curve in
                        let animation: Animation
                        switch UIView.AnimationCurve(rawValue: curve) ?? .easeInOut {
                        case .easeIn: animation = .easeIn(duration: duration)
                        case .easeOut: animation = .easeOut(duration: duration)
                        case .linear: animation = .linear(duration: duration)
                        default: animation = .easeInOut(duration: duration)
                        }
                        withAnimation(reduceMotion ? nil : animation) { bottomInset = inset }
                    }
                    .allowsHitTesting(false)
                }
        }
    }
}

/// The system presentation owns sizing, safe areas and interactive dismissal.
/// Sheets use the native grabber; zoom presentations retain the player handle.
struct IOSNowPlayingPresentation<Content: View>: View {
    @Binding var isPresented: Bool
    var showsDismissIndicator = true
    var deferDismissCompletion: (@escaping () -> Void) -> Void
    @ViewBuilder var content: () -> Content
    @State private var isDismissing = false
    @Environment(\.nowPlayingBackgroundIsExternal) private var backgroundIsExternal

    var body: some View {
        GeometryReader { proxy in
            let isPad = UIDevice.current.userInterfaceIdiom == .pad
            ZStack(alignment: .top) {
                content()
                    .environment(\.dismissNowPlayingAction) { dismiss() }
                    .environment(\.dismissNowPlayingThenAction, NowPlayingDismissThenAction { completion in
                        dismiss(onDismissed: completion)
                    })

                if showsDismissIndicator {
                    indicator
                        .frame(width: isPad ? proxy.size.width : NowPlayingPresentationMetrics.indicatorHitWidth,
                               height: isPad || proxy.size.height > proxy.size.width ? 44 : NowPlayingPresentationMetrics.indicatorHitHeight,
                               alignment: .top)
                        .contentShape(Rectangle())
                        .padding(.top, isPad ? (proxy.size.height > proxy.size.width ? min(32, max(24, proxy.size.height * 0.04)) : NowPlayingSplitGeometry.verticalInset(height: proxy.size.height)) - 1 : 0)
                        .simultaneousGesture(
                            TapGesture().onEnded { dismiss() },
                            including: handleTapDismisses ? .all : .none
                        )
                        .accessibilityLabel("下拉关闭播放页")
                        .accessibilityAction(named: Text("关闭播放页")) { dismiss() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// The zoom presentation (iOS 18+) closes by its own drag; before it the
    /// cover has no system gesture, so a tap on the handle closes it too.
    private var handleTapDismisses: Bool {
        if #available(iOS 18.0, *) { return backgroundIsExternal }
        return true
    }

    private var indicator: some View {
        Capsule()
            .fill(.white.opacity(UIDevice.current.userInterfaceIdiom == .pad ? 0.38 : 0.52))
            .frame(width: UIDevice.current.userInterfaceIdiom == .pad ? 44 : NowPlayingPresentationMetrics.indicatorWidth,
                   height: NowPlayingPresentationMetrics.indicatorHeight)
            .padding(.top, UIDevice.current.userInterfaceIdiom == .pad ? 1 : NowPlayingPresentationMetrics.indicatorTopSpacing)
            .accessibilityIdentifier("nowPlayingDismissIndicator")
    }

    private func dismiss(onDismissed completion: (() -> Void)? = nil) {
        guard !isDismissing else { return }
        isDismissing = true
        if let completion { deferDismissCompletion(completion) }
        isPresented = false
    }
}
#endif
