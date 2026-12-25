#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// Use the existing plugin, folder and file dispatch rules everywhere, including
/// the hero, search results and expanded category view.
struct FilmModuleLink<Label: View>: View {
    let video: Video
    let client: CatalogClient
    let label: () -> Label
    @State private var showConfig = false
    var body: some View {
        Group {
            if let url = ConfigCenter.page(of: video, site: client.site) {
                Button { showConfig = true } label: { label() }
                    .sheet(isPresented: $showConfig) { ConfigCenterView { ConfigCenter.local(url) ?? url } }
            } else {
                RouteLink { CatalogDestination(video: video, client: client) } label: { label() }
            }
        }.buttonStyle(.plain).accessibilityLabel(video.name)
    }
}

struct FilmModuleTile: View {
    let video: Video
    let width: CGFloat
    let wide: Bool
    var body: some View {
        VStack(alignment: wide ? .leading : .center, spacing: 4) {
            PosterImage(url: video.poster, headers: video.posterHeaders, symbol: video.isFolder ? "folder" : "film")
                .frame(width: width, height: wide ? width * 0.56 : width * 1.5).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(video.name).font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.top, 1)
            let detail = wide ? [video.year ?? "", video.category ?? video.remarks].filter { !$0.isEmpty }.joined(separator: " · ") : (video.year ?? video.remarks)
            if !detail.isEmpty { Text(detail).font(.system(size: 11)).opacity(0.62).lineLimit(1) }
        }.frame(width: width, alignment: wide ? .leading : .center).contentShape(Rectangle())
    }
}

struct FilmModuleHero: View {
    let videos: [Video]
    let client: CatalogClient
    @Binding var page: Int
    let running: Bool
    let width: CGFloat
    let height: CGFloat
    @State private var touching = false
    private var current: Int { min(max(page, 0), max(videos.count - 1, 0)) }
    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $page) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    FilmModuleLink(video: video, client: client) {
                        ZStack(alignment: .bottom) {
                            PosterImage(url: video.poster, headers: video.posterHeaders).frame(width: width, height: height).clipped()
                            LinearGradient(stops: [.init(color: .black.opacity(0.14), location: 0), .init(color: .clear, location: 0.48),
                                .init(color: .black.opacity(0.57), location: 0.82), .init(color: .black.opacity(0.72), location: 1)], startPoint: .top, endPoint: .bottom)
                            caption(video).padding(.horizontal, 24).padding(.bottom, 49)
                        }.frame(width: width, height: height).contentShape(Rectangle())
                    }.tag(index)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            .simultaneousGesture(DragGesture(minimumDistance: 7).onChanged { _ in touching = true }.onEnded { _ in touching = false })
            HStack(spacing: 9) {
                ForEach(videos.indices, id: \.self) { i in
                    Circle().fill(.white.opacity(i == current ? 1 : 0.32)).frame(width: 6, height: 6)
                }
            }.padding(.bottom, 13).allowsHitTesting(false).accessibilityHidden(true)
        }
        .frame(width: width, height: height)
        .appOnChange(of: videos.map(\.id)) { _, _ in page = 0 }
        .task(id: running && !touching && videos.count > 1 ? current : -1) {
            guard running, !touching, videos.count > 1 else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.36)) { page = (current + 1) % videos.count }
        }
        .accessibilityIdentifier("film.module.banner")
    }
    private func caption(_ v: Video) -> some View {
        VStack(spacing: 8) {
            Text(v.name).font(.system(size: 32, weight: .bold)).lineLimit(1).minimumScaleFactor(0.82)
            let tags = [v.year ?? "", v.remarks].filter { !$0.isEmpty }.joined(separator: "    ")
            if !tags.isEmpty { Text(tags).font(.subheadline.weight(.medium)).lineLimit(1) }
            let synopsis = v.synopsis.isEmpty ? (v.category ?? "") : v.synopsis
            if !synopsis.isEmpty { Text(synopsis).font(.caption).lineLimit(2).multilineTextAlignment(.center) }
        }.foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 4).frame(maxWidth: .infinity)
    }
}

struct FilmModuleNetwork: View {
    let brand: TMDBCatalog.Brand
    let width: CGFloat
    let active: Bool
    @State private var artworks: [URL] = []
    var body: some View {
        let height = width * 0.48
        return HStack(spacing: 9) {
            Group {
                if let logo = brand.logo {
                    TMDBArtwork(url: logo, maxPixels: 460, fill: false)
                } else {
                    Text(brand.name).font(.title3.bold()).foregroundStyle(.black).lineLimit(2).minimumScaleFactor(0.6)
                }
            }.frame(width: width * 0.37, height: height * 0.64)
            HStack(spacing: 5) {
                ForEach(artworks, id: \.self) { art in
                    TMDBArtwork(url: art, maxPixels: 380).frame(width: width * 0.22, height: width * 0.42)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                if artworks.isEmpty { Image(systemName: "play.rectangle.on.rectangle").font(.largeTitle).foregroundStyle(.gray.opacity(0.38)) }
            }.rotationEffect(.degrees(21)).frame(width: width * 0.50)
        }.frame(width: width, height: height)
            .background(LinearGradient(colors: [.white, Color(red: 0.91, green: 0.88, blue: 0.88)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityLabel(brand.name)
            .task(id: active) {
                guard active, artworks.isEmpty else { return }
                guard let page = try? await TMDBCatalog.page(brand.feed), !Task.isCancelled else { return }
                var seen = Set<URL>()
                artworks = Array(page.items.compactMap(\.poster).filter { seen.insert($0).inserted }.prefix(2))
            }
    }
}
#endif
