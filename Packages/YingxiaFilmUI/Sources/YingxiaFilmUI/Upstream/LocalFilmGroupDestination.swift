import SwiftUI
import YingxiaFilmCore

/// A source-scoped search hit. Metadata here is only a candidate; the detail and its
/// actual flags/episodes are loaded by this option's own CatalogClient.
struct LocalFilmSourceOption: Identifiable {
    let id: String
    let video: Video
    let site: Site
    let origin: URL
    let jarURL: URL?

    var label: String { SourceLabel(site.name).text }
    var resourceTitle: String {
        let value = video.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(value.prefix(180))
    }
    var resourceDetail: String? {
        var values: [String] = []
        if let year = video.year, !year.isEmpty { values.append("年份：\(year)") }
        let remarks = video.remarks.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remarks.isEmpty { values.append("站点备注：\(String(remarks.prefix(120)))") }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }
    var client: CatalogClient { CatalogClient(site: site, origin: origin, jarURL: jarURL) }
}

/// Opens one title group in the shared detail page. Source and work selection remain
/// inline; changing either switches to that hit's own site/client without auto-playing.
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
        _selectedResourceID = State(initialValue: card.group.representative.id)
    }

    private var sourceOptions: [LocalFilmSourceOption] {
        group.resources.map { resource in
            LocalFilmSourceOption(id: resource.id, video: resource.video, site: resource.site,
                                  origin: origin, jarURL: jarURL)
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
