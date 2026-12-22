import SwiftUI

/// The source configuration sheet. Scrolling changes no source order or reader position.
struct DiscoverySourcePickerList: View {
    let sources: [BookSource]
    let selectedURL: String?
    let choose: (BookSource) -> Void
    let close: () -> Void
    @ObservedObject private var store: BookSourceStore
    @State private var pins: DiscoverySourcePins
    @State private var query = ""
    @State private var viewport = CGRect.zero
    @State private var edgeFrames: [ReaderTOCEdge: CGRect] = [:]
    @State private var latestFrame: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(sources: [BookSource], selectedURL: String?,
         choose: @escaping (BookSource) -> Void, close: @escaping () -> Void,
         store: BookSourceStore = .shared, pins: DiscoverySourcePins? = nil) {
        self.sources = sources
        self.selectedURL = selectedURL
        self.choose = choose
        self.close = close
        _store = ObservedObject(wrappedValue: store)
        _pins = State(initialValue: pins ?? DiscoverySourcePins())
    }

    @State private var displayedSources: [BookSource] = []
    @State private var didLocateSelection = false

    private func rebuildRows(from snapshot: [BookSource]) {
        // Publisher payloads are current even during @Published's willSet callback.
        // Filtering runs on data/query/pin changes, never for a scroll-frame preference.
        let allowed = Set(sources.map(\.id))
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        displayedSources = snapshot.filter {
            allowed.contains($0.id) && (term.isEmpty
                || $0.bookSourceName.localizedStandardContains(term)
                || $0.bookSourceUrl.localizedStandardContains(term))
        }
    }

    private var initialLocationTarget: UUID? {
        guard !didLocateSelection else { return nil }
        return SourcePickerActions.initialSelectionID(in: displayedSources, selectedURL: selectedURL)
    }

    private var isAtLatest: Bool {
        ReaderTOCEdgeVisibility.isAtLatest(row: latestFrame, viewport: viewport,
                                          verticalColumns: false)
    }

    private var edgeActionTitle: String {
        localized(isAtLatest ? "回頂部" : "去底部")
    }

    var body: some View {
        let rows = displayedSources
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                // Fixed, non-scrolling search bar pinned strictly at the top
                HStack(spacing: DSSpacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(DSColor.textSecondary)
                    TextField(localized("搜尋來源配置名稱或網址"), text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(DSColor.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DSSpacing.md)
                .padding(.vertical, DSSpacing.sm)
                .background(DSColor.neutralControlFill, in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
                .padding(.horizontal, DSSpacing.md)
                .padding(.top, DSSpacing.xs)
                .padding(.bottom, DSSpacing.xs)
                .background(DSColor.groupedBackground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("discovery.source.searchHeader")

                List {
                    Section {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, source in
                            row(source)
                                .id(source.id)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                                    if index == rows.count - 1 { latestFrame = frame }
                                }
                        }
                    }
                    .interfaceSectionSurface()
                }
                .listStyle(.plain)
                .listSectionSpacing(0)
                .contentMargins(.top, 0, for: .scrollContent)
                .environment(\.defaultMinListRowHeight, 44)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
                .accessibilityIdentifier("discovery.source.list")
            }
            .onAppear { rebuildRows(from: store.sources) }
            .onReceive(store.sourcesPublisher) { rebuildRows(from: $0) }
            .onChange(of: sources.map(\.id)) { _, _ in rebuildRows(from: store.sources) }
            .onChange(of: query) { _, _ in rebuildRows(from: store.sources) }

            .task(id: initialLocationTarget) {
                guard let target = initialLocationTarget else { return }
                for _ in 0..<5 {
                    await Task.yield()
                }
                guard !Task.isCancelled, !didLocateSelection else { return }
                proxy.scrollTo(target, anchor: .center)
                didLocateSelection = true
            }
            .onChange(of: rows.map(\.id)) { _, _ in latestFrame = nil }
            .navigationTitle(localized("來源配置"))
            .navigationBarTitleDisplayMode(.inline)
            .themedAppSurface(for: .explore)
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if rows.isEmpty {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView(localized("沒有來源配置"), systemImage: "books.vertical")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(localized("關閉"), action: close)
                        .accessibilityIdentifier("discovery.source.close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let toTop = isAtLatest
                        guard let target = SourcePickerActions.edgeID(in: rows, toTop: toTop) else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                            proxy.scrollTo(target, anchor: toTop ? .top : .bottom)
                        }
                    } label: {
                        Text(edgeActionTitle)
                    }
                    .disabled(rows.isEmpty)
                    .accessibilityIdentifier("discovery.source.edge")
                }
            }
        }
    }

    private func row(_ source: BookSource) -> some View {
        let selected = source.bookSourceUrl == selectedURL
        return Button { choose(source) } label: {
            HStack(spacing: 12) {
                if store.pinRecord(for: source.id)?.position == .top {
                    Image(systemName: "pin.fill")
                        .foregroundStyle(DSColor.accent)
                        .accessibilityHidden(true)
                }
                Text(BookSourceDisplayName.title(source.bookSourceName))
                    .fontWeight(selected ? .semibold : .regular)
                    .lineLimit(2)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? DSColor.accent : DSColor.textSecondary.opacity(0.42))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(DSColor.textPrimary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(selected ? DSColor.accent.opacity(0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous)
                    .strokeBorder(selected ? DSColor.accent.opacity(0.45) : .clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("discovery.source.choose.\(source.bookSourceUrl)")
        .accessibilityValue((store.pinRecord(for: source.id)?.position == .top) ? localized("已置頂") : "")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { delete(source) } label: {
                Label(localized("刪除"), systemImage: "trash")
            }
            .accessibilityIdentifier("discovery.source.delete.\(source.id)")
            Button {
                if store.pinRecord(for: source.id)?.position == .top {
                    store.unpin(id: source.id)
                } else {
                    store.pinToTop(id: source.id)
                }
                rebuildRows(from: store.sources)
            } label: {
                Label(localized((store.pinRecord(for: source.id)?.position == .top) ? "取消置頂" : "置頂"),
                      systemImage: (store.pinRecord(for: source.id)?.position == .top) ? "pin.slash" : "pin")
            }
            .tint(DSColor.accent)
        }
        .accessibilityAction(named: Text(localized("刪除"))) { delete(source) }
    }

    private func delete(_ source: BookSource) {
        _ = SourcePickerActions.delete(sourceID: source.id, store: store, pins: pins)
        edgeFrames = [:]
    }
}

private struct SourcePickerViewportKey: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

@MainActor
enum SourcePickerActions {
    static func initialSelectionID(in sources: [BookSource], selectedURL: String?) -> UUID? {
        guard let selectedURL else { return nil }
        return sources.first { $0.bookSourceUrl == selectedURL }?.id
    }

    static func edgeID(in sources: [BookSource], toTop: Bool) -> UUID? {
        toTop ? sources.first?.id : sources.last?.id
    }

    /// Delete the persisted source, not a filtered/display-only copy. The store's
    /// mutation revision protects this deletion from stale cloud-sync snapshots.
    @discardableResult
    static func delete(sourceID: UUID, store: BookSourceStore, pins: DiscoverySourcePins,
                       defaults: UserDefaults = .standard) -> Bool {
        guard let removed = store.source(id: sourceID), store.delete(id: sourceID) > 0 else { return false }
        pins.removePin(sourceID)
        // Other configurations with the same URL remain valid if one still exists.
        if !store.sources.contains(where: { $0.bookSourceUrl == removed.bookSourceUrl }) {
            let remembered = "yd_discovery_five_categories.v1.source."
            for (key, value) in defaults.dictionaryRepresentation()
                where key.hasPrefix(remembered) || key == SourceDiscoverySelection.preferenceKey {
                if value as? String == removed.bookSourceUrl { defaults.removeObject(forKey: key) }
            }
        }
        return true
    }
}
