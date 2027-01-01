#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// MacCat's queue: changing a line only browses it; choosing an episode starts that
/// exact source entry. Search, reverse order and ranges never change playback order.
struct CompactPlayerQueuePanel: View {
    let channel: Channel
    let close: () -> Void
    @Environment(Store.self) private var store
    @FocusState private var editingSearch: Bool
    @ScaledMetric(relativeTo: .subheadline) private var tileWidth: CGFloat = 50
    @State private var tmdb = TMDBLookup()
    @State private var selectedFlag: String?
    @State private var query = ""
    @State private var descending = false
    @State private var group = 0
    @State private var locateRevision = 0
    @State private var loadedIdentity: String?
    @State private var filled: FilmSeasonPreview?
    @AppStorage("local.playback.queueView") private var viewMode = "cards"
    @AppStorage("local.playback.prefetchNext") private var prefetch = true
    private var playing: Channel { store.playing.flatMap { store.catalog(for: $0) != nil ? $0 : nil } ?? channel }
    private var lookupIdentity: String {
        guard let catalog = store.catalog(for: playing) else { return playing.id }
        return [TMDBServiceSettings.identity, catalog.scope, catalog.client.site.key, catalog.client.site.api, catalog.video.id].joined(separator: "|")
    }
    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 0) {
                if let catalog = store.catalog(for: playing) { queue(catalog) }
                else {
                    queueHeader(nil)
                    VStack(spacing: 12) { Image(systemName: "list.bullet.rectangle").font(.title2); Text("正在播放单个媒体") }
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    playbackSettings
                }

            }
            .task(id: lookupIdentity) { await lookup() }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in
                loadedIdentity = nil; tmdb = TMDBLookup()
            }
        }
    }
    private var playbackSettings: some View {
        VStack(spacing: 0) {
            Toggle("播完自动播放下一集", isOn: Binding(get: { store.autoPlayNext }, set: { store.autoPlayNext = $0 })).padding(.vertical, 8)
            Toggle("预缓存下一集", isOn: $prefetch).padding(.vertical, 8)
        }.font(.system(size: 12)).toggleStyle(.switch).controlSize(.mini)
            .padding(.top, 8).overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
            .padding(.horizontal, 16).padding(.bottom, 10)
    }
    private struct QueueSnapshot {
        let flags: [String]
        let flag: String
        let current: Episode?
        let episodes: [Episode]
        let titles: [String]
        let visible: [Int]
        let hasMetadata: Bool
        let preview: FilmSeasonPreview?
        let metadata: [Episode.ID: TMDBMatch.EpisodeInfo]
        let thumbnails: Bool
    }

    private func snapshot(_ catalog: PlaybackCatalog) -> QueueSnapshot {
        let flags = catalog.playlist.flags
        let current = playing.historyContext?.episode(in: catalog.video.episodes)
        let flag = selectedFlag.flatMap { flags.contains($0) ? $0 : nil } ?? current?.flag ?? flags.first ?? ""
        let episodes = catalog.video.episodes.filter { $0.flag == flag }
        let season = PlayerQueueFilter.season(flag) ?? PlayerQueueFilter.season(catalog.video.name)
        let names = episodes.map(\.name)
        let visible = PlayerQueueFilter.visibleIndices(names: names, query: query, group: group,
                                                      descending: descending, defaultSeason: season)
        let hasMetadata = loadedIdentity == lookupIdentity && tmdb.details != nil
        // Do not switch grids when enrichment finishes or fails. Keep both old preferences.
        let thumbnails = viewMode != "list"
        let inherited = catalog.preview.flatMap { $0.current ? $0 : nil }
        let preview = inherited ?? (hasMetadata && filled?.work == tmdb.details && filled?.current == true ? filled : nil)
        let metadata: [Episode.ID: TMDBMatch.EpisodeInfo]
        if thumbnails, let preview {
            metadata = preview.entries(episodes, flag: flag, title: catalog.video.name)
        } else {
            let sameSeason = season == nil || tmdb.details?.season?.number == season
            metadata = thumbnails && hasMetadata && sameSeason ? tmdb.episodes(episodes) : [:]
        }
        return QueueSnapshot(flags: flags, flag: flag, current: current, episodes: episodes,
                             titles: CompactQueueLabels.titles(names), visible: visible,
                             hasMetadata: hasMetadata, preview: preview, metadata: metadata, thumbnails: thumbnails)
    }

    private func queue(_ catalog: PlaybackCatalog) -> some View {
        let value = snapshot(catalog)
        return GeometryReader { geometry in
            WithPerceptionTracking {
                let wide = geometry.size.width >= 540 && value.thumbnails
                queueContent(value, catalog: catalog, wide: wide)
            }
        }
    }

    private func queueContent(_ value: QueueSnapshot, catalog: PlaybackCatalog, wide: Bool) -> some View {
        VStack(spacing: 4) {
            // Keep the field mounted as the keyboard appears. Give the header's 44pt
            // back to the grid while typing, with Done and Close still in reach.
            let layout = wide ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 4))
            layout {
                if !editingSearch { queueHeader(value) }
                queueSearch(value, catalog: catalog)
            }
            ScrollViewReader { proxy in
                WithPerceptionTracking {
                    queueScroll(value, catalog: catalog, wide: wide)
                        .appOnChange(of: wide) { _, _ in scrollToCurrent(value, proxy: proxy) }
                        .appOnChange(of: value.current?.id) { _, _ in scrollToCurrent(value, proxy: proxy) }
                        .onAppear { scrollToCurrent(value, proxy: proxy) }
                        .appOnChange(of: value.flag) { _, _ in scrollToFirst(value, proxy: proxy) }
                        .appOnChange(of: value.visible.first) { _, _ in scrollToFirst(value, proxy: proxy) }
                        .appOnChange(of: locateRevision) { _, _ in
                            Task { @MainActor in
                                await Task.yield()
                                withAnimation { scrollToCurrent(value, proxy: proxy) }
                            }
                        }
                        .appOnChange(of: query) { _, next in if !next.isEmpty { group = 0 } }
                }
            }
        }.padding(.top, 4)
    }

    private func scrollToFirst(_ value: QueueSnapshot, proxy: ScrollViewProxy) {
        if let index = value.visible.first { proxy.scrollTo(value.episodes[index].id, anchor: .top) }
    }

    private func scrollToCurrent(_ value: QueueSnapshot, proxy: ScrollViewProxy) {
        if let id = value.current?.id { proxy.scrollTo(id, anchor: .center) }
    }

    private func queueScroll(_ value: QueueSnapshot, catalog: PlaybackCatalog, wide: Bool) -> some View {
        ScrollView {
            WithPerceptionTracking {
                VStack(spacing: 4) {
                    resolvingStatus
                    if value.visible.isEmpty {
                        Text(value.episodes.isEmpty ? "当前线路暂无剧集" : "没有匹配的剧集")
                            .foregroundStyle(.secondary).padding()
                    } else if wide {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(value.visible, id: \.self) { index in
                                    WithPerceptionTracking {
                                        episodeButton(index: index, value: value, catalog: catalog)
                                            .frame(width: max(142, tileWidth * 2.8), alignment: .topLeading)
                                    }
                                }
                            }.scrollTargetLayout().padding(.horizontal, 14).padding(.vertical, 3)
                        }.scrollTargetBehavior(.viewAligned).accessibilityIdentifier("player.queue.rail")
                    } else {
                        episodeGrid(value, catalog: catalog)
                    }
                    playbackSettings
                }.font(.system(size: 12))
            }
        }.scrollDismissesKeyboard(.interactively)
    }

    private func queueHeader(_ value: QueueSnapshot?) -> some View {
        HStack(spacing: 6) {
            Text("选集").font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if let value {
                if let season = PlayerQueueFilter.season(value.flag) ?? value.preview?.work.season?.number ?? (value.hasMetadata ? tmdb.details?.season?.number : nil) {
                    Text("第\(season)季").font(.caption.bold())
                }
                Text("\(value.episodes.count) 集").font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let value {
                lineChoice(value)
                Button { viewMode = value.thumbnails ? "list" : "cards" } label: {
                    Image(systemName: value.thumbnails ? "square.grid.3x3" : "rectangle.grid.2x2")
                        .font(.body.weight(.medium)).playerControlTarget()
                }.buttonStyle(.plain)
                    .accessibilityLabel(value.thumbnails ? "切换为紧凑网格" : "切换为剧照卡片")
                    .accessibilityIdentifier("player.queue.layout")
            }
            CompactPlayerCloseButton(close: close)
        }.lineLimit(1).padding(.leading, 16).padding(.trailing, 6)
    }

    private func lineName(_ flag: String) -> String { flag.isEmpty ? "默认线路" : flag }

    @ViewBuilder private func lineChoice(_ value: QueueSnapshot) -> some View {
        let name = lineName(value.flag)
        if value.flags.count > 1 {
            Menu {
                ForEach(value.flags, id: \.self) { item in
                    Button { selectedFlag = item; group = 0 } label: {
                        if item == value.flag { Label(lineName(item), systemImage: "checkmark") }
                        else { Text(lineName(item)) }
                    }.accessibilityAddTraits(item == value.flag ? .isSelected : [])
                }
            } label: {
                HStack(spacing: 5) {
                    Text(name).truncationMode(.middle)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 30)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .playerControlTarget()
            }
            .buttonStyle(.plain).accessibilityLabel("切换线路").accessibilityValue(name)
            .accessibilityIdentifier("player.queue.line")
        } else {
            Text(name).font(.system(size: 13)).truncationMode(.middle).foregroundStyle(.secondary)
                .accessibilityLabel("线路：" + name)
        }
    }

    private func queueSearch(_ value: QueueSnapshot, catalog: PlaybackCatalog) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("搜索剧集", text: $query).textFieldStyle(.plain).focused($editingSearch)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search).onSubmit { editingSearch = false }
                    .frame(minHeight: 44).accessibilityLabel("搜索当前线路剧集")
                    .accessibilityIdentifier("player.queue.search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).playerControlTarget()
                    }.buttonStyle(.plain).accessibilityLabel("清除搜索")
                }
            }
            .padding(.leading, 10)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            if editingSearch {
                Button { editingSearch = false } label: { Text("完成").playerControlTarget() }.buttonStyle(.plain)
                CompactPlayerCloseButton(close: close)
            } else {
                if value.episodes.count > 100 { rangePicker(count: value.episodes.count) }
                Button { descending.toggle() } label: {
                    Text(descending ? "倒序" : "正序").playerControlTarget()
                }.buttonStyle(CompactPlayerControlStyle(selected: descending, inset: false))
                    .accessibilityLabel("剧集显示顺序").accessibilityValue(descending ? "倒序" : "正序")
                    .accessibilityAddTraits(descending ? .isSelected : [])
                Button { locate(value, catalog: catalog) } label: {
                    Image(systemName: "scope").font(.system(size: 17)).playerControlTarget()
                }.buttonStyle(CompactPlayerControlStyle(inset: false))
                    .disabled(value.current == nil).accessibilityLabel("定位到当前")
            }
        }.font(.system(size: 14)).padding(.horizontal, 12).padding(.bottom, 4)
    }

    private func locate(_ value: QueueSnapshot, catalog: PlaybackCatalog) {
        selectedFlag = value.current?.flag
        query = ""
        let playingItems = catalog.video.episodes.filter { $0.flag == value.current?.flag }
        let index = playingItems.firstIndex { $0.id == value.current?.id } ?? 0
        group = playingItems.count > 100 ? index / 100 + 1 : 0
        locateRevision += 1
    }

    private func rangePicker(count: Int) -> some View {
        func title(_ index: Int) -> String {
            index == 0 ? "全部区间" : "\((index - 1) * 100 + 1)–\(min(count, index * 100))"
        }
        return Menu {
            ForEach(0...((count + 99) / 100), id: \.self) { index in
                Button { group = index; query = "" } label: {
                    if index == group { Label(title(index), systemImage: "checkmark") }
                    else { Text(title(index)) }
                }.accessibilityAddTraits(index == group ? .isSelected : [])
            }
        } label: {
            Text(group == 0 ? "区间" : title(group)).font(.system(size: 12).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 66).playerControlTarget()
        }.buttonStyle(CompactPlayerControlStyle(selected: group != 0, inset: false))
            .accessibilityLabel("剧集区间").accessibilityValue(title(group))
    }

    private var resolvingStatus: some View {
        WithPerceptionTracking {
            if let error = store.episodeError { Text(error).foregroundStyle(.orange).font(.caption) }
        }
    }

    private func episodeGrid(_ value: QueueSnapshot, catalog: PlaybackCatalog) -> some View {
        let longest = value.titles.lazy.map(\.count).max() ?? 0
        let width = max(tileWidth, longest <= 3 ? 50 : longest <= 6 ? 84 : 120)
        let columns = value.thumbnails ? [GridItem(.adaptive(minimum: max(134, tileWidth * 2.5)), spacing: 10)]
                                       : [GridItem(.adaptive(minimum: width), spacing: 6)]
        return LazyVGrid(columns: columns, spacing: value.thumbnails ? 12 : 6) {
            ForEach(value.visible, id: \.self) { index in
                WithPerceptionTracking { episodeButton(index: index, value: value, catalog: catalog) }
            }
        }.id(value.flag).padding(.horizontal, 12).padding(.vertical, 2)
    }

    private func episodeButton(index: Int, value: QueueSnapshot, catalog: PlaybackCatalog) -> some View {
        let episode = value.episodes[index]
        let active = episode.id == value.current?.id && value.flag == value.current?.flag
        let pending = store.resolvingEpisode?.id == episode.id && store.resolvingEpisode?.flag == episode.flag
        return Button {
            guard !active, store.resolvingEpisode == nil else { return }
            editingSearch = false
            store.selectEpisode(episode, from: playing)
        } label: {
            if value.thumbnails {
                thumbnail(episode, title: value.titles[index], info: value.metadata[episode.id], active: active,
                          backdrop: value.preview?.work.backdrop ?? (value.hasMetadata ? tmdb.details?.backdrop : nil),
                          fallback: catalog.video.poster, headers: catalog.video.posterHeaders)
            } else { episodeTile(value.titles[index], active: active) }
        }.buttonStyle(CompactPlayerControlStyle(selected: active, inset: false))
            .overlay {
                if pending {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.47))
                        .overlay { ProgressView().tint(.white) }.allowsHitTesting(false)
                }
            }
            .disabled(store.resolvingEpisode != nil).id(episode.id)
            .accessibilityLabel("播放 " + CompactQueueLabels.sourceTitle(episode.name))
            .accessibilityHint(Text(verbatim: value.metadata[episode.id]?.overview ?? ""))
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityValue(pending ? "正在打开" : active ? "正在播放" : "")
            .contextMenu { Text(CompactQueueLabels.sourceTitle(episode.name)) }
    }

    private func episodeTile(_ title: String, active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return HStack(spacing: 3) {
            if active { Image(systemName: "play.fill").font(.system(size: 10)).accessibilityHidden(true) }
            Text(title).font(.subheadline.weight(active ? .semibold : .regular).monospacedDigit())
                .lineLimit(title.count <= 6 ? 1 : 2).minimumScaleFactor(0.8)
                .truncationMode(.middle).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(.white)
        .background(active ? Color.accentColor.opacity(0.55) : Color.white.opacity(0.04), in: shape)
        .overlay { if active { shape.strokeBorder(.white.opacity(0.9), lineWidth: 1.5) } }
        .contentShape(Rectangle())
    }

    private func thumbnail(_ episode: Episode, title: String, info: TMDBMatch.EpisodeInfo?, active: Bool,
                           backdrop: URL?, fallback: URL?, headers: [String: String]) -> some View {
        let number = info?.number ?? PlayerQueueFilter.number(episode.name, query: false)
        let specification = EpisodeFileInfo.summary(episode.name)
        let secondary = CompactQueueLabels.caption(title, source: episode.name, catalog: info?.name, specification: specification)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Color.white.opacity(0.06).aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    LocalCatalogEpisodeArtwork(primary: info?.still ?? (info == nil ? backdrop : nil),
                                                fallback: info != nil && backdrop != nil ? backdrop : fallback,
                                                headers: info != nil && backdrop != nil ? [:] : headers,
                                                placeholderNumber: info?.number)
                }.clipped()
                .clipShape(shape)
                .overlay { if active { shape.strokeBorder(.white, lineWidth: 1.5) } }
                .overlay(alignment: .bottomTrailing) {
                    if active {
                        Label("正在播放", systemImage: "play.fill").font(.caption2.weight(.semibold))
                            .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.black.opacity(0.76), in: Capsule()).padding(6)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                if let number, secondary != "第 \(number) 集" {
                    HStack(spacing: 4) {
                        Text("第\(number)集")
                        if let runtime = info?.runtime, runtime.isFinite, let minutes = Int(exactly: runtime.rounded(.down)), minutes > 0 {
                            Text("· \(minutes) 分钟")
                        }
                    }.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(secondary).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .lineLimit(1).truncationMode(.tail)
                FilmEpisodeSummary(info: info)
                if let specification {
                    Text(specification).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, minHeight: 39, alignment: .leading)
                .padding(.horizontal, 4).padding(.vertical, 5)
        }
        .clipShape(shape)
        .contentShape(Rectangle())
    }
    private func lookup() async {
        let identity = lookupIdentity
        let lookup = TMDBLookup(); tmdb = lookup; loadedIdentity = identity; filled = nil
        guard let catalog = store.catalog(for: playing), TMDBLookup.applies(to: catalog.client.site) else { lookup.skip(); return }
        // A confirmed season already contains all available summaries and stills.
        if catalog.preview?.current == true { return }
        let source = PosterPresentation.matchSourceIdentity(origin: catalog.client.origin, sourceKey: catalog.client.site.sourceKey)
        let key = TMDBMatchStore.key(source: source, video: catalog.video.id)
        let request = TMDBMatch.Request(video: catalog.video, listVideo: catalog.video, source: .init(key: catalog.client.site.key, name: catalog.client.site.name))
        guard !TMDBMatch.labeledNotOnTMDB(request) else { lookup.skip(); return }
        await lookup.run(key: key, request: request)
        guard !Task.isCancelled, lookup === tmdb, identity == lookupIdentity,
              let work = lookup.details, work.mediaType == .tv, work.season != nil,
              lookup.numbering == .season, lookup.offset == 0 else { return }
        let scope = FilmPeoplePool.scope
        let patches = await TMDBMatch.episodeGaps(work, session: FilmCatalogRace.session)
        guard !patches.isEmpty, scope == FilmPeoplePool.scope, !Task.isCancelled, lookup === tmdb,
              identity == lookupIdentity, lookup.details == work else { return }
        filled = FilmSeasonPreview(scope: scope, work: work, revision: 0, patches: patches)
    }
}

/// Only compact an explicit episode marker followed exclusively by technical tags.
/// No synthetic row numbers, no splitting arbitrary titles on a middle dot. If two
/// versions collapse to the same label, keep both source names to disambiguate them.
enum CompactQueueLabels {
    private static let numberedFile = try? NSRegularExpression(
        pattern: #"^((?:S\d{1,3}[ ._-]*)?EP?[ ._-]*\d{1,4}|(?:第\s*)?\d{1,4}\s*[集话話期回]?)(?:\s*·\s*(?:\d+(?:\.\d+)?\s*[KMGT](?:I?B)?|[248]K|\d{3,4}P|MKV|MP4|MOV|M4V|WEBM|AVI|M3U8))+$"#,
        options: .caseInsensitive)

    static func sourceTitle(_ name: String) -> String {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "未命名剧集" : text
    }

    static func titles(_ names: [String]) -> [String] {
        let labels = names.map { name -> String in
            let text = sourceTitle(name)
            if LocalDetailEpisodeNumbers.isNumberedFile(text) {
                let n = LocalDetailEpisodeNumbers.numbers(text)
                if let episode = n.episode, episode > 0 {
                    let prefix = n.season.map { $0 > 1 ? "第 \($0) 季 · " : $0 == 0 ? "特别篇 · " : "" } ?? ""
                    return prefix + "第 \(episode) 集"
                }
            }
            guard text.contains("·"),
                  let match = numberedFile?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let marker = Range(match.range(at: 1), in: text) else { return text }
            return String(text[marker]).trimmingCharacters(in: .whitespaces)
        }
        var seen = Set<String>(), duplicates = Set<String>()
        for label in labels where !seen.insert(label).inserted { duplicates.insert(label) }
        guard !duplicates.isEmpty else { return labels }
        // Resolve different encodes by their actual tags, not an invented index.
        let versions = labels.indices.map { i -> String in
            guard duplicates.contains(labels[i]) else { return labels[i] }
            guard LocalDetailEpisodeNumbers.isNumberedFile(names[i]),
                  let spec = EpisodeFileInfo.summary(names[i]) else { return sourceTitle(names[i]) }
            return labels[i] + " · " + spec
        }
        seen.removeAll(); duplicates.removeAll()
        for title in versions where !seen.insert(title).inserted { duplicates.insert(title) }
        return versions.indices.map { duplicates.contains(versions[$0]) ? sourceTitle(names[$0]) : versions[$0] }
    }

    static func caption(_ label: String, source: String, catalog: String?, specification: String?) -> String {
        if label == sourceTitle(source), LocalDetailEpisodeNumbers.isNumberedFile(source) { return label }
        if let name = catalog?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        if let specification, label.hasSuffix(" · " + specification), LocalDetailEpisodeNumbers.isNumberedFile(source) {
            return String(label.dropLast(specification.count + 3))
        }
        return label
    }
}
#endif
