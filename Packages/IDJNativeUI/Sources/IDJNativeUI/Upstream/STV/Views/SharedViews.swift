import SwiftUI
import UIKit

enum Fmt {
    static func count(_ n: Int) -> String {
        if n >= 100_000_000 { return String(format: "%.1f亿", Double(n) / 100_000_000) }
        if n >= 10_000 { return String(format: "%.1f万", Double(n) / 10_000) }
        return "\(n)"
    }
    static func duration(_ sec: Int) -> String { String(format: "%d:%02d", sec / 60, sec % 60) }
    /// h:mm:ss for long videos (mm:ss under an hour).
    static func clock(_ sec: Int) -> String { sec >= 3600 ? String(format: "%d:%02d:%02d", sec / 3600, sec / 60 % 60, sec % 60) : duration(sec) }
    static func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
    /// Short meta line, e.g. "剧 / 80集" or "1.2万播放".
    static func meta(_ s: HGSeries) -> String {
        if s.source.isLongVideo {
            let parts = [s.duration > 0 ? clock(s.duration) : s.episodeCount > 1 ? "\(s.episodeCount)集" : nil, s.playCount > 0 ? count(s.playCount) + "观看" : nil]
                .compactMap { $0 }
            // TVBox / 采集站 cards have neither: their remark ("更新至12集", "HD") is the only meta there is.
            return parts.isEmpty ? (s.source.isDynamic ? s.subtitle ?? "" : "") : parts.joined(separator: " · ")
        }
        if s.episodeCount > 0 && s.playCount > 0 { return "\(s.episodeCount)集 · \(count(s.playCount))热度" }
        if s.episodeCount > 0 { return "\(s.episodeCount)集" }
        if s.playCount > 0 { return count(s.playCount) + "热度" }
        return s.subtitle ?? ""
    }
    /// Resume line. Single long videos resume by time, anything with episodes by episode (also multi-episode TVBox titles).
    static func resume(_ p: WatchProgress) -> String {
        p.series.source.isLongVideo && p.episodeIndex == 0 && p.series.episodeCount <= 1 ? "看到 " + clock(Int(p.seconds)) : "看到第\(p.episodeNumber)集"
    }
}

// MARK: Navigation

/// A rank board: a titled, pageable list (hongguo rank sub or huangguo channel).
struct BoardSpec: Hashable, Identifiable {
    enum Kind: Hashable { case hongguo(HGRankGenre, HGRankSub), huangguo(HuangguoChannel), site(DramaSource, SiteCategory) }
    let kind: Kind
    var id: String {
        switch kind {
        case .hongguo(let g, let s): "hg-\(g.rawValue)-\(s.rawValue)"
        case .huangguo(let c): "hu-" + c.id
        case .site(let src, let c): "site-\(src.rawValue)-\(c.id)"
        }
    }
    var title: String {
        switch kind {
        case .hongguo(let g, let s): (g == .all ? "" : g.label) + s.label + "榜"
        case .huangguo(let c): c.title.hasSuffix("榜") ? c.title : c.title + "榜"
        case .site(_, let c): c.title
        }
    }
    var isRank: Bool {
        switch kind {
        case .hongguo: true
        case .huangguo: false
        case .site(_, let c): c.isRank
        }
    }
    func fetch(_ prev: HGPage, _ seen: [HGSeries]) async throws -> HGPage {
        switch kind {
        case .hongguo(let g, let s):
            return try await HongguoClient.shared.rank(sub: s, genre: g, offset: prev.nextOffset ?? 0, seenIds: seen.map(\.seriesId))
        case .huangguo(let c):
            return try await HuangguoClient.shared.list(c, page: max(1, prev.nextOffset ?? 1))
        case .site(let src, let c):
            #if DEBUG
            if let fx = HeroFixtures.page(src, c) { return fx }
            #endif
            if src.pluginID != nil {
                return try await JSVideoProvider(source: src).listBoard(c, prev: prev, seenIds: seen.map(\.seriesId))
            }
            guard let p = Sites.provider(src) else { throw ProviderError.unsupported(src.label) }
            return try await p.list(c, page: max(1, prev.nextOffset ?? 1))
        }
    }
}

enum Route: Hashable {
    case series(HGSeries)
    case board(BoardSpec)
    case play(HGSeries, Int?)
    case actor(HGCelebrity)
    case search
    case searchFromSource(DramaSource)
    case searchInFolder(String)
    case searchFor(String, source: DramaSource? = nil)
    case actorRank
    case favorites
    case history
    case sources
    case licenses
    case plugins
    case contentFilter
    case tvboxConfig
    case webdav
    case runtimeStatus
}

struct ZoomNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    var zoomNS: Namespace.ID? { get { self[ZoomNamespaceKey.self] } set { self[ZoomNamespaceKey.self] = newValue } }
}

extension View {
    /// iOS 18+ zoom transition source; no-op on 17.
    @ViewBuilder func zoomSource(_ id: String, _ ns: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let ns { self.matchedTransitionSource(id: id, in: ns) } else { self }
    }
    @ViewBuilder func zoomDestination(_ id: String, _ ns: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let ns { self.navigationTransition(.zoom(sourceID: id, in: ns)) } else { self }
    }
    func routes() -> some View {
        navigationDestination(for: Route.self) { r in
            switch r {
            case .series(let s): DramaDetailView(series: s)
            case .board(let b): BoardListView(board: b)
            case .play(let s, let i): VerticalPlayerView(series: s, startIndex: i)
            case .actor(let a): ActorView(actor: a)
            case .search: SearchView()
            case .searchFromSource(let source): SearchView(initialSource: source)
            case .searchInFolder(let id): SearchView(initialFolderID: id)
            case .searchFor(let query, let source): SearchView(initialQuery: query, initialSource: source)
            case .actorRank: ActorRankView()
            case .favorites: LibraryListView(kind: .favorites)
            case .history: LibraryListView(kind: .history)
            case .sources: SourcesView()
            case .licenses: LicensesView()
            case .plugins: PluginsView()
            case .contentFilter: ContentFilterSettingsView().dsNavigation("内容过滤")
            case .tvboxConfig: TVBoxConfigView()
            case .webdav: WebDAVSyncView()
            case .runtimeStatus: IDJRuntimeStatusView()
            }
        }
    }
}

extension View {
    /// Use at the destination, not the link: covers value, Boolean and inline pushes.
    func dramaNativeBackSwipe() -> some View {
        overlay(InteractivePopEnabler().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// A child of the pushed controller. UIKit owns the transition, cancellation and
/// NavigationStack binding. Don't install a pan, invoke dismiss or replace nav.delegate.
struct InteractivePopEnabler: UIViewControllerRepresentable {
    @Environment(\.rootTabActive) private var tabActive
    private let blocked: Bool

    init(blocked: Bool = false) { self.blocked = blocked }

    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ controller: Probe, context: Context) {
        controller.blocked = blocked || !tabActive
        controller.refresh()
    }
    static func dismantleUIViewController(_ controller: Probe, coordinator: ()) {
        controller.detach()
    }

    final class Probe: UIViewController, UIGestureRecognizerDelegate {
        var blocked = false
        private var appeared = false
        private weak var page: UIViewController?
        private weak var pop: UIGestureRecognizer?
        private weak var savedDelegate: UIGestureRecognizerDelegate?
        private var savedEnabled = false
        private weak var alternate: UIGestureRecognizer?
        private var alternateEnabled = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            appeared = true
            refresh()
        }

        // Not willDisappear: an interactive pop may still be cancelled.
        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            appeared = false
            detach()
        }

        func refresh() {
            guard appeared, let nav = navigationController, nav.viewControllers.count > 1 else { return }
            var destination: UIViewController = self
            while let parent = destination.parent, parent !== nav { destination = parent }
            guard nav.topViewController === destination else { return }

            // As in the host reader, constrain iOS 26's native content pop to
            // the first 30 pt. Earlier systems use UIKit's physical edge only.
            let edge = nav.interactivePopGestureRecognizer
            var selected = edge
            if #available(iOS 26.0, *), let content = nav.interactiveContentPopGestureRecognizer {
                selected = content
            }
            guard let gesture = selected, gesture.state == .possible else { return }
            if pop !== gesture || gesture.delegate !== self {
                detach()
                // Adjacent destinations may finish their callbacks in either order.
                (gesture.delegate as? Probe)?.detach()
                page = destination
                pop = gesture
                savedDelegate = gesture.delegate
                savedEnabled = gesture.isEnabled
                if gesture !== edge {
                    alternate = edge
                    alternateEnabled = edge?.isEnabled ?? false
                }
                gesture.delegate = self
            }
            alternate?.isEnabled = false
            gesture.isEnabled = true
        }

        func detach() {
            if let pop, pop.delegate === self {
                pop.delegate = savedDelegate
                pop.isEnabled = savedEnabled
                alternate?.isEnabled = alternateEnabled
            }
            page = nil
            pop = nil
            alternate = nil
            savedDelegate = nil
        }

        private var canBegin: Bool {
            guard appeared, !blocked, viewIfLoaded?.window != nil,
                  let nav = navigationController, let page,
                  nav.topViewController === page, nav.viewControllers.count > 1,
                  nav.transitionCoordinator == nil,
                  nav.presentedViewController == nil, page.presentedViewController == nil else { return false }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard canBegin, let container = gestureRecognizer.view, container.bounds.width > 0 else { return false }
            let x = touch.location(in: container).x
            return (0...30).contains(x)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard canBegin, let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  pan.numberOfTouches <= 1 else { return false }
            let delta = pan.translation(in: pan.view)
            let direction = delta == .zero ? pan.velocity(in: pan.view) : delta
            return direction == .zero || (direction.x > 0 && direction.x >= abs(direction.y))
        }

        // Defer scroll pans only for a qualifying edge touch, never a button tap.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}

// MARK: Common views

struct ErrorStateView: View {
    let error: Error
    let retry: () -> Void
    @State private var verify: VerifyTarget?
    private var title: String {
        guard let t = error.verifyTarget else { return "加载失败" }
        // 黄果 never auto-solves (issue #12): the user verifies in the visible sheet.
        return t.source == .huangguo ? "需要验证" : "需要站点验证（自动验证未通过）"
    }
    var body: some View {
        VStack(spacing: 0) {
            DSEmptyState(title, systemImage: error.verifyTarget == nil ? "wifi.exclamationmark" : "shield.lefthalf.filled", message: error.localizedDescription)
                .padding(.bottom, -22)
            HStack(spacing: 10) {
                if let t = error.verifyTarget {
                    Button { verify = t } label: { PillButtonLabel(title: "去验证", small: true) }
                }
                Button { CFSolver.shared.resetCooldown(); retry() } label: {
                    if error.verifyTarget == nil { PillButtonLabel(title: "重试", small: true) } else { MiniButtonLabel(title: "重试") }
                }
            }
            .buttonStyle(PressScale())
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 36)
        .sheet(item: $verify) { t in SiteVerifySheet(target: t, onDone: retry) }
        .task {
            #if DEBUG
            // Screenshot hook: STV_AUTO_VERIFY=1 opens the verify sheet straight away.
            if ProcessInfo.processInfo.environment["STV_AUTO_VERIFY"] == "1", let t = error.verifyTarget { verify = t }
            #endif
        }
    }
}

enum Catalog {
    @MainActor private static var details: [String: HGSeriesDetail] = [:]

    /// Legacy watch-history / cloud-sync items may carry `.hongguo` even after the user installed and updated
    /// the external `com.iduanju.hongguo` plugin. Route them transparently to the active plugin so plugin updates
    /// immediately apply to existing history records too (instead of hitting the stale built-in HongguoClient).
    nonisolated static func effectiveSource(for source: DramaSource) -> DramaSource {
        guard source == .hongguo else { return source }
        if let rec = PluginStore.snapshot("com.iduanju.hongguo"), rec.enabled {
            return .plugin(rec.id)
        }
        return source
    }

    /// Invalidates cached series details for a plugin (called on install / update / uninstall / toggle / clearData).
    @MainActor static func invalidate(pluginID: String) {
        let prefix = "p.\(pluginID):"
        details = details.filter { key, _ in
            if key.hasPrefix(prefix) { return false }
            if pluginID == "com.iduanju.hongguo", key.hasPrefix("hongguo:") { return false }
            return true
        }
        if pluginID == "com.iduanju.hongguo" {
            Task { await HongguoClient.shared.clearResolveCache() }
        }
    }

    @MainActor static func invalidate(seriesID: String) {
        details.removeValue(forKey: seriesID)
    }

    @MainActor static func detail(_ s: HGSeries) async throws -> HGSeriesDetail {
        if let d = details[s.id] { return d }
        let eff = effectiveSource(for: s.source)
        let d: HGSeriesDetail
        switch eff {
        case .hongguo: d = try await HongguoClient.shared.detail(seriesId: s.seriesId, web: false)
        case .huangguo: d = try await HuangguoClient.shared.detail(s)
        default:
            guard let p = Sites.provider(eff) else { throw ProviderError.unsupported(eff.label) }
            var routed = s
            routed.source = eff
            d = try await p.detail(routed)
        }
        // live lists are cached (and refreshed) by the TVBox engine; their groups depend on what the user unlocked
        if eff.tvboxLiveUID == nil { details[s.id] = d }
        return d
    }

    /// 红果 second pass: cast / tags / rating from the official site, merged into the cached detail.
    @MainActor static func enriched(_ s: HGSeries, _ d: HGSeriesDetail) async -> HGSeriesDetail? {
        guard effectiveSource(for: s.source) == .hongguo, d.cast.isEmpty, d.tags.isEmpty,
              let w = try? await HongguoClient.shared.webDetail(seriesId: s.seriesId) else { return nil }
        let out = HongguoClient.enrich(details[s.id] ?? d, with: w)
        details[s.id] = out
        return out
    }
    static func resolve(_ s: HGSeries, _ ep: HGEpisode) async throws -> HGResolvedVideo {
        let eff = effectiveSource(for: s.source)
        switch eff {
        case .hongguo: return try await HongguoClient.shared.resolve(seriesId: s.seriesId, vid: ep.vid)
        case .huangguo: return try await HuangguoClient.shared.resolve(seriesId: s.seriesId, episode: ep)
        default:
            guard let p = Sites.provider(eff) else { throw ProviderError.unsupported(eff.label) }
            var routed = s
            routed.source = eff
            return try await p.resolve(routed, ep)
        }
    }
}

#if DEBUG
/// DEBUG `STV_FIXTURE_SITES=1`: long-video boards return neutral placeholder items whose covers are
/// solid colours (`fixture://RRGGBB`), so hero/grid layout can be screenshotted without any real site imagery.
enum HeroFixtures {
    static var on: Bool { ProcessInfo.processInfo.environment["STV_FIXTURE_SITES"] == "1" }
    static let colors = ["3D5A80", "98C1D9", "EE6C4D", "293241", "6A994E", "BC4749", "F2CC8F", "81B29A"]
    static func page(_ s: DramaSource, _ c: SiteCategory) -> HGPage? {
        guard on else { return nil }
        let items = (0..<8).map { i in
            HGSeries(source: s, seriesId: "fx-\(c.id)-\(i)", title: "示例影片 \(c.title) 第 \(i + 1) 部（占位数据）",
                     cover: "fixture://" + colors[(i + c.id.count) % colors.count], subtitle: "2026-11-0\(i % 9 + 1)",
                     duration: 1800 + i * 431, playCount: 12_000 * (i + 1), orientation: "landscape",
                     tags: ["标签一", "标签二", "高清"], page: nil)
        }
        return HGPage(items: items, hasMore: false)
    }
}
#endif
