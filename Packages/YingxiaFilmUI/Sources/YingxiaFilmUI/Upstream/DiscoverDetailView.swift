import SwiftUI
import Perception
import YingxiaFilmCore
import AVKit

/// Catalog detail uses the same independent, full-bleed paint layer as the home hero.
/// Available actions use Yingxia's source search and system share sheet.
struct DiscoverDetailView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.isLocalPageActive) private var localPageActive
    #endif
    #if os(iOS)
    // A listing has no catalog identity until a real, type-qualified match arrives.
    let item: TMDBCatalog.Item?
    #else
    let item: TMDBCatalog.Item
    #endif
    var openingSeason: Int? = nil
    var initialSource: LocalFilmSourceOption? = nil
    #if os(iOS)
    var direct: FilmSourceContext? = nil
    var rematch: (() -> Void)? = nil
    var listing: FilmDetailListing? = nil
    @State private var requestedSources = false
    @State private var metadataRetry = 0
    private var work: TMDBCatalog.Item? {
        guard let item, item.id > 0 else { return nil }
        return item
    }
    @State private var bridge = FilmPlaybackBridge()
    #endif
    @State private var model = DiscoverDetailModel()
    @State private var seasonNumber: Int?
    @State private var season: TMDBMatch.Season?
    @State private var loadingSeason = false
    @State private var seasonFailed = false
    @State private var onScreen = false
    @State private var overviewShown = false
    @State private var trailerShown = false
    @State private var searchShown = false
    #if os(iOS)
    @State private var panShown = false
    @State private var panSettingsShown = false
    @State private var calendarShown = false
    @State private var detailSectionsPresented = false
    @State private var episodeChoice: FilmEpisodeChoice?
    @State private var progressShown = false
    @State private var receipt: FilmShelfTitle?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.localDockInset) private var dockHeight
    @State private var detailRevision = 0
    @State private var scrollToResources = 0
    @State private var trailerOperation: Task<Void, Never>?
    @State private var trailerFailed = false
    #endif
    @State private var still: DiscoverStill?
    @State private var episode: DiscoverEpisode?
    #if os(tvOS)
    @State private var tvScrolled = false
    @State private var tvOverviewShown = false
    #endif
    private var displayName: String {
        #if os(iOS)
        return details?.name ?? work?.name ?? listing?.name ?? ""
        #else
        return details?.name ?? item.name
        #endif
    }
    private var displayYear: Int? {
        #if os(iOS)
        return details?.year ?? work?.year ?? listing?.year
        #else
        return details?.year ?? item.year
        #endif
    }
    private var displayKind: TMDBMatch.MediaType? {
        #if os(iOS)
        return work?.mediaType ?? listing?.kind
        #else
        return item.mediaType
        #endif
    }
    #if os(iOS)
    private var displayPaint: DiscoverPaint? { model.artwork(for: work?.key) }
    private struct LoadKey: Equatable {
        let work: String?
        let revision: Int
        let retry: Int
        let listingPoster: PosterResource?
        let listingID: String?
    }
    private var loadKey: LoadKey {
        LoadKey(work: work?.key, revision: detailRevision, retry: metadataRetry,
                listingPoster: listing.flatMap { value in
                    value.video.poster.map { PosterResource(url: $0, headers: value.video.posterHeaders) }
                }, listingID: listing?.video.id)
    }
    #endif
    private var details: TMDBMatch.Details? {
        #if os(iOS)
        guard let work, let value = model.details, value.id == work.id, value.mediaType == work.mediaType else { return nil }
        return value
        #else
        return model.details
        #endif
    }
    private var detailOverview: String {
        let value = details?.overview.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        #if os(iOS)
        if !value.isEmpty { return value }
        if let summary = work?.overview, !summary.isEmpty { return summary }
        return listing?.overview ?? ""
        #else
        return value.isEmpty ? item.overview : value
        #endif
    }
    private var dark: Bool {
        #if os(iOS)
        return true
        #else
        return model.paint?.isDark ?? true
        #endif
    }
    private var seasons: [TMDBMatch.SeasonSummary] { details?.seasons.filter { $0.number > 0 } ?? [] }
    private var previewActive: Bool {
        #if os(iOS)
        onScreen && localPageActive && scenePhase == .active && store.playing == nil && store.music.track == nil && !panSettingsShown && !calendarShown && !detailSectionsPresented && !progressShown
        #else
        onScreen && scenePhase == .active
        #endif
    }

    var body: some View {
        WithPerceptionTracking {
            page
            #if os(iOS)
            .modifier(DiscoverHomeSearchPresentation(isPresented: $searchShown))
            .preference(key: FilmDetailChromeKey.self, value: localPageActive && onScreen)
            .overlay(alignment: .bottom) {
                if let receipt {
                    FilmCatalogTicket(title: receipt, caption: "已加入待看 · 我的")
                        .padding(.horizontal, 18).frame(maxWidth: 460)
                        .padding(.bottom, max(12, dockHeight + 12))
                        .allowsHitTesting(false)
                        .transition(reducedMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        .task(id: receipt.id) {
                            do { try await Task.sleep(for: .seconds(2)) } catch { return }
                            if self.receipt == receipt { self.receipt = nil }
                        }
                }
            }
            .animation(reducedMotion ? nil : .easeOut(duration: 0.24), value: receipt?.id)
            .appOnChange(of: localPageActive) { _, active in if !active { receipt = nil } }
            #else
            .modifier(DiscoverSearchPresentation(isPresented: $searchShown))
            #endif
            .onAppear { onScreen = true }
            .onDisappear {
                onScreen = false
                #if os(iOS)
                trailerOperation?.cancel(); trailerOperation = nil; trailerShown = false
                #endif
            }
            #if os(iOS)
            .task(id: loadKey) { [loadKey] in
                guard !Task.isCancelled else { return }
                if let item = work {
                    await model.load(item, fallback: listing?.video, refresh: loadKey.retry > 0 || listing?.refresh == true,
                                     validated: listing?.validated)
                } else {
                    await model.showListing(listing?.video)
                }
            }
            .appOnChange(of: work?.key) { _, _ in
                seasonNumber = nil; season = nil; episodeChoice = nil; bridge.preview = nil
                progressShown = false; calendarShown = false; receipt = nil; panShown = false
                trailerOperation?.cancel(); trailerOperation = nil; trailerShown = false; trailerFailed = false
            }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed).receive(on: DispatchQueue.main)) { _ in
                model = DiscoverDetailModel(); season = nil; seasonNumber = nil; bridge.preview = nil
                episodeChoice = nil; progressShown = false; receipt = nil; detailRevision += 1
                requestedSources = false; panShown = false
            }
            #else
            .task(id: item.key) { await model.load(item) }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in
                model = DiscoverDetailModel(); season = nil; seasonNumber = nil
                let current = model
                Task { await current.load(item) }
            }
            #endif
            .appOnChange(of: details?.id) { _, _ in
                if seasonNumber == nil {
                    seasonNumber = seasons.first { $0.number == openingSeason }?.number ?? seasons.first?.number ?? details?.season?.number
                }
            }
            #if !os(iOS)
            .task(id: seasonNumber) { await loadSeason() }
            #endif
            #if os(iOS)
            .localGlassDialog(isPresented: $panSettingsShown, title: "盘搜设置", maxWidth: 520, maxHeight: 680, layout: .centered) {
                PanSearchSettingsView()
            }
            .localGlassDialog(isPresented: $calendarShown, title: "播出日历", maxWidth: 510, layout: .calendar) {
                WithPerceptionTracking {
                    if let item = work { DiscoverBroadcastCalendarView(item: item, seasons: seasons, details: details) }
                }
            }
            .localGlassDialog(isPresented: $overviewShown, title: "剧情简介", maxWidth: 560, layout: .centered) {
                WithPerceptionTracking {
                    LocalCatalogSynopsisSheet(title: displayName, overview: detailOverview)
                }
            }
            #else
            .sheet(isPresented: $overviewShown) {
                WithPerceptionTracking {
                    NavigationStack {
                        WithPerceptionTracking {
                            ScrollView {
                                WithPerceptionTracking {
                                    VStack(alignment: .leading, spacing: 18) {
                                        Text(details?.name ?? item.name).font(.title2.bold())
                                        #if !os(iOS)
                                        if let tagline = details?.tagline, !tagline.isEmpty { Text(tagline).font(.headline).foregroundStyle(.secondary) }
                                        #endif
                                        Text(detailOverview).font(.body).lineSpacing(5).selectable()
                                    }.padding(24)
                                }
                            }.navigationTitle(L10n.text("Overview"))
                                .toolbar { WithPerceptionTracking {  ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { overviewShown = false } }   }}
                        }
                    }.presentationDetents([.medium, .large]).discoverSheetSize(width: 560, height: 480)
                }
            }
            #endif
            #if os(tvOS)
            // Full-screen pages, as the TV presents things: the iPhone's sheets froze the TV app when they opened.
            .fullScreenCover(item: $episode) { selection in WithPerceptionTracking { tvEpisodeScreen(selection.value) } }
            .fullScreenCover(item: $still) { selection in
                WithPerceptionTracking {
                    ZStack { Color.black; TMDBArtwork(url: selection.url, maxPixels: 2400, fill: false) }.ignoresSafeArea()
                }
            }
            #else
            .sheet(item: $episode) { selection in
                WithPerceptionTracking {
                    NavigationStack {
                        WithPerceptionTracking {
                            ScrollView {
                                WithPerceptionTracking {
                                    VStack(alignment: .leading, spacing: 18) {
                                        PosterImage(url: selection.value.still ?? details?.backdrop).aspectRatio(16.0 / 9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 16))
                                        Text(selection.value.name).font(.title2.bold())
                                        Text(selection.value.overview).lineSpacing(4)
                                        sourceButton
                                    }.padding(20)
                                }
                            }.navigationTitle(selection.value.name)
                                .toolbar { WithPerceptionTracking {  ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { episode = nil } }   }}
                        }
                    }.presentationDetents([.medium, .large]).discoverSheetSize(width: 600, height: 640)
                }
            }
            .sheet(item: $still) { selection in
                WithPerceptionTracking {
                    NavigationStack {
                        WithPerceptionTracking {
                            TMDBArtwork(url: selection.url, maxPixels: 2400, fill: false)
                                .background(.black).ignoresSafeArea(edges: .bottom)
                                .toolbar { WithPerceptionTracking {  ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { still = nil } }   }}
                        }
                    }.preferredColorScheme(.dark).discoverSheetSize(width: 1000, height: 640)
                }
            }
            #endif
            #if os(tvOS)
            // The system player, full screen: the iPhone's sheet with SwiftUI's VideoPlayer froze the TV app.
            .fullScreenCover(isPresented: $trailerShown) {
                WithPerceptionTracking {
                    if let trailer = details?.trailer { DiscoverTVTrailerScreen(trailer: trailer) }
                }
            }
            .fullScreenCover(isPresented: $tvOverviewShown) { WithPerceptionTracking { tvOverviewScreen } }
            #elseif os(macOS)
            .sheet(isPresented: $trailerShown) {
                WithPerceptionTracking {
                    if let trailer = details?.trailer { DiscoverTrailerScreen(trailer: trailer, title: item.name).discoverSheetSize(width: 960, height: 600) }
                }
            }
            #endif
        }
    }

    @ViewBuilder private var page: some View {
        #if os(tvOS)
        tvPage
        #else
        GeometryReader { geometry in
            WithPerceptionTracking {
                let width = geometry.size.width
                let coverHeight = width < 600 ? width * 1.5 : min(760, width * 0.7)
                ZStack(alignment: .top) {
                    #if os(iOS)
                    (displayPaint?.color ?? Color(red: 0.13, green: 0.14, blue: 0.18))
                        .overlay(Color.black.opacity(displayPaint?.isDark == false ? 0.56 : 0.12))
                        .ignoresSafeArea().allowsHitTesting(false)
                    #else
                    DiscoverDetailBackground(model: model, width: width, height: coverHeight,
                                             active: previewActive && !trailerShown && !searchShown && still == nil && !overviewShown)
                    #endif
                    ScrollViewReader { scroll in
                    ScrollView {
                        WithPerceptionTracking {
                            VStack(alignment: .leading, spacing: 14) {
                                WithPerceptionTracking {
                                    #if os(iOS)
                                    mobileIdentity(width: width, height: coverHeight)
                                    #else
                                    identity(width: width)
                                    #endif
                                    if model.failed {
                                        #if os(iOS)
                                        if let reason = model.lastIssue {
                                            Text((details == nil ? "" : "已显示上次资料 · ") + reason)
                                                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18)
                                        }
                                        Button { metadataRetry += 1 } label: {
                                            Label(details == nil ? "重新加载 TMDB 资料" : "更新 TMDB 资料", systemImage: "arrow.clockwise")
                                                .font(.footnote.weight(.medium)).frame(minHeight: 44)
                                        }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal, 18)
                                        if model.missingWork, let listing, listing.automatic {
                                            Button("重新匹配 TMDB", action: listing.retry)
                                                .buttonStyle(.plain).font(.footnote).padding(.horizontal, 18)
                                                .frame(minHeight: 44).accessibilityIdentifier("detail.retryIdentity")
                                        }
                                        #else
                                        Button(L10n.text("Try Again")) { Task { await model.load(item) } }.padding(.horizontal, 20)
                                        #endif
                                    }
                                    #if os(iOS)
                                    if work == nil, let listing, let rematch {
                                        FilmDetailLookupBar(listing: listing, choose: rematch)
                                    }
                                    if let item = work, let details, details.mediaType == .tv,
                                       !seasons.isEmpty || details.season != nil {
                                        FilmSeasonRail(item: item, details: details, revision: model.catalogRevision, bridge: bridge, number: $seasonNumber,
                                                       selected: $episodeChoice, progressShown: $progressShown,
                                                       ready: bridge.ready, trailerBusy: trailerShown,
                                                       trailerFailed: trailerFailed, playTrailer: playTrailer) {
                                            scrollToResources += 1
                                        }.id("\(item.key).\(detailRevision)")
                                    }
                                    resources(width: max(0, width - 36))
                                        .environment(\.filmEpisodeRevision, model.catalogRevision)
                                        .padding(.horizontal, 18)
                                        .id("discover.real.resources")
                                    if panShown, let item = work {
                                        PanSearchView(title: displayName, year: displayYear.map(String.init),
                                                      metadataHint: MediaMetadataHint(id: item.id, mediaType: item.mediaType, season: seasonNumber,
                                                                                     poster: details?.poster ?? item.poster),
                                                      embedded: true, close: { panShown = false }, revealQuery: {
                                                          withAnimation(.easeOut(duration: 0.2)) {
                                                              scroll.scrollTo("discover.pan.query.anchor", anchor: .center)
                                                          }
                                                      })
                                            .padding(.horizontal, 20)
                                    }
                                    #else
                                    if !seasons.isEmpty { episodes }
                                    #endif
                                    if let details {
                                        #if os(iOS)
                                        CatalogDetailSections(details: details) { detailSectionsPresented = $0 }
                                            .id(work?.key)
                                        #else
                                        if !details.cast.isEmpty { people(details.cast, title: L10n.text("Cast")) }
                                        if details.crew.contains(where: { $0.profile != nil }) { people(details.crew, title: L10n.text("Crew")) }
                                        if let studios = details.studios, !studios.isEmpty { studioRail(studios) }
                                        if !details.genres.isEmpty { genreRail(details) }
                                        if let images = details.stills, !images.isEmpty { stillRail(images) }
                                        if details.trailer != nil { trailerCard }
                                        facts(details)
                                        if let recommendations = details.recommendations, !recommendations.isEmpty { related(recommendations) }
                                        Link(destination: details.link) { Label(L10n.text("View on TMDB"), systemImage: "arrow.up.right.square") }
                                            .font(.footnote).frame(maxWidth: .infinity).padding(.vertical, 15)
                                        #endif
                                    }
                                }
                                    #if os(iOS)
                                    if details?.stills?.isEmpty != false, let photos = listing?.chart?.photos, !photos.isEmpty {
                                        stillRail(photos)
                                    }
                                    #endif
                            }.padding(.bottom, 40)
                        }
                    }
                    .scrollIndicators(.hidden)
                    #if !os(iOS)
                    .modifier(DiscoverDetailScroll(model: model))
                    #endif
                    #if os(iOS)
                    .appOnChange(of: scrollToResources) { _, _ in
                        withAnimation(.easeOut(duration: 0.22)) {
                            scroll.scrollTo("discover.real.resources", anchor: UnitPoint(x: 0.5, y: 0.15))
                        }
                    }
                    .appOnChange(of: panShown) { _, shown in
                        if shown { withAnimation { scroll.scrollTo("discover.pan.query.anchor", anchor: .center) } }
                    }
                    #endif
                    }
                }
            }
        }
        .foregroundStyle(dark ? Color.white : Color.black)
        .environment(\.colorScheme, dark ? .dark : .light)
        .ignoresSafeArea(edges: .top)
        .navigationTitle("")
        #if os(macOS)
        .artUnderToolbar()
        #else
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(dark ? .dark : .light, for: .navigationBar)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .tint(.white)
        #endif
        #endif
        #if !os(iOS)
        .toolbar { WithPerceptionTracking {

                ToolbarItemGroup(placement: .primaryAction) {
                    #if !os(iOS)
                    Button { searchShown = true } label: { Image(systemName: "text.magnifyingglass") }
                        .accessibilityLabel(L10n.text("Search Catalog"))
                        .accessibilityIdentifier("discover.detail.search")
                    #endif
                    #if !os(tvOS)
                    ShareLink(item: details?.link ?? URL(string: "https://www.themoviedb.org/\(item.mediaType.rawValue)/\(item.id)")!) {
                        Image(systemName: "square.and.arrow.up")
                    }.accessibilityLabel(L10n.text("Share"))
                    #endif
                }

         }}
        #endif
        #endif
    }

    #if !os(iOS)
    private func identity(width: CGFloat) -> some View {
        VStack(spacing: 16) {
            Color.clear.frame(height: width < 600 ? width * 0.95 : width * 0.25)
            Group {
                if let logo = details?.logo {
                    TMDBArtwork(url: logo, maxPixels: 1000, fill: false)
                        .frame(width: min(width * 0.82, 440), height: 116)
                        .accessibilityLabel(details?.name ?? item.name)
                } else {
                    Text(details?.name ?? item.name).font(.system(size: 38, weight: .semibold))
                        .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                        .frame(minHeight: 70)
                }
            }
            Text(metadata).font(.system(size: 13)).multilineTextAlignment(.center).opacity(0.88)
            HStack(spacing: 12) {
                sourceButton
                if let trailer = details?.trailer, trailer.site == "IMDb" {
                    Button { trailerShown = true } label: {
                        Image(systemName: "play.rectangle").font(.system(size: 21)).frame(width: 54, height: 54)
                            .glassSurface(.regular, in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel(L10n.text("Trailer"))
                        .accessibilityIdentifier("discover.detail.playTrailer")
                }
            }
            overviewButton
            if let rating = details?.rating ?? item.rating {
                HStack(spacing: 5) {
                    TMDBBadge()
                    Text(rating, format: .number.precision(.fractionLength(1))).font(.system(size: 12, design: .rounded))
                    if let votes = details?.voteCount { Text("(\(votes))").font(.system(size: 11, design: .rounded)).opacity(0.6) }
                }
            }
            if model.loading, details == nil { ProgressView().padding(10) }
        }
        .padding(.horizontal, 20).padding(.bottom, 0)
        #if os(macOS)
        .frame(maxWidth: 640)
        #endif
        .frame(maxWidth: .infinity)
    }

    #endif

    @ViewBuilder private var overviewButton: some View {
        #if os(iOS)
        let text = detailOverview
        if text.isEmpty {
            Text("暂无剧情简介。").font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LocalCatalogSynopsisButton(overview: text) { overviewShown = true }
                .accessibilityIdentifier("discover.detail.overview")
        }
        #else
        Button { overviewShown = true } label: {
            Text(details?.overview ?? item.overview).font(.system(size: 12)).lineLimit(3)
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("discover.detail.overview")
        #endif
    }

    #if os(iOS)
    @ViewBuilder private func resources(width: CGFloat) -> some View {
        let hint = work.map { item in
            MediaMetadataHint(id: item.id, mediaType: item.mediaType, season: seasonNumber ?? openingSeason,
                              poster: details?.poster ?? item.poster)
        }
        if let direct {
            // Keep exactly one live resource owner, even while the TMDB id changes.
            direct.resources(width: width, choice: episodeChoice, bridge: bridge, matched: hint)
        } else if initialSource != nil || work != nil || requestedSources {
            // Adding metadata must not replace the original query, line or file.
            let original = listing?.query ?? ""
            let keepSource = (initialSource != nil || requestedSources) && !original.isEmpty
            LocalFilmPosterResources(title: keepSource ? original : displayName,
                                     year: (keepSource ? listing?.year : displayYear).map(String.init),
                                     movie: (keepSource ? listing?.kind : displayKind).map { $0 == .movie }, width: width,
                                     episodeChoice: episodeChoice, initialSource: initialSource,
                                     bridge: bridge, hint: hint)
        } else if let listing, !listing.query.isEmpty {
            Button { requestedSources = true } label: {
                Label("在已启用站点查找片源", systemImage: "magnifyingglass").frame(minHeight: 44)
            }.buttonStyle(.plain).font(.subheadline)
        }
    }

    private var mobileFacts: String {
        let count = details?.episodeCount ?? seasons.reduce(0) { sum, season in
            sum > 100000 ? sum : sum + min(100001, max(0, season.episodeCount))
        }
        let facts = FilmDetailFormat.facts(date: details?.date ?? work?.date, year: displayYear,
                                           minutes: details?.runtime, episodes: displayKind == .tv ? count : nil)
        if details == nil, let note = listing?.video.remarks, !note.isEmpty, note.count <= 36 {
            return [facts, note].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        }
        return facts
    }

    private func mobileIdentity(width: CGFloat, height: CGFloat) -> some View {
        let name = displayName
        let logoHeight = min(width * 0.24, 128)
        let compact = width < 365
        return VStack(spacing: 0) {
            Color.clear.frame(height: max(86, height * 0.845 - logoHeight)).allowsHitTesting(false)
            FilmDetailWordmark(name: name, logo: details?.logo, width: width).id(details?.logo)
            Text(mobileFacts).font(.system(size: 13, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.76).frame(height: 20).padding(.top, 8)
                .accessibilityIdentifier("discover.detail.metadata")
            HStack(spacing: compact ? 7 : 14) {
                FilmDetailTransport(ready: currentPlayable, fallback: displayKind == .tv ? "选集播放" : "选择片源") {
                    if currentPlayable != nil { bridge.send(.resume) } else { scrollToResources += 1 }
                }
                HStack(spacing: compact ? 0 : 6) {
                    if let item = work { FilmWatchButton(item: item, receipt: $receipt) }
                    Button {
                        if bridge.ready == nil { scrollToResources += 1 } else { bridge.send(.favorite) }
                    } label: {
                        Image(systemName: bridge.ready?.saved == true ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(bridge.ready?.saved == true ? Color.pink : Color.white)
                            .frame(width: 44, height: 45).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(bridge.ready?.busy == true)
                    .accessibilityLabel(bridge.ready == nil ? "选择片源后收藏" : bridge.ready?.saved == true ? "取消片源收藏" : "收藏当前片源")
                    .accessibilityIdentifier("discover.detail.sourceFavorite")
                }.padding(.horizontal, compact ? 0 : 3).background(Color.white.opacity(0.16), in: Capsule())
                detailMenu
            }.padding(.top, 15)
            if !detailOverview.isEmpty {
                Button { overviewShown = true } label: {
                    Text("「" + name + "」" + detailOverview)
                        .font(.system(size: 12, weight: .medium)).lineLimit(2).lineSpacing(2)
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.top, 10).accessibilityIdentifier("discover.detail.overview")
            }
            FilmDetailScores(item: work, details: details, chartRating: listing?.chart?.rating).padding(.top, 5)
            if work != nil && model.loading && details == nil { ProgressView().controlSize(.small).padding(.top, 10) }
            if trailerFailed { Text("暂时无法加载预告片").font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 18).frame(width: width)
        .background(alignment: .top) { FilmDetailCover(paint: displayPaint, width: width, height: height) }
    }
    // A season change must never make the large Play button play the last season's file.
    private var currentPlayable: FilmPlayable? {
        guard let ready = bridge.ready else { return nil }
        if displayKind == .tv, let n = seasonNumber ?? openingSeason {
            if let actual = ready.season { guard actual == n else { return nil } }
            else if n != 1 || seasons.count > 1 { return nil }
        }
        return ready
    }
    private var detailMenu: some View {
        Menu {
            WithPerceptionTracking {
                if currentPlayable != nil {
                    Button("从头播放", systemImage: "gobackward") { bridge.send(.restart) }
                        .disabled(bridge.ready?.busy == true)
                }
                Button("选择片源", systemImage: "rectangle.stack") { scrollToResources += 1 }
                if bridge.ready != nil {
                    Button("下载", systemImage: "arrow.down.circle") { bridge.send(.download) }
                        .disabled(bridge.ready?.busy == true)
                }
                if let rematch { Button("更换 TMDB 匹配", systemImage: "magnifyingglass", action: rematch) }
                if details?.playableTrailer != nil {
                    Button("预告片", systemImage: "play.rectangle", action: playTrailer).disabled(trailerShown)
                }
                if work?.mediaType == .tv {
                    Button("播出日历", systemImage: "calendar") { calendarShown = true }
                    if !seasons.isEmpty || details?.season != nil {
                        Button("追剧进度", systemImage: "checklist") { progressShown = true }
                    }
                }
                if let item = work {
                    Button("刷新 TMDB 资料", systemImage: "arrow.clockwise") { metadataRetry += 1 }
                        .disabled(model.loading)
                    Button(panShown ? "关闭盘搜" : "盘搜", systemImage: "cloud") { panShown.toggle() }
                        .accessibilityIdentifier("discover.panSearch")
                    Button("盘搜设置", systemImage: "slider.horizontal.3") { panSettingsShown = true }
                        .accessibilityIdentifier("discover.panSettings")
                    ShareLink(item: details?.link ?? URL(string: "https://www.themoviedb.org/\(item.mediaType.rawValue)/\(item.id)")!) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold))
                .frame(width: 45, height: 45).background(Color.white.opacity(0.16), in: Circle())
        }.accessibilityLabel("更多").accessibilityIdentifier("discover.detail.more")
    }
    #endif

    private var metadata: String {
        #if os(iOS)
        return mobileFacts
        #else
        var values = [details?.date ?? item.year.map(String.init) ?? ""]
        if let details {
            values += [countries(details), details.genres.prefix(2).joined(separator: " / ")]
            if let runtime = details.runtime, runtime > 0 { values.append("\(Int(runtime)) " + L10n.text("min")) }
        } else { values.append(item.genreNames) }
        return values.filter { !$0.isEmpty }.joined(separator: " · ")
        #endif
    }

    private var sourceButton: some View {
        Button {
            episode = nil
            if store.subscription == nil { store.section = .settings }
            #if os(iOS)
            if store.subscription != nil { scrollToResources += 1 }
            #else
            if store.subscription != nil { store.searchVideos(item.name) }
            #endif
        } label: {
            Label(L10n.text(store.subscription == nil ? "Add Subscription" : "Search Sources"), systemImage: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 54)
                .foregroundStyle(dark ? Color.black : Color.white)
                .background(dark ? Color.white : Color.black, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("discover.findSources")
    }

    private var episodes: some View {
        VStack(alignment: .leading, spacing: 14) {
            Menu {
                WithPerceptionTracking {
                    ForEach(seasons, id: \.number) { value in
                        WithPerceptionTracking {
                            Button { seasonNumber = value.number } label: {
                                if seasonNumber == value.number { Label(value.name, systemImage: "checkmark") } else { Text(value.name) }
                            }
                        }
                    }
                }
            } label: {
                WithPerceptionTracking {
                    HStack(spacing: 10) {
                        Text(seasons.first { $0.number == seasonNumber }?.name ?? L10n.text("Seasons"))
                        Image(systemName: "chevron.down").font(.system(size: 16, weight: .medium))
                    }.font(.system(size: 22, weight: .semibold)).padding(.horizontal, 20)
                }
            }.buttonStyle(.plain).accessibilityIdentifier("discover.detail.season")
            if loadingSeason { ProgressView().frame(maxWidth: .infinity).frame(height: 120) }
            else if seasonFailed { Button(L10n.text("Try Again")) { Task { await loadSeason() } }.padding(.horizontal, 20) }
            else if let season {
                DiscoverRail(arrowCenter: 73) {
                    LazyHStack(alignment: .top, spacing: 13) {
                        WithPerceptionTracking {
                            ForEach(season.episodes, id: \.number) { value in
                                WithPerceptionTracking {
                                    DiscoverButton { episode = DiscoverEpisode(value: value) } label: {
                                        VStack(alignment: .leading, spacing: 7) {
                                            PosterImage(url: value.still ?? details?.backdrop).frame(width: 260, height: 146.25)
                                                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                                .overlay(alignment: .bottomTrailing) {
                                                    WithPerceptionTracking {
                                                        if let runtime = value.runtime { Text("\(Int(runtime)) " + L10n.text("min")).font(.caption2).padding(5).background(.black.opacity(0.55), in: Capsule()).padding(8).foregroundStyle(.white) }
                                                    }
                                                }
                                            Text("\(value.number). \(value.name)").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                            Text(value.overview).font(.system(size: 12)).lineLimit(2).opacity(0.65)
                                        }.frame(width: 260, alignment: .leading)
                                    }.buttonStyle(.plain).accessibilityIdentifier("discover.detail.episode.\(value.number)")
                                }
                            }
                        }
                    }.padding(.horizontal, 20)
                }
            }
        }
    }

    private func people(_ people: [TMDBMatch.Person], title: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(title)
            DiscoverRail(arrowCenter: 41.5) {
                LazyHStack(alignment: .top, spacing: 13) {
                    WithPerceptionTracking {
                        ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                            WithPerceptionTracking {
                                if let id = person.id, id > 0 {
                                    RouteLink { WithPerceptionTracking { DiscoverPersonView(id: id, name: person.name, profile: person.profile) } } label: { WithPerceptionTracking { personCard(person) } }
                                        .buttonStyle(.plain).accessibilityIdentifier("discover.detail.person.\(id)")
                                        .accessibilityLabel("查看\(person.name)的作品")
                                } else { personCard(person) }
                            }
                        }
                    }
                }.padding(.horizontal, 20)
            }
        }
    }

    private func personCard(_ person: TMDBMatch.Person) -> some View {
        VStack(spacing: 7) {
            PosterImage(url: person.profile, symbol: "person.fill").frame(width: 83, height: 83).clipShape(Circle())
            VStack(spacing: 2) {
                Text(person.name).font(.system(size: 13)).lineLimit(1)
                if let role = person.role { Text(role).font(.system(size: 11)).lineLimit(1).opacity(0.55) }
            }
        }.frame(width: 99).contentShape(Rectangle())
    }

    private func studioRail(_ studios: [TMDBMatch.Studio]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L10n.text("Studios & Networks"))
            DiscoverRail {
                HStack(spacing: 13) {
                    ForEach(Array(studios.enumerated()), id: \.offset) { _, studio in
                        WithPerceptionTracking {
                            if let id = studio.id {
                                RouteLink { WithPerceptionTracking { DiscoverBrowseView(title: studio.name, filter: .studio(id, type: studio.kind == "network" ? .tv : .movie), logo: studio.logo) } } label: { WithPerceptionTracking { studioCard(studio) } }
                                    .buttonStyle(.plain).accessibilityIdentifier("discover.detail.studio.\(id)")
                            } else { studioCard(studio) }
                        }
                    }
                }.padding(.horizontal, 20)
            }
        }
    }

    private func studioCard(_ studio: TMDBMatch.Studio) -> some View {
        VStack(spacing: 10) {
            AsyncImage(url: studio.logo) { phase in
                WithPerceptionTracking {
                    if let image = phase.image { image.resizable().scaledToFit() } else { Image(systemName: "film.stack") }
                }
            }.frame(width: 100, height: 44)
            Text(studio.name).font(.system(size: 11)).lineLimit(1)
        }.padding(15).frame(width: 145).background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func genreRail(_ details: TMDBMatch.Details) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L10n.text("Genres"))
            DiscoverRail {
                HStack(spacing: 10) {
                    if let genres = details.genreItems, !genres.isEmpty {
                        ForEach(genres) { genre in
                            WithPerceptionTracking {
                                RouteLink { WithPerceptionTracking { DiscoverBrowseView(title: genre.name, filter: .genre(genre.id, type: details.mediaType)) } } label: { WithPerceptionTracking { genreChip(genre.name) } }
                                    .buttonStyle(.plain).accessibilityIdentifier("discover.detail.genre.\(genre.id)")
                            }
                        }
                    } else {
                        ForEach(details.genres, id: \.self) { perceptionArgument0 in WithPerceptionTracking { genreChip(perceptionArgument0) } }
                    }
                }.padding(.horizontal, 20)
            }
        }
    }
    private func genreChip(_ name: String) -> some View {
        Text(name).font(.system(size: 14, weight: .medium)).padding(.horizontal, 20).padding(.vertical, 12)
            .background(.primary.opacity(0.08), in: Capsule())
    }

    private func stillRail(_ images: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L10n.text("Stills"))
            DiscoverRail(arrowCenter: 73) {
                LazyHStack(spacing: 13) {
                    WithPerceptionTracking {
                        ForEach(images, id: \.self) { url in
                            WithPerceptionTracking {
                                DiscoverButton { still = DiscoverStill(url: url) } label: {
                                    PosterImage(url: url).frame(width: 260, height: 146.25).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                }.buttonStyle(.plain).accessibilityIdentifier("discover.detail.still")
                            }
                        }
                    }
                }.padding(.horizontal, 20)
            }
        }
    }

    private var trailerBackdrop: URL? {
        #if os(iOS)
        return details?.backdrop ?? work?.backdrop
        #else
        return details?.backdrop ?? item.backdrop
        #endif
    }
    private var trailerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L10n.text("Trailer"))
            Button {
                #if os(iOS)
                playTrailer()
                #else
                trailerShown = true
                #endif
            } label: {
                PosterImage(url: trailerBackdrop).frame(height: 210)
                    .overlay { WithPerceptionTracking { Image(systemName: "play.fill").font(.system(size: 28)).frame(width: 64, height: 64).glassSurface(.regular, in: Circle()) } }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }.buttonStyle(.plain).padding(.horizontal, 20).accessibilityIdentifier("discover.detail.trailer")
            #if os(iOS)
            if trailerShown {
                HStack {
                    ProgressView(); Text("正在加载预告片…").font(.subheadline)
                    Spacer()
                    Button("取消") { trailerOperation?.cancel(); trailerOperation = nil; trailerShown = false }
                        .frame(minHeight: 44)
                }.padding(.horizontal, 20)
            }
            if trailerFailed {
                HStack {
                    Text(L10n.text("Trailer Unavailable")).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.text("Try Again")) { playTrailer() }.frame(minHeight: 44)
                }.padding(.horizontal, 20)
            }
            #endif
        }
    }

    #if os(iOS)
    private func playTrailer() {
        guard localPageActive, onScreen, !trailerShown, let trailer = details?.playableTrailer else { return }
        let token = store.beginFilmPlayback()
        trailerOperation?.cancel(); trailerFailed = false; trailerShown = true
        let title = displayName
        trailerOperation = Task {
            let stream = await DiscoverTrailerResolver.shared.resolve(trailer)
            guard !Task.isCancelled else { return }
            trailerShown = false; trailerOperation = nil
            guard onScreen, localPageActive, scenePhase == .active, store.acceptsFilmPlayback(token) else { return }
            guard let stream else { trailerFailed = true; return }
            // The root owns the only full-screen player and its shared session. A trailer has no
            // history context; stopping PiP presentation lets that same root show the new channel.
            store.playing = Channel(name: title + " · " + L10n.text("Trailer"), url: stream.url, headers: stream.headers)
            PictureInPicture.shared.stop()
        }
    }
    #endif

    private func facts(_ details: TMDBMatch.Details) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L10n.text("Information"))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 18) {
                WithPerceptionTracking {
                    fact(L10n.text("Original Title"), details.originalName)
                    fact(L10n.text("Release Date"), details.date ?? "—")
                    fact(L10n.text("Country / Region"), countries(details))
                    fact(L10n.text("Status"), details.status.map { L10n.text($0) } ?? "—")
                    if !details.crew.isEmpty { fact(L10n.text("Crew"), details.crew.map(\.name).joined(separator: " / ")) }
                }
            }.padding(18).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20)).padding(.horizontal, 20)
        }
    }
    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11)).opacity(0.55)
            Text(value).font(.system(size: 14)).lineLimit(3)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func related(_ items: [TMDBMatch.Candidate]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L10n.text("You May Like"))
            DiscoverRail(arrowCenter: 87) {
                LazyHStack(alignment: .top, spacing: 13) {
                    WithPerceptionTracking {
                        ForEach(items, id: \.key) { candidate in
                            WithPerceptionTracking {
                                RouteLink { WithPerceptionTracking { DiscoverDetailView(item: candidate.catalogItem) } } label: { WithPerceptionTracking { DiscoverTile(item: candidate.catalogItem).frame(width: 116) } }.tmdbCardButton()
                            }
                        }
                    }
                }.padding(.horizontal, 20)
            }
        }
    }
    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 19, weight: .semibold)).padding(.horizontal, 20)
    }
    private func countries(_ details: TMDBMatch.Details) -> String {
        let locale = Locale(identifier: TMDBMatch.language)
        return details.countries.map { locale.localizedString(forRegionCode: $0) ?? $0 }.joined(separator: " / ")
    }
    private func loadSeason() async {
        #if os(iOS)
        guard let item = work else { return }
        #endif
        guard let number = seasonNumber else { return }
        loadingSeason = true; seasonFailed = false; season = nil
        defer { if !Task.isCancelled { loadingSeason = false } }
        do {
            let value = try await TMDBMatch.details(item.mediaType, id: item.id, season: number)
            if !Task.isCancelled { season = value.season }
        } catch { if !Task.isCancelled { seasonFailed = true } }
    }
}

@MainActor @Perceptible private final class DiscoverDetailModel {
    var details: TMDBMatch.Details?
    private(set) var catalogRevision = 0
    var paint: DiscoverPaint?
    var loading = true
    var failed = false
    var scrollY: CGFloat = 0
    private var generation = 0
    private var displayedKey: String?
    private var displayedScope = ""
    var lastIssue: String?
    var missingWork = false
    private var paintedURL: URL?
    private var listingImage: DiscoverPaint?
    private var listingResource: PosterResource?

    func artwork(for key: String?) -> DiscoverPaint? {
        // Never briefly display the previous TMDB work during rematching.
        if let key, key == displayedKey, let paint { return paint }
        return listingImage
    }

    // A provider's headers are only valid for its original image, never a TMDB CDN.
    private func loadListingArtwork(_ video: Video?, generation token: Int) async {
        guard generation == token, !Task.isCancelled else { return }
        guard let video, let url = video.poster else {
            listingResource = nil; listingImage = nil; return
        }
        let source = PosterResource(url: url, headers: video.posterHeaders)
        if listingResource != source { listingResource = source; listingImage = nil }
        guard listingImage == nil, paint == nil else { return }
        let image = await DiscoverPainter.shared.paint(url, headers: source.headers)
        guard generation == token, !Task.isCancelled, listingResource == source, paint == nil else { return }
        listingImage = image
    }

    // Fetch the catalog cover in parallel, even if details never arrive. A late
    // list image cannot replace a successfully upgraded title-specific poster.
    private func loadArtwork(_ candidates: [URL?], generation token: Int, upgrade: Bool) async {
        var visited = Set<URL>()
        for case let url? in candidates where visited.insert(url).inserted {
            guard generation == token, !Task.isCancelled, upgrade || paint == nil else { return }
            if paintedURL == url { return }
            guard let next = await DiscoverPainter.shared.poster(url) else { continue }
            guard generation == token, !Task.isCancelled, upgrade || paint == nil else { return }
            paint = next; paintedURL = url
            return
        }
    }

    func showListing(_ video: Video?) async {
        generation += 1
        let token = generation
        displayedKey = nil; details = nil; paint = nil; paintedURL = nil
        loading = false; failed = false; missingWork = false; lastIssue = nil
        await loadListingArtwork(video, generation: token)
    }

    func load(_ item: TMDBCatalog.Item, fallback: Video? = nil, refresh: Bool = false,
              validated: ((TMDBCatalog.Item) async -> Void)? = nil) async {
        generation += 1
        let token = generation
        let service = TMDBServiceSettings.identity, language = TMDBMatch.language
        let scope = service + "|" + language
        if displayedKey != item.key || displayedScope != scope {
            displayedScope = scope
            displayedKey = item.key; paint = nil; paintedURL = nil
            details = FilmCatalogRecall.shared.recentDetails(item, scope: scope)
        }
        loading = true; failed = false; missingWork = false; lastIssue = nil
        defer { if token == generation { loading = false } }
        async let initial: Void = loadArtwork([item.poster, item.backdrop], generation: token, upgrade: false)
        async let original: Void = loadListingArtwork(fallback, generation: token)
        do {
            if details == nil, let saved = await TMDBMatch.savedDetails(item.mediaType, id: item.id) {
                guard token == generation, !Task.isCancelled, scope == FilmPeoplePool.scope else { return }
                details = saved
            }
            guard token == generation, !Task.isCancelled, scope == FilmPeoplePool.scope else { return }
            let transport = scope.hasPrefix("builtin|") ? FilmCatalogRace.session : URLSession.shared
            let value = try await TMDBMatch.details(item.mediaType, id: item.id, season: nil, language: language,
                                                    session: transport, refresh: refresh, expectedService: service)
            guard token == generation, !Task.isCancelled else { return }
            guard scope == FilmPeoplePool.scope else { return }
            guard value.id == item.id, value.mediaType == item.mediaType else { throw URLError(.badServerResponse) }
            FilmCatalogRecall.shared.remember(value, for: item, scope: scope)
            details = value; catalogRevision += 1; loading = false
            await validated?(item)
            guard token == generation, !Task.isCancelled, scope == FilmPeoplePool.scope else { return }
            let alternatives: [URL?] = [value.heroPoster, value.poster, item.poster,
                                        value.posters?.first, value.backdrop, item.backdrop, value.stills?.first]
            await loadArtwork(alternatives, generation: token, upgrade: true)
        } catch {
            guard token == generation, !Task.isCancelled, scope == FilmPeoplePool.scope else { return }
            if let failure = error as? TMDBMatch.Failure, failure.code == "http" {
                missingWork = ["HTTP 404", "HTTP 405"].contains(failure.message)
            }
            lastIssue = "详情更新失败：\(FilmQueryStatus.message(error))"
            failed = true; loading = false
        }
        _ = await (initial, original)
    }
}

private struct DiscoverDetailBackground: View {
    let model: DiscoverDetailModel
    let width: CGFloat
    let height: CGFloat
    let active: Bool
    var body: some View {
        WithPerceptionTracking {
            DiscoverBackdrop(paint: model.paint, width: width, heroHeight: height, scrollY: model.scrollY,
                             trailer: model.details?.trailer, playsTrailer: active && model.scrollY < height * 0.35)
        }
    }
}
private struct DiscoverDetailScroll: ViewModifier {
    let model: DiscoverDetailModel
    @ViewBuilder func body(content: Content) -> some View {
        WithPerceptionTracking {
            if #available(iOS 18, macOS 15, tvOS 18, *) {
                content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, value in model.scrollY = value }
            } else { content }
        }
    }
}
private struct DiscoverStill: Identifiable { let url: URL; var id: URL { url } }
private struct DiscoverEpisode: Identifiable { let value: TMDBMatch.EpisodeInfo; var id: Int { value.number } }

private struct DiscoverTrailerScreen: View {
    @Environment(\.dismiss) private var dismiss
    let trailer: TMDBMatch.Trailer
    let title: String
    @State private var player = AVPlayer()
    @State private var failed = false
    var body: some View {
        WithPerceptionTracking {
            NavigationStack {
                WithPerceptionTracking {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VideoPlayer(player: player)
                        if failed { Text(L10n.text("Trailer Unavailable")).foregroundStyle(.white) }
                    }.navigationTitle(title)
                        .toolbar { WithPerceptionTracking {  ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { dismiss() } }   }}
                }
            }.preferredColorScheme(.dark)
                .task {
                    guard let stream = await DiscoverTrailerResolver.shared.resolve(trailer), !Task.isCancelled else { failed = true; return }
                    let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
                    player.replaceCurrentItem(with: AVPlayerItem(asset: asset)); player.play()
                }
                .onDisappear { player.pause(); player.replaceCurrentItem(with: nil) }
        }
    }
}


struct DiscoverSearchPresentation: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(\.openRoute) private var openRoute
    @Environment(Store.self) private var store
    func body(content: Content) -> some View {
        WithPerceptionTracking {
            #if os(iOS)
            // Store handed in: the iPad app on a Mac presents a full-screen cover without the presenter's environment objects.
            content.fullScreenCover(isPresented: $isPresented) { WithPerceptionTracking { DiscoverSearchView().environment(store) } }
                // Search Sources on a detail page opened from here switches to the Search tab, which is behind this
                // full-screen sheet: close it so the source results show instead of the catalog search.
                .appOnChange(of: store.section) { if isPresented { isPresented = false } }
            #else
            // A page of its own (Back returns), rather than the iPhone's full-screen sheet: on the Mac with the toolbar's
            // search field, on the TV laid out for the remote.
            content.appOnChange(of: isPresented) { _, shown in
                guard shown else { return }
                isPresented = false
                #if os(macOS)
                openRoute?(Route { AnyView(DiscoverMacSearchView()) })
                #else
                openRoute?(Route { AnyView(DiscoverTVSearchView()) })
                #endif
            }
            #endif
        }
    }
}

extension View {
    /// Artwork that runs under the bars. On the Mac it is laid out beside the sidebar: the split view's detail reports
    /// the sidebar's width as a leading inset, so ignoring every edge stretched the art under the sidebar. On macOS 26
    /// a mirrored, blurred copy fills the space under the floating sidebar instead, so the page has no hard edge there.
    @ViewBuilder func discoverFullBleed() -> some View {
        #if os(macOS)
        if #available(macOS 26, *) {
            backgroundExtensionEffect().ignoresSafeArea(edges: .top)
        } else {
            ignoresSafeArea(edges: .top)
        }
        #else
        ignoresSafeArea()
        #endif
    }

    /// A sheet's size on the Mac, where a sheet otherwise shrinks to its content's smallest size.
    func discoverSheetSize(width: CGFloat, height: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: width * 0.8, idealWidth: width, minHeight: height * 0.8, idealHeight: height)
        #else
        self
        #endif
    }
}

#if os(tvOS)
/// The detail page on the TV, laid out like Rex: the backdrop fills the screen with the logo, actions and summary at
/// its foot; below it, rows sized for the remote. Scrolling frosts the backdrop.
extension DiscoverDetailView {
    private static let tvGutter: CGFloat = 96

    var tvPage: some View {
        ScrollView {
            WithPerceptionTracking {
                LazyVStack(alignment: .leading, spacing: 60) {
                    WithPerceptionTracking {
                        tvHero
                        if model.failed {
                            Button(L10n.text("Try Again")) { Task { await model.load(item) } }.padding(.horizontal, Self.tvGutter)
                        }
                        if !seasons.isEmpty { tvEpisodes }
                        if let details {
                            if !details.cast.isEmpty { tvPeople(details.cast, title: L10n.text("Cast")) }
                            if details.crew.contains(where: { $0.profile != nil }) { tvPeople(details.crew, title: L10n.text("Crew")) }
                            if !details.genres.isEmpty { tvGenres(details) }
                            if let images = details.stills, !images.isEmpty { tvStills(images) }
                            if let recommendations = details.recommendations, !recommendations.isEmpty { tvRelated(recommendations) }
                        }
                    }
                }.padding(.bottom, 90)
            }
        }
        .appScrollClipDisabled()
        // Only crossing the hero's edge matters. A per-frame offset re-rendered the page on every scroll step, and a
        // sheet's presentation fed back into it until the watchdog killed the app.
        .modifier(DiscoverTVScrolled(scrolled: $tvScrolled))
        .background { WithPerceptionTracking { tvBackdrop } }
        .ignoresSafeArea()
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var tvPlaysTrailer: Bool {
        onScreen && scenePhase == .active && !tvScrolled && !trailerShown && !searchShown && !tvOverviewShown && episode == nil && still == nil
    }

    private var tvBackdrop: some View {
        ZStack {
            Color.black
            if let url = details?.backdrop ?? item.backdrop { TMDBArtwork(url: url, maxPixels: 2400) }
            // The trailer plays behind the title, as in Rex, until the page scrolls or something covers it.
            if let trailer = details?.trailer, tvPlaysTrailer { DiscoverTrailer(trailer: trailer) }
            LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.regularMaterial).opacity(tvScrolled ? 1 : 0)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: tvScrolled)
    }

    private var tvHero: some View {
        VStack(alignment: .leading, spacing: 34) {
            Group {
                if let logo = details?.logo {
                    TMDBArtwork(url: logo, maxPixels: 1400, fill: false)
                        .frame(width: 600, height: 240, alignment: .bottomLeading)
                        .accessibilityLabel(details?.name ?? item.name)
                } else {
                    Text(details?.name ?? item.name).font(.system(size: 76, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
                        .frame(maxWidth: 1000, alignment: .bottomLeading)
                }
            }.shadow(color: .black.opacity(0.4), radius: 12)
            HStack(alignment: .top, spacing: 56) {
                VStack(alignment: .leading, spacing: 14) {
                    Button { tvFindSources() } label: {
                        Label(L10n.text(store.subscription == nil ? "Add Subscription" : "Search Sources"), systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DiscoverTVActionStyle(height: 82, font: 30))
                    .accessibilityIdentifier("discover.findSources")
                    HStack(spacing: 7) {
                        if details?.trailer != nil {
                            tvIconButton("play.rectangle", "Trailer", "discover.detail.playTrailer") { trailerShown = true }
                        }
                        tvIconButton("text.alignleft", "Overview", "discover.detail.overview") { tvOverviewShown = true }
                        tvIconButton("text.magnifyingglass", "Search Catalog", "discover.detail.search") { searchShown = true }
                    }
                }.frame(width: 368).focusSection()
                VStack(alignment: .leading, spacing: 14) {
                    Text(details?.overview ?? item.overview).font(.system(size: 28)).lineLimit(2).lineSpacing(4)
                    Text(metadata).font(.system(size: 26)).opacity(0.65).lineLimit(1)
                    if let rating = details?.rating ?? item.rating {
                        HStack(spacing: 10) {
                            TMDBBadge()
                            Text(rating, format: .number.precision(.fractionLength(1))).font(.system(size: 26, design: .rounded))
                            if let votes = details?.voteCount { Text("(\(votes))").font(.system(size: 22, design: .rounded)).opacity(0.6) }
                        }
                    }
                    if model.loading, details == nil { ProgressView() }
                }.frame(maxWidth: 1150, alignment: .leading)
            }
        }
        .padding(.horizontal, Self.tvGutter)
        .frame(maxWidth: .infinity, minHeight: 950, alignment: .bottomLeading)
    }

    private func tvIconButton(_ symbol: String, _ label: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(maxWidth: .infinity) }
            .buttonStyle(DiscoverTVActionStyle(height: 75, font: 30, corner: 24))
            .accessibilityLabel(L10n.text(label))
            .accessibilityIdentifier(identifier)
    }

    /// The whole overview, over the dimmed backdrop: the hero shows only two lines of it.
    private var tvOverviewScreen: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black
            if let url = details?.backdrop ?? item.backdrop { TMDBArtwork(url: url, maxPixels: 2400).opacity(0.35) }
            LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.3)], startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 24) {
                Text(details?.name ?? item.name).font(.system(size: 56, weight: .bold)).lineLimit(2)
                if let tagline = details?.tagline, !tagline.isEmpty { Text(tagline).font(.system(size: 30, weight: .medium)).opacity(0.7) }
                Text(details?.overview ?? item.overview).font(.system(size: 30)).lineSpacing(6).lineLimit(14)
                Text(metadata).font(.system(size: 26)).opacity(0.6)
            }
            .frame(maxWidth: 1300, alignment: .leading)
            .padding(Self.tvGutter)
            // Something must hold focus for Menu to close the page.
            .focusable()
        }
        .ignoresSafeArea().foregroundStyle(.white).preferredColorScheme(.dark)
    }

    private func tvFindSources() {
        episode = nil
        if store.subscription == nil { store.section = .settings } else { store.searchVideos(item.name) }
    }

    func tvEpisodeScreen(_ value: TMDBMatch.EpisodeInfo) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.black
            PosterImage(url: value.still ?? details?.backdrop).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.92), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 24) {
                Text("\(value.number). \(value.name)").font(.system(size: 56, weight: .bold)).lineLimit(2)
                if !value.overview.isEmpty {
                    Text(value.overview).font(.system(size: 28)).lineSpacing(4).lineLimit(4).opacity(0.8)
                        .frame(maxWidth: 1300, alignment: .leading)
                }
                Button { tvFindSources() } label: {
                    Label(L10n.text(store.subscription == nil ? "Add Subscription" : "Search Sources"), systemImage: "magnifyingglass")
                        .frame(width: 380)
                }
                .buttonStyle(DiscoverTVActionStyle(height: 86, font: 30))
                .accessibilityIdentifier("discover.episode.findSources")
            }.padding(Self.tvGutter)
        }
        .ignoresSafeArea().foregroundStyle(.white).preferredColorScheme(.dark)
    }

    private func tvRow(_ title: String?, spacing: CGFloat = 40, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).font(.system(size: 34, weight: .medium)).opacity(0.6).padding(.horizontal, DiscoverLayout.gutter) }
            ScrollView(.horizontal) {
                WithPerceptionTracking {
                    LazyHStack(alignment: .top, spacing: spacing) { WithPerceptionTracking { content() } }
                        .padding(.horizontal, DiscoverLayout.gutter).padding(.vertical, 24)
                }
            }.appScrollClipDisabled()
        }.focusSection()
    }

    private var tvEpisodes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Menu {
                WithPerceptionTracking {
                    ForEach(seasons, id: \.number) { value in
                        WithPerceptionTracking {
                            Button { seasonNumber = value.number } label: {
                                if seasonNumber == value.number { Label(value.name, systemImage: "checkmark") } else { Text(value.name) }
                            }
                        }
                    }
                }
            } label: {
                WithPerceptionTracking {
                    Label(seasons.first { $0.number == seasonNumber }?.name ?? L10n.text("Seasons"), systemImage: "chevron.down")
                }
            }
            .menuStyle(.button).buttonStyle(DiscoverTVChipStyle(active: false))
            .padding(.horizontal, DiscoverLayout.gutter)
            .accessibilityIdentifier("discover.detail.season")
            if loadingSeason { ProgressView().frame(maxWidth: .infinity).frame(height: 300) }
            else if seasonFailed { Button(L10n.text("Try Again")) { Task { await loadSeason() } }.padding(.horizontal, DiscoverLayout.gutter) }
            else if let season {
                tvRow(nil) {
                    ForEach(season.episodes, id: \.number) { value in
                        WithPerceptionTracking {
                            Button { episode = DiscoverEpisode(value: value) } label: {
                                tvLandscape(value.still ?? details?.backdrop, width: 420,
                                            badge: value.runtime.map { "\(Int($0)) " + L10n.text("min") }) {
                                                WithPerceptionTracking {
                                        Text("\(value.number). \(value.name)").font(.system(size: 26, weight: .semibold)).lineLimit(1)
                                        Text(value.overview).font(.system(size: 22)).lineLimit(2).opacity(0.6)
                                                }
                                }
                            }
                            .cardButton(.roundedRectangle(radius: 16))
                            .accessibilityIdentifier("discover.detail.episode.\(value.number)")
                        }
                    }
                }
            }
        }
    }

    /// A landscape image over left-aligned captions; only the image lifts with focus.
    private func tvLandscape(_ url: URL?, width: CGFloat, badge: String? = nil, @ViewBuilder captions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PosterImage(url: url).frame(width: width, height: width * 9 / 16)
                .posterClip(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .coverOverlay(alignment: .bottomTrailing) {
                    WithPerceptionTracking {
                        if let badge {
                            Text(badge).font(.system(size: 20, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(.black.opacity(0.6), in: Capsule()).padding(12)
                        }
                    }
                }
            VStack(alignment: .leading, spacing: 4) { captions() }.padding(.horizontal, 4).cardCaption()
        }.frame(width: width, alignment: .leading)
    }

    private func tvPeople(_ people: [TMDBMatch.Person], title: String) -> some View {
        tvRow(title, spacing: 36) {
            ForEach(Array(people.enumerated()), id: \.offset) { _, person in
                WithPerceptionTracking {
                    if let id = person.id {
                        RouteLink { WithPerceptionTracking { DiscoverPersonView(id: id, name: person.name, profile: person.profile) } } label: { WithPerceptionTracking { tvPerson(person) } }
                            .cardButton(.circle)
                            .accessibilityIdentifier("discover.detail.person.\(id)")
                    } else { tvPerson(person) }
                }
            }
        }
    }

    private func tvPerson(_ person: TMDBMatch.Person) -> some View {
        VStack(spacing: 12) {
            PosterImage(url: person.profile, symbol: "person.fill").frame(width: 190, height: 190).posterClip(Circle())
            VStack(spacing: 4) {
                Text(person.name).font(.system(size: 26)).lineLimit(1)
                if let role = person.role { Text(role).font(.system(size: 22)).lineLimit(1).opacity(0.55) }
            }.cardCaption()
        }.frame(width: 210)
    }

    private func tvGenres(_ details: TMDBMatch.Details) -> some View {
        tvRow(L10n.text("Genres"), spacing: 20) {
            if let genres = details.genreItems, !genres.isEmpty {
                ForEach(genres) { genre in
                    WithPerceptionTracking {
                        RouteLink { WithPerceptionTracking { DiscoverBrowseView(title: genre.name, filter: .genre(genre.id, type: item.mediaType)) } } label: { WithPerceptionTracking { Text(genre.name) } }
                            .buttonStyle(DiscoverTVChipStyle(active: false))
                            .accessibilityIdentifier("discover.detail.genre.\(genre.id)")
                    }
                }
            } else {
                ForEach(details.genres, id: \.self) { name in
                    WithPerceptionTracking {
                        Text(name).font(.system(size: 26, weight: .medium)).padding(.horizontal, 30).frame(height: 62)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                }
            }
        }
    }

    private func tvStills(_ images: [URL]) -> some View {
        tvRow(L10n.text("Stills")) {
            ForEach(images, id: \.self) { url in
                WithPerceptionTracking {
                    Button { still = DiscoverStill(url: url) } label: {
                        PosterImage(url: url).frame(width: 560, height: 315).posterClip(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .cardButton(.roundedRectangle(radius: 16))
                    .accessibilityIdentifier("discover.detail.still")
                }
            }
        }
    }

    private func tvRelated(_ items: [TMDBMatch.Candidate]) -> some View {
        tvRow(L10n.text("You May Like")) {
            ForEach(items, id: \.key) { candidate in
                WithPerceptionTracking {
                    let value = candidate.catalogItem
                    RouteLink { WithPerceptionTracking { DiscoverDetailView(item: value) } } label: {
                        WithPerceptionTracking {
                            tvLandscape(value.backdrop ?? value.poster, width: 380) {
                                WithPerceptionTracking {
                                    Text(value.name).font(.system(size: 26, weight: .semibold)).lineLimit(1)
                                    HStack(spacing: 10) {
                                        if let rating = value.rating {
                                            Label(rating.formatted(.number.precision(.fractionLength(1))), systemImage: "star.fill")
                                                .labelStyle(DiscoverTVStarLabel())
                                        }
                                        if let year = value.year { Text(String(year)).opacity(0.6) }
                                    }.font(.system(size: 22))
                                    Text(value.overview).font(.system(size: 22)).lineLimit(2).opacity(0.6)
                                }
                            }
                        }
                    }
                    .cardButton(.roundedRectangle(radius: 16))
                    .accessibilityIdentifier("discover.detail.related.\(value.key)")
                }
            }
        }
    }
}

private struct DiscoverTVScrolled: ViewModifier {
    @Binding var scrolled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        WithPerceptionTracking {
            if #available(tvOS 18, *) {
                content.onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 120 } action: { _, value in scrolled = value }
            } else { content }
        }
    }
}

/// A trailer on the TV in the system player; Menu returns to the page.
private struct DiscoverTVTrailerScreen: View {
    let trailer: TMDBMatch.Trailer
    @State private var failed = false
    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Color.black
                DiscoverTVTrailerPlayer(trailer: trailer, failed: $failed)
                if failed { Text(L10n.text("Trailer Unavailable")).font(.system(size: 32)).foregroundStyle(.white) }
            }.ignoresSafeArea()
        }
    }
}

private struct DiscoverTVTrailerPlayer: UIViewControllerRepresentable {
    let trailer: TMDBMatch.Trailer
    @Binding var failed: Bool
    final class Coordinator { var task: Task<Void, Never>? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer()
        controller.player = player
        let failed = $failed
        context.coordinator.task = Task { @MainActor in
            guard let stream = await DiscoverTrailerResolver.shared.resolve(trailer) else { failed.wrappedValue = true; return }
            guard !Task.isCancelled else { return }
            let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            player.play()
        }
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.task?.cancel()
        controller.player?.pause()
        controller.player?.replaceCurrentItem(with: nil)
    }
}

/// A yellow star beside the rating, as on Rex's cards.
private struct DiscoverTVStarLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        WithPerceptionTracking {
            HStack(spacing: 4) { configuration.icon.foregroundStyle(.yellow); configuration.title }
        }
    }
}

/// The detail page's actions: Liquid Glass plates that turn white under focus.
struct DiscoverTVActionStyle: ButtonStyle {
    let height: CGFloat
    let font: CGFloat
    var corner: CGFloat?
    func makeBody(configuration: Configuration) -> some View { WithPerceptionTracking { Action(configuration: configuration, style: self) } }
    private struct Action: View {
        let configuration: ButtonStyleConfiguration
        let style: DiscoverTVActionStyle
        @Environment(\.isFocused) private var focused
        var body: some View {
            WithPerceptionTracking {
                let shape = RoundedRectangle(cornerRadius: style.corner ?? style.height / 2, style: .continuous)
                configuration.label
                    .font(.system(size: style.font, weight: .medium)).lineLimit(1)
                    .foregroundStyle(focused ? Color.black : Color.white)
                    .padding(.horizontal, 18).frame(height: style.height)
                    .glassSurface(focused ? .regular.tint(.white.opacity(0.9)).interactive() : .regular.interactive(), in: shape)
                    .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.06 : 1)
                    .shadow(color: .black.opacity(focused ? 0.35 : 0), radius: 16, y: 10)
                    .animation(.easeOut(duration: 0.18), value: focused)
            }
        }
    }
}
#endif
