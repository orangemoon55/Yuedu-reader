import Foundation
import Testing
@testable import yuedu_app

/// 新增來源配置 (Phase 5 plan, decision 31; 5h-4): the one flow behind 來源配置管理's 「+」 and
/// 資源庫's •••. A scratch library, so the simulator's own sources are never touched.
@MainActor
@Suite(.serialized)
struct BookSourceAddFlowTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("BookSourceAddFlowTests-\(UUID().uuidString)", isDirectory: true)

    private let oneSource = #"[{"bookSourceName":"甲","bookSourceUrl":"https://a.test"}]"#

    /// Runs `body` with the source disclaimer set as given, then puts the reader's value back.
    private func withDisclaimer(accepted: Bool, _ body: () throws -> Void) rethrows {
        let settings = GlobalSettings.shared
        let saved = settings.sourceDisclaimerAccepted
        settings.sourceDisclaimerAccepted = accepted
        defer { settings.sourceDisclaimerAccepted = saved }
        try body()
    }

    @Test("a route waits for the disclaimer, then opens")
    func disclaimerFirst() {
        withDisclaimer(accepted: false) {
            let flow = BookSourceAddFlow(store: BookSourceStore(directory: directory))
            flow.begin(.network)
            #expect(flow.showsDisclaimer)
            #expect(!flow.showsNetworkImport)
            flow.acceptDisclaimer()
            flow.afterDisclaimerDismissal()
            #expect(flow.showsNetworkImport)
        }
    }

    @Test("each route opens its sheet")
    func routes() {
        withDisclaimer(accepted: true) {
            let flow = BookSourceAddFlow(store: BookSourceStore(directory: directory))
            flow.begin(.add)
            flow.begin(.local)
            flow.begin(.network)
            #expect(flow.showsEditor && flow.showsImport && flow.showsNetworkImport)
            #expect(!flow.showsDisclaimer)
        }
    }

    @Test("iOS 17's chooser opens the route only after it dismisses")
    func chooserSequenced() {
        withDisclaimer(accepted: true) {
            let flow = BookSourceAddFlow(store: BookSourceStore(directory: directory))
            flow.openChooser()
            flow.choose(.local)
            #expect(!flow.showsImport)
            flow.afterChooserDismissal()
            #expect(flow.showsImport)
        }
    }

    @Test("text that is not a source is an error, and nothing is reviewed")
    func badText() {
        let flow = BookSourceAddFlow(store: BookSourceStore(directory: directory))
        flow.importText("not a source")
        #expect(flow.message?.isError == true)
        #expect(flow.importCoordinator.pending == nil)
    }

    @Test("a read-only external JSON is untouched and is only stored after dismissal and confirmation")
    func localFileImportQueuesReview() async throws {
        let folder = directory.appendingPathComponent("Downloads", isDirectory: true)
        let library = directory.appendingPathComponent("app-owned-library", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("書源-😀.json")
        let bytes = Data(#"[{"bookSourceName":"📚來源測試","bookSourceUrl":"https://fixture.invalid","ruleSearch":{"name":"a@text"}}]"#.utf8)
        try bytes.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        let before = try FileManager.default.attributesOfItem(atPath: file.path)
        let store = BookSourceStore(directory: library)
        defer {
            store.waitForQueuedWrites()
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: directory)
        }

        let flow = BookSourceAddFlow(store: store)
        flow.showsImport = true
        await flow.handleImportFile(.success(file))

        #expect(flow.message == nil)
        #expect(!flow.showsImport)
        #expect(flow.importCoordinator.pending == nil)
        #expect(store.sources.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: library.appendingPathComponent("book_sources.json").path))
        flow.afterImportSheetDismissal()
        #expect(flow.importCoordinator.pending?.plan.entries.count == 1)
        #expect(flow.importCoordinator.pending?.plan.entries.first?.source.bookSourceName == "📚來源測試")
        #expect(store.sources.isEmpty)
        // Releasing the provider's scope must not invalidate the parsed review payload.
        flow.commitImportReview()
        #expect(store.sources.count == 1)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [file.lastPathComponent])
        let after = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        #expect(after[.posixPermissions] as? Int == 0o444)
    }

    @Test("an unreadable local handoff reports failure without queuing review")
    func missingLocalFileDoesNotReview() async {
        let store = BookSourceStore(directory: directory)
        let flow = BookSourceAddFlow(store: store)
        await flow.handleImportFile(.success(directory.appendingPathComponent("missing.json")))
        #expect(flow.message?.isError == true)
        #expect(flow.importCoordinator.pending == nil)
        #expect(store.sources.isEmpty)
    }

    @Test("the review waits for the import sheet to dismiss, and writes nothing")
    func reviewAfterTheSheet() {
        let store = BookSourceStore(directory: directory)
        let flow = BookSourceAddFlow(store: store)
        flow.showsImport = true
        flow.importJSON = oneSource
        flow.importText(flow.importJSON)
        #expect(!flow.showsImport)
        #expect(flow.importJSON.isEmpty)
        #expect(flow.importCoordinator.pending == nil)
        flow.afterImportSheetDismissal()
        #expect(flow.importCoordinator.pending != nil)
        #expect(store.sources.isEmpty)
    }
}
