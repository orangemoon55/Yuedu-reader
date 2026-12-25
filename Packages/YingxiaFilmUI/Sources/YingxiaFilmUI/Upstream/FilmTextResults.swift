import SwiftUI
import Perception
import YingxiaFilmCore

/// No upstream text, URL, or credentials are displayed with a failed search.
enum FilmQueryStatus {
    static func message(_ error: Error) -> String {
        if let failure = error as? TMDBMatch.Failure {
            switch failure.message {
            case "HTTP 401", "HTTP 403": return "目录服务拒绝了请求，请检查 TMDB 设置"
            case "HTTP 429": return "目录请求过于频繁，请稍后再试"
            default: break
            }
        }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet: return "当前没有网络连接"
            case .timedOut, .cannotConnectToHost, .cannotFindHost: return "暂时连不上目录服务"
            default: break
            }
        }
        return "目录暂时不可用，请重试"
    }
}

/// A committed search can still return actual library titles when the metadata
/// service has no title or fails. This is a small section in the same path, not
/// a second router. Never send a stream of incomplete IME edits to providers.
struct FilmTextResults: View {
    let keyword: String
    let failed: Bool
    let loading: Bool
    let failure: String
    let confirmed: Bool
    let confirm: () -> Void
    let retry: () -> Void
    @Environment(Store.self) private var store
    @Environment(\.isLocalPageActive) private var active
    @State private var search = SearchModel()
    @State private var hits: [SearchVideoResult] = []
    @State private var started = false
    @State private var revision = 0
    @State private var owner: Scope?
    private struct Scope: Equatable {
        let title: String
        let origin: URL?
        let sites: [Site]
        let imported: Date?
        let hidden: Int
        let confirmed: Bool
        let active: Bool
        let revision: Int
    }
    private var scope: Scope {
        let config = store.subscription
        return Scope(title: keyword, origin: config?.origin, sites: config?.sites ?? [], imported: config?.importedAt,
                     hidden: store.hiddenSources.revision, confirmed: confirmed, active: active, revision: revision)
    }
    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                if let config = store.subscription, confirmed {
                    if !hits.isEmpty && owner == scope {
                        Text("资源库").font(.headline)
                        ForEach(hits) { result in
                            WithPerceptionTracking {
                                if let site = config.sites.first(where: { $0.id == result.site.id && $0 == result.site && $0.provenance == result.site.provenance }),
                                   !store.hiddenSources.contains(site, origin: config.origin) {
                                    row(result.video, client: CatalogClient(site: site, origin: config.origin, jarURL: config.spiderURL))
                                }
                            }
                        }
                    } else if search.busy || !started {
                        if !loading { ProgressView("正在查找资源库…").font(.footnote) }
                    } else if !loading {
                        Text(search.total == 0 ? "暂无可搜索的站点" : search.failures.count == search.total ? "站点暂时无法连接" : "资源库中没有找到相关影片")
                            .foregroundStyle(.secondary).font(.subheadline)
                        Button("重新查找") { revision += 1 }.frame(minHeight: 44)
                    }
                } else if !loading {
                    if !failed { Text("没有找到相关影片").foregroundStyle(.secondary) }
                    if store.subscription != nil {
                        Button(action: confirm) { Label("在资源库查找", systemImage: "magnifyingglass").frame(minHeight: 44) }
                    }
                }
                if failed && hits.isEmpty {
                    Button(action: retry) { Label(failure, systemImage: "arrow.clockwise").font(.footnote).frame(minHeight: 44) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.top, 16)
            .task(id: scope) { await start(scope) }
            .task(id: search.publicationRevision) { await publish() }
            .onDisappear { search.suspend() }
            .accessibilityIdentifier("discover.search.library")
        }
    }
    private func row(_ video: Video, client: CatalogClient) -> some View {
        RouteLink { CatalogDestination(video: video, client: client) } label: {
            HStack(spacing: 14) {
                PosterImage(url: video.poster, headers: video.posterHeaders).frame(width: 80, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text(video.name).font(.headline).lineLimit(2)
                    Text([video.year ?? "", video.category ?? "", video.remarks].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    if !video.synopsis.isEmpty { Text(video.synopsis).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }.frame(height: 136).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func start(_ input: Scope) async {
        search.reset(); hits.removeAll(); started = false; owner = nil
        guard input.active, input.confirmed, !input.title.isEmpty, let config = store.subscription else { return }
        if loading {
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
        }
        guard !Task.isCancelled, scope == input else { return }
        let source = store
        search.currentCatalog = { [weak source] in source?.subscription }
        search.order = store.sourceOrder
        search.search(input.title, config: config) { [hidden = store.hiddenSources] site in
            hidden.contains(site, origin: config.origin)
        }
        search.selectGroup(nil)
        owner = input; started = true
        await publish()
    }
    private func publish() async {
        guard let owner, owner == scope, search.keyword == owner.title else { return }
        let revision = search.publicationRevision
        let input = search.items
        let work = Task.detached(priority: .utility) { () -> [SearchVideoResult] in
            var seen = Set<[String]>(), output: [SearchVideoResult] = []
            for result in input {
                if Task.isCancelled || output.count >= 60 { break }
                let video = result.video
                guard let title = FilmSearchAggregation.titleKey(video), title.localizedStandardContains(FilmTitlePolicy.normalized(owner.title)) else { continue }
                let key = [title, video.year ?? "", video.category ?? ""]
                if seen.insert(key).inserted { output.append(result) }
            }
            return output
        }
        let fresh = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled, self.owner == owner, owner == scope, search.publicationRevision == revision else { return }
        hits = fresh
    }
}
