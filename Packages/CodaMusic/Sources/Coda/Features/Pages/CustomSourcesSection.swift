import SwiftUI

/// Adapted official presentation host. Presentations live on Settings' Form,
/// not inside the transient Section. No pasteboard access until the user taps.
@MainActor
final class CustomSourcesPresentation: ObservableObject {
    @Published var showsLinkPrompt = false
    @Published var link = ""
    @Published var isImporting = false
    @Published var importError: String?
    @Published var pendingApproval: String?
    @Published var pendingDeletion: String?
    @Published var bindingSourceID: String?
    private var operation: Task<Void, Never>?

    func beginLinkImport() {
        bindingSourceID = nil; link = ""; showsLinkPrompt = true
    }
    func beginBinding(_ source: CodaSourceManifest) {
        bindingSourceID = source.id; link = source.sourceURL ?? ""; showsLinkPrompt = true
    }
    func saveLink() {
        guard let id = bindingSourceID else { importLink(); return }
        do {
            try CodaDeviceMediaLibrary.shared.bindSourceURL(id, address: link)
            bindingSourceID = nil
            ToastCenter.shared.show("已保存更新链接；没有下载或执行脚本。")
        } catch { importError = error.localizedDescription }
    }
    func unbindLink() {
        guard let id = bindingSourceID else { return }
        do {
            try CodaDeviceMediaLibrary.shared.bindSourceURL(id, address: nil)
            bindingSourceID = nil
            ToastCenter.shared.show("已解除更新链接，保留本机脚本。")
        } catch { importError = error.localizedDescription }
    }
    func refresh(_ id: String) {
        run {
            let changed = try await CodaDeviceMediaLibrary.shared.refreshSource(id)
            ToastCenter.shared.show(changed ? "已更新，需重新审核并信任启用。" : "已是相同脚本，未改变信任状态。")
        }
    }

    func run(_ body: @escaping @MainActor () async throws -> Void) {
        guard !isImporting else { return }
        isImporting = true
        operation = Task { @MainActor in
            defer { isImporting = false; operation = nil }
            do { try await body() }
            catch is CancellationError { }
            catch { importError = error.localizedDescription }
        }
    }
    func cancel() { operation?.cancel() }
    func importLink() {
        let address = link
        run {
            try await CodaDeviceMediaLibrary.shared.importOnline(address)
            ToastCenter.shared.show("已导入、信任并启用。")
        }
    }
    func importFromClipboard() {
        guard let text = Platform.pasteboardString, !text.isEmpty else { importError = "剪贴板里没有音源"; return }
        run {
            let count = try await CodaDeviceMediaLibrary.shared.importClipboard(text)
            ToastCenter.shared.show("已导入并启用 \(count) 个音源。")
        }
    }
    func exportToClipboard() {
        do {
            Platform.copyToPasteboard(string: try CodaDeviceMediaLibrary.shared.exportSources())
            ToastCenter.shared.show("已复制音源到剪贴板（包含完整脚本，请谨慎分享）")
        } catch { importError = error.localizedDescription }
    }
    func approve(_ id: String) {
        pendingApproval = nil
        run { try await CodaDeviceMediaLibrary.shared.approveSource(id) }
    }
    func remove(_ id: String) {
        pendingDeletion = nil
        do { try CodaDeviceMediaLibrary.shared.removeSource(id) }
        catch { importError = error.localizedDescription }
    }
}

struct CustomSourcesPresenter: ViewModifier {
    @ObservedObject var presentation: CustomSourcesPresentation
    private var hasApproval: Binding<Bool> {
        Binding(get: { presentation.pendingApproval != nil }, set: { if !$0 { presentation.pendingApproval = nil } })
    }
    private var hasDeletion: Binding<Bool> {
        Binding(get: { presentation.pendingDeletion != nil }, set: { if !$0 { presentation.pendingDeletion = nil } })
    }
    private var hasError: Binding<Bool> {
        Binding(get: { presentation.importError != nil }, set: { if !$0 { presentation.importError = nil } })
    }
    func body(content: Content) -> some View {
        content
            .alert(presentation.bindingSourceID == nil ? "从链接导入" : "绑定／编辑更新链接", isPresented: $presentation.showsLinkPrompt) {
                TextField("公共 HTTPS .js 链接（支持 GitHub）", text: $presentation.link)
                Button("取消", role: .cancel) { presentation.bindingSourceID = nil }
                Button(presentation.bindingSourceID == nil ? "导入并启用" : "仅保存链接") { presentation.saveLink() }
                if presentation.bindingSourceID != nil {
                    Button("解除绑定", role: .destructive) { presentation.unbindLink() }
                }
            } message: { Text("GitHub blob 自动转 raw。仅接受无凭据、无查询参数的公共 HTTPS .js 地址；下载最多 512 KiB，不跟随重定向。导入将默认信任并初始化启用，初始化可联网。绑定不下载，刷新后的不同脚本仍须重新确认信任。") }
            .alert("信任并启用此音源？", isPresented: hasApproval, presenting: presentation.pendingApproval) { id in
                Button("取消", role: .cancel) { presentation.pendingApproval = nil }
                Button("信任并启用") { presentation.approve(id) }
            } message: { _ in Text("此操作将初始化你选择信任的 JavaScript。初始化、播放或搜索时脚本可通过受限的公共 HTTPS 桥联网。Coda 不提供、也不推荐任何音源，请自行审核并承担责任。") }
            .alert("删除自定义音源？", isPresented: hasDeletion, presenting: presentation.pendingDeletion) { id in
                Button("取消", role: .cancel) { presentation.pendingDeletion = nil }
                Button("删除", role: .destructive) { presentation.remove(id) }
            } message: { _ in Text("仅删除此音源及其脚本，不影响本地音频和其他音源。已绑定此音源的队列将不可解析。") }
            .alert("音源操作失败", isPresented: hasError) { Button("好", role: .cancel) { } } message: { Text(presentation.importError ?? "") }
            .onDisappear { presentation.cancel() }
    }
}
