import SwiftUI

/// The source's own buttons/inputs/toggles remain available when its explore endpoint
/// returns no categories (many aggregators require 登录, 搜索 or 刷新 before it does).
/// These controls are the same scripts as 快捷操作 in 發現頁設定; they are not a
/// replacement for the source's data or a synthetic result list.
struct DiscoverSourceQuickActions: View {
    @ObservedObject var discover: DiscoverViewModel
    @State private var editingInput: DiscoverQuickAction?
    @State private var inputDraft = ""
    @State private var loginSource: BookSource?

    private static func presentToast(_ message: String) {
        BookSourceFormLoginView.presentToastAlert(message: message)
    }

    var body: some View {
        let actions = discover.quickActions
        if !actions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DSSpacing.sm) {
                    ForEach(actions) { action in
                        quickAction(action)
                    }
                }
                .padding(.horizontal, DSSpacing.lg)
                .padding(.vertical, DSSpacing.xs)
            }
            .contentMargins(.vertical, 0, for: .scrollContent)
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("discovery.source.quickActions")
            .sheet(item: $loginSource, onDismiss: { discover.reload(forceRefresh: true) }) { source in
                BookSourceLoginSheet(source: source) { loginSource = nil }
            }
            .alert(
                editingInput.map(discover.displayName(for:)) ?? "",
                isPresented: Binding(get: { editingInput != nil }, set: { if !$0 { editingInput = nil } }),
                presenting: editingInput
            ) { action in
                TextField(localized("輸入"), text: $inputDraft)
                Button(localized("取消"), role: .cancel) {}
                Button(localized("確定")) {
                    let text = inputDraft
                    Task { await discover.submitText(text, for: action, presentToast: { Self.presentToast($0) }) }
                }
            }
        }
    }

    private func quickAction(_ action: DiscoverQuickAction) -> some View {
        let name = discover.displayName(for: action)
        let value = discover.quickActionValues[action.title] ?? ""
        let running = discover.runningQuickActionID == action.id
        return Button {
            switch action.kind {
            case .button:
                if action.opensSourceLogin {
                    loginSource = discover.selectedSource
                } else {
                    Task { await discover.runButton(action, presentToast: { Self.presentToast($0) }) }
                }
            case .text:
                inputDraft = value
                editingInput = action
            case .toggle:
                Task { await discover.cycleToggle(action, presentToast: { Self.presentToast($0) }) }
            }
        } label: {
            HStack(spacing: DSSpacing.xs) {
                if action.kind == .button { Image(systemName: "bolt.fill").font(.system(size: 11, weight: .semibold)) }
                switch action.kind {
                case .button:
                    Text(name)
                case .text:
                    Text(name)
                    Text(value.isEmpty ? localized("輸入") : value).foregroundStyle(.secondary)
                case .toggle:
                    let current = action.toggleValue(in: discover.quickActionValues)
                    Text(action.valueTrails ? name + current : current + name)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DSColor.textPrimary)
            .padding(.horizontal, 14)
            .frame(minHeight: DSLayout.minimumTapTarget)
            .background { NavigationGlassCapsule(tint: DSColor.accent) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(discover.runningQuickActionID != nil)
        .opacity(running ? 0.55 : 1)
        .accessibilityIdentifier("discovery.source.quickAction.\(action.id)")
    }
}
