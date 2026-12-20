import SwiftUI
import Perception
import YingxiaFilmCore

#if os(iOS)
enum LocalHomeSourceKind: String, CaseIterable, Identifiable {
    case sites, python
    var id: String { rawValue }
}

/// All homepage destinations live in the same compact dock selector.
struct LocalHomeSourcePanel: View {
    @Environment(Store.self) private var store
    @State private var kind: LocalHomeSourceKind
    @State private var websiteShown = false
    @State private var query = ""
    let pickedSites: [AppSection: Site]
    let homeSelected: Bool
    let pick: (Site) -> Void
    let home: () -> Void
    let close: () -> Void

    init(initialKind: LocalHomeSourceKind, pickedSites: [AppSection: Site], homeSelected: Bool, pick: @escaping (Site) -> Void, home: @escaping () -> Void, close: @escaping () -> Void) {
        _kind = State(initialValue: initialKind)
        self.pickedSites = pickedSites
        self.homeSelected = homeSelected
        self.pick = pick
        self.home = home
        self.close = close
    }

    private var sourceGroup: LocalSourceGroup { kind == .python ? .python : .subscription }
    private var activeSubscription: SubscriptionEntry? { store.managedSubscriptions(in: sourceGroup).first(where: \.enabled) }
    private var websiteSite: Site? {
        guard let activeSubscription, let document = store.documents[activeSubscription.address] else { return nil }
        return document.sites.first { $0.raw["catPawOpen"] != nil }
    }

    var body: some View {
        WithPerceptionTracking {
            List {
                Section {
                    Picker(L10n.text("Sources"), selection: $kind) {
                        Text(L10n.text("Subscriptions")).tag(LocalHomeSourceKind.sites)
                        Text("Python").tag(LocalHomeSourceKind.python)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("home.source.kind")
                    header
                }
                .listRowBackground(Color.clear)
                siteSources
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .localGlassBackdrop()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L10n.text("Search Sources"))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .navigationTitle(L10n.text("Sources"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: close) { Image(systemName: "xmark") }
                        .accessibilityLabel(L10n.text("Close"))
                        .accessibilityIdentifier("home.source.close")
                }
            }
            .appOnChange(of: kind) { _, _ in query = "" }
            .sheet(isPresented: $websiteShown) {
                WithPerceptionTracking {
                    if let entry = activeSubscription, let document = store.documents[entry.address], let site = websiteSite {
                        ConfigCenterView { await CatPawOpen.configCenter(site: site, origin: document.origin, jarURL: document.spiderURL) }
                    } else {
                        NavigationStack {
                            AppContentUnavailableView("当前订阅没有 website", systemImage: "globe", description: Text("此入口用于当前订阅提供的配置中心。"))
                                .navigationTitle("website").navigationBarTitleDisplayMode(.inline)
                                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { websiteShown = false } } }
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        WithPerceptionTracking {
            HStack(spacing: 0) {
                Menu {
                    ForEach(store.managedSubscriptions(in: sourceGroup)) { entry in
                        Button {
                            Task { await store.setSubscription(entry, enabled: true) }
                        } label: {
                            if entry.enabled { Label(entry.title, systemImage: "checkmark") }
                            else { Text(entry.title) }
                        }
                    }
                    if store.managedSubscriptions(in: sourceGroup).isEmpty { Text("尚未导入订阅") }
                } label: {
                    HStack(spacing: 6) {
                        Text(activeSubscription?.title ?? "选择订阅")
                            .font(.subheadline.weight(.semibold)).lineLimit(2)
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .disabled(store.importing)
                .accessibilityLabel("切换订阅，" + (activeSubscription?.title ?? "尚未选择"))
                .accessibilityIdentifier("home.source.subscription")
                if kind == .sites && websiteSite != nil {
                    Button { websiteShown = true } label: { SettingsIcon(symbol: "globe", tint: Brand.teal).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("website").accessibilityIdentifier("home.source.website")
                }
                RouteLink {
                    LocalSourceSettingsView(kind: sourceGroup)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    SettingsIcon(symbol: "slider.horizontal.3", tint: Brand.indigo).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(kind == .python ? "python 设置" : "订阅设置")
                .accessibilityIdentifier("home.source.settings." + (kind == .python ? "python" : "subscription"))
            }
            .buttonStyle(.plain).font(.system(size: 17, weight: .medium))
            .padding(.horizontal, 16).padding(.bottom, 4)
        }
    }

    private var siteSources: some View {
        let python = kind == .python
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = store.subscription
        let candidates = config.map { config in
            store.homeSourceSites(config).filter { !$0.isBuiltIn && (store.localSourceGroup(for: $0) == .python) == python }
        } ?? []
        let matches = candidates.filter { term.isEmpty || $0.name.localizedStandardContains(term) || $0.sourceKey.localizedStandardContains(term) }
        let remembered = pickedSites[python ? .python : .sites]
        return Section {
            if !python && (term.isEmpty || L10n.text("Watch Now").localizedStandardContains(term)) {
                selectionRow(L10n.text("Watch Now"), symbol: "house", selected: homeSelected, action: home)
                    .accessibilityIdentifier("home.source.builtin")
            }
            ForEach(matches) { site in
                let selected = config.map { config in
                    guard let remembered else { return false }
                    return site.sourceKey == remembered.sourceKey
                        && LocalHomeSourceSelection.stableOrigin(site.origin(or: config.origin).absoluteString)
                        == LocalHomeSourceSelection.stableOrigin(remembered.origin(or: config.origin).absoluteString)
                } ?? false
                // No DismissAction here: the stable owner closes once, then commits.
                selectionRow(SourceLabel(site.name).text, symbol: python ? "chevron.left.forwardslash.chevron.right" : "play.rectangle", selected: selected) { pick(site) }
                    .accessibilityIdentifier("source." + site.key)
            }
            if store.importing { ProgressView(L10n.text("Loading…")) }
            else if matches.isEmpty { emptyRow(empty: candidates.isEmpty) }
            if let failure = activeSubscription.flatMap({ store.subscriptionErrors[$0.address] }) {
                Text(failure).foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Color.clear)
        .accessibilityIdentifier("home.source." + kind.rawValue)
    }

    private func emptyRow(empty: Bool) -> some View {
        ContentUnavailableView(L10n.text(empty ? "No Sources Yet" : "No Results"), systemImage: "magnifyingglass")
    }

    private func selectionRow(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Brand.accent).accessibilityHidden(true) }
            }
            .foregroundStyle(.primary)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
