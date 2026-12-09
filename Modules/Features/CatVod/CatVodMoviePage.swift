import SwiftUI

struct CatVodMoviePage: View {
    let sourceID: String
    let siteKey: String
    let videoID: String
    let title: String
    @EnvironmentObject private var store: BookStore
    @ObservedObject private var library = MediaHubLibrary.shared
    @State private var detail: CatVodVideo?
    @State private var failure: String?
    @State private var routeID = ""
    @State private var retry = 0
    @State private var session: YingxiaCatVodPlaybackSession?
    var body: some View {
        List {
            if let detail {
                HStack(alignment: .top) {
                    FilmPoster(sourceID: sourceID, raw: detail.poster).frame(width: 100, height: 145).clipped()
                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail.title).font(.title2.bold())
                        Text([detail.year, detail.area, detail.remarks].filter { !$0.isEmpty }.joined(separator: " · "))
                        Button(isSaved ? "取消收藏" : "收藏") { bookmark(detail) }
                    }
                }
                if !detail.summary.isEmpty { Text(ReaderHTMLUtilities.displayText(fromHTMLFragment: detail.summary)) }
                if !detail.actor.isEmpty { Text(detail.actor).font(.caption) }
                Picker("线路", selection: $routeID) {
                    ForEach(detail.routes) { Text($0.name).tag($0.id) }
                }
                if let route = detail.routes.first(where: { $0.id == routeID }) {
                    ForEach(route.episodes) { episode in
                        Button(episode.title) {
                            session = YingxiaCatVodPlaybackSession(sourceID: sourceID, siteKey: siteKey,
                                detail: detail, route: route, episode: episode)
                        }
                    }
                }
            } else if failure == nil { ProgressView() }
            if let failure { Text(failure).foregroundStyle(.red); Button("重试") { retry += 1 } }
        }.navigationTitle(title)
        .task(id: retry) {
            do {
                let next = try await CatVodCatalog.shared.detail(sourceID: sourceID, siteKey: siteKey, videoID: videoID)
                try Task.checkCancellation(); detail = next; routeID = next.routes.first?.id ?? ""; failure = nil
            } catch { if !Task.isCancelled { failure = CatVodCatalog.message(error) } }
        }
        .fullScreenCover(item: $session, onDismiss: { session?.close(); session = nil }) { playing in
            FilmPlayerView(session: playing) { playing.close(); session = nil }.environmentObject(store)
        }
    }
    private var isSaved: Bool { library.contains(sourceID: sourceID, siteKey: siteKey, videoID: videoID) }
    private func bookmark(_ detail: CatVodVideo) {
        let item = MediaHubLibraryItem(sourceID: sourceID, siteKey: siteKey, videoID: videoID,
            title: detail.title, poster: detail.poster, kind: .film, siteName: siteKey)
        do { if isSaved { try library.remove(item) } else { try library.save(item) } }
        catch { failure = error.localizedDescription }
    }
}
