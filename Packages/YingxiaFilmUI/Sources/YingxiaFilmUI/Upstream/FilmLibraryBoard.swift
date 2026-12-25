#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

extension EnvironmentValues {
    @Entry var filmLibraryAddRequest: UUID? = nil
    @Entry var filmSearchOrigin: AppSection = .home
}
struct FilmModuleChromeKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
struct FilmLibraryRootKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Diffuse tint common to the two collection boards. No image or network dependency.
struct FilmBoardBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            LinearGradient(colors: [.cyan.opacity(0.035), .pink.opacity(0.09), .indigo.opacity(0.10), .clear],
                           startPoint: .top, endPoint: .bottomTrailing)
            RadialGradient(colors: [.purple.opacity(scheme == .dark ? 0.13 : 0.055), .clear],
                           center: .leading, startRadius: 0, endRadius: 350)
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

extension View {
    func filmBoardTile() -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.78),
                   in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// ResourceLibraryViewController / ResourceLibraryCardCell: independent server
/// and module boards. Addresses, credentials and raw request headers are never labels.
struct FilmLibraryBoard: View {
    @Environment(Store.self) private var store
    @Environment(\.openRoute) private var openRoute
    @Environment(\.isLocalPageActive) private var active
    @Environment(\.filmLibraryAddRequest) private var addRequest
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene
    @State private var drives: [CloudFilesDrive] = []
    @State private var editing = false
    @State private var showingAdd = false
    @State private var next: FilmLibraryAction?
    @State private var serverForm: AListServer?
    @State private var filter: LocalSourceGroup?
    @State private var visible = false
    @State private var query = ""

    private var columns: [GridItem] {
        type.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 138, maximum: 220), spacing: 14)]
    }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func matches(_ title: String) -> Bool { term.isEmpty || title.localizedStandardContains(term) }
    private func reload() { if active { drives = CloudFiles.drives() } }

    var body: some View {
        WithPerceptionTracking {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if editing { management }
                    servers
                    modules
                    quickLinks
                }.padding(.leading, 18).padding(.trailing, 16).padding(.vertical, 16)
            }
            .background { FilmBoardBackground() }
            .navigationTitle("资源库").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? "完成" : "编辑") { editing.toggle() }
                        .fontWeight(.semibold).accessibilityIdentifier("film.library.edit")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingAdd = true } label: { Label("添加资源库", systemImage: "plus") }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索服务器与模块")
            .scrollDismissesKeyboard(.interactively)
            .preference(key: FilmLibraryRootKey.self, value: active && visible)
            .onAppear { visible = true; reload() }
            .onDisappear { visible = false }
            .appOnChange(of: active) { _, value in if value { reload() } }
            .appOnChange(of: scene) { _, phase in if phase == .active { reload() } }
            .appOnChange(of: addRequest) { _, _ in if active && visible { showingAdd = true } }
            .sheet(isPresented: $showingAdd, onDismiss: finishAdding) {
                FilmAddLibrarySheet { action in next = action; showingAdd = false }
                    .presentationDetents([.fraction(0.68), .large]).presentationDragIndicator(.visible)
            }
            .sheet(item: $serverForm, onDismiss: reload) { server in
                AListServerForm(server: server, saved: reload)
            }
            .accessibilityIdentifier("film.library.board")
        }
    }

    private var servers: some View {
        let shown = drives.filter { matches($0.name) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("媒体服务器").font(.subheadline.bold()).foregroundStyle(.secondary)
                Spacer()
                RouteLink { CloudFilesView() } label: { Label("管理", systemImage: "slider.horizontal.3").font(.caption) }
            }
            if shown.isEmpty {
                emptyTile(drives.isEmpty ? "添加服务器或网盘" : "无匹配的服务器", add: drives.isEmpty)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(shown) { drive in driveTile(drive) }
                }
            }
        }
    }

    @ViewBuilder private func driveTile(_ drive: CloudFilesDrive) -> some View {
        if editing, case .alist(let server) = drive {
            Button { serverForm = server } label: { driveLabel(drive, mark: "pencil") }.buttonStyle(.plain)
        } else if editing {
            RouteLink { CloudDriveView() } label: { driveLabel(drive, mark: "person.fill") }.buttonStyle(.plain)
        } else {
            RouteLink { CloudFolderView(drive: drive, folder: drive.root, name: drive.name) } label: {
                driveLabel(drive, mark: "chevron.right")
            }.buttonStyle(.plain).contextMenu {
                if case .alist(let server) = drive {
                    Button("编辑服务器", systemImage: "pencil") { serverForm = server }
                }
                RouteLink { CloudFilesView() } label: { Label("管理来源", systemImage: "slider.horizontal.3") }
            }
        }
    }

    private func driveLabel(_ drive: CloudFilesDrive, mark: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: drive.symbol).font(.title2).foregroundStyle(drive.tint)
                Spacer()
                Image(systemName: mark).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(drive.name).font(.subheadline.bold()).lineLimit(2)
            Text(driveKind(drive)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .padding(16).filmBoardTile().contentShape(Rectangle())
    }
    private func driveKind(_ drive: CloudFilesDrive) -> String {
        guard case .alist(let server) = drive else { return "网盘" }
        if server.isEmby { return "Emby / Jellyfin" }
        return server.isWebDAV ? "WebDAV" : "AList / OpenList"
    }

    @ViewBuilder private var modules: some View {
        WithPerceptionTracking {
            let config = store.subscription
            let sites = config.map { moduleList($0) } ?? []
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("模块").font(.subheadline.bold())
                    Text("\(sites.count)").font(.caption.weight(.medium)).monospacedDigit()
                    if store.importing { ProgressView().controlSize(.small) }
                    Spacer()
                    Menu {
                        Button("全部") { filter = nil }
                        Button("猫源") { filter = .subscription }
                        Button("Python") { filter = .python }
                    } label: {
                        Label(filter == .python ? "Python" : filter == .subscription ? "猫源" : "全部",
                              systemImage: "line.3.horizontal.decrease.circle").font(.caption).frame(minHeight: 36)
                    }.accessibilityIdentifier("film.library.filter")
                }.foregroundStyle(.secondary)
                if let config, !sites.isEmpty {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(sites) { site in
                            WithPerceptionTracking { moduleTile(site, config: config) }
                        }
                    }
                } else if !store.importing {
                    emptyTile(term.isEmpty ? "添加订阅或 Python 来源" : "无匹配模块", add: term.isEmpty)
                }
            }
        }
    }

    private func moduleList(_ config: Subscription) -> [Site] {
        let available = store.homeSourceSites(config).filter { site in
            matches(SourceLabel(site.name).text) && (filter == nil || store.localSourceGroup(for: site) == filter)
        }
        return store.pinnedSources.arrange(available, origin: config.origin)
    }
    @ViewBuilder private func moduleTile(_ site: Site, config: Subscription) -> some View {
        let pinned = store.pinnedSources.contains(site, origin: config.origin)
        let group = store.localSourceGroup(for: site)
        let label = VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "square.grid.2x2.fill").font(.body).padding(6)
                    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                if editing || pinned {
                    Image(systemName: pinned ? "pin.fill" : "pin").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Text(SourceLabel(site.name).text).font(.subheadline.bold()).lineLimit(2)
            Text((group == .python ? "Python" : "订阅") + " · " + engine(site.runtime))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .padding(16).filmBoardTile().contentShape(Rectangle())
        if editing {
            Button { store.pinnedSources.toggle(site, origin: config.origin) } label: { label }
                .accessibilityHint(pinned ? "取消置顶" : "置顶模块").buttonStyle(.plain)
        } else {
            RouteLink { FilmModuleDestination(site: site, origin: config.origin) } label: { label }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(pinned ? "取消置顶" : "置顶模块", systemImage: pinned ? "pin.slash" : "pin") {
                        store.pinnedSources.toggle(site, origin: config.origin)
                    }
                    Button("管理来源", systemImage: "gearshape") {
                        openRoute?(Route { AnyView(LocalSourceSettingsView(kind: group)) })
                    }
                }
        }
    }
    private func engine(_ runtime: SourceRuntime) -> String {
        switch runtime {
        case .api: "API"
        case .javascript: "JS"
        case .jar: "JAR"
        case .python: "Py"
        default: "其他"
        }
    }
    private func emptyTile(_ title: String, add: Bool) -> some View {
        Button { if add { showingAdd = true } else { query = "" } } label: {
            Label(title, systemImage: add ? "plus.circle" : "xmark.circle")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 78).filmBoardTile()
        }.buttonStyle(.plain)
    }
    private var management: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("轻点模块可置顶或取消置顶").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 20) {
                RouteLink { CloudFilesView() } label: { Text("服务器") }
                RouteLink { LocalSourceSettingsView(kind: .subscription) } label: { Text("订阅管理") }
                RouteLink { LocalSourceSettingsView(kind: .python) } label: { Text("Python 管理") }
            }.font(.subheadline.weight(.semibold))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16).filmBoardTile()
    }

    private var quickLinks: some View {
        VStack(spacing: 4) {
            Button { store.cancelResume(); store.section = .discover } label: {
                Label("站点浏览与切换", systemImage: "rectangle.on.rectangle").frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 44).accessibilityIdentifier("local.dock.discover")
            Divider()
            RouteLink { LocalPushView(localFileMode: true) } label: {
                Label("当前设备", systemImage: "iphone").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }.font(.subheadline.weight(.medium)).buttonStyle(.plain).padding(12).filmBoardTile()
    }

    // Do not push a browser (or present the server editor) while the picker still
    // owns a sheet. An interactive cancellation has no pending action to apply.
    private func finishAdding() {
        defer { next = nil }
        guard let next, active else { return }
        switch next {
        case .device: openRoute?(Route { AnyView(LocalPushView(localFileMode: true)) })
        case .webdav: serverForm = AListServer(name: "", address: "", kind: .webdav)
        case .emby: serverForm = AListServer(name: "", address: "", kind: .emby)
        case .alist: serverForm = AListServer(name: "", address: "", kind: .alist)
        case .drives: openRoute?(Route { AnyView(CloudDriveView()) })
        case .subscription: openRoute?(Route { AnyView(LocalSourceSettingsView(kind: .subscription)) })
        case .python: openRoute?(Route { AnyView(LocalSourceSettingsView(kind: .python)) })
        }
    }
}

/// Never reuse a removed or replaced provider when a retained tab wakes up.
private struct FilmModuleDestination: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let site: Site
    let origin: URL
    var body: some View {
        WithPerceptionTracking {
            if let config = store.subscription, config.origin == origin,
               let current = store.homeSourceSites(config).first(where: {
                   $0.id == site.id && $0 == site && $0.provenance == site.provenance
               }) {
                FilmModuleBoard(site: current, origin: config.origin, jarURL: config.spiderURL)
                    .id(config.importedAt)
            } else {
                ContentUnavailableView {
                    Label("模块已更新或停用", systemImage: "square.grid.2x2")
                } actions: { Button("返回资源库") { dismiss() } }
            }
        }
    }
}

private enum FilmLibraryAction { case device, webdav, alist, emby, drives, subscription, python }
private struct FilmAddLibrarySheet: View {
    let choose: (FilmLibraryAction) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Image(systemName: "externaldrive.badge.plus").font(.largeTitle)
                    Text("添加资源库").font(.title2.bold())
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                        .accessibilityLabel("关闭")
                }
                group("文件系统") {
                    option("WebDAV", "folder.fill", .blue, .webdav)
                    option("当前设备", "iphone", .teal, .device)
                }
                group("媒体服务器") {
                    option("Emby / Jellyfin", "play.diamond.fill", .green, .emby)
                    option("AList / OpenList", "externaldrive.fill", .indigo, .alist)
                }
                group("网盘与 NAS") {
                    option("夸克 · UC · 115", "icloud.fill", .cyan, .drives)
                }
                group("模块") {
                    option("订阅 / 猫源", "square.grid.2x2.fill", .orange, .subscription)
                    option("Python", "chevron.left.forwardslash.chevron.right", .blue, .python)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }
    }
    private func group<Body: View>(_ title: String, @ViewBuilder _ content: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 150), spacing: 12)], alignment: .leading, spacing: 12) {
                content()
            }
        }
    }
    private func option(_ title: String, _ glyph: String, _ tint: Color, _ action: FilmLibraryAction) -> some View {
        Button { choose(action) } label: {
            VStack(spacing: 8) {
                Image(systemName: glyph).font(.system(size: 30, weight: .medium))
                    .foregroundStyle(tint).frame(width: 58, height: 54)
                    .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(title).font(.caption.weight(.semibold)).lineLimit(2)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
#endif
