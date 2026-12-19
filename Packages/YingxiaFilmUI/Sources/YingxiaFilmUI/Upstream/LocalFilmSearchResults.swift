#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// A value-only link owns the escaping destination closure, not GlobalSearchView or its model.
struct LocalFilmSearchResultLink: View {
    let card: LocalFilmSearchCard
    let origin: URL
    let jarURL: URL?
    let listed: Bool

    var body: some View {
        let group = card.group
        let origin = origin
        let jarURL = jarURL
        let card = card
        let listed = listed
        RouteLink {
            LocalFilmGroupDestination(card: card, origin: origin, jarURL: jarURL)
        } label: {
            LocalFilmSearchCardView(card: card, listed: listed)
        }
        .cardButton()
        .id(group.id)
        .accessibilityIdentifier("search.result.group." + group.id)
    }
}

/// Only immutable presentation values reach a row; it never observes the streaming search store.
private struct LocalFilmSearchCardView: View {
    let card: LocalFilmSearchCard
    let listed: Bool
    @ScaledMetric(relativeTo: .body) private var scaledPosterWidth: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        WithPerceptionTracking {
            if listed { row } else { poster }
        }
    }

    private var row: some View {
        HStack(alignment: .top, spacing: Layout.cardSpacing) {
            let width = min(scaledPosterWidth, Layout.posterMin)
            Color.clear.frame(width: width, height: width * 1.5)
                .overlay { PosterImage(url: card.group.video.poster, headers: card.group.video.posterHeaders) }
                .posterClip(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(card.title).font(.headline).foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                if !card.detail.isEmpty {
                    Text(card.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                // Video has no rating field: no stars, zero score or guessed rating is rendered.
                if !card.qualitySummary.isEmpty {
                    Text(card.qualitySummary).font(.caption.weight(.medium)).foregroundStyle(Brand.accent)
                        .lineLimit(2)
                }
                if !card.synopsis.isEmpty {
                    Text(card.synopsis).font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 3)
                }
                Text(card.sourceSummary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Layout.cardSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("查看各来源资源并选择播放线路")
    }

    private var poster: some View {
        VStack(alignment: .leading, spacing: 4) {
            LocalSitePosterCard(video: card.group.video, landscape: false)
            if !card.detail.isEmpty {
                Text(card.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if !card.qualitySummary.isEmpty {
                Text(card.qualitySummary).font(.caption2).foregroundStyle(Brand.accent).lineLimit(1)
            }
            Text(card.sourceSummary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
