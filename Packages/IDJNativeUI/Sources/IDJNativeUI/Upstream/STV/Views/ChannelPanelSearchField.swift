import SwiftUI
import UIKit

/// Only the channel-management sheet uses this bridge. UIKit owns first responder,
/// selection and marked text; SwiftUI receives committed queries, not IME drafts.
struct ChannelPanelSearchField: UIViewRepresentable {
    @Binding var text: String
    // Optional observation only. The sheet does not bind its presentation to focus.
    var onFocusChanged: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ChannelPanelEditorHost {
        let host = ChannelPanelEditorHost(frame: .zero)
        let field = host.editor
        field.delegate = context.coordinator
        // Only the idle, transparent native control tracks this first press.
        // It is a sibling, not a text-field recognizer competing with selection.
        host.activation.addTarget(context.coordinator, action: #selector(Coordinator.activate(_:)), for: .touchUpInside)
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
        return host
    }

    // UIViewRepresentable's default sizing accepts the sheet's offered height.
    // A single-line editor must never absorb the flexible space above the results.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChannelPanelEditorHost, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.editor.intrinsicContentSize.width, height: 46)
    }

    func updateUIView(_ host: ChannelPanelEditorHost, context: Context) {
        let field = host.editor
        context.coordinator.parent = self
        // Do not push an old committed binding into an active Chinese composition.
        // Also ignore a redraw between UIKit's unmark and editingChanged callbacks.
        context.coordinator.applyModel(to: field)
        field.updateClearButton()
    }

    static func dismantleUIView(_ host: ChannelPanelEditorHost, coordinator: Coordinator) {
        let field = host.editor
        // Removal means the sheet is closing. Never write SwiftUI state at teardown.
        coordinator.pendingActivation = nil
        field.delegate = nil
        host.activation.removeTarget(coordinator, action: #selector(Coordinator.activate(_:)), for: .touchUpInside)
        field.removeTarget(coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.resignFirstResponder()
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var pendingActivation: UUID?
        var parent: ChannelPanelSearchField
        var lastPublishedText: String
        private var applyingModel = false
        init(_ parent: ChannelPanelSearchField) {
            self.parent = parent
            self.lastPublishedText = ""
        }

        @objc func activate(_ sender: UIControl) {
            guard let container = sender.superview as? ChannelPanelEditorHost,
                  sender === container.activation, sender.isEnabled, !sender.isHidden,
                  let window = container.window, !window.isHidden,
                  let controller = container.editor.hostController, !controller.isBeingDismissed else { return }
            let field = container.editor
            let request = UUID()
            pendingActivation = request
            // Start synchronously in the actual touch event. If presentation or
            // an ancestor ended editing during that event, make one bounded
            // check on completion. Never fight Done, Clear or a later tap.
            let attempt = { [weak self, weak field, weak window, weak controller] in
                guard let self, self.pendingActivation == request,
                      let field, let window, let controller,
                      field.window === window, field.hostController === controller, field.delegate === self,
                      !window.isHidden, window.windowScene?.activationState == .foregroundActive,
                      !controller.isBeingDismissed, !controller.isMovingFromParent, controller.presentedViewController == nil,
                      field.isEnabled, field.isUserInteractionEnabled, !field.isHidden, !field.isFirstResponder else { return }
                _ = field.becomeFirstResponder()
            }
            attempt()
            let finish = { [weak self] in
                guard let self, self.pendingActivation == request else { return }
                attempt()
                self.pendingActivation = nil
            }
            if let transition = controller.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { [weak self] context in
                   if !context.isCancelled { finish() }
                   else if self?.pendingActivation == request { self?.pendingActivation = nil }
               }) { return }
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { finish() }
            }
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
            (textField.superview as? ChannelPanelEditorHost)?.activation.isHidden = true
            (textField as? ChannelPanelTextField)?.updateBorder(editing: true)
            parent.onFocusChanged(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            (textField.superview as? ChannelPanelEditorHost)?.activation.isHidden = false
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

/// Before editing, any tap in the 46pt row is one UIControl action. While
/// editing, the sibling is absent from hit testing and UIKit owns selection,
/// long press, marked text and the clear button. Neither editor is rebuilt.
final class ChannelPanelEditorHost: UIView {
    let editor = ChannelPanelTextField(frame: .zero)
    let activation = UIControl(frame: .zero)
    override init(frame: CGRect) {
        super.init(frame: frame)
        activation.isAccessibilityElement = false
        activation.backgroundColor = .clear
        addSubview(editor)
        addSubview(activation)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        editor.frame = bounds
        activation.frame = bounds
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
