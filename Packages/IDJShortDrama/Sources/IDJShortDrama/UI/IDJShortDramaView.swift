// SPDX-License-Identifier: GPL-3.0-only
// Behavioral adaptation: iDuanJu 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5,
// STV/Views/CategoryView.swift (video source/category selection) and
// STV/Views/SearchView.swift (source-scoped query/results); rewritten for SDStore.
// No Music/Manga/Novel/Telegram implementation is included. See ui-report/PROVENANCE.json.
import SwiftUI

private struct SDBrowseRequest: Hashable {
    let sourceID: String?
    let query: String
    let categoryID: String?
    let revision: Int
    let retry: Int
}

@MainActor
public struct IDJShortDramaView: View {
    @StateObject private var store: SDStore
    @State private var sourceID: String?
    @State private var categoryID: String?
    @State private var query = ""
    @State private var retry = 0
    @State private var items: [SDItem] = []
    @State private var categories: [SDCategory] = []
    @State private var hasMore = false
    @State private var loading = false
    @State private var paging = false
    @State private var message: String?
    @State private var path: [SDItem] = []
    @State private var managing = false
    @State private var pageTask: Task<Void, Never>?
    @State private var pageToken = UUID()
    @State private var activeRequest: SDBrowseRequest?
    @Environment(\.dismiss) private var dismiss
    private let onClose: (() -> Void)?
    private let categoryMenu: AnyView?
    private let isLibrary: Bool

    public init() {
        onClose = nil
        categoryMenu = nil
        isLibrary = false
        _store = StateObject(wrappedValue: SDStore())
    }

    public init(isLibrary: Bool = false, onClose: @escaping () -> Void, categoryMenu: AnyView? = nil) {
        self.onClose = onClose
        self.categoryMenu = categoryMenu
        self.isLibrary = isLibrary
        _store = StateObject(wrappedValue: SDStore())
    }

    private var enabledSources: [SDSource] { store.sources.filter(\.enabled) }
    private var effectiveSourceID: String? {
        enabledSources.first(where: { $0.id == sourceID })?.id ?? enabledSources.first?.id
    }
    private var request: SDBrowseRequest {
        SDBrowseRequest(sourceID: effectiveSourceID,
                        query: query.trimmingCharacters(in: .whitespacesAndNewlines),
                        categoryID: categoryID, revision: store.authorizationRevision, retry: retry)
    }
    private var sourceName: String {
        enabledSources.first(where: { $0.id == effectiveSourceID })?.name ?? "选择片源"
    }

    public var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    sourcePicker
                    if !categories.isEmpty {
                        Picker("分类", selection: $categoryID) {
                            Text("全部").tag(String?.none)
                            ForEach(categories) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .pickerStyle(.menu).frame(minHeight: 44)
                        .accessibilityIdentifier("shortDrama.category")
                    }
                } footer: {
                    Text("仅搜索当前启用的片源。片源与网络权限由你管理。")
                }
                if enabledSources.isEmpty {
                    SDStatusView(title: "还没有启用的片源", message: "导入并核对权限，然后在片源管理中手动启用。",
                                 symbol: "film", actionTitle: "管理片源", action: { managing = true })
                        .listRowSeparator(.hidden)
                } else if loading {
                    ProgressView("正在加载短剧…").frame(minHeight: 60)
                } else {
                    if let message {
                        SDStatusView(title: "加载未完成", message: message, action: { retry += 1 })
                    }
                    if items.isEmpty && message == nil {
                        SDStatusView(title: "暂无内容", message: query.isEmpty ? "尝试其他分类或片源。" : "未找到相关短剧，可修改关键词后重试。",
                                     symbol: "magnifyingglass", action: { retry += 1 })
                    }
                    ForEach(items) { item in
                        NavigationLink(value: item) { SDItemRow(store: store, item: item) }
                            .accessibilityIdentifier("shortDrama.item.\(item.id)")
                    }
                    if hasMore {
                        Button(action: loadMore) {
                            HStack {
                                if paging { ProgressView().accessibilityLabel("正在加载更多") }
                                Text(paging ? "正在加载…" : "加载更多")
                            }.frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(paging).accessibilityIdentifier("shortDrama.loadMore")
                    } else if !items.isEmpty {
                        Text("已显示全部内容").foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(isLibrary ? "短剧库" : "短剧")
            .searchable(text: $query, prompt: "搜索当前片源")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(onClose == nil ? "关闭" : "返回阅读", action: close)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(onClose == nil ? "关闭短剧" : "返回阅读")
                        .accessibilityIdentifier("shortDrama.close")
                }
                if let categoryMenu {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu { categoryMenu } label: { Label(isLibrary ? "短剧库" : "短剧", systemImage: "play.rectangle") }
                            .contextMenu { categoryMenu }
                            .accessibilityHint("轻点或长按切换分类")
                            .accessibilityIdentifier("mediaCategory.shortDrama")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { managing = true } label: {
                        Label("管理片源", systemImage: "slider.horizontal.3").frame(minWidth: 44, minHeight: 44)
                    }.accessibilityIdentifier("shortDrama.manage")
                }
            }
            .navigationDestination(for: SDItem.self) { SDDetailView(store: store, item: $0, onClose: close) }
            .refreshable { retry += 1 }
        }
        .sheet(isPresented: $managing) { SDSourceManagerView(store: store) }
        .task(id: request) { await load(request) }
        .onChange(of: effectiveSourceID) { _, _ in
            categoryID = nil; path.removeAll(); cancelPaging()
        }
        .onChange(of: store.authorizationRevision) { _, _ in
            // Any authority change invalidates the entire navigation/playback generation.
            path.removeAll(); items = []; categories = []; cancelPaging()
        }
        .onDisappear { cancelPaging() }
        .accessibilityIdentifier("shortDrama.home")
    }

    private var sourcePicker: some View {
        Menu {
            ForEach(enabledSources) { source in
                Button {
                    categoryID = nil; sourceID = source.id
                } label: {
                    if source.id == effectiveSourceID { Label(source.name, systemImage: "checkmark") }
                    else { Text(source.name) }
                }
            }
            Divider()
            Button("管理与导入片源") { managing = true }
        } label: {
            HStack {
                Label(sourceName, systemImage: "server.rack")
                Spacer()
                Image(systemName: "chevron.down").accessibilityHidden(true)
            }.frame(minHeight: 44)
        }
        .accessibilityLabel("当前片源：\(sourceName)")
        .accessibilityHint("选择片源，或打开片源管理")
        .accessibilityIdentifier("shortDrama.source")
    }

    private func load(_ expected: SDBrowseRequest) async {
        guard !Task.isCancelled, request == expected else { return }
        cancelPaging(); activeRequest = expected
        loading = expected.sourceID != nil; message = nil; items = []; categories = []; hasMore = false
        guard let id = expected.sourceID else { loading = false; return }
        do {
            // Cancel the debounce rather than issuing a request for every keystroke.
            try await Task.sleep(for: .milliseconds(300))
            try Task.checkCancellation()
            guard request == expected else { return }
            if store.selectedSourceID != id { await store.selectSource(id) }
            try Task.checkCancellation()
            guard request == expected, store.selectedSourceID == id else { return }
            await store.search(expected.query, categoryID: expected.categoryID)
            try Task.checkCancellation()
            guard request == expected, activeRequest == expected, store.selectedSourceID == id,
                  store.sources.contains(where: { $0.id == id && $0.enabled }) else { return }
            items = store.items.filter { $0.sourceID == id }
            categories = store.categories; hasMore = store.hasMore
            message = store.message == nil ? nil : "片源未能完成请求。请重试，或在管理中核对片源。"
            loading = false
        } catch {
            guard request == expected, !Task.isCancelled else { return }
            loading = false; message = sdErrorMessage(error)
        }
    }

    private func loadMore() {
        let expected = request
        guard !loading, !paging, hasMore, activeRequest == expected else { return }
        cancelPaging(); paging = true
        let token = UUID(); pageToken = token
        pageTask = Task { @MainActor in
            await store.loadMore()
            guard !Task.isCancelled, pageToken == token, request == expected,
                  activeRequest == expected, store.selectedSourceID == expected.sourceID else { return }
            items = store.items.filter { $0.sourceID == expected.sourceID }
            hasMore = store.hasMore
            message = store.message == nil ? nil : "加载更多未完成。可重试当前搜索。"
            paging = false; pageTask = nil
        }
    }

    private func close() {
        cancelPaging()
        if let onClose { onClose() } else { dismiss() }
    }

    private func cancelPaging() {
        pageToken = UUID(); pageTask?.cancel(); pageTask = nil; paging = false
    }
}
