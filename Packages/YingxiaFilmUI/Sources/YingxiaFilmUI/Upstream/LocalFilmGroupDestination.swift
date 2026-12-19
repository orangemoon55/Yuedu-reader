import SwiftUI
import YingxiaFilmCore

struct LocalFilmSiteOption: Identifiable {
    let id: String
    let name: String
    let count: Int
}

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

    private var sites: [LocalFilmSiteOption] {
        var order: [String] = []
        var names: [String: String] = [:]
        var counts: [String: Int] = [:]
        for option in sourceOptions {
            if counts[option.site.id] == nil {
                order.append(option.site.id)
                names[option.site.id] = SourceLabel(option.site.name).text
            }
            counts[option.site.id, default: 0] += 1
        }
        return order.map { LocalFilmSiteOption(id: $0, name: names[$0] ?? $0, count: counts[$0] ?? 0) }
    }

    private var activeSiteID: String {
        sourceOptions.first(where: { $0.id == selectedResourceID })?.site.id ?? sites.first?.id ?? ""
    }

    private var resourcesForActiveSite: [LocalFilmSourceOption] {
        sourceOptions.filter { $0.site.id == activeSiteID }
    }

    private var selectedSource: LocalFilmSourceOption? {
        sourceOptions.first(where: { $0.id == selectedResourceID }) ?? sourceOptions.first
    }

    private func selectSite(_ id: String) {
        guard let first = sourceOptions.first(where: { $0.site.id == id }) else { return }
        selectedResourceID = first.id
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
                    sourceSites: sites,
                    onSelectSource: { id in selectedResourceID = id },
                    onSelectSite: selectSite
                )
                .id("\(group.id)#\(selectedSource.id)")
            } else {
                EmptyResults(symbol: "film", title: card.title, message: "没有可用来源。", action: "返回") {}
            }
        }
        .accessibilityIdentifier("search.titleGroup.\(group.id)")
    }
}
