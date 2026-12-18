import SwiftUI
import YingxiaFilmCore

/// A source that can be switched without leaving the shared film detail page.
/// The video and the quality choice are frozen at the search-result boundary.
struct LocalFilmSourceOption: Identifiable {
    let id: String
    let name: String
    let quality: String
    let video: Video
    let site: Site
    let origin: URL
    let jarURL: URL?
    let preferredFlag: String?
    let preferredEpisode: String?

    var label: String { SourceLabel(site.name).text }
    var qualityGroup: String {
        let value = quality.uppercased()
        return value.contains("4K") || value.contains("8K") ? "4K" : "其他"
    }
    /// The route title comes from the provider's episode flag when available. It is
    /// deliberately not a decoder/engine label: it identifies the playable source.
    var resourceTitle: String {
        let flag = preferredFlag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !flag.isEmpty { return flag }
        let remarks = video.remarks.trimmingCharacters(in: .whitespacesAndNewlines)
        return remarks.isEmpty ? quality : remarks
    }
    var resourceDetail: String? {
        let episode = video.episodes.first(where: { $0.id == preferredEpisode }) ?? video.episodes.first
        guard let episode else { return nil }
        return EpisodeFileInfo.summary(episode.name, besides: quality)
    }
    var client: CatalogClient { CatalogClient(site: site, origin: origin, jarURL: jarURL) }
}

/// Opens a title directly in the shared catalog detail page. Sources are an inline
/// choice on that page; there is no intermediate poster/source chooser screen.
struct LocalFilmGroupDestination: View {
    let card: LocalFilmSearchCard
    let origin: URL
    let jarURL: URL?
    private var group: SearchVideoGroup { card.group }
    @State private var selectedResourceID: String

    init(card: LocalFilmSearchCard, origin: URL, jarURL: URL?) {
        self.card = card
        self.origin = origin
        self.jarURL = jarURL
        _selectedResourceID = State(initialValue: card.group.resources.first?.id ?? "")
    }

    private var sourceOptions: [LocalFilmSourceOption] {
        group.resources.map { resource in
            let choice = card.choices[resource.id] ?? FilmResourceQuality.best(for: resource.video)
            return LocalFilmSourceOption(
                id: resource.id,
                name: SourceLabel(resource.site.name).text,
                quality: choice.label,
                video: resource.video,
                site: resource.site,
                origin: origin,
                jarURL: jarURL,
                preferredFlag: choice.flag,
                preferredEpisode: choice.episodeID
            )
        }
    }

    private var selectedSource: LocalFilmSourceOption? {
        sourceOptions.first(where: { $0.id == selectedResourceID }) ?? sourceOptions.first
    }

    var body: some View {
        Group {
            if let selectedSource {
                VideoDetailView(
                    video: selectedSource.video,
                    client: selectedSource.client,
                    autoPlayOnOpen: false,
                    preferredFlag: selectedSource.preferredFlag,
                    preferredEpisode: selectedSource.preferredEpisode,
                    sourceOptions: sourceOptions,
                    selectedSourceID: selectedSource.id,
                    onSelectSource: { id in selectedResourceID = id }
                )
                .id("\(group.id)#\(selectedSource.id)")
            } else {
                EmptyResults(symbol: "film", title: card.title, message: "没有可用来源。", action: "返回") {}
            }
        }
        .accessibilityIdentifier("search.titleGroup.\(group.id)")
    }
}
