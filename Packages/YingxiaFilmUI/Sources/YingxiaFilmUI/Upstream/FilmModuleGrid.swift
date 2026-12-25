#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// Pushed on the library path. Category pages and station search never change
/// the selected tab. A search runs only on this client, not on all sites.
struct FilmModuleGrid: View {
    let client: CatalogClient
    let title: String
    let category: YingxiaFilmCore.Category?
    let initial: [Video]
    var searching = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isLocalPageActive) private var active
    @Environment(Store.self) private var store
    @FocusState private var focused: Bool
    @State private var browser = CatalogBrowser(usesInitialFilters: false)
    @State private var text = ""
    @State private var query = ""
    @State private var revision = 0
    @State private var choices: [String: String]?
    @State private var visible = false
    private var remote: Bool { category != nil || (searching && !query.isEmpty) }
    private var current: Bool {
        guard let config = store.subscription else { return false }
        return store.homeSourceSites(config).contains { $0.id == client.site.id && $0 == client.site && $0.provenance == client.site.provenance && $0.origin(or: config.origin) == client.origin }
    }
    private var list: [Video] {
        if !remote || (!searching && !browser.loaded && browser.videos.isEmpty && choices == nil) { return initial }
        return browser.videos
    }
    var body: some View {
        WithPerceptionTracking {
            Group {
                if !current { ContentUnavailableView("站点已更新或停用", systemImage: "externaldrive.badge.xmark") }
                else if searching && query.isEmpty {
                    Text("暂无推荐内容").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else { grid }
            }
            .background { FilmBoardBackground() }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) { if searching && current { field } }
            .preference(key: FilmModuleChromeKey.self, value: active && visible)
            .onAppear { visible = true; if searching && query.isEmpty { focused = true } }
            .onDisappear { visible = false; focused = false; browser.cancel() }
            .task(id: active && current && visible ? revision : -1) {
                guard active, current, visible, remote, !browser.loaded else { return }
                let base = category.map { browser.openingFilters(for: $0, catPawOpen: client.site.isCatPawOpen) } ?? [:]
                await browser.load(.list(category: category?.id, query: query, page: 1, filters: choices ?? base), client: client)
            }
        }
    }
    private var grid: some View {
        GeometryReader { geo in
            WithPerceptionTracking {
                let columns = max(2, Int((geo.size.width - 20) / 111))
                let width = max(1, (geo.size.width - 32 - CGFloat(columns - 1) * 12) / CGFloat(columns))
                ScrollView {
                    WithPerceptionTracking {
                        VStack(spacing: 16) {
                            if let category, !category.filters.isEmpty {
                                CategoryFilterBar(filters: category.filters, choices: choices ?? browser.filters) { value in
                                    choices = value; reload()
                                }
                            }
                            if browser.busy { ProgressView().padding(.vertical, 42) }
                            if browser.error != nil {
                                Button(action: reload) { Label("加载失败，点此重试", systemImage: "arrow.clockwise").frame(minHeight: 44) }
                            } else if !browser.busy && list.isEmpty && (!remote || browser.loaded) {
                                Text(searching ? "当前站点没有找到相关影片" : "没有内容").font(.subheadline).padding(.top, 88)
                            }
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 12, alignment: .top), count: columns), spacing: 20) {
                                ForEach(list) { video in
                                    FilmModuleLink(video: video, client: client) { FilmModuleTile(video: video, width: width, wide: false) }
                                }
                            }
                            if browser.hasMore {
                                if browser.loadingMore { ProgressView() }
                                else {
                                    Button(browser.moreError == nil ? "加载更多" : "重试下一页") {
                                        Task { await browser.loadMore(client: client) }
                                    }.frame(minHeight: 44)
                                }
                            }
                        }.padding(16).padding(.bottom, 30).frame(width: geo.size.width)
                    }
                }.scrollDismissesKeyboard(.interactively)
            }
        }
    }
    private var field: some View {
        HStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("搜索", text: $text).focused($focused).submitLabel(.search).autocorrectionDisabled()
                    .onSubmit {
                        let term = LocalCatalogSearchPolicy.keyword(text)
                        guard !term.isEmpty else { return }
                        query = term; focused = false; reload()
                    }
                    .appOnChange(of: text) { _, value in
                        if value.isEmpty { query = ""; browser.cancel() }
                    }
            }.padding(.horizontal, 15).frame(height: 46).glassSurface(.regular, in: Capsule())
            Button { focused = false; dismiss() } label: {
                Image(systemName: "xmark").font(.title3.bold()).frame(width: 46, height: 46).glassSurface(.regular, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("关闭")
        }.padding(.horizontal, 16).padding(.bottom, 8)
    }
    private func reload() {
        browser.cancel(); browser = CatalogBrowser(usesInitialFilters: false); revision += 1
    }
}
#endif
