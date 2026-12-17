import SwiftUI
import YingxiaFilmCore

/// A frozen, source-scoped chooser. It receives all resources directly from the search
/// tap and never queries a live result index after navigation has begun.
struct LocalFilmGroupDestination: View {
    let card: LocalFilmSearchCard
    let origin: URL
    let jarURL: URL?
    private var group: SearchVideoGroup { card.group }

    private var qualities: [String] {
        Array(Set(group.resources.map { card.choices[$0.id]?.label ?? FilmResourceQuality.label(for: $0.video) })).sorted { lhs, rhs in
            let left = qualitySort(lhs), right = qualitySort(rhs)
            return left == right ? lhs < rhs : left > right
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 16) {
                    Color.clear.frame(width: 92, height: 138)
                        .overlay { PosterImage(url: group.video.poster, headers: group.video.posterHeaders) }
                        .posterClip(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        Text(card.title).font(.title2.weight(.bold)).lineLimit(3)
                        if let year = group.video.year, !year.isEmpty {
                            Text(year).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Text("\(group.resources.count) 个来源").font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(qualities, id: \.self) { quality in
                                Text(quality).font(.caption.weight(.semibold))
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !card.synopsis.isEmpty {
                    Text(card.synopsis).font(.subheadline).foregroundStyle(.secondary).lineLimit(5)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("选择来源与画质").font(.headline)
                    Text("画质来自站点返回的信息；未标注时显示“画质待确认”。").font(.footnote).foregroundStyle(.secondary)
                    ForEach(group.resources) { resource in
                        resourceButton(resource)
                    }
                }
                .padding(16)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .screenBackdrop()
        .screenTitle(card.title)
        .accessibilityIdentifier("search.titleGroup.\(group.id)")
    }

    private func resourceButton(_ resource: SearchVideoResult) -> some View {
        let site = resource.site
        let video = resource.video
        let client = CatalogClient(site: site, origin: origin, jarURL: jarURL)
        let choice = card.choices[resource.id] ?? FilmResourceQuality.best(for: video)
        let quality = choice.label
        return RouteLink {
            CatalogDestination(video: video, client: client, autoPlayOnOpen: true,
                               preferredFlag: choice.flag, preferredEpisode: choice.episodeID)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.rectangle.fill").font(.title3).foregroundStyle(Brand.accent)
                    .frame(width: 42, height: 42)
                    .background(Brand.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(SourceLabel(site.name).text).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(video.remarks.isEmpty ? quality : LocalCatalogBoundedText.display(video.remarks, limit: 80).text)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                Text(quality).font(.caption.weight(.bold)).lineLimit(1)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(SourceLabel(site.name).text)，\(quality)")
        .accessibilityIdentifier("search.titleGroup.resource.\(resource.id)")
    }

    private func qualitySort(_ quality: String) -> Int {
        if quality.hasPrefix("8K") { return 8 }
        if quality.hasPrefix("4K") { return 6 }
        if quality.hasPrefix("2K") { return 5 }
        if quality.hasPrefix("1080P") { return 4 }
        if quality.hasPrefix("720P") { return 3 }
        switch quality {
        case "蓝光": return 2
        case "高清": return 1
        default: return 0
        }
    }
}
