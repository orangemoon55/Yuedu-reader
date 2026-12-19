import SwiftUI

struct DiscoverySourceCategoryPage: View {
    @ObservedObject var model: DiscoveryCategoryModel
    let configuration: String
    let page: HomePage?
    let sources: [BookSource]
    @State private var showsSources = false
    @State private var feed: DiscoverViewModel?
    // The frozen login request belongs above the source-keyed controls. Source
    // revisions and loading/empty-state transitions must never re-present it.
    @State private var loginSource: BookSource?
    @State private var loginPresentationActive = false

    private var active: BookSource? {
        guard let activation = model.activeSource else { return nil }
        return sources.first { activation.matches($0) }
    }
    private var prepareKey: [AnyHashable] {
        [configuration, page, sources.map { "\($0.id)@\($0.lastUpdateTime)" }]
    }

    var body: some View {
        VStack(spacing: 0) {
            if let source = active, let activation = model.activeSource {
                DiscoverySourceControls(source: source,
                    onSwitchSource: { showsSources = true },
                    onReload: { values, items, error, refreshBooks in
                        model.reconcileSource(values: values, items: items,
                                              error: error, refreshBooks: refreshBooks, activation: activation)
                    }, onModelReady: { feed = $0 },
                    isLoginPresented: loginPresentationActive,
                    onOpenLogin: { source in
                        guard !loginPresentationActive, loginSource == nil else { return }
                        loginPresentationActive = true
                        loginSource = source
                    }) {
                    if !model.catalog.isEmpty {
                        DiscoveryCategoryBar(catalog: model.catalog, selection: model.current?.reference) {
                            model.select($0, activation: activation)
                        }
                    }
                }
                .id(activation)
            }

            content
        }
        // SearchCategoryHome owns the single navigation title above the field and chips.
        .task(id: prepareKey) {
            model.prepare(configuration: configuration, page: page, sources: sources)
        }
        .sheet(item: $loginSource, onDismiss: {
            // Refresh controls only after UIKit has completed dismissal, not
            // while credentials/variables are being written by the login script.
            loginPresentationActive = false
        }) { source in
            BookSourceLoginSheet(source: source) { loginSource = nil }
        }
        .sheet(isPresented: $showsSources) {
            DiscoverySearchSourcePicker(sources: sources, selectedURL: model.activeSource?.sourceURL,
                choose: { source in
                    guard sources.contains(where: { $0.id == source.id && $0.lastUpdateTime == source.lastUpdateTime }) else {
                        showsSources = false
                        return
                    }
                    model.switchSource(to: source)
                    showsSources = false
                }, close: { showsSources = false })
        }
    }

    @ViewBuilder private var content: some View {
        if let source = active, let choice = model.current, choice.reference.sourceURL == source.bookSourceUrl {
            if let feed, feed.selectedSource?.id == source.id {
                // Keep one source runtime for filters, login and the mixed discovery feed.
                SearchDiscoveryShowcasePage(discover: feed, selectedCategory: choice.reference)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if model.isLoadingCatalog {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                UnavailableLabel(localized(active == nil ? "尚未設定分類" : "暫無發現內容"), systemImage: "square.grid.2x2")
            } description: {
                if let error = model.catalogError { Text(error) }
            } actions: {
                Button(localized("切換來源配置")) { showsSources = true }
                    .disabled(sources.isEmpty)
                    .accessibilityIdentifier("discovery.category.changeEmpty")
            }
        }
    }
}

/// Search keeps its existing source toolbar above this feed; only the feed body is shared
/// with Explore's source-owned charts and cover shelves.
private struct SearchDiscoveryShowcasePage: View {
    @ObservedObject var discover: DiscoverViewModel
    let selectedCategory: ExploreCategoryReference

    var body: some View {
        DiscoverShowcaseView(
            discover: discover,
            showsSourceControls: false,
            scrollToCategory: selectedCategory,
            showsControlsRow: false
        )
    }
}

struct DiscoveryBookList: View {
    @ObservedObject var model: DiscoveryBookListModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let section = model.section {
                    ForEach(Array(model.books.enumerated()), id: \.element.id) { index, display in
                        if index > 0 {
                            Divider()
                                .padding(.leading, DSLayout.discoverRowCoverWidth + DSSpacing.md)
                        }
                        NavigationLink(value: ExploreNavigationRoute.book(display.book)) {
                            DiscoverBookRow(
                                rank: section.style == .ranked ? index + 1 : nil,
                                display: display,
                                section: section,
                                showsIntro: true
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("discovery.book.\(index)")
                        .task(id: model.loaded) {
                            await model.loadMoreIfNeeded(after: display.id)
                        }
                    }
                }
                if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if let reason = model.error {
                    VStack(spacing: DSSpacing.sm) {
                        Text(reason).font(DSFont.caption).foregroundStyle(DSColor.textSecondary).lineLimit(3)
                        Button(localized("載入失敗，點按重試")) { Task { await model.retry() } }
                    }
                    .padding()
                } else if model.hasMore, model.loaded {
                    Button(localized("載入更多")) { Task { await model.loadMore() } }
                        .frame(maxWidth: .infinity, minHeight: DSLayout.minimumTapTarget)
                }
            }
            // Measure the content container, not a separately recycled zero-height row.
            .rootTabTitleScrollAnchor()
            .padding(.horizontal, DSSpacing.lg)
            .padding(.bottom, DSSpacing.lg)
        }
        .overlay {
            if model.loaded && model.books.isEmpty && !model.isLoading && model.error == nil {
                ContentUnavailableView { UnavailableLabel(localized("暫無發現內容"), systemImage: "books.vertical") }
            }
        }
        // The fixed controls above this nested scroll view already occupy the top
        // safe area. Keep its own content margin explicit (not the refresh inset).
        .contentMargins(.top, 0, for: .scrollContent)
        .softScrollEdges()
        .refreshable { await model.loadFirst(force: true) }
        .task(id: ObjectIdentifier(model)) { await model.loadFirst() }
        .accessibilityIdentifier("discovery.bookList")
    }
}
