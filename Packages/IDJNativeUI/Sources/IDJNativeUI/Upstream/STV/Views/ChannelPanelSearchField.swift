import SwiftUI
import UIKit

/// Only the channel-management sheet uses this bridge. UIKit owns first responder,
/// selection and marked text; SwiftUI receives committed queries, not IME drafts.
struct ChannelPanelSearchField: UIViewRepresentable {
    @Binding var text: String
    // Optional observation only. The sheet does not bind its presentation to focus.
    var onFocusChanged: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ChannelPanelTextField {
        let field = ChannelPanelTextField(frame: .zero)
        field.delegate = context.coordinator
        // Match the original whole-row tap, without putting a SwiftUI gesture or
        // button above the editor. Native selection and subcontrols still win.
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.activate(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesEnded = false
        tap.delegate = context.coordinator
        context.coordinator.activationTap = tap
        field.addGestureRecognizer(tap)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.placeholder = "搜索频道、片源或分组…"
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = .label
        field.tintColor = .systemGreen
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = .done
        field.accessibilityIdentifier = "home.channelPanel.search"
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    // UIViewRepresentable's default sizing accepts the sheet's offered height.
    // A single-line editor must never absorb the flexible space above the results.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChannelPanelTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: 46)
    }

    func updateUIView(_ field: ChannelPanelTextField, context: Context) {
        context.coordinator.parent = self
        // Do not push an old committed binding into an active Chinese composition.
        // Also ignore a redraw between UIKit's unmark and editingChanged callbacks.
        context.coordinator.applyModel(to: field)
        field.updateClearButton()
    }

    static func dismantleUIView(_ field: ChannelPanelTextField, coordinator: Coordinator) {
        // Removal means the sheet is closing. Never write SwiftUI state at teardown.
        coordinator.pendingActivation = nil
        field.delegate = nil
        if let tap = coordinator.activationTap { field.removeGestureRecognizer(tap) }
        field.removeTarget(coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.resignFirstResponder()
    }

    final class Coordinator: NSObject, UITextFieldDelegate, UIGestureRecognizerDelegate {
        weak var activationTap: UITapGestureRecognizer?
        var pendingActivation: UUID?
        private var clearing = false
        var parent: ChannelPanelSearchField
        var lastPublishedText: String
        private var applyingModel = false
        init(_ parent: ChannelPanelSearchField) {
            self.parent = parent
            self.lastPublishedText = ""
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            pendingActivation = nil
            guard let field = gestureRecognizer.view as? ChannelPanelTextField, field.isEnabled else { return false }
            // Protect caret and clear taps too. This non-cancelling recognizer
            // observes the button's touch, but never starts editing for it.
            clearing = false
            if let clear = field.rightView, let hit = touch.view,
               hit === clear || hit.isDescendant(of: clear) { clearing = true }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Cooperate with UITextField selection, not a tap-to-dismiss on
            // the sheet host or window. The former blanket `true` allowed both.
            guard gestureRecognizer === activationTap, let field = gestureRecognizer.view,
                  let view = otherGestureRecognizer.view else { return false }
            return view === field || view.isDescendant(of: field)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Only an ancestor's single tap must wait for this editor tap to
            // fail. Never install/modify a window gesture or block sheet pans.
            guard gestureRecognizer === activationTap, let field = gestureRecognizer.view,
                  let tap = otherGestureRecognizer as? UITapGestureRecognizer,
                  tap.numberOfTapsRequired == 1, tap.numberOfTouchesRequired == 1,
                  let ancestor = tap.view, ancestor !== field else { return false }
            return field.isDescendant(of: ancestor)
        }

        @objc func activate(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended, !clearing, let field = tap.view as? ChannelPanelTextField,
                  field.window != nil, field.isEnabled,
                  field.bounds.contains(tap.location(in: field)) else { return }
            // A hosting gesture can still end editing later in this touch's
            // dispatch. Decide once AFTER dispatch, even if UIKit already began
            // editing. A new touch, Done or teardown invalidates this intent.
            let request = UUID()
            pendingActivation = request
            RunLoop.main.perform(inModes: [.common]) { [weak self, weak field, weak window = field.window] in
                MainActor.assumeIsolated {
                    guard let self, self.pendingActivation == request, let field, let window else { return }
                    self.activateWhenPresented(field, window: window, request: request)
                }
            }
        }

        private func activateWhenPresented(_ field: ChannelPanelTextField, window: UIWindow, request: UUID) {
            guard let host = field.hostController, !host.isBeingDismissed else { return }
            let commit = { [weak self, weak field, weak window, weak host] in
                guard let self, self.pendingActivation == request else { return }
                self.pendingActivation = nil
                guard let field, let window, let host,
                      field.window === window, field.hostController === host, field.delegate === self,
                      window.isKeyWindow, window.windowScene?.activationState == .foregroundActive,
                      !host.isBeingDismissed, !host.isMovingFromParent, host.presentedViewController == nil,
                      field.isEnabled, field.isUserInteractionEnabled, !field.isHidden,
                      !field.isFirstResponder else { return }
                field.becomeFirstResponder()
            }
            // Merely having a window doesn't mean the sheet finished presenting.
            // Use its actual transition completion, never a guessed duration.
            if let transition = host.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { context in
                   if !context.isCancelled { commit() }
               }) { return }
            commit()
        }

        func applyModel(to field: UITextField) {
            guard lastPublishedText != parent.text, field.markedTextRange == nil else { return }
            applyingModel = true
            defer { applyingModel = false }
            if field.text != parent.text { field.text = parent.text }
            lastPublishedText = parent.text
        }

        @objc func changed(_ field: UITextField) {
            (field as? ChannelPanelTextField)?.updateClearButton()
            publishCommittedText(field)
        }

        private func publishCommittedText(_ field: UITextField) {
            guard !applyingModel, field.markedTextRange == nil else { return }
            let committed = field.text ?? ""
            lastPublishedText = committed
            if parent.text != committed { parent.text = committed }
        }

        func textFieldDidChangeSelection(_ textField: UITextField) {
            // Some IMEs finish composition through selection/unmark without a final
            // editingChanged. Equality guards make the two callbacks idempotent.
            (textField as? ChannelPanelTextField)?.updateClearButton()
            publishCommittedText(textField)
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            (textField as? ChannelPanelTextField)?.updateBorder(editing: true)
            parent.onFocusChanged(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            (textField as? ChannelPanelTextField)?.updateBorder(editing: false)
            publishCommittedText(textField)
            parent.onFocusChanged(false)
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            pendingActivation = nil
            textField.unmarkText()
            publishCommittedText(textField)
            textField.resignFirstResponder()
            return true
        }
    }
}

/// A native right-view button never transfers focus to a SwiftUI Button. Explicit
/// Clear cancels any marked draft, publishes the empty query and stays editable.
final class ChannelPanelTextField: UITextField {
    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        updateBorder(editing: false)
        let icon = UIImageView(image: UIImage(systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)))
        icon.frame = CGRect(x: 0, y: 0, width: 40, height: 46)
        icon.contentMode = .center
        icon.tintColor = .tertiaryLabel
        icon.isUserInteractionEnabled = false
        icon.isAccessibilityElement = false
        leftView = icon
        leftViewMode = .always

        let clear = UIButton(type: .system)
        clear.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        clear.tintColor = .tertiaryLabel
        clear.frame = CGRect(x: 0, y: 0, width: 44, height: 46)
        clear.accessibilityLabel = "清除搜索"
        clear.accessibilityIdentifier = "home.channelPanel.search.clear"
        clear.addTarget(self, action: #selector(clearQuery), for: .touchUpInside)
        rightView = clear
        rightViewMode = .never
        clearButtonMode = .never
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // Follow this editor's responder chain, not the app's first scene/root.
    var hostController: UIViewController? {
        var responder = next
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    override func leftViewRect(forBounds bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX, y: bounds.minY, width: 40, height: bounds.height)
    }

    func updateBorder(editing: Bool) {
        let color = editing ? UIColor.systemGreen.withAlphaComponent(0.55) : UIColor.separator.withAlphaComponent(0.16)
        layer.borderColor = color.resolvedColor(with: traitCollection).cgColor
    }

    func updateClearButton() {
        let mode: UITextField.ViewMode = hasText ? .whileEditing : .never
        if rightViewMode != mode { rightViewMode = mode }
    }

    @objc private func clearQuery() {
        unmarkText()
        text = ""
        updateClearButton()
        sendActions(for: .editingChanged)
        // Deliberately no becomeFirstResponder: tapping Clear keeps the existing session.
    }
}
