import SwiftUI
import Perception
import YingxiaFilmCore

#if os(iOS)
enum LocalHomeSourceKind: String, CaseIterable, Identifiable {
    case sites, python, html
    var id: String { rawValue }
}

/// All homepage destinations live in the same compact dock selector.
struct LocalHomeSourcePanel: View {
    @Environment(Store.self) private var store
    @AppStorage(LocalHTMLHomeStore.key) private var htmlHomeData = Data()
    @State private var kind: LocalHomeSourceKind
    @State private var websiteShown = false
    @State private var htmlFailure = ""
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
    private var htmlHomes: LocalHTMLHomeStore { _ = htmlHomeData; return .load() }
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
                        Text("HTML").tag(LocalHomeSourceKind.html)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("home.source.kind")
                    header
                }
                .listRowBackground(Color.clear)
                if kind == .html { htmlSources }
                else { siteSources }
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
                if kind != .html {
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
                } else {
                    Spacer(minLength: 0).frame(minHeight: 44)
                }
                if kind == .sites && websiteSite != nil {
                    Button { websiteShown = true } label: { SettingsIcon(symbol: "globe", tint: Brand.teal).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("website").accessibilityIdentifier("home.source.website")
                }
                RouteLink {
                    if kind == .html {
                        ScrollView { LocalHTMLHomeSettingsSection().padding(16) }
                            .navigationTitle("HTML 首页").navigationBarTitleDisplayMode(.inline)
                            .toolbar(.visible, for: .navigationBar)
                            .localGlassBackdrop()
                    } else {
                        LocalSourceSettingsView(kind: sourceGroup)
                            .toolbar(.visible, for: .navigationBar)
                    }
                } label: {
                    SettingsIcon(symbol: "slider.horizontal.3", tint: Brand.indigo).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(kind == .html ? "HTML 首页设置" : kind == .python ? "python 设置" : "订阅设置")
                .accessibilityIdentifier("home.source.settings." + (kind == .html ? "html" : kind == .python ? "python" : "subscription"))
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
                selectionRow(L10n.text("Watch Now"), symbol: "house", selected: homeSelected && htmlHomes.active == nil) { chooseHome("builtin") }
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

    private var htmlSources: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = htmlHomes.sources.filter {
            term.isEmpty || $0.name.localizedStandardContains(term) || ($0.address?.localizedStandardContains(term) ?? false)
        }
        return Section {
            ForEach(matches) { source in
                selectionRow(source.name, symbol: source.isFile ? "doc.text" : "globe",
                             selected: homeSelected && htmlHomes.activeID == source.id) { chooseHome(source.id) }
                    .accessibilityIdentifier("home.source.html." + source.id)
            }
            if matches.isEmpty { emptyRow(empty: htmlHomes.sources.isEmpty) }
            if !htmlFailure.isEmpty { Text(htmlFailure).foregroundStyle(.secondary) }
        }
        .listRowBackground(Color.clear)
        .accessibilityIdentifier("home.source.html")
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

    private func chooseHome(_ id: String) {
        var next = htmlHomes
        next.select(id)
        do { try next.save(); home() }
        catch { htmlFailure = error.localizedDescription }
    }
}
#endif
