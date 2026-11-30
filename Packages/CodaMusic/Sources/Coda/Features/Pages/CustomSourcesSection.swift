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
    private var operation: Task<Void, Never>?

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
            ToastCenter.shared.show("已导入，尚未执行；请确认信任后启用。")
        }
    }
    func importFromClipboard() {
        guard let text = Platform.pasteboardString, !text.isEmpty else { importError = "剪贴板里没有音源"; return }
        run {
            let count = try await CodaDeviceMediaLibrary.shared.importClipboard(text)
            ToastCenter.shared.show("已导入 \(count) 个音源，尚未执行；请确认信任后启用。")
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
            .alert("从链接导入", isPresented: $presentation.showsLinkPrompt) {
                TextField("公共 HTTPS 音源链接", text: $presentation.link)
                Button("取消", role: .cancel) { }
                Button("下载但不执行") { presentation.importLink() }
            } message: { Text("仅下载你指定的链接，不执行脚本、不访问脚本内网址。最多 512 KiB；不接受重定向或凭据。") }
            .alert("信任并启用此音源？", isPresented: hasApproval, presenting: presentation.pendingApproval) { id in
                Button("取消", role: .cancel) { presentation.pendingApproval = nil }
                Button("信任并启用") { presentation.approve(id) }
            } message: { _ in Text("此操作将离线初始化你导入的 JavaScript。播放或搜索时脚本可通过受限的公共 HTTPS 桥联网。Coda 不提供、也不推荐任何音源，请自行审核并承担责任。") }
            .alert("删除自定义音源？", isPresented: hasDeletion, presenting: presentation.pendingDeletion) { id in
                Button("取消", role: .cancel) { presentation.pendingDeletion = nil }
                Button("删除", role: .destructive) { presentation.remove(id) }
            } message: { _ in Text("仅删除此音源及其脚本，不影响本地音频和其他音源。已绑定此音源的队列将不可解析。") }
            .alert("音源操作失败", isPresented: hasError) { Button("好", role: .cancel) { } } message: { Text(presentation.importError ?? "") }
            .onDisappear { presentation.cancel() }
    }
}
