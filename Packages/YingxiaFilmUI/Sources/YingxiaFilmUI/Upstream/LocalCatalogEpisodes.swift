import SwiftUI
import YingxiaFilmCore

#if os(iOS)
/// The whole row competes for space, not each button independently. Even the
/// compact variant keeps an explicit hit target and VoiceOver label per action.
struct LocalCatalogEpisodeToolbar: View {
    let count: Int?
    @Binding var reversed: Bool
    @Binding var list: Bool
    let refreshing: Bool
    let refresh: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(compact: false)
            row(compact: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("detail.episodes.toolbar")
    }

    private func row(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text("剧集").font(.headline)
                if let count {
                    Text("\(count) 集").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .minimumScaleFactor(0.5)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if let count, count > 1 {
                Button { reversed.toggle() } label: {
                    tool(reversed ? "倒序" : "正序", symbol: reversed ? "arrow.up" : "arrow.down", compact: compact)
                }
                .accessibilityLabel(reversed ? "切换为正序" : "切换为倒序")
                .accessibilityIdentifier("episodes.reverse")
            }
            if let count, count > 0 {
                Button { list.toggle() } label: {
                    tool(list ? "缩略图" : "列表", symbol: list ? "rectangle.stack" : "list.bullet", compact: compact)
                        .foregroundStyle(list ? Brand.accent : Color.primary)
                }
                .accessibilityLabel(list ? "显示剧集缩略图" : "显示默认剧集列表")
                .accessibilityIdentifier("detail.episodes.layout")
            }
            Button(action: refresh) {
                tool("刷新", symbol: "arrow.clockwise", compact: compact)
                    .opacity(refreshing ? 0 : 1)
                    .overlay { if refreshing { ProgressView().controlSize(.small) } }
            }
            .disabled(refreshing)
            .accessibilityLabel(refreshing ? "正在刷新片源" : "刷新片源和剧集")
            .accessibilityIdentifier("detail.episodes.refresh")
        }
        .lineLimit(1).buttonStyle(.plain)
    }

    private func tool(_ title: String, symbol: String, compact: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            if !compact { Text(title) }
        }
        .font(compact ? .system(size: 16, weight: .medium) : .footnote.weight(.medium))
        .padding(.horizontal, compact ? 0 : 5)
        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct LocalCatalogDetailEpisode: Identifiable {
    let episode: Episode
    let info: TMDBMatch.EpisodeInfo?
    let sourceLabel: String
    var specification: String? {
        LocalDetailEpisodeNumbers.isNumberedFile(episode.name) ? EpisodeFileInfo.summary(episode.name) : fileDetail
    }
    var title: String {
        CompactQueueLabels.caption(sourceLabel, source: episode.name, catalog: info?.name, specification: specification)
    }
    let movieTitle: String?
    let numberLabel: String?
    let fileDetail: String?
    let key: LocalCatalogDetailRules.EpisodeKey
    var id: Episode.ID { episode.id }

    static func entries(_ episodes: [Episode], metadata: [Episode.ID: TMDBMatch.EpisodeInfo], details: TMDBMatch.Details?,
                        sourceTitle: String, flag: String, fileDetails: [Episode.ID: String]) -> [Self] {
        let titleSeason = LocalCatalogDetailRules.numbers(flag).season ?? LocalCatalogDetailRules.numbers(sourceTitle).season ?? 1
        let movieTitle = details?.mediaType == .movie ? details?.name : nil
        let labels = CompactQueueLabels.titles(episodes.map(\.name))
        return episodes.enumerated().map { index, episode in
            let numbers = LocalCatalogDetailRules.numbers(episode.name)
            let info = metadata[episode.id]
            let number = info?.number ?? numbers.episode
            let season = info == nil ? numbers.season ?? titleSeason : details?.season?.number ?? numbers.season ?? titleSeason
            let extra = LocalCatalogDetailRules.isExtra(episode.name)
            let prefix = season == 0 ? "特别篇 · " : season > 1 ? "第 \(season) 季 · " : ""
            let label = movieTitle == nil && !extra ? number.map { prefix + "第 \($0) 集" } : nil
            return Self(episode: episode, info: info, sourceLabel: labels[index], movieTitle: movieTitle,
                        numberLabel: label, fileDetail: fileDetails[episode.id],
                        key: .init(index: index, season: season, number: number, extra: extra))
        }
    }
}

/// Only use the episode's own text. Air dates are facts, not a substitute synopsis.
struct FilmEpisodeSummary: View {
    let info: TMDBMatch.EpisodeInfo?
    var body: some View {
        let overview = info?.overview.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !overview.isEmpty {
            Text(overview).font(.caption).lineSpacing(2).foregroundStyle(.secondary)
                .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("episode.overview")
        } else if let date = info?.airDate, LocalCatalogDetailRules.date(date) != nil {
            Text("播出日期 · " + date).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct LocalCatalogDetailEpisodeCard: View {
    let value: LocalCatalogDetailEpisode
    let video: Video
    let movieArtwork: URL?
    let movie: Bool
    let loading: Bool
    private var size: String? { value.fileDetail?.components(separatedBy: " · ").last.flatMap { ["M", "G", "T"].contains(where: $0.hasSuffix) ? $0 : nil } }
    private var overview: String { value.info?.overview.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    private var artwork: URL? { movieArtwork ?? value.info?.still ?? video.poster }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if artwork != nil {
                Color.clear.aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay { LocalCatalogEpisodeArtwork(primary: movieArtwork ?? value.info?.still, fallback: video.poster, headers: video.posterHeaders,
                                                        placeholderNumber: value.info?.number) }
                    .overlay {
                        if loading { ProgressView().tint(.white).padding(12).background(.black.opacity(0.5), in: Circle()) }
                        else if value.info == nil { Image(systemName: "play.fill").font(.system(size: 17)).foregroundStyle(.white).padding(11).background(.black.opacity(0.35), in: Circle()) }
                    }
                    .overlay(alignment: .top) { badges.padding(8) }
                    .overlay(alignment: .bottomTrailing) {
                        if let runtime = value.info?.runtime, runtime.isFinite, runtime > 0,
                           let minutes = Int(exactly: runtime.rounded(.towardZero)) {
                            badge("\(minutes) 分钟").padding(8)
                        }
                    }.clipped()
            } else { badges.padding([.top, .horizontal], 9) }
            VStack(alignment: overview.isEmpty ? .center : .leading, spacing: 6) {
                Text(value.movieTitle ?? value.title).font(.subheadline.weight(.semibold)).lineLimit(overview.isEmpty ? 2 : 1)
                    .frame(maxWidth: .infinity, alignment: overview.isEmpty ? .center : .leading)
                if !movie, let spec = value.specification {
                    Text(spec).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
                if movie, value.movieTitle != value.episode.name {
                    Text(value.episode.name).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
                if !movie { FilmEpisodeSummary(info: value.info) }
            }.padding(.horizontal, 13).padding(.top, 12).padding(.bottom, 14)
        }
        .frame(width: 216, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
    }
    private var badges: some View {
        HStack(alignment: .top, spacing: 6) {
            if let number = value.numberLabel, value.title != number { badge(number) }
            Spacer(minLength: 0)
            if movie, let size { badge(size) }
        }
    }
    private func badge(_ title: String) -> some View {
        Text(title).font(.system(size: 10, weight: .medium)).monospacedDigit().lineLimit(1).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Keep the source poster visible if a TMDB still is missing or its download/decoding fails.
/// Source-specific headers belong only to that source's poster, never to image.tmdb.org.
struct LocalCatalogEpisodeArtwork: View {
    let primary: URL?
    let fallback: URL?
    let headers: [String: String]
    var placeholderNumber: Int? = nil
    @State private var loaded: CGImage?
    @State private var loadedURL: URL?
    var body: some View {
        ZStack {
            PosterImage(url: fallback, headers: headers, symbol: "play.rectangle")
            if loadedURL == primary, let loaded {
                Color.clear.overlay { Image(decorative: loaded, scale: 1).resizable().scaledToFill() }
            } else if let number = placeholderNumber {
                Color.black.opacity(0.46)
                Text("第\(number)集").font(.headline.bold().monospacedDigit())
                    .foregroundStyle(.white).shadow(radius: 3).accessibilityHidden(true)
            }
        }.clipped()
            .task(id: primary) {
                loaded = nil
                guard let primary, primary != fallback else { return }
                let image = await TMDBArtwork.load(primary, maxPixels: 720)
                guard !Task.isCancelled else { return }
                loadedURL = primary; loaded = image
            }
    }
}

struct LocalCatalogDetailEpisodeRow: View {
    let value: LocalCatalogDetailEpisode
    let movie: Bool
    let loading: Bool
    var body: some View {
        HStack(spacing: 8) {
            if loading { ProgressView().controlSize(.small) } else { Image(systemName: "play.fill").font(.system(size: 12)) }
            VStack(alignment: .leading, spacing: 4) {
                let heading = value.movieTitle ?? value.numberLabel ?? value.title
                Text(heading).font(.subheadline.weight(.semibold)).lineLimit(2)
                let subtitle = movie ? value.episode.name : value.title
                if subtitle != heading { Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                if !movie, let spec = value.specification {
                    Text(spec).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }.padding(12).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.09), lineWidth: 0.5) }
            .contentShape(Rectangle())
    }
}
#endif
