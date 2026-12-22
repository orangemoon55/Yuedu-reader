#if os(iOS)
import SwiftUI
import Perception
import UIKit
import YingxiaFilmCore

struct LocalDiscoverSourceAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// The anchor lives in the real catalog header; presentation belongs to LocalAppNavigation.
struct LocalDiscoverSiteButton: View {
    let title: String
    @Environment(\.openLocalHomeSources) private var openSources
    @Environment(\.localDiscoverAnchorActive) private var anchorActive
    var body: some View {
        Button { openSources?() } label: {
            HStack(spacing: 5) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 12).frame(minWidth: 72, maxWidth: 132, minHeight: 44)
            .localGlassSurface(cornerRadius: 24).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择站点，" + title).accessibilityIdentifier("site.sources")
        .anchorPreference(key: LocalDiscoverSourceAnchorKey.self, value: .bounds) { anchorActive ? $0 : nil }
    }
}

struct LocalDiscoverRuntimeButton: View {
    let runtime: LocalDiscoverRuntime
    let choose: (LocalDiscoverRuntime) -> Void
    var body: some View {
        Menu {
            ForEach(LocalDiscoverRuntime.allCases) { group in
                Button { choose(group) } label: {
                    if group == runtime { Label(group.title, systemImage: "checkmark") }
                    else { Text(group.title) }
                }
                .accessibilityIdentifier("discover.runtime." + group.rawValue)
            }
        } label: {
            HStack(spacing: 3) {
                Text(runtime.title).font(.caption.weight(.semibold))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }.padding(.horizontal, 7).frame(minWidth: 48, minHeight: 44).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel("切换来源，" + runtime.title)
        .accessibilityIdentifier("discover.runtime")
    }
}

/// Native text storage owns composition. Never replace marked text during root keyboard/dock updates.
struct LocalDiscoverSearchField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let identifier: String
    var submit: (() -> Void)? = nil
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.text = text
        field.font = .preferredFont(forTextStyle: .subheadline)
        field.adjustsFontForContentSizeCategory = true
        field.autocapitalizationType = .none; field.autocorrectionType = .no
        field.returnKeyType = .search; field.clearButtonMode = .whileEditing
        field.accessibilityIdentifier = identifier
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: 44)
    }
    func updateUIView(_ field: UITextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if coordinator.lastPublished != text, field.markedTextRange == nil {
            coordinator.applyingModel = true
            if field.text != text { field.text = text }
            coordinator.lastPublished = text
            coordinator.applyingModel = false
        }
    }
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: LocalDiscoverSearchField
        var lastPublished: String
        var applyingModel = false
        init(_ parent: LocalDiscoverSearchField) { self.parent = parent; lastPublished = parent.text }
        @objc func changed(_ field: UITextField) {
            guard !applyingModel, field.markedTextRange == nil else { return }
            let committed = field.text ?? ""
            lastPublished = committed
            if parent.text != committed { parent.text = committed }
        }
        func textFieldDidChangeSelection(_ field: UITextField) { changed(field) }
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            guard field.markedTextRange == nil else { return false }
            parent.text = field.text ?? ""; parent.submit?(); field.resignFirstResponder()
            return true
        }
    }
}

private struct LocalDiscoverAnchorActiveKey: EnvironmentKey {
    static let defaultValue = false
}
private struct LocalDiscoverRuntimeKey: EnvironmentKey {
    static let defaultValue: LocalDiscoverRuntime? = nil
}
private struct LocalDiscoverChooseRuntimeKey: EnvironmentKey {
    static let defaultValue: (@MainActor (LocalDiscoverRuntime) -> Void)? = nil
}
extension EnvironmentValues {
    var localDiscoverAnchorActive: Bool {
        get { self[LocalDiscoverAnchorActiveKey.self] }
        set { self[LocalDiscoverAnchorActiveKey.self] = newValue }
    }
    var localDiscoverRuntime: LocalDiscoverRuntime? {
        get { self[LocalDiscoverRuntimeKey.self] }
        set { self[LocalDiscoverRuntimeKey.self] = newValue }
    }
    var chooseLocalDiscoverRuntime: (@MainActor (LocalDiscoverRuntime) -> Void)? {
        get { self[LocalDiscoverChooseRuntimeKey.self] }
        set { self[LocalDiscoverChooseRuntimeKey.self] = newValue }
    }
}

struct LocalDiscoverSourcePanel: View {
    @Environment(Store.self) private var store
    @State private var query = ""
    let runtime: LocalDiscoverRuntime
    let selected: Site?
    let choose: (LocalHomeSourcePicker.Choice) -> Void
    private var group: LocalSourceGroup { runtime == .python ? .python : .subscription }
    private var availableSiteCount: Int {
        guard let config = store.subscription else { return 0 }
        return store.homeSourceSites(config).filter { !$0.isBuiltIn && store.localSourceGroup(for: $0) == group }.count
    }

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 8) {
                HStack {
                    Text("选择站点").font(.headline)
                    Text("\(availableSiteCount)")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .accessibilityLabel("\(availableSiteCount) 个可用站点")
                    Spacer()
                    Button("管理") { choose(.manageDiscover(runtime)) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("discover.sites.manage")
                }.padding(.horizontal, 10)
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    LocalDiscoverSearchField(placeholder: "筛选站点", text: $query, identifier: "discover.sites.filter")
                }
                .padding(.horizontal, 12).frame(height: 44).localGlassInputSurface()
                .padding(.horizontal, 4)
                ScrollView {
                    LazyVStack(spacing: 3) {
                        siteRows
                    }.padding(.vertical, 4)
                }
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("discover.sites.list")
            }
            .padding(12)
            .accessibilityElement(children: .contain).accessibilityIdentifier("discover.sites.panel")
        }
    }

    private var siteRows: some View {
        let config = store.subscription
        let candidates = config.map { config in
            store.homeSourceSites(config).filter { !$0.isBuiltIn && store.localSourceGroup(for: $0) == group }
        } ?? []
        let matches = candidates.filter { LocalDiscoverSourcePolicy.matches(query: query, name: $0.name, key: $0.sourceKey) }
        return Group {
            ForEach(matches) { site in
                row(SourceLabel(site.name).text, selected: isSelected(site, config: config)) { choose(.site(site)) }
                    .accessibilityIdentifier("source." + site.key)
            }
            if store.importing { ProgressView("加载中…").padding() }
            else if matches.isEmpty {
                Text(candidates.isEmpty ? "暂无可用站点，请在管理中导入或启用来源" : "没有匹配的站点")
                    .font(.subheadline).foregroundStyle(.secondary).padding()
            }
            ForEach(store.managedSubscriptions(in: group).filter(\.enabled)) { entry in
                if let failure = store.subscriptionErrors[entry.address] {
                    Text(failure).font(.caption).foregroundStyle(.secondary).padding(8)
                }
            }
        }
    }

    private func isSelected(_ site: Site, config: Subscription?) -> Bool {
        guard let config, let selected else { return false }
        return site.sourceKey == selected.sourceKey
            && LocalHomeSourceSelection.stableOrigin(site.origin(or: config.origin).absoluteString)
            == LocalHomeSourceSelection.stableOrigin(selected.origin(or: config.origin).absoluteString)
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).font(.body.weight(selected ? .semibold : .regular)).lineLimit(2)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Brand.accent) }
            }
            .foregroundStyle(.primary).padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(Color.primary.opacity(selected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 17))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#endif
