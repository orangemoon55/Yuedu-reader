#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// One portrait, its sampled color, and a wordmark. Placed in the header's
/// own coordinate space so iOS 17 scrolls it with the title too.
struct FilmDetailCover: View {
    let paint: DiscoverPaint?
    let width: CGFloat
    let height: CGFloat
    var body: some View {
        ZStack(alignment: .top) {
            if let paint {
                Image(decorative: paint.image, scale: 1).resizable().scaledToFill()
                    .frame(width: width, height: height).clipped()
                    .mask(LinearGradient(stops: [
                        .init(color: .black, location: 0), .init(color: .black, location: 0.58),
                        .init(color: .black.opacity(0.86), location: 0.71), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
            }
            LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: min(135, height * 0.28))
        }.frame(width: width, height: height, alignment: .top)
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct FilmDetailWordmark: View {
    let name: String
    let logo: URL?
    let width: CGFloat
    @State private var aspect: CGFloat?
    var body: some View {
        ZStack(alignment: .bottom) {
            if let logo {
                TMDBArtwork(url: logo, maxPixels: 1100, fill: false, aspect: $aspect)
                    .accessibilityHidden(true)
            }
            if aspect == nil || logo == nil {
                Text(name).font(.system(size: 36, weight: .bold, design: .serif))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.54)
                    .shadow(color: .black.opacity(0.42), radius: 4, y: 2)
                    .padding(.bottom, 6)
            }
        }.frame(width: max(1, min(width * 0.62, 360)), height: min(width * 0.24, 128), alignment: .bottom)
            .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(.isHeader)
    }
}

struct FilmDetailScores: View {
    let item: TMDBCatalog.Item?
    let details: TMDBMatch.Details?
    var chartRating: Double? = nil
    @State private var score: DoubanRating.Score?
    private var workKey: String { item?.key ?? "listing" }
    var body: some View {
        HStack(spacing: 9) {
            if let rating = LocalCatalogSearchPolicy.rating(details?.rating ?? item?.rating), rating > 0 {
                HStack(spacing: 3) {
                    TMDBBadge()
                    Text(rating, format: .number.precision(.fractionLength(1)))
                }.accessibilityElement(children: .combine)
            }
            HStack(spacing: 3) {
                Text("豆").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 12, height: 12).background(Color(red: 0, green: 0.51, blue: 0.18))
                    .accessibilityLabel("豆瓣")
                if let value = score?.value ?? chartRating, value.isFinite, value > 0, value <= 10 {
                    Text(value, format: .number.precision(.fractionLength(1)))
                }
            }.accessibilityElement(children: .combine)
        }.font(.system(size: 12, weight: .semibold)).frame(height: 16)
            .task(id: workKey) { [key = workKey, item] in
                score = nil
                guard let item, item.id > 0 else { return }
                let fresh = await DoubanRating.score(tmdbID: item.id, mediaType: item.mediaType)
                guard !Task.isCancelled, key == workKey else { return }
                score = fresh
            }
    }
}

/// Only the mounted file owner can consume a play intent. While no real
/// file is known this reveals source selection; it never plays a guessed URL.
struct FilmDetailTransport: View {
    let ready: FilmPlayable?
    let fallback: String
    let play: () -> Void
    var body: some View {
        Button(action: play) {
            HStack(spacing: 10) {
                if ready?.busy == true { ProgressView().controlSize(.small) }
                else { Image(systemName: "play.fill").font(.system(size: 16)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(ready == nil ? fallback : ready?.time == nil ? "播放" : "继续播放")
                        .font(.system(size: 14, weight: .semibold))
                    if let caption = ready?.caption {
                        Text(caption).font(.system(size: 11, weight: .medium)).opacity(0.66)
                    }
                }.lineLimit(1).minimumScaleFactor(0.72)
            }.padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 45)
                .background(alignment: .leading) {
                    if let ready, ready.time != nil, let fraction = ready.fraction {
                        GeometryReader { geo in Color.primary.opacity(0.10).frame(width: geo.size.width * CGFloat(fraction)) }
                    }
                }.background(.primary.opacity(0.16)).clipShape(Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain).disabled(ready?.busy == true)
            .accessibilityIdentifier("discover.playback.reveal")
    }
}
#endif
