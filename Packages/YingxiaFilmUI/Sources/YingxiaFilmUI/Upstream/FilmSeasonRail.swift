#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// Catalog episodes are not URLs. Only a unique number on the active, real
/// provider line can preselect a file, and playback still requires a second tap.
struct FilmEpisodeChoice: Equatable, Sendable {
    let season: Int
    let episode: Int
    let singleSeason: Bool
    var title: String { "第 \(season) 季 · 第 \(episode) 集" }

    func match(in files: [Episode], flag: String, title: String) -> Episode? {
        guard season > 0, episode > 0 else { return nil }
        let lineSeason = LocalCatalogDetailRules.numbers(flag).season
        let workSeason = LocalCatalogDetailRules.numbers(title).season
        var found: Episode?
        for file in files where file.flag == flag {
            let numbers = LocalCatalogDetailRules.numbers(file.name)
            guard numbers.episode == episode, !LocalCatalogDetailRules.isExtra(file.name) else { continue }
            let evidence = [numbers.season, lineSeason, workSeason].compactMap { $0 }
            guard evidence.isEmpty ? (singleSeason && season == 1) : evidence.allSatisfy({ $0 == season }) else { continue }
            guard found == nil else { return nil }
            found = file
        }
        return found
    }
}

/// MediaDetailsSeasonBar + MediaDetailsEpisodeItemView. A season change
/// invalidates both the local range and any previous source selection hint.
struct FilmSeasonRail: View {
    let item: TMDBCatalog.Item
    let details: TMDBMatch.Details
    let revision: Int
    let bridge: FilmPlaybackBridge
    @Binding var number: Int?
    @Binding var selected: FilmEpisodeChoice?
    @Binding var progressShown: Bool
    @Environment(Store.self) private var store
    let ready: FilmPlayable?
    let trailerBusy: Bool
    let trailerFailed: Bool
    let playTrailer: () -> Void
    let revealResources: () -> Void
    @State private var loadedSeason: Int?
    @State private var installedRevision: Int?
    @State private var entries: [TMDBMatch.EpisodeInfo] = []
    @State private var failed = false
    @State private var page = 0
    @State private var retry = 0
    @State private var generation = UUID()
    @Environment(\.isLocalPageActive) private var active
    private var seasons: [TMDBMatch.SeasonSummary] {
        var seen = Set<Int>()
        return details.seasons.filter { $0.number > 0 && seen.insert($0.number).inserted }
    }
    private var current: Int { number ?? seasons.first?.number ?? details.season?.number ?? 1 }
    private var groupSize: Int { LocalCatalogDetailRules.groupSize }
    private struct Request: Equatable {
        let key: String
        let scope: String
        let season: Int
        let revision: Int
        let retry: Int
        let active: Bool
    }
    private var request: Request {
        Request(key: item.key, scope: FilmPeoplePool.scope, season: current, revision: revision, retry: retry, active: active)
    }

    var body: some View {
        WithPerceptionTracking {
            let marks = store.filmShelf.archive.record(item.key)?.watched[current] ?? []
            content(marks)
                .sheet(isPresented: $progressShown) {
                    FilmProgressSheet(item: item, number: current, episodes: entries, marked: marks,
                                      fallback: details.backdrop ?? item.poster, selected: selected)
                        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                }
        }
    }

    private func content(_ marks: Set<Int>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Menu {
                    if loadedSeason == current, !entries.isEmpty {
                        Button("追剧进度", systemImage: "checklist") { progressShown = true }
                            .accessibilityIdentifier("discover.detail.progress")
                        Divider()
                    }
                    ForEach(seasons, id: \.number) { value in
                        Button {
                            guard current != value.number else { return }
                            selected = nil; number = value.number; page = 0; loadedSeason = nil; entries = []; failed = false
                            retry = 0; installedRevision = nil; bridge.preview = nil
                        } label: {
                            if current == value.number { Label(value.name, systemImage: "checkmark") }
                            else { Text(value.name) }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("第 \(current) 季").font(.system(size: 18, weight: .bold))
                        Image(systemName: "chevron.down").font(.system(size: 16, weight: .heavy))
                    }.frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("discover.detail.season")
                Spacer()
                Button(action: playTrailer) {
                    if trailerBusy { ProgressView().controlSize(.small) }
                    else { Text(trailerFailed ? "重试预告片" : "预告片").font(.system(size: 16, weight: .semibold)) }
                }.frame(minWidth: 60, minHeight: 44).buttonStyle(.plain)
                    .foregroundStyle(.secondary).disabled(trailerBusy || details.playableTrailer == nil)
                    .accessibilityIdentifier("discover.detail.trailer")
            }.padding(.leading, 18).padding(.trailing, 16)
            if loadedSeason == current, !entries.isEmpty {
                rail(entries, marks: marks)
            }
            if failed {
                Button { retry += 1 } label: {
                    Label("重新加载分集资料", systemImage: "arrow.clockwise").font(.subheadline)
                }.padding(.horizontal, 18).frame(minHeight: 44)
            } else if loadedSeason != current || entries.isEmpty {
                ProgressView("正在读取分集资料").font(.caption).frame(maxWidth: .infinity, minHeight: 98)
            }
        }
        .task(id: request) { [request] in await load(request) }
    }

    private func rail(_ episodes: [TMDBMatch.EpisodeInfo], marks: Set<Int>) -> some View {
        let count = (episodes.count - 1) / groupSize + 1
        let index = min(page, count - 1)
        let start = index * groupSize
        let end = min(start + groupSize, episodes.count)
        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(start..<end, id: \.self) { offset in
                        episodeCard(episodes[offset], watched: marks.contains(episodes[offset].number))
                    }
                }.scrollTargetLayout().padding(.vertical, 3)
            }.contentMargins(.horizontal, 18, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned).id("\(current).\(index)")
            if count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<count, id: \.self) { group in
                            Button { page = group } label: {
                                Text("\(episodes[group * groupSize].number) · \(episodes[min((group + 1) * groupSize, episodes.count) - 1].number)")
                                    .font(.caption.weight(.semibold)).monospacedDigit()
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(Color.primary.opacity(group == index ? 0.13 : 0.04), in: Capsule())
                            }.buttonStyle(.plain).frame(minHeight: 44).accessibilityAddTraits(group == index ? .isSelected : [])
                        }
                    }.padding(.horizontal, 18)
                }
            }
        }
    }

    private func episodeCard(_ episode: TMDBMatch.EpisodeInfo, watched: Bool) -> some View {
        let choice = FilmEpisodeChoice(season: current, episode: episode.number,
                                       singleSeason: seasons.count == 1 && seasons.first?.number == 1)
        let playing = ready?.matches(current, episode.number, single: choice.singleSeason) == true
        let chosen = selected.map { $0 == choice } ?? playing
        return Button {
            selected = choice
            revealResources()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color.primary.opacity(0.05).aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        LocalCatalogEpisodeArtwork(primary: episode.still, fallback: details.backdrop ?? item.poster, headers: [:],
                                                   placeholderNumber: episode.number)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        if playing, let position = ready?.time {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("看到 " + position).font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white).shadow(radius: 3)
                                if let fraction = ready?.fraction {
                                    ProgressView(value: fraction).tint(.white)
                                }
                            }.padding(12).padding(.top, 12)
                                .background(LinearGradient(colors: [.clear, .black.opacity(0.7)],
                                                           startPoint: .top, endPoint: .bottom))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else if watched {
                            Label("已看", systemImage: "checkmark.circle.fill").font(.caption2.bold())
                                .padding(.horizontal, 8).padding(.vertical, 4).foregroundStyle(.white)
                                .background(.black.opacity(0.65), in: Capsule()).padding(8)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(chosen ? Color.yellow : Color.primary.opacity(0.06), lineWidth: chosen ? 2 : 1)
                            .padding(chosen ? -3 : 0)
                    }
                HStack(spacing: 6) {
                    Text("第 \(episode.number) 集")
                    if let runtime = episode.runtime, runtime.isFinite, runtime > 0,
                       let minutes = Int(exactly: runtime.rounded(.towardZero)) { Text("· \(minutes) 分钟") }
                }.font(.caption).foregroundStyle(.secondary)
                if !episode.name.isEmpty { Text(episode.name).font(.subheadline.bold()).lineLimit(1) }
                FilmEpisodeSummary(info: episode)
            }.frame(width: 200, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityHint("在真实片源中查找本集").accessibilityIdentifier("discover.detail.episode.\(episode.number)")
    }

    @MainActor private func install(_ season: TMDBMatch.Season, from work: TMDBMatch.Details) {
        guard work.id == item.id, work.mediaType == .tv, season.number == current else { return }
        var seen = Set<Int>()
        entries = season.episodes.filter { $0.number > 0 && seen.insert($0.number).inserted }
            .sorted { $0.number < $1.number }
        failed = entries.isEmpty
        loadedSeason = failed ? nil : season.number
        installedRevision = failed ? nil : revision
        bridge.preview = failed ? nil : FilmSeasonPreview(scope: FilmPeoplePool.scope, work: work, revision: revision)
        if let choice = selected, choice.season == season.number, !failed,
           !entries.contains(where: { $0.number == choice.episode }) { selected = nil }
    }

    @MainActor private func supplement(_ work: TMDBMatch.Details, request input: Request, token: UUID) async {
        guard !failed, input.scope == "builtin|zh-CN", generation == token, request == input else { return }
        let patches = await TMDBMatch.episodeGaps(work, session: FilmCatalogRace.session)
        guard !patches.isEmpty, generation == token, !Task.isCancelled, request == input,
              var preview = bridge.preview, preview.work.id == work.id, preview.scope == input.scope,
              preview.revision == input.revision, preview.work.season?.number == input.season else { return }
        entries = entries.map { patches[$0.number] ?? $0 }
        preview.patches = patches
        bridge.preview = preview
    }

    @MainActor private func load(_ input: Request) async {
        guard input.active, input == request, !Task.isCancelled else { return }
        let token = UUID(); generation = token
        // A saved preview and its network replacement can have the same season number.
        if loadedSeason == input.season, installedRevision == input.revision, !entries.isEmpty,
           bridge.preview?.scope == input.scope, bridge.preview?.work.id == item.id { return }
        failed = false
        if input.retry == 0, let cached = details.season, cached.number == input.season, !cached.episodes.isEmpty {
            install(cached, from: details)
            await supplement(details, request: input, token: token)
            return
        }
        do {
            let result = try await TMDBMatch.details(item.mediaType, id: item.id, season: input.season, refresh: input.retry > 0)
            guard generation == token, !Task.isCancelled, request == input else { return }
            guard result.id == item.id, result.mediaType == item.mediaType,
                  let value = result.season, value.number == input.season, !value.episodes.isEmpty else {
                failed = true; return
            }
            install(value, from: result)
            await supplement(result, request: input, token: token)
        } catch {
            guard generation == token, !Task.isCancelled, request == input else { return }
            failed = true
        }
    }
}
#endif
