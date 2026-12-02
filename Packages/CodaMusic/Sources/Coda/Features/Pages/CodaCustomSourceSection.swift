import SwiftUI
import UniformTypeIdentifiers

/// Native Form content only; no old Readcc music host, remote script URL or login.
struct CodaCustomSourceSection: View {
    @ObservedObject private var library = CodaDeviceMediaLibrary.shared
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
            Button { importing = true } label: { Label("从文件导入", systemImage: "doc.badge.plus") }
                .accessibilityIdentifier("coda.customSource.import")
            Button { presentation.link = ""; presentation.showsLinkPrompt = true } label: {
                Label("从链接导入", systemImage: "link.badge.plus")
            }.accessibilityIdentifier("coda.customSource.importLink")
            Button { presentation.exportToClipboard() } label: {
                Label("导出音源到剪贴板", systemImage: "square.and.arrow.up")
            }.disabled(library.sources.isEmpty).accessibilityIdentifier("coda.customSource.exportClipboard")
            Button { presentation.importFromClipboard() } label: {
                Label("从剪贴板导入音源", systemImage: "square.and.arrow.down")
            }.accessibilityIdentifier("coda.customSource.importClipboard")
            Text("仅接受可信的非空 UTF-8 LX .js 脚本（本地导入不设文件大小上限）。导入不会执行，须另行确认信任并启用；只支持受限的公共 HTTPS 桥，初始化离线执行。")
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
                    if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                    Text(item.capabilitySummary ?? "未初始化；确认信任并启用后读取平台与音质")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button(item.isApproved ? "重新加载" : "信任并启用") { presentation.pendingApproval = item.id }
                        if let address = item.sourceURL {
                            Button("重新下载") { presentation.link = address; presentation.showsLinkPrompt = true }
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
                Text("原生曲目菜单的LX播放会新建独立队列，并固定当前音源与平台；不修改原曲或旧队列。")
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
                    Text("此 LX 音源仅提供 musicUrl 解析，没有声明 search。可通过离线 API 测试验证，不能用它检索歌曲。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: { Text("自定义音源") } footer: {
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
    @State private var importing = false
    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $presenting,
            allowedContentTypes: [UTType(filenameExtension: "js") ?? .plainText], allowsMultipleSelection: false) { result in
            guard !importing else { return }
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }; importing = true
                Task { @MainActor in
                    defer { importing = false }
                    do {
                        try CodaDeviceMediaLibrary.shared.stageSourceFile(url)
                        ToastCenter.shared.show("已导入，尚未执行；请确认信任后启用。")
                    }
                    catch { ToastCenter.shared.show(error.localizedDescription) }
                }
            case .failure(let error): ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }
}
