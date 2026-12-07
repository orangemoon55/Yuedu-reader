// License: upstream declares GPL-3.0; original LICENSE/README retained.
// Adapted from my-name-is-alan/iDuanJu@8c7bea88f4dc6c8352c81f448fd6e86efa079bd5
// STV/Music/MusicSecondaryViews.swift: MusicSettingsView LX section and
// MusicImportLXSheet; STV/Music/MusicLXSource.swift: LXMusicSourceStore.
// Transforms: retain CodaDeviceMediaLibrary as sole manifest/trust authority,
// confirmed delete/update/reload, persistent source selection as preference,
// plus existing Coda-only search/export/URL binding. No second source store.
// Runtime routing to IDJSourceRuntime/QuickJS is main-owned; not asserted here.
// See ThirdPartyNotices/iDuanJu-8c7bea88/ for GPL and transformation records.
import SwiftUI
import UniformTypeIdentifiers

/// Real persisted source lifecycle; presenters live on the dedicated page's Form.
struct CodaCustomSourceSection: View {
    @ObservedObject private var library = CodaDeviceMediaLibrary.shared
    @ObservedObject private var player = PlayerService.shared
    @Binding var importing: Bool
    @ObservedObject var presentation: CustomSourcesPresentation
    @State private var provider = ""
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var busy = false
    @State private var searchID = UUID()
    @State private var request: Task<Void, Never>?
    private var source: CodaSourceManifest? { library.sources.first { $0.id == library.selectedSourceID } }
    private var selectedProvider: CodaSourceProvider? { source?.providers.first { $0.id == provider } ?? source?.providers.first }
    var body: some View {
        Section {
            if let id = player.currentTrack?.customSource?.sourceID, player.isPlaying,
               let playing = library.sources.first(where: { $0.id == id }) {
                Label("当前播放：\(playing.name)", systemImage: "waveform")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("coda.customSource.currentPlaying")
            }
            Text(library.sources.isEmpty ? "暂未导入洛雪音源" : "已导入源 · \(library.sources.count)")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("music.lx.sourceCount")
            Toggle("失败自动换源", isOn: $library.automaticSourceFallback)
                .accessibilityIdentifier("coda.customSource.automaticFallback")
            Text("仅比较已信任并启用的音源；首选源优先，同档位按列表顺序尝试。最高音质策略由上方设置控制。关闭自动换源后固定首选源，不改写歌曲或队列身份。")
                .font(.caption).foregroundStyle(.secondary)
            Group {
                Button { importing = true } label: { Label("从本地 .js 文件导入（可多选）", systemImage: "doc.badge.plus") }
                    .accessibilityIdentifier("coda.customSource.import")
                Button { presentation.beginLinkImport() } label: {
                    Label("从链接导入", systemImage: "link.badge.plus")
                }.accessibilityIdentifier("coda.customSource.importLink")
                Button { presentation.exportToClipboard() } label: {
                    Label("导出音源到剪贴板", systemImage: "square.and.arrow.up")
                }.disabled(library.sources.isEmpty).accessibilityIdentifier("coda.customSource.exportClipboard")
                Button { presentation.importFromClipboard() } label: {
                    Label("从剪贴板导入音源", systemImage: "square.and.arrow.down")
                }.accessibilityIdentifier("coda.customSource.importClipboard")
            }
            .disabled(presentation.isImporting)
            Text("仅接受可信的非空 UTF-8 LX .js 脚本（QuickJS 单文件上限 3 MiB，序列化后另受宿主边界约束）。导入即表示信任，将自动初始化并启用；初始化失败时保持停用。仅支持受限的公共 HTTP/HTTPS 桥，脚本可能在初始化时联网。")
                .font(.caption).foregroundStyle(.secondary)
            if presentation.isImporting {
                ProgressView("正在处理音源…")
                Button("取消操作", role: .cancel) { presentation.cancel() }
            }
            if let error = library.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            ForEach(library.sources) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Button {
                            do { try library.selectSource(item.id); resetSearch() }
                            catch { presentation.importError = error.localizedDescription }
                        } label: {
                            Label(item.name, systemImage: item.id == library.selectedSourceID ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.plain).disabled(!item.isEnabled || !item.isApproved)
                        Spacer()
                        Toggle("启用 \(item.name)", isOn: Binding(get: { item.isEnabled }, set: { enabled in
                            if enabled && !item.isApproved { presentation.pendingApproval = item.id }
                            else {
                                do { try library.setSourceEnabled(item.id, enabled) }
                                catch { presentation.importError = error.localizedDescription }
                            }
                        })).labelsHidden()
                        Button(role: .destructive) { presentation.pendingDeletion = item.id } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).accessibilityLabel("删除音源 \(item.name)")
                    }
                    if let notice = library.sourceUpdateNotices[item.id] {
                        Text(notice).font(.caption).foregroundStyle(.orange).lineLimit(3)
                    }
                    HStack(spacing: 8) {
                        Circle().fill(item.isEnabled ? Color.green : Color.gray).frame(width: 8, height: 8)
                        Text(item.isEnabled ? "已启用" : (item.isApproved ? "已停用" : "待信任"))
                        if item.sourceURL != nil { Label("URL", systemImage: "link") }
                        if player.isPlaying && player.currentTrack?.customSource?.sourceID == item.id {
                            Label("当前播放", systemImage: "waveform").foregroundStyle(Color.accentColor)
                        } else if item.id == library.selectedSourceID { Text("已选中") }
                    }.font(.caption)
                    if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                    Text(item.capabilitySummary ?? "未初始化；确认信任并启用后读取平台与音质")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button(item.isApproved ? "重新加载" : "信任并启用") { presentation.pendingApproval = item.id }
                        Button { presentation.beginBinding(item) } label: {
                            Label(item.sourceURL == nil ? "绑定 URL" : "编辑 URL", systemImage: item.sourceURL == nil ? "link.badge.plus" : "pencil")
                        }.accessibilityIdentifier("coda.customSource.bindURL.\(item.id)")
                        if item.sourceURL != nil {
                            Button { presentation.refresh(item.id) } label: { Label("刷新", systemImage: "arrow.clockwise") }
                                .disabled(presentation.isImporting)
                                .accessibilityIdentifier("coda.customSource.refresh.\(item.id)")
                        }
                        if let index = library.sources.firstIndex(where: { $0.id == item.id }) {
                            Button("上移") { move(index, index - 1) }.disabled(index == 0)
                            Button("下移") { move(index, index + 2) }.disabled(index + 1 == library.sources.count)
                        }
                    }.font(.caption).buttonStyle(.borderless)
                }
            }
            if let source {
                Picker("原生目录 LX 播放平台", selection: $provider) {
                    ForEach(source.providers) { Text($0.name).tag($0.id) }
                }
                .onChange(of: provider) { value in
                    guard !value.isEmpty else { return }
                    do { try library.selectProvider(sourceID: source.id, providerID: value) }
                    catch { ToastCenter.shared.show(error.localizedDescription) }
                    resetSearch(resetProvider: false)
                }
                Text("原生曲目菜单的LX播放会新建独立队列；自动切源时只匹配同一首歌，不修改原曲或旧队列。")
                    .font(.caption).foregroundStyle(.secondary)
                if selectedProvider?.canSearch == true {
                    HStack {
                        TextField("搜索自定义音源", text: $query).onSubmit { search() }
                        Button("搜索") { search() }.disabled(busy || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if busy { ProgressView() }
                    ForEach(results) { track in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(track.name).lineLimit(1)
                                Text(track.artistNames).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                PlayerService.shared.play(tracks: results, source: .none, startAt: track)
                            } label: { Image(systemName: "play.fill") }
                            .buttonStyle(.plain).accessibilityLabel("播放 \(track.name)")
                        }
                    }
                } else {
                    Text("此 LX 音源仅提供 musicUrl 解析，没有声明 search。可供已有真实歌曲标识的播放解析使用，不能用它检索歌曲。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: { Text("自定义源管理") } footer: {
            Text("Coda 不提供、也不推荐任何音源，导入的脚本及其访问的服务由你自行选择并承担责任，请遵守所在地法律法规。")
        }
        .onAppear { provider = library.selectedProviderID ?? source?.providers.first?.id ?? "" }
        .onChange(of: library.selectedSourceID) { _ in
            provider = library.selectedProviderID ?? source?.providers.first?.id ?? ""
            resetSearch(resetProvider: false)
        }
        .onDisappear { request?.cancel() }
    }
    private func move(_ index: Int, _ destination: Int) {
        do { try library.moveSources(from: IndexSet(integer: index), to: destination) }
        catch { presentation.importError = error.localizedDescription }
    }
    private func resetSearch(resetProvider: Bool = true) {
        request?.cancel(); searchID = UUID(); busy = false; results = []
        if resetProvider { provider = library.selectedProviderID ?? source?.providers.first?.id ?? "" }
    }
    private func search() {
        guard let source, let entry = selectedProvider, entry.canSearch else { return }
        request?.cancel(); let id = UUID(); searchID = id; busy = true; results = []
        request = Task { @MainActor in
            defer { if searchID == id { busy = false } }
            do {
                let songs = try await library.search(sourceID: source.id, provider: entry.id, query: query)
                guard !Task.isCancelled, searchID == id else { return }
                results = songs
                if songs.isEmpty { ToastCenter.shared.show("没有找到可安全保存元数据的歌曲") }
            } catch is CancellationError { }
            catch { if searchID == id { ToastCenter.shared.show(error.localizedDescription) } }
        }
    }
}

struct CodaSourceFileImporter: ViewModifier {
    @Binding var presenting: Bool
    @ObservedObject var presentation: CustomSourcesPresentation
    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $presenting,
            allowedContentTypes: [UTType(filenameExtension: "js") ?? .plainText], allowsMultipleSelection: true) { result in
            guard !presentation.isImporting else { return }
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                presentation.run {
                    var imported = 0
                    var failed = 0
                    for url in urls {
                        try Task.checkCancellation()
                        do { try await CodaDeviceMediaLibrary.shared.importSource(url); imported += 1 }
                        catch is CancellationError { throw CancellationError() }
                        catch { failed += 1 }
                    }
                    let summary = "\(imported) 个音源已信任并启用，失败 \(failed) 个。"
                    ToastCenter.shared.show(summary)
                    if failed > 0 {
                        presentation.importError = summary + " 初始化失败的源保持停用；可逐项重新加载以查看具体错误。未通过文件校验的源不会写入。"
                    }
                }
            case .failure(let error): presentation.importError = error.localizedDescription
            }
        }
    }
}
