import SwiftUI

/// Film-only destination. The original Coda music and independent Short Drama roots are not reused here.
struct FilmHubRootView: View {
    let isLibrary: Bool
    let onClose: () -> Void
    var categoryMenu: AnyView? = nil
    @ObservedObject private var sources = Md5SourceLibrary.shared
    @ObservedObject private var library = MediaHubLibrary.shared
    @State private var showsImport = false
    @State private var failure: String?
    var body: some View {
        NavigationStack {
            List {
                if !CatVodRuntime.frameworkAvailable {
                    Label("此构建缺少 NodeMobile；无法执行影视源。", systemImage: "exclamationmark.triangle")
                }
                if let failure { Text(failure).foregroundStyle(.red) }
                if isLibrary {
                    Section("影视收藏") {
                        ForEach(library.items.filter { $0.kind == .film }) { item in
                            NavigationLink(item.title) {
                                CatVodMoviePage(sourceID: item.sourceID, siteKey: item.siteKey,
                                    videoID: item.videoID, title: item.title)
                            }.swipeActions { Button("删除", role: .destructive) { remove(item) } }
                        }
                    }
                }
                Section("已安装影视源") {
                    ForEach(sources.sources) { source in
                        NavigationLink {
                            FilmSiteList(source: source)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(source.title)
                                Text(source.host).font(.caption).foregroundStyle(.secondary)
                            }
                        }.swipeActions { Button("移除", role: .destructive) { remove(source) } }
                    }
                    if sources.sources.isEmpty { Text("添加你有权使用的 .js 或 .js.md5 影视源后浏览。") }
                    Button("添加影视源", systemImage: "plus") { showsImport = true }
                }
                Section { Text("源代码在独立 Node 运行时执行，请仅安装可信且有权使用的源。不内置订阅或私有账号。") }
            }
            .navigationTitle(isLibrary ? "影视库" : "影视")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("返回", action: onClose) }
                if let categoryMenu {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu { categoryMenu } label: { Label(isLibrary ? "影视库" : "影视", systemImage: "film") }
                            .contextMenu { categoryMenu }
                            .accessibilityHint("轻点或长按切换分类")
                            .accessibilityIdentifier("mediaCategory.film")
                    }
                }
            }
            .sheet(isPresented: $showsImport) { FilmSourceImportView() }
            .task { sources.loadIfNeeded() }
        }
    }
    private func remove(_ item: MediaHubLibraryItem) { do { try library.remove(item) } catch { failure = error.localizedDescription } }
    private func remove(_ source: Md5Source) {
        do { try CatVodCatalog.shared.remove(source) } catch { failure = CatVodCatalog.message(error) }
    }
}

private struct FilmSourceImportView: View {
    @StateObject private var model = Md5SourceImportModel()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                TextField("源名称（可选）", text: $model.title)
                TextField("https://…/index.js.md5", text: $model.address)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Button("读取与校验") { Task { await model.fetch() } }.disabled(!model.canFetch)
                if model.isLoading { ProgressView() }
                switch model.phase {
                case .preview(let preview):
                    Text("\(preview.title) · \(preview.data.count) bytes")
                    Text(preview.checksum.isEmpty ? "此源未提供 MD5；确认信任后安装。" : "MD5 一致，仍需确认源可信。")
                    Button("确认安装") { Task { await model.commit() } }
                case .failed(let error): Text(error).foregroundStyle(.red)
                case .done: Label("已安装", systemImage: "checkmark.circle").onAppear { dismiss() }
                default: EmptyView()
                }
            }.navigationTitle("添加影视源")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}
