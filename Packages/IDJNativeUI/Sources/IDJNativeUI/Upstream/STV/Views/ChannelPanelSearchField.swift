import SwiftUI
import UIKit

/// Only the channel-management sheet uses this bridge. UIKit owns first responder,
/// selection and marked text; SwiftUI receives committed queries, not IME drafts.
struct ChannelPanelSearchField: UIViewControllerRepresentable {
    @Binding var text: String
    // No focus binding: keyboard geometry and result changes cannot request a blur.
    var onFocusChanged: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class EditorController: UIViewController {
        let field = ChannelPanelTextField(frame: .zero)
        override func loadView() {
            let container = UIView(frame: .zero)
            container.backgroundColor = .clear
            field.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(field)
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                field.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                field.topAnchor.constraint(equalTo: container.topAnchor),
                field.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            view = container
        }
    }

    func makeUIViewController(context: Context) -> EditorController {
        let owner = EditorController()
        let field = owner.field
        field.delegate = context.coordinator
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
        return owner
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: EditorController, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiViewController.field.intrinsicContentSize.width, height: 46)
    }

    func updateUIViewController(_ owner: EditorController, context: Context) {
        let field = owner.field
        context.coordinator.parent = self
        // Do not push an old committed binding into an active Chinese composition.
        // Also ignore a redraw between UIKit's unmark and editingChanged callbacks.
        context.coordinator.applyModel(to: field)
        field.updateClearButton()
    }

    static func dismantleUIViewController(_ owner: EditorController, coordinator: Coordinator) {
        let field = owner.field
        // Removal means the sheet is closing. Never write SwiftUI state at teardown.
        coordinator.disconnect()
        field.trace("dismantle")
        field.delegate = nil
        field.removeTarget(coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.resignFirstResponder()
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: ChannelPanelSearchField
        var lastPublishedText: String
        private var applyingModel = false
        init(_ parent: ChannelPanelSearchField) {
            self.parent = parent
            self.lastPublishedText = ""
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
            guard !applyingModel, field.markedTextRange == nil,
                  (field as? ChannelPanelTextField)?.discardingDraft != true else { return }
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

        private var beganAt: TimeInterval?
        private var finishing = false
        private weak var editingField: UITextField?
        private var keyboardVisible = false

        // Scope the veto to this editor's software keyboard startup, not the
        // lifetime of the sheet. Hardware input may never produce a didShow.
        @objc private func keyboardShown(_ note: Notification) {
            guard let field = editingField, field.isFirstResponder, let window = field.window,
                  window.isKeyWindow, note.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool != false,
                  let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                  window.convert(rect, from: window.screen.coordinateSpace).intersects(window.bounds) else { return }
            keyboardVisible = true
            (field as? ChannelPanelTextField)?.trace("keyboard-shown")
        }

        func disconnect() {
            NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardDidShowNotification, object: nil)
            editingField = nil; beganAt = nil; keyboardVisible = false
        }

        static func protectsOpening(elapsed: TimeInterval, shown: Bool, finishing: Bool) -> Bool {
            !shown && !finishing && (0..<0.8).contains(elapsed)
        }

        // The channel page contains one editor. Reject a spurious early end
        // while the keyboard is opening, never reacquire a lost responder.
        func textFieldShouldEndEditing(_ textField: UITextField) -> Bool {
            guard editingField === textField, let beganAt, textField.isFirstResponder,
                  let window = textField.window, window.isKeyWindow, !window.isHidden,
                  window.windowScene?.activationState == .foregroundActive,
                  !UIAccessibility.isVoiceOverRunning,
                  Self.protectsOpening(elapsed: ProcessInfo.processInfo.systemUptime - beganAt,
                                       shown: keyboardVisible, finishing: finishing) else { return true }
            var next: UIResponder? = textField
            while let node = next {
                if let page = node as? UIViewController {
                    if page.isBeingDismissed || page.isMovingFromParent || page.presentedViewController != nil { return true }
                    if page.presentingViewController != nil && page.parent == nil { break }
                }
                next = node.next
            }
            (textField as? ChannelPanelTextField)?.trace("protected-opening")
            return false
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            disconnect()
            editingField = textField
            beganAt = ProcessInfo.processInfo.systemUptime
            finishing = false
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardShown(_:)),
                name: UIResponder.keyboardDidShowNotification, object: nil)
            (textField as? ChannelPanelTextField)?.trace("begin")
            (textField as? ChannelPanelTextField)?.updateBorder(editing: true)
            parent.onFocusChanged(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            (textField as? ChannelPanelTextField)?.trace(finishing ? "done" : keyboardVisible ? "end" : "end-before-show")
            disconnect()
            (textField as? ChannelPanelTextField)?.updateBorder(editing: false)
            publishCommittedText(textField)
            parent.onFocusChanged(false)
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            finishing = true
            defer { finishing = false }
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
    private let traceID = UUID().uuidString.prefix(8)
    func trace(_ event: String) {
        #if DEBUG
        // Never log the query, provider or marked text.
        NSLog("ChannelEditor %@ %@ window=%d key=%d responder=%d", String(traceID), event,
              window == nil ? 0 : 1, window?.isKeyWindow == true ? 1 : 0, isFirstResponder ? 1 : 0)
        #endif
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        trace(window == nil ? "detach" : "attach")
    }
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

    // UIKit must receive the original hit (including any internal text views).
    // Don't redirect hits or start editing while its tap is still in progress.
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

    fileprivate private(set) var discardingDraft = false

    @objc private func clearQuery() {
        // Unmark may synchronously notify the selection delegate. Don't briefly
        // publish the pinyin that the user just chose to discard.
        discardingDraft = true
        unmarkText()
        discardingDraft = false
        text = ""
        updateClearButton()
        sendActions(for: .editingChanged)
    }
}
