import SwiftUI
import Perception
import YingxiaFilmCore

/// No upstream text, URL, or credentials are displayed with a failed search.
enum FilmQueryStatus {
    static func message(_ error: Error) -> String {
        if let failure = error as? TMDBMatch.Failure {
            switch failure.message {
            case "HTTP 401", "HTTP 403":
                return TMDBServiceSettings.load().enabled ? "自定义 TMDB 服务拒绝访问，请检查设置" : "内置 TMDB 目录暂时拒绝访问"
            case "HTTP 500", "HTTP 502", "HTTP 503", "HTTP 504", "HTTP 520", "HTTP 522", "HTTP 524":
                return "TMDB 目录服务暂时异常"
            case "HTTP 429": return "目录请求过于频繁，请稍后再试"
            case "HTTP 404", "HTTP 405":
                let service = TMDBServiceSettings.load().enabled ? "自定义 TMDB" : "内置 TMDB"
                let reason = failure.message == "HTTP 404" ? "未找到资源" : "不支持该请求"
                return "\(service) \(reason)（\(failure.message)）"
            case "HTTP 408": return "TMDB 目录响应超时"
            case "HTTP 400", "HTTP 422": return "TMDB 目录未接受这次查询"
            default:
                if failure.code == "http", failure.message.hasPrefix("HTTP "),
                   let code = Int(failure.message.dropFirst(5)), (100...599).contains(code) {
                    return "TMDB 目录未能响应（HTTP \(code)）"
                }
            }
        }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled: return "TMDB 请求中断，请重试"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
                return "无法安全连接 TMDB 目录"
            case .dataLengthExceedsMaximum: return "TMDB 目录返回的资料过大"
            case .badURL, .unsupportedURL: return "TMDB 服务地址无效，请检查设置"
            case .notConnectedToInternet: return "当前没有网络连接"
            case .timedOut: return "TMDB 目录响应超时"
            case .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return "暂时连不上 TMDB 目录"
            case .cannotParseResponse, .cannotDecodeContentData, .badServerResponse: return "TMDB 目录返回的数据异常"
            default: break
            }
        }
        return error is DecodingError ? "TMDB 目录返回的数据异常" : "暂时无法更新 TMDB 目录"
    }
}

/// Only an explicit tap after both title lookups finish consents to a
/// supplemental search. A subscription or service change invalidates consent.
struct FilmTextResults: View {
    let keyword: String
    let failed: Bool
    let confirmed: Bool
    let confirm: () -> Void
    @Environment(Store.self) private var store
    @Environment(\.isLocalPageActive) private var active
    @State private var search = SearchModel()
    @State private var hits: [SearchVideoResult] = []
    @State private var started = false
    @State private var revision = 0
    @State private var owner: Scope?
    @State private var approved: Choice?
    private struct Choice: Equatable {
        let title: String
        let origin: URL?
        let sites: [Site]
        // Site equality deliberately omits provenance. A remapped source or
        // a different subscription jar must never inherit a prior tap.
        let provenance: [SourceProvenance?]
        let spider: URL?
        let imported: Date?
        let hidden: Int
        let service: String
    }
    private struct Scope: Equatable {
        let choice: Choice
        var title: String { choice.title }
        let confirmed: Bool
        let active: Bool
        let revision: Int
    }
    private var scope: Scope {
        let config = store.subscription
        let sites = config?.sites ?? []
        let choice = Choice(title: keyword, origin: config?.origin, sites: sites,
                            provenance: sites.map(\.provenance), spider: config?.spiderURL, imported: config?.importedAt,
                            hidden: store.hiddenSources.revision, service: TMDBServiceSettings.identity)
        return Scope(choice: choice, confirmed: confirmed && approved == choice, active: active, revision: revision)
    }
    var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                if let config = store.subscription, scope.confirmed {
                    if !hits.isEmpty && owner == scope {
                        Text("补充查找 · 站点结果").font(.headline)
                        ForEach(hits) { result in
                            WithPerceptionTracking {
                                if let site = config.sites.first(where: { $0.id == result.site.id && $0 == result.site && $0.provenance == result.site.provenance }),
                                   !store.hiddenSources.contains(site, origin: config.origin) {
                                    row(result.video, client: CatalogClient(site: site, origin: config.origin, jarURL: config.spiderURL))
                                }
                            }
                        }
                    } else if search.busy || !started {
                        ProgressView("正在查找站点…").font(.footnote)
                    } else {
                        Text(search.total == 0 ? "暂无可搜索的站点" : search.failures.count == search.total ? "站点暂时无法连接" : "资源库中没有找到相关影片")
                            .foregroundStyle(.secondary).font(.subheadline)
                        Button("重新查找") { revision += 1 }.frame(minHeight: 44)
                    }
                } else {
                    if !failed { Text("没有找到相关影片").foregroundStyle(.secondary) }
                    if store.subscription != nil {
                        Button { approved = scope.choice; confirm() } label: {
                            Label("搜索已启用站点", systemImage: "magnifyingglass")
                                .font(.subheadline.weight(.medium)).padding(.horizontal, 16).frame(minHeight: 44)
                                .glassSurface(.regular, in: Capsule())
                        }.accessibilityIdentifier("discover.search.confirmLibrary")
                    }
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
                guard let title = FilmSearchAggregation.titleKey(video), title == FilmTitlePolicy.normalized(owner.title) else { continue }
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
