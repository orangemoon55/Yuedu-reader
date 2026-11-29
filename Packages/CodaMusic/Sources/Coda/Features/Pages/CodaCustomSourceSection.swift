import SwiftUI
import UniformTypeIdentifiers

/// Native Form content only; no old Readcc music host, remote script URL or login.
struct CodaCustomSourceSection: View {
    @ObservedObject private var library = CodaDeviceMediaLibrary.shared
    @Binding var importing: Bool
    @State private var provider = ""
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var busy = false
    @State private var searchID = UUID()
    @State private var request: Task<Void, Never>?
    private var source: CodaSourceManifest? { library.sources.first { $0.id == library.selectedSourceID } }
    private var selectedProvider: CodaSourceProvider? { source?.providers.first { $0.id == provider } ?? source?.providers.first }
    var body: some View {
        Section("自定义音源 · LX") {
            Button { importing = true } label: { Label("导入本地 .js 音源", systemImage: "square.and.arrow.down") }
                .accessibilityIdentifier("coda.customSource.import")
            Text("仅导入可信的 UTF-8 LX 脚本（512 KiB 以内）。不接受脚本网址、凭据、付费或 DRM 绕过。网络仅支持隔离的公共 HTTPS 桥；初始化离线执行。")
                .font(.caption).foregroundStyle(.secondary)
            if let error = library.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            ForEach(library.sources) { item in
                HStack {
                    Button {
                        do { try library.selectSource(item.id); resetSearch() }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    } label: {
                        Label(item.name, systemImage: item.id == library.selectedSourceID ? "checkmark.circle.fill" : "circle")
                    }.buttonStyle(.plain)
                    Spacer()
                    Button(role: .destructive) {
                        do { try library.removeSource(item.id); resetSearch() }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    } label: { Image(systemName: "trash") }.buttonStyle(.plain).accessibilityLabel("删除音源 \(item.name)")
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
        }
        .onAppear { provider = library.selectedProviderID ?? source?.providers.first?.id ?? "" }
        .onChange(of: library.selectedSourceID) { _ in
            provider = library.selectedProviderID ?? source?.providers.first?.id ?? ""
            resetSearch(resetProvider: false)
        }
        .onDisappear { request?.cancel() }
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
                    do { try await CodaDeviceMediaLibrary.shared.importSource(url) }
                    catch { ToastCenter.shared.show(error.localizedDescription) }
                }
            case .failure(let error): ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }
}
