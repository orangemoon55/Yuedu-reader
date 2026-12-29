import SwiftUI
import Perception
import YingxiaFilmCore

/// Catalog search with a bottom input bar, persistent filters,
/// Full-height touch targets, horizontal 136-point cards and circular people rails.
struct DiscoverSearchView: View {
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.isLocalPageActive) private var localPageActive
    #else
    private let localPageActive = true
    #endif
    var returnToTab: (() -> Void)? = nil
    @State private var submitted = ""
    @State private var allowLibrary = false
    init(returnToTab: (() -> Void)? = nil, initialQuery: String = "") {
        self.returnToTab = returnToTab
        _query = State(initialValue: LocalCatalogSearchPolicy.keyword(initialQuery))
    }
    private func submitText(_ raw: String) {
        let term = LocalCatalogSearchPolicy.keyword(raw)
        // Keyboard return, history chips and deep links never consent to a site search.
        query = term; submitted = term; focused = false; filterSection = nil
        allowLibrary = false
        model.remember(term)
        if model.failed && !model.loading { revision += 1 }
    }
    @State private var model = DiscoverSearchModel()
    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var feed: TMDBCatalog.SearchFeed = .popular
    @State private var filter: TMDBCatalog.Filter?
    @State private var filterSection: DiscoverFilterSection?
    @State private var expanded: Set<TMDBCatalog.SearchKind> = []
    @State private var focused = false
    @State private var revision = 0
    @State private var recentExpanded = false
    private var keyword: String { LocalCatalogSearchPolicy.keyword(query) }
    private var libraryAllowed: Bool { FilmTitlePolicy.allowsLibrary(term: keyword, confirmed: submitted, approved: allowLibrary) }
    private var isLanding: Bool { LocalCatalogSearchPolicy.isLanding(keyword: keyword, hasFilters: filter != nil) }
    private var request: DiscoverSearchRequest { .init(keyword: keyword, feed: feed, filter: filter, revision: revision, recentLanding: true) }
    private var activeRequest: DiscoverSearchRequest? {
        // The stack survives both tab switches and pushing a person. On pop
        // rotate the landing rail, but leave actual search results untouched.
        guard !isLanding || path.isEmpty else { return nil }
        return localPageActive ? request : nil
    }
    private let sections: [DiscoverFilterSection] = [.type, .genres, .years]

    var body: some View {
        WithPerceptionTracking {
            NavigationStack(path: $path) {
                WithPerceptionTracking {
                    GeometryReader { geometry in
                        WithPerceptionTracking {
                            ZStack(alignment: .top) {
                                ScrollView {
                                    WithPerceptionTracking {
                                        LazyVStack(alignment: .leading, spacing: 0) {
                                            WithPerceptionTracking {
                                                searchContent(width: geometry.size.width)
                                            }
                                        }.padding(.bottom, 16)
                                    }
                                }
                                .scrollIndicators(.hidden)
                                #if os(iOS)
                                .scrollDismissesKeyboard(.interactively)
                                #endif
                                .safeAreaInset(edge: .top, spacing: 0) { WithPerceptionTracking { topChrome } }
                                .safeAreaInset(edge: .bottom, spacing: 0) { WithPerceptionTracking { bottomChrome } }
                                if let section = filterSection {
                                    Color.clear.contentShape(Rectangle()).onTapGesture { filterSection = nil }
                                        .padding(.top, 44)
                                    DiscoverSearchFilters(filter: Binding(get: { filter ?? .init() }, set: { filter = $0 }), section: section)
                                        .frame(maxHeight: max(150, geometry.size.height - 122))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.horizontal, 16).padding(.top, 54)
                                        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                                }
                            }.frame(width: geometry.size.width, height: geometry.size.height).clipShape(DiscoverSearchHorizontalClip())
                        }
                    }
                    .background { WithPerceptionTracking { DiscoverSearchAtmosphere() } }
                    #if !os(macOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
                    .routeDestinations()
                    .navigationDestination(for: TMDBCatalog.Item.self) { perceptionArgument0 in WithPerceptionTracking { DiscoverDetailView(item: perceptionArgument0) } }
                    .navigationDestination(for: TMDBCatalog.SearchPerson.self) { perceptionArgument0 in WithPerceptionTracking { DiscoverPersonView(id: perceptionArgument0.id, name: perceptionArgument0.name, profile: perceptionArgument0.profile, knownWorks: perceptionArgument0.works) } }
                }
            }
            .environment(\.openRoute, RouteOpener { path.append($0) })
            .tint(.primary)
            .task(id: activeRequest) { [activeRequest] in
                guard !Task.isCancelled else { return }
                guard let request = activeRequest else {
                    focused = false; filterSection = nil; allowLibrary = false
                    return
                }
                if model.current != request { expanded.removeAll() }
                await model.load(request)
            }
            .onReceive(NotificationCenter.default.publisher(for: FilmCatalogRecall.profilesChanged)) { _ in
                if isLanding, activeRequest == request { model.fillEmptyRail(request) }
            }
            .appOnChange(of: keyword) { _, value in
                if value != submitted { submitted = ""; allowLibrary = false }
                filterSection = nil
            }
            .appOnChange(of: filter) { _, _ in allowLibrary = false }
            .appOnChange(of: feed) { _, _ in allowLibrary = false }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed).receive(on: DispatchQueue.main)) { _ in
                allowLibrary = false; submitted = ""; path = NavigationPath()
                model = DiscoverSearchModel(); revision += 1
            }
            .appOnChange(of: path.count) { _, value in if value > 0 { focused = false; filterSection = nil } }
        }
    }

    @ViewBuilder private func searchContent(width: CGFloat) -> some View {
        if model.current == request {
            ForEach([TMDBCatalog.SearchKind.person, .movie, .tv], id: \.self) { kind in
                WithPerceptionTracking {
                    // A local hit is already actionable. Never cover it with a
                    // loading placeholder or a second copy of the same error.
                    if let group = model.visible(kind), group.count > 0 || group.hasMore {
                        results(group, kind: kind, width: width)
                    } else if model.pending.contains(kind), model.isEmpty {
                        sectionHeading(kind, expandable: false)
                        if isLanding && kind == .person {
                            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 36)
                                .accessibilityLabel(L10n.text("People"))
                        } else {
                            FilmSearchSkeleton(kind: kind, width: width).padding(.bottom, 6)
                        }
                    }
                }
            }
            if model.loading, !model.isEmpty, !isLanding {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 34)
                    .accessibilityLabel("正在更新搜索结果")
            }
            if !model.loading, let issue = model.issue {
                recovery(issue, empty: model.isEmpty && !isLanding)
            }
            if !isLanding && model.isEmpty && !model.loading && !model.failed && filter != nil {
                EmptyResults(symbol: "magnifyingglass", title: L10n.text("No Results"),
                             message: L10n.text("Try another title or change your filters."),
                             action: L10n.text("Reset Filters"), actionSymbol: "xmark") { filter = nil }
                    .accessibilityIdentifier("discover.search.empty")
            }
            if localPageActive, filter == nil, !keyword.isEmpty, model.titlesEmpty, !model.loading {
                FilmTextResults(keyword: keyword, failed: model.failed, confirmed: libraryAllowed,
                                confirm: { submitted = keyword; allowLibrary = true })
                    .id(keyword)
            }
        }
        if isLanding {
            if !model.opened.isEmpty { recentlyOpened(width: width) }
            else if !model.history.isEmpty { history.padding(.top, 12) }
        }
    }

    private func recovery(_ issue: String, empty: Bool) -> some View {
        HStack(spacing: 12) {
            if empty { Image(systemName: "magnifyingglass").font(.title2).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 3) {
                if empty { Text("未能完成搜索").font(.headline) }
                Text(issue).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { retry() } label: {
                Image(systemName: "arrow.clockwise").font(.body.weight(.medium)).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("重试未完成的查询")
                .accessibilityIdentifier("discover.search.retry")
        }
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, empty ? 14 : 4)
        .modifier(FilmSearchSurface()).padding(.horizontal, 16).padding(.top, 12)
    }

    private func retry() { allowLibrary = false; revision += 1 }

    private var topChrome: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                WithPerceptionTracking {
                    GlassGroup(spacing: 8) { HStack(spacing: 8) {
                        ForEach(sections, id: \.self) { section in
                            WithPerceptionTracking {
                                if section == .type {
                                    Menu {
                                        WithPerceptionTracking {
                                            Button(L10n.text("Any")) { filter = nil; filterSection = nil }
                                            ForEach([TMDBCatalog.SearchKind.movie, .tv], id: \.self) { kind in
                                                WithPerceptionTracking {
                                                    Button(kind.title) {
                                                        var next = filter ?? .init()
                                                        next.switchKind(kind)
                                                        filter = next; filterSection = nil; focused = false
                                                    }
                                                }
                                            }
                                        }
                                    } label: { WithPerceptionTracking { filterChip(section) } }
                                        .accessibilityIdentifier("discover.filter.section.type")
                                } else {
                                    Button {
                                        focused = false
                                        withAnimation(.easeInOut(duration: 0.2)) { filterSection = filterSection == section ? nil : section }
                                    } label: { filterChip(section) }
                                        .accessibilityIdentifier("discover.filter.section.\(section.rawValue)")
                                }
                            }
                        }
                        if filter != nil {
                            Button { filter = nil; filterSection = nil } label: { Image(systemName: "xmark").frame(width: 38, height: 38).glassSurface(.regular, in: Circle()).iosTouchTarget() }
                                .accessibilityLabel(L10n.text("Reset Filters")).accessibilityIdentifier("discover.search.resetFilters")
                        }
                    } }.padding(.horizontal, 16)
                }
            }.scrollIndicators(.hidden).appScrollClipDisabled().frame(height: 44)
        }.padding(.top, 4)
    }
    private func filterChip(_ section: DiscoverFilterSection) -> some View {
        FilterChipLabel(title: section.chipTitle(filter), open: filterSection == section, compact: true)
    }
    private var bottomChrome: some View {
        VStack(alignment: .leading, spacing: 8) {
            if focused && !model.history.isEmpty { editingHistory }
            bottomInputBar
        }
    }

    /// This bar has a stable structural identity while its side buttons change.
    /// The input itself is never moved between an idle/editing conditional branch.
    private var bottomInputBar: some View {
        HStack(spacing: 8) {
            if !focused && filter == nil {
                Button { if let returnToTab { returnToTab() } else { dismiss() } } label: { Image(systemName: "safari.fill").font(.system(size: 26)).frame(width: 48, height: 48).glassSurface(.regular, in: Circle()) }
                    .accessibilityLabel(L10n.text("Close")).accessibilityIdentifier("discover.search.close")
            }
            HStack(spacing: 12) {
                if filter == nil {
                    Menu {
                        WithPerceptionTracking {
                            ForEach(TMDBCatalog.SearchFeed.allCases, id: \.self) { value in
                                WithPerceptionTracking {
                                    Button { feed = value } label: { if feed == value { Label(value.title, systemImage: "checkmark") } else { Text(value.title) } }
                                }
                            }
                        }
                    } label: { WithPerceptionTracking { Image(systemName: "line.3.horizontal.decrease.circle").font(.system(size: 23)).foregroundStyle(.secondary) } }
                        .accessibilityLabel(L10n.text("Discover More")).accessibilityIdentifier("discover.search.feed")
                } else { Image(systemName: "magnifyingglass").font(.system(size: 19)).foregroundStyle(.secondary) }
                DiscoverSearchInput(text: $query, focused: $focused) { submitText($0) }
                    .frame(height: 44)
                if focused && !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).iosTouchTarget() }
                        .accessibilityLabel(L10n.text("Clear")).accessibilityIdentifier("discover.search.clear")
                }
            }.padding(.horizontal, 18).frame(height: 48).glassSurface(.regular, in: Capsule())
            if focused || filter != nil {
                Button {
                    if focused { focused = false } else { filter = nil; filterSection = nil }
                } label: { Image(systemName: "xmark").font(.system(size: 23)).frame(width: 48, height: 48).glassSurface(.regular, in: Circle()) }
                    .accessibilityLabel(L10n.text("Close")).accessibilityIdentifier("discover.search.cancel")
            }
        }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 10)
    }
    private var editingHistory: some View {
        ScrollView(.horizontal) {
            WithPerceptionTracking {
                HStack(spacing: 8) {
                    ForEach(model.history, id: \.self) { text in
                        WithPerceptionTracking {
                            HStack(spacing: 0) {
                                Button { submitText(text) } label: {
                                    Text(text).font(.subheadline.weight(.medium)).lineLimit(1).padding(.leading, 14).padding(.trailing, 4).frame(height: 36)
                                }
                                Button { model.removeHistory(text) } label: {
                                    Image(systemName: "xmark").font(.caption.weight(.semibold)).frame(width: 36, height: 36)
                                }.accessibilityLabel(L10n.text("Remove Search") + " " + text)
                            }.buttonStyle(.plain).glassSurface(.regular, in: Capsule())
                        }
                    }
                }.padding(.horizontal, 20)
            }
        }.scrollIndicators(.hidden).accessibilityIdentifier("discover.search.historyChips")
    }

    private func recentlyOpened(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    recentExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text(L10n.text("Recently Opened")).font(.system(size: 16, weight: .semibold))
                        Image(systemName: "arrow.up.and.down.square").font(.system(size: 15))
                    }.frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("discover.search.recentLayout")
                Spacer()
                Button(L10n.text("Clear")) { model.clearOpened() }
                    .font(.subheadline).foregroundStyle(.secondary).frame(minHeight: 44)
                    .accessibilityLabel(L10n.text("Clear Recently Viewed"))
                    .accessibilityIdentifier("discover.search.clearOpened")
            }.padding(.horizontal, 16)
            if recentExpanded {
                ForEach(model.opened, id: \.key) { item in
                    WithPerceptionTracking { recentButton(item).padding(.horizontal, 16) }
                }
            } else {
                ScrollView(.horizontal) {
                    WithPerceptionTracking {
                        LazyHStack(spacing: 10) {
                            ForEach(model.opened, id: \.key) { item in
                                WithPerceptionTracking { recentButton(item).frame(width: max(1, min(280, width - 32))) }
                            }
                        }.padding(.horizontal, 16)
                    }
                }.scrollIndicators(.hidden).frame(height: 136)
            }
        }.padding(.bottom, 12).accessibilityIdentifier("discover.search.recentlyOpened")
    }

    private func recentButton(_ item: FilmSearchRecent) -> some View {
        Button {
            focused = false; model.rememberOpened(item)
            switch item {
            case .person(let person): path.append(person)
            case .title(let title): path.append(title)
            }
        } label: {
            switch item {
            case .person(let person): FilmSearchPersonCard(person: person)
            case .title(let title): DiscoverSearchRow(item: title)
            }
        }.buttonStyle(.plain)
            .accessibilityIdentifier("discover.search.opened.\(item.key)")
            .contextMenu {
                Button(role: .destructive) { model.removeOpened(item) } label: {
                    Label(L10n.text("Remove Recently Viewed"), systemImage: "trash")
                }
            }
            .accessibilityAction(named: Text(L10n.text("Remove Recently Viewed"))) { model.removeOpened(item) }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("Recent Searches")).font(.system(size: 16, weight: .semibold)); Spacer()
                Button { model.clearHistory() } label: { Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(.secondary) }
                    .accessibilityLabel(L10n.text("Clear Search History"))
            }.padding(.horizontal, 16)
            ScrollView(.horizontal) {
                WithPerceptionTracking {
                    HStack(spacing: 8) {
                        ForEach(model.history, id: \.self) { text in
                            WithPerceptionTracking {
                                Button { submitText(text) } label: { Text(text).font(.system(size: 13)).padding(.horizontal, 14).frame(height: 34).glassSurface(.regular, in: Capsule()).iosTouchTarget() }
                            }
                        }
                    }.padding(.horizontal, 16)
                }
            }.scrollIndicators(.hidden)
        }
    }
    @ViewBuilder private func results(_ group: DiscoverSearchGroup, kind: TMDBCatalog.SearchKind, width: CGFloat) -> some View {
        // Expanded rows remain direct lazy children, avoiding a tall nested stack that
        // repeatedly changes its estimated height during pagination.
        Section {
            if kind == .person {
                ScrollView(.horizontal) {
                    WithPerceptionTracking {
                        LazyHStack(alignment: .top, spacing: 14) {
                            WithPerceptionTracking {
                                ForEach(group.people) { person in
                                    WithPerceptionTracking {
                                        Button { model.remember(keyword); model.rememberOpened(.person(person)); focused = false; path.append(person) } label: { DiscoverSearchPersonRow(person: person) }
                                            .buttonStyle(.plain).accessibilityIdentifier("discover.search.person.\(person.id)")
                                    }
                                }
                                if group.hasMore { moreButton(group, kind: kind).frame(width: 92) }
                            }
                        }.padding(.horizontal, 16)
                    }
                }.scrollIndicators(.hidden).frame(height: 120).padding(.bottom, 6)
            } else if expanded.contains(kind) || filter != nil {
                ForEach(group.items, id: \.key) { item in WithPerceptionTracking { titleButton(item).padding(.horizontal, 16).padding(.bottom, 10) } }
                if group.hasMore { moreButton(group, kind: kind) }
            } else {
                ScrollView(.horizontal) {
                    WithPerceptionTracking {
                        LazyHStack(spacing: 10) {
                            WithPerceptionTracking {
                                ForEach(group.items, id: \.key) { item in WithPerceptionTracking { titleButton(item).frame(width: max(1, min(280, width - 32))) } }
                                if group.hasMore { moreButton(group, kind: kind).frame(width: 100) }
                            }
                        }.padding(.horizontal, 16)
                    }
                }.scrollIndicators(.hidden).frame(height: 136).padding(.bottom, 6)
            }
        } header: {
            HStack(spacing: 0) {
                sectionHeading(kind, expandable: kind != .person && filter == nil)
                if model.isLocal(kind) {
                    Spacer(minLength: 0)
                    Text(isLanding ? "已缓存" : "本机匹配").font(.caption).foregroundStyle(.secondary)
                        .fixedSize().padding(.trailing, 16)
                }
            }
        }
    }

    private func moreButton(_ group: DiscoverSearchGroup, kind: TMDBCatalog.SearchKind) -> some View {
        Button { Task { await model.more(kind, request: request) } } label: {
            Group {
                if group.loadingMore { ProgressView() }
                else { Text(L10n.text(group.failedMore ? "Try Again" : "Load More")) }
            }.frame(maxWidth: .infinity, minHeight: 44)
        }.disabled(group.loadingMore).accessibilityIdentifier("discover.search.more.\(kind.rawValue)")
    }

    @ViewBuilder private func sectionHeading(_ kind: TMDBCatalog.SearchKind, expandable: Bool) -> some View {
        let title = Text(kind.title).font(.system(size: 15, weight: .semibold))
        if expandable {
            Button {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    focused = false
                    if expanded.contains(kind) { expanded.remove(kind) } else { expanded.insert(kind) }
                }
            } label: {
                HStack(spacing: 6) {
                    title
                    Image(systemName: expanded.contains(kind) ? "rectangle.split.2x1" : "arrow.up.and.down.square")
                        .font(.system(size: 15, weight: .medium))
                    Spacer()
                }.frame(height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("discover.search.expand.\(kind.rawValue)")
                .padding(.horizontal, 16)
        } else {
            HStack(spacing: 6) {
                title
                if kind != .person && filter == nil {
                    Image(systemName: "arrow.up.and.down.square").font(.system(size: 15, weight: .medium))
                }
            }.frame(height: 44).padding(.horizontal, 16).accessibilityAddTraits(.isHeader)
        }
    }
    private func titleButton(_ item: TMDBCatalog.Item) -> some View {
        Button { model.remember(keyword); model.rememberOpened(.title(item)); focused = false; path.append(item) } label: { DiscoverSearchRow(item: item) }
            .buttonStyle(.plain).accessibilityIdentifier("discover.search.result.\(item.key)")
    }
}

struct DiscoverSearchRow: View {
    let item: TMDBCatalog.Item
    private var metadata: String {
        let kind = L10n.text(item.mediaType == .tv ? "Series" : "Movies")
        let date = LocalCatalogSearchPolicy.date(item.date, year: item.year)
        let year = date.flatMap { value -> String? in
            guard let year = Int(value.prefix(4)), (1000...9999).contains(year) else { return nil }
            return String(year)
        }
        let genres = item.genreNames.replacingOccurrences(of: " / ", with: " · ")
        return [kind, year, genres.isEmpty ? nil : genres].compactMap { $0 }.joined(separator: " · ")
    }
    var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 10) {
                PosterImage(url: item.poster).frame(width: 80, height: 120).clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(metadata)
                        .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    if let rating = LocalCatalogSearchPolicy.rating(item.rating) {
                        let halfStars = Int(rating.rounded())
                        HStack(spacing: 5) {
                            HStack(spacing: 1) {
                                ForEach(0..<5) { index in
                                    WithPerceptionTracking {
                                        let units = halfStars - index * 2
                                        Image(systemName: units >= 2 ? "star.fill" : units == 1 ? "star.leadinghalf.filled" : "star")
                                            .font(.system(size: 11)).frame(width: 12).foregroundStyle(units > 0 ? Color.yellow : .secondary)
                                    }
                                }
                            }
                            Text(ratingText(rating)).font(.system(size: 13)).foregroundStyle(.yellow)
                        }.frame(height: 18).accessibilityElement(children: .ignore).accessibilityLabel("TMDB \(ratingText(rating))")
                    }
                    if !item.overview.isEmpty {
                        Text(item.overview).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).lineSpacing(2)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4)
            }.padding(8).frame(height: 136).modifier(FilmSearchSurface())
        }
    }

    private func ratingText(_ rating: Double) -> String {
        rating.formatted(.number.precision(.fractionLength(1)))
    }
}
private struct DiscoverSearchPersonRow: View {
    let person: TMDBCatalog.SearchPerson
    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 0) {
                PosterImage(url: person.profile, symbol: "person.fill").frame(width: 78, height: 78).clipShape(Circle())
                Text(person.name).font(.system(size: 13)).lineLimit(1).padding(.top, 8)
                Text(FilmSearchPersonCard.role(person))
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).padding(.top, 2)
            }.frame(width: 78)
        }
    }
}
/// Keep Duo's side display clear while allowing glass shadows through the vertical safe areas.
private struct DiscoverSearchHorizontalClip: Shape {
    func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX, y: rect.minY - 1000, width: rect.width, height: rect.height + 2000)) }
}
struct DiscoverSearchAtmosphere: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = Date()
    var body: some View {
        WithPerceptionTracking {
            GeometryReader { geometry in
                WithPerceptionTracking {
                    // A drift this slow needs no more than 15 frames a second, and soft-edged gradients look like the
                    // blurred ellipses they replace: two full-screen blurs redrawn at the display's rate kept the GPU
                    // busy for as long as the page was open (issue #368).
                    TimelineView(.animation(minimumInterval: 1.0 / 15, paused: reduceMotion)) { timeline in
                        WithPerceptionTracking {
                            let shift = reduceMotion ? 0 : Self.shift(timeline.date.timeIntervalSince(started))
                            ZStack {
                                (scheme == .dark ? Color(red: 0.22, green: 0.19, blue: 0.26) : Color(red: 0.96, green: 0.95, blue: 0.99))
                                Self.glow(Color(red: 0.60, green: 0.52, blue: 0.77).opacity(scheme == .dark ? 0.18 : 0.22),
                                          width: geometry.size.width * 1.8, height: geometry.size.height * 0.95, blur: 90)
                                    .offset(x: -90 + 160 * shift, y: -50 - 120 * shift)
                                Self.glow(Color(red: 1, green: 0.62, blue: 0.70).opacity(scheme == .dark ? 0.10 : 0.20),
                                          width: geometry.size.width * 1.3, height: geometry.size.height * 0.8, blur: 100)
                                    .offset(x: 90 - 190 * shift, y: 270 - 160 * shift)
                            }
                        }
                    }
                }
            }.discoverFullBleed().allowsHitTesting(false)
        }
    }

    /// An ellipse of this size as if blurred by `blur`: a gradient that falls off as a Gaussian blur does, from
    /// solid inside to clear three blur radii past the edge.
    private static func glow(_ color: Color, width: CGFloat, height: CGFloat, blur: CGFloat) -> some View {
        let half = min(width, height) / 2, reach = half + blur * 3
        let stops = (0...12).map { step in
            let location = Double(step) / 12
            // How far past the ellipse's edge this stop lies, in blur radii.
            let outside = (location * Double(reach) - Double(half)) / Double(blur)
            return Gradient.Stop(color: color.opacity(0.5 * Darwin.erfc(outside / Double(2).squareRoot())), location: location)
        }
        return EllipticalGradient(stops: stops, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            // Drawn past the ellipse's frame, as the blur was, without changing the layout.
            .frame(width: width + blur * 6, height: height + blur * 6).frame(width: width, height: height)
    }

    /// 0 to 1 and back every 32 s, eased in and out as the 16 s `easeInOut` it replaces.
    private static func shift(_ elapsed: TimeInterval) -> CGFloat {
        let phase = elapsed.truncatingRemainder(dividingBy: 32) / 16
        let t = phase <= 1 ? phase : 2 - phase
        return t * t * (3 - 2 * t)
    }
}
struct DiscoverSearchRequest: Equatable {
    let keyword: String
    let feed: TMDBCatalog.SearchFeed
    let filter: TMDBCatalog.Filter?
    let revision: Int
    // Mobile empty search shows recommended people and local recently-opened titles.
    // Desktop/TV keep their full recommendation feeds.
    var recentLanding = false

    // The catalog's discover mode ignores q. For a mobile text query use the
    // actual search endpoint and apply the visible predicates in server order.
    var serverFilter: TMDBCatalog.Filter? { recentLanding && !keyword.isEmpty ? nil : filter }
    func accepts(_ item: TMDBCatalog.Item, in kind: TMDBCatalog.SearchKind) -> Bool {
        guard item.id > 0, item.mediaType.rawValue == kind.rawValue else { return false }
        guard recentLanding, !keyword.isEmpty, let filter else { return true }
        guard filter.kind == kind, filter.genres.isSubset(of: item.genreIDs) else { return false }
        if filter.from.isEmpty && filter.to.isEmpty { return true }
        guard let year = item.year ?? item.date.flatMap({ Int($0.prefix(4)) }) else { return false }
        return year >= (Int(filter.from) ?? 1870) && year <= (Int(filter.to) ?? 2100)
    }
}
struct DiscoverSearchGroup {
    var items: [TMDBCatalog.Item] = []
    var people: [TMDBCatalog.SearchPerson] = []
    var page = 0
    var totalPages = 0
    var loadingMore = false
    var failedMore = false
    var count: Int { items.count + people.count }
    var hasMore: Bool { page < totalPages }

    mutating func merge(_ result: TMDBCatalog.SearchPage) {
        items = LocalCatalogSearchResults.merging(items, result.items, by: \.key)
        people = LocalCatalogSearchResults.merging(people, result.people, by: \.id)
        page = result.page; totalPages = result.totalPages
        loadingMore = false; failedMore = false
    }
}
private extension DiscoverSearchGroup {
    mutating func restrict(to kind: TMDBCatalog.SearchKind, request: DiscoverSearchRequest) {
        items.removeAll { !request.accepts($0, in: kind) }
        people.removeAll { kind != .person || $0.id <= 0 || $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        totalPages = min(500, totalPages)
    }
}

@MainActor @Perceptible final class DiscoverSearchModel {
    private(set) var groups: [TMDBCatalog.SearchKind: DiscoverSearchGroup] = [:]
    private(set) var pending = Set<TMDBCatalog.SearchKind>()
    private(set) var failures: [TMDBCatalog.SearchKind: String] = [:]
    private(set) var current: DiscoverSearchRequest?
    private(set) var loading = false
    var failed: Bool { !failures.isEmpty }
    private var titleFailed: Bool { failures[.movie] != nil || failures[.tv] != nil }
    var history: [String] = YingxiaFilmStorage.defaults.stringArray(forKey: "discover.search.keywords") ?? []
    private let openedKey: String
    private(set) var opened: [FilmSearchRecent]
    private var generation = 0
    private var scope = ""
    private var local: [TMDBCatalog.SearchKind: DiscoverSearchGroup] = [:]
    private var blocked = Set<TMDBCatalog.SearchKind>()
    private var supplemental: [TMDBCatalog.SearchKind: DiscoverSearchGroup] = [:]
    private var attemptedSupplement = false

    func isLocal(_ kind: TMDBCatalog.SearchKind) -> Bool {
        (groups[kind]?.count ?? 0) == 0 && supplemental[kind] == nil && (local[kind]?.count ?? 0) > 0
    }
    func visible(_ kind: TMDBCatalog.SearchKind) -> DiscoverSearchGroup? {
        if let result = groups[kind], result.count > 0 { return result }
        if let cached = supplemental[kind] ?? local[kind], cached.count > 0 {
            // A local filtered match shouldn't hide a real next page.
            var combined = cached
            if let group = groups[kind], group.hasMore {
                combined.page = group.page; combined.totalPages = group.totalPages
                combined.failedMore = group.failedMore; combined.loadingMore = group.loadingMore
            }
            return combined
        }
        return groups[kind]
    }
    var issue: String? {
        let order: [TMDBCatalog.SearchKind] = [.tv, .movie, .person]
        let missing = order.filter { failures[$0] != nil && supplemental[$0] == nil }
        guard let first = missing.first, let message = failures[first] else { return nil }
        if isEmpty { return message }
        if missing.count == order.count { return "已显示本机匹配 · " + message }
        if missing.allSatisfy({ isLocal($0) }) { return message }
        return missing.map { $0.title }.joined(separator: "、") + "未能更新"
    }
    var titlesEmpty: Bool { (visible(.movie)?.count ?? 0) + (visible(.tv)?.count ?? 0) == 0 }
    var isEmpty: Bool {
        TMDBCatalog.SearchKind.allCases.allSatisfy { kind in
            guard let group = visible(kind) else { return true }
            return group.count == 0 && !group.hasMore
        }
    }

    init() {
        let service = TMDBServiceSettings.identity
        let key = service == "builtin" ? "discover.search.opened" : "discover.search.opened.\(service)"
        openedKey = key
        opened = FilmSearchRecent.restore(YingxiaFilmStorage.defaults.data(forKey: key))
    }

    // The home feed, a poster or a detail can supply real people before
    // /popular answers. Fill an empty landing only, never replace text hits.
    func fillEmptyRail(_ request: DiscoverSearchRequest) {
        guard request.recentLanding, request.keyword.isEmpty, request.filter == nil,
              current == request, scope == FilmPeoplePool.scope,
              (visible(.person)?.count ?? 0) == 0 else { return }
        let prior = FilmPeoplePool.shared.preview(feed: request.feed, scope: scope)
        let people = FilmPeoplePool.shared.draw(prior, rail: .search(request.feed))
        if !people.isEmpty { local[.person] = DiscoverSearchGroup(people: people) }
    }

    func load(_ request: DiscoverSearchRequest) async {
        guard !Task.isCancelled else { return }
        let service = FilmPeoplePool.scope
        let landing = request.recentLanding && LocalCatalogSearchPolicy.isLanding(keyword: request.keyword, hasFilters: request.filter != nil)
        // A kept-alive tab rotates on entry, but does not reissue a completed
        // text query or discard its additional pages.
        if !landing, current == request, service == scope, !loading, !failed { return }
        let retryFailed = service == scope && !loading && failed && !landing
            && current?.keyword == request.keyword && current?.feed == request.feed && current?.filter == request.filter
        let failedKinds = Set(failures.keys)
        generation += 1
        let token = generation
        current = request; scope = service
        loading = true; pending = []; failures = [:]
        blocked = []; attemptedSupplement = false
        if !retryFailed { groups = [:]; supplemental = [:] }
        local = FilmCatalogRecall.shared.local(request, opened: opened, scope: service)
        defer {
            if token == generation {
                pending = []; loading = false
                if Task.isCancelled || service != FilmPeoplePool.scope { current = nil }
            }
        }
        guard request.filter?.isValid != false else { return }
        do {
            if !request.keyword.isEmpty { try await Task.sleep(for: .milliseconds(350)) }
            guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return }
            if landing {
                pending = [.person]
                let prior = FilmPeoplePool.shared.preview(feed: request.feed, scope: service)
                let rail = FilmPeoplePool.Rail.search(request.feed)
                if !prior.isEmpty {
                    let people = FilmPeoplePool.shared.draw(prior, rail: rail)
                    local[.person] = DiscoverSearchGroup(people: people)
                }
                if prior.isEmpty {
                    let recent = opened.compactMap { entry -> TMDBCatalog.SearchPerson? in
                        if case .person(let person) = entry { return person }
                        return nil
                    }
                    if !recent.isEmpty {
                        let page = TMDBCatalog.suggestedPage(recent)
                        local[.person] = DiscoverSearchGroup(people: FilmPeoplePool.shared.draw([page], rail: rail))
                    }
                }
                let pages = try await FilmPeoplePool.shared.pages(feed: request.feed, scope: service)
                guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return }
                var result = DiscoverSearchGroup()
                for page in pages { result.merge(page) }
                result.items = []
                if let existing = local[.person], !existing.people.isEmpty,
                   Set(existing.people.map(\.id)) == Set(result.people.map(\.id)) {
                    let rank = existing.people.map(\.id)
                    result.people.sort { (rank.firstIndex(of: $0.id) ?? rank.count) < (rank.firstIndex(of: $1.id) ?? rank.count) }
                } else {
                    result.people = FilmPeoplePool.shared.draw(pages, rail: .search(request.feed))
                }
                if result.people.isEmpty { failures[.person] = "暂无人物推荐，重新加载" }
                else { groups[.person] = result }
                return
            }
            let kinds = request.filter.map { [$0.kind] } ?? TMDBCatalog.SearchKind.allCases
            pending = retryFailed ? failedKinds : Set(kinds)
            let requestingTitles = pending.contains(.movie) || pending.contains(.tv)
            // Each child publishes its own group; title recovery never waits
            // for a slow person endpoint or inherits its failure policy.
            async let people = first(.person, request, token: token, service: service)
            async let movies = first(.movie, request, token: token, service: service)
            async let series = first(.tv, request, token: token, service: service)
            // If the built-in grouped route is slow, the compact endpoint can
            // publish real title cards early. No speculative custom/site traffic.
            let early = Task { @MainActor in
                guard requestingTitles, request.recentLanding, request.filter == nil, !request.keyword.isEmpty,
                      service.hasPrefix("builtin|") else { return }
                do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
                guard token == generation, service == FilmPeoplePool.scope, titlesEmpty,
                      pending.contains(.movie) || pending.contains(.tv) else { return }
                await supplement(request, token: token, service: service)
            }
            defer { early.cancel() }
            let titleStatus = await (movies, series)
            guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return }
            let recoverable = requestingTitles && titleStatus.0 && titleStatus.1
            if request.filter == nil, !request.keyword.isEmpty, recoverable, titlesEmpty || titleFailed {
                if attemptedSupplement {
                    await withTaskCancellationHandler { await early.value } onCancel: { early.cancel() }
                }
                else {
                    early.cancel()
                    await supplement(request, token: token, service: service)
                }
            } else { early.cancel() }
            _ = await people
        } catch {
            guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return }
            if landing {
                if (local[.person]?.people.isEmpty ?? true) {
                    let preview = FilmPeoplePool.shared.preview(feed: request.feed, scope: service)
                    local[.person] = DiscoverSearchGroup(people: FilmPeoplePool.shared.draw(preview, rail: .search(request.feed)))
                }
                failures[.person] = FilmQueryStatus.message(error)
            }
        }
    }

    private func supplement(_ request: DiscoverSearchRequest, token: Int, service: String) async {
        guard token == generation, service == FilmPeoplePool.scope, !Task.isCancelled,
              !attemptedSupplement, blocked.isEmpty else { return }
        let missing = [TMDBCatalog.SearchKind.movie, .tv].filter { (groups[$0]?.count ?? 0) == 0 && supplemental[$0] == nil }
        guard !missing.isEmpty else { return }
        attemptedSupplement = true
        let extra = Set(missing).subtracting(pending)
        pending.formUnion(extra)
        defer { if token == generation { pending.subtract(extra) } }
        guard let hits = try? await TMDBCatalog.alternateTitles(request.keyword),
              token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return }
        for kind in missing where (groups[kind]?.count ?? 0) == 0 {
            let items = hits.filter { request.accepts($0, in: kind) }
            guard !items.isEmpty else { continue }
            let group = DiscoverSearchGroup(items: items, page: 1, totalPages: 1)
            if request.recentLanding { supplemental[kind] = group }
            else { groups[kind] = group }
            failures[kind] = nil
        }
    }

    private func first(_ kind: TMDBCatalog.SearchKind, _ request: DiscoverSearchRequest, token: Int, service: String) async -> Bool {
        guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope, pending.contains(kind) else { return true }
        defer { if token == generation { pending.remove(kind) } }
        do {
            let page = try await TMDBCatalog.search(query: request.keyword, kind: kind, feed: request.feed, filter: request.serverFilter)
            guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return false }
            guard page.page == 1 else { throw URLError(.cannotParseResponse) }
            var result = DiscoverSearchGroup()
            result.merge(page)
            result.restrict(to: kind, request: request)
            groups[kind] = result
            if !result.items.isEmpty { FilmCatalogRecall.shared.remember(result.items, scope: service) }
            return true
        } catch {
            guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return false }
            let recoverable = TMDBCatalog.canRecoverTitleSearch(error)
            if !recoverable { blocked.insert(kind) }
            if supplemental[kind] == nil { failures[kind] = FilmQueryStatus.message(error) }
            return recoverable
        }
    }

    func more(_ kind: TMDBCatalog.SearchKind, request: DiscoverSearchRequest) async {
        let service = scope
        guard current == request, service == FilmPeoplePool.scope, !pending.contains(kind),
              var group = groups[kind], group.hasMore, (1..<500).contains(group.page), !group.loadingMore else { return }
        let token = generation
        group.loadingMore = true; group.failedMore = false; groups[kind] = group
        do {
            let page = try await TMDBCatalog.search(query: request.keyword, kind: kind, page: group.page + 1,
                                                    feed: request.feed, filter: request.serverFilter)
            guard token == generation, !Task.isCancelled, service == FilmPeoplePool.scope else { return }
            guard page.page == group.page + 1 else { throw URLError(.cannotParseResponse) }
            group.merge(page)
            group.restrict(to: kind, request: request)
            groups[kind] = group
        } catch {
            guard token == generation, service == FilmPeoplePool.scope else { return }
            group.loadingMore = false; group.failedMore = true; groups[kind] = group
        }
    }
    func remember(_ keyword: String) {
        guard !LocalCatalogSearchPolicy.keyword(keyword).isEmpty else { return }
        history = LocalCatalogSearchPolicy.remembering(keyword, in: history)
        YingxiaFilmStorage.defaults.set(history, forKey: "discover.search.keywords")
    }
    func clearHistory() { history = []; YingxiaFilmStorage.defaults.removeObject(forKey: "discover.search.keywords") }
    func removeHistory(_ keyword: String) {
        history.removeAll { $0 == keyword }
        YingxiaFilmStorage.defaults.set(history, forKey: "discover.search.keywords")
    }
    func rememberOpened(_ item: FilmSearchRecent) {
        opened = LocalCatalogSearchPolicy.remembering(item, in: opened, by: \.key); saveOpened()
    }
    func clearOpened() { opened = []; saveOpened() }
    func removeOpened(_ item: FilmSearchRecent) { opened.removeAll { $0.key == item.key }; saveOpened() }
    private func saveOpened() { YingxiaFilmStorage.defaults.set(try? JSONEncoder().encode(opened), forKey: openedKey) }
}
#if os(macOS)
/// The Mac's catalog search, a page in the window rather than the iPhone's full-screen sheet: the search field sits in
/// the toolbar, each filter opens in a popover, and results fill grids.
struct DiscoverMacSearchView: View {
    @Environment(\.openRoute) private var openRoute
    @State private var model = DiscoverSearchModel()
    @State private var query = ""
    @State private var searching = true
    @State private var feed: TMDBCatalog.SearchFeed = .popular
    @State private var filter: TMDBCatalog.Filter?
    @State private var filterSection: DiscoverFilterSection?
    @State private var expanded: Set<TMDBCatalog.SearchKind> = []
    @State private var revision = 0
    private var keyword: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var request: DiscoverSearchRequest { .init(keyword: keyword, feed: feed, filter: filter, revision: revision) }
    private let sections: [DiscoverFilterSection] = [.type, .genres, .years, .sort, .platform, .language, .region, .keywords]
    private let columns = [GridItem(.adaptive(minimum: 300, maximum: 460), spacing: 14)]
    /// Cards a section shows until See All.
    private let preview = 6

    var body: some View {
        WithPerceptionTracking {
            ScrollView {
                WithPerceptionTracking {
                    VStack(alignment: .leading, spacing: 26) {
                        filters
                        if keyword.isEmpty && filter == nil && !model.history.isEmpty { history }
                        if model.loading && model.groups.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                        ForEach([TMDBCatalog.SearchKind.person, .movie, .tv], id: \.self) { kind in
                            WithPerceptionTracking {
                                if let group = model.groups[kind], group.count > 0 || (filter != nil && group.hasMore) { results(group, kind: kind) }
                            }
                        }
                        if model.isEmpty && !model.loading && !model.failed {
                            EmptyResults(symbol: "magnifyingglass", title: L10n.text("No Results"), message: L10n.text("Try another title or change your filters."),
                                             action: filter == nil ? nil : L10n.text("Reset Filters"), actionSymbol: "xmark") { filter = nil }
                                .accessibilityIdentifier("discover.search.empty")
                        }
                        if model.failed { EmptyResults(symbol: "wifi.exclamationmark", title: L10n.text("Couldn't Load Results"), action: L10n.text("Try Again")) { revision += 1 } }
                    }
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 28)
                }
            }
            .background { WithPerceptionTracking { DiscoverSearchAtmosphere() } }
            .navigationTitle(L10n.text("Search Catalog"))
            .searchable(text: $query, isPresented: $searching, placement: .toolbar, prompt: Text(L10n.text("Search")))
            .onSubmit(of: .search) { model.remember(keyword) }
            .appOnChange(of: query) { _, value in if value.count > 100 { query = String(value.prefix(100)) } }
            .toolbar { WithPerceptionTracking {

                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            WithPerceptionTracking {
                                ForEach(TMDBCatalog.SearchFeed.allCases, id: \.self) { value in
                                    WithPerceptionTracking {
                                        Button { feed = value } label: { if feed == value { Label(value.title, systemImage: "checkmark") } else { Text(value.title) } }
                                    }
                                }
                            }
                        } label: { WithPerceptionTracking { Label(L10n.text("Discover More"), systemImage: "line.3.horizontal.decrease.circle") } }
                            .disabled(filter != nil)
                            .accessibilityIdentifier("discover.search.feed")
                    }

             }}
            .task(id: request) { expanded.removeAll(); await model.load(request) }
        }
    }

    private var filters: some View {
        DiscoverChipFlow(spacing: 8) {
            ForEach(sections, id: \.self) { section in
                WithPerceptionTracking {
                    Button { filterSection = filterSection == section ? nil : section } label: { chip(section.chipTitle(filter), open: filterSection == section) }
                        .buttonStyle(.plain)
                        .popover(isPresented: Binding(get: { filterSection == section }, set: { if !$0, filterSection == section { filterSection = nil } }),
                                 arrowEdge: .bottom) {
                                     WithPerceptionTracking {
                                DiscoverSearchFilters(filter: Binding(get: { filter ?? .init() }, set: { filter = $0 }), section: section).frame(width: 360)
                                     }
                        }
                        .accessibilityIdentifier("discover.filter.section.\(section.rawValue)")
                }
            }
            if filter != nil {
                Button { filter = nil; filterSection = nil } label: {
                    Label(L10n.text("Reset Filters"), systemImage: "xmark").font(.system(size: 13)).padding(.horizontal, 12).frame(height: 30)
                        .contentShape(Capsule())
                }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityIdentifier("discover.search.resetFilters")
            }
        }
    }

    private func chip(_ title: String, open: Bool) -> some View {
        FilterChipLabel(title: title, open: open)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("Recent Searches")).font(.title3.weight(.semibold))
                Spacer()
                Button { model.clearHistory() } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L10n.text("Clear Search History"))
            }
            DiscoverChipFlow(spacing: 8) {
                ForEach(model.history, id: \.self) { text in
                    WithPerceptionTracking {
                        Button { query = text } label: {
                            Text(text).font(.system(size: 13)).padding(.horizontal, 12).frame(height: 28)
                                .background(.primary.opacity(0.07), in: Capsule()).contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private func results(_ group: DiscoverSearchGroup, kind: TMDBCatalog.SearchKind) -> some View {
        let all = expanded.contains(kind) || filter != nil
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(filter == nil ? kind.title : L10n.text("Filtered Results")).font(.title3.weight(.semibold))
                Spacer()
                if kind != .person, filter == nil, group.items.count > preview || group.hasMore {
                    Button(L10n.text(all ? "Show Less" : "See All")) {
                        if all { expanded.remove(kind) } else { expanded.insert(kind) }
                    }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityIdentifier("discover.search.expand.\(kind.rawValue)")
                }
            }
            if kind == .person {
                DiscoverRail(arrowCenter: 41.5) {
                    LazyHStack(alignment: .top, spacing: 18) {
                        WithPerceptionTracking {
                            ForEach(group.people) { person in
                                WithPerceptionTracking {
                                    DiscoverButton { open(person) } label: { DiscoverSearchPersonRow(person: person) }
                                        .buttonStyle(.plain).accessibilityIdentifier("discover.search.person.\(person.id)")
                                }
                            }
                        }
                    }
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    WithPerceptionTracking {
                        ForEach(all ? group.items : Array(group.items.prefix(preview)), id: \.key) { item in
                            WithPerceptionTracking {
                                Button { open(item) } label: { DiscoverSearchRow(item: item) }
                                    .buttonStyle(.plain).accessibilityIdentifier("discover.search.result.\(item.key)")
                            }
                        }
                    }
                }
                if all, group.hasMore {
                    Button { Task { await model.more(kind, request: request) } } label: {
                        Group { if group.loadingMore { ProgressView().controlSize(.small) } else { Text(L10n.text(group.failedMore ? "Try Again" : "Load More")) } }
                            .frame(maxWidth: .infinity).frame(height: 36)
                    }.disabled(group.loadingMore).accessibilityIdentifier("discover.search.more.\(kind.rawValue)")
                }
            }
        }
    }

    private func open(_ item: TMDBCatalog.Item) {
        model.remember(keyword); model.rememberOpened(.title(item))
        openRoute?(Route { AnyView(DiscoverDetailView(item: item)) })
    }
    private func open(_ person: TMDBCatalog.SearchPerson) {
        model.remember(keyword)
        openRoute?(Route { AnyView(DiscoverPersonView(id: person.id, name: person.name, profile: person.profile)) })
    }
}

/// Chips in rows, wrapping when a row is full.
struct DiscoverChipFlow: SwiftUI.Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, point) in rows(bounds.width, subviews).points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing; rowHeight = max(rowHeight, size.height); widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + rowHeight))
    }
}
#endif

extension TMDBCatalog.SearchKind {
    var title: String { L10n.text(self == .movie ? "Movies" : self == .tv ? "Catalog Series" : "People") }
}
extension TMDBCatalog.SearchFeed {
    var title: String { L10n.text(self == .day ? "Trending Today" : self == .week ? "Trending This Week" : "Popular") }
}

#if os(iOS)
import UIKit
/// Do not submit marked text while a Chinese/Japanese IME is still composing.
private struct DiscoverSearchInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    let submit: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.font = .systemFont(ofSize: 17)
        field.textColor = .label
        field.tintColor = .label
        field.placeholder = L10n.text("Search")
        field.text = text
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.accessibilityIdentifier = "discover.search.input"
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
        if coordinator.lastFocus != focused {
            coordinator.lastFocus = focused
            if !focused { field.resignFirstResponder() }
        }
        // User taps start editing. Never reassert first responder during redraws.
    }

    static func dismantleUIView(_ field: UITextField, coordinator: Coordinator) {
        field.delegate = nil
        field.removeTarget(coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.resignFirstResponder()
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: DiscoverSearchInput
        var lastPublished: String
        var lastFocus = false
        var applyingModel = false
        init(_ parent: DiscoverSearchInput) { self.parent = parent; lastPublished = parent.text }
        @objc func changed(_ field: UITextField) {
            guard !applyingModel, field.markedTextRange == nil else { return }
            let committed = String((field.text ?? "").prefix(100))
            lastPublished = committed
            if parent.text != committed { parent.text = committed }
        }
        func textFieldDidChangeSelection(_ field: UITextField) { changed(field) }
        func textFieldDidBeginEditing(_ field: UITextField) { lastFocus = true; if !parent.focused { parent.focused = true } }
        func textFieldDidEndEditing(_ field: UITextField) { changed(field); lastFocus = false; if parent.focused { parent.focused = false } }
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            guard field.markedTextRange == nil else { return false }
            changed(field); field.resignFirstResponder(); parent.submit(lastPublished); return true
        }
    }
}
#else
private struct DiscoverSearchInput: View {
    @Binding var text: String
    @Binding var focused: Bool
    let submit: (String) -> Void
    @FocusState private var hasFocus: Bool
    var body: some View {
        WithPerceptionTracking {
            TextField(L10n.text("Search"), text: $text)
                .font(.system(size: 16)).focused($hasFocus).autocorrectionDisabled().onSubmit { submit(text) }
                .appOnChange(of: focused) { _, value in hasFocus = value }
                .appOnChange(of: hasFocus) { _, value in focused = value }
                .accessibilityIdentifier("discover.search.input")
        }
    }
}
#endif
