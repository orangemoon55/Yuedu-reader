import Foundation
import Testing
import UniformTypeIdentifiers
@testable import yuedu_app

@Suite("ReadCC 70 document handoff", .serialized)
@MainActor
struct ReadingDocumentHandoffTests {
    private let json = Data(#"[{"bookSourceName":"本地測試","bookSourceUrl":"https://fixture.invalid"}]"#.utf8)

    @Test("Files can report JSON or native bundles as generic data")
    func contentTypes() {
        #expect(BookSourceAddFlow.importContentTypes.contains(.json))
        #expect(BookSourceAddFlow.importContentTypes.contains(.data))
        #expect(ReadingPackageBytes.types.contains(.data))
        #expect(ReadingPackageBytes.appearanceTypes.contains(.yueduReaderStyle))
    }

    @Test("A layout JSON picked in the source editor cannot create a blank source")
    func unrelatedJSON() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("readConfig.json")
        try Data(#"{"textSize":23}"#.utf8).write(to: file)
        let flow = BookSourceAddFlow(store: BookSourceStore(directory: root))
        flow.showsImport = true
        await flow.handleImportFile(.success(file))
        #expect(flow.showsImport && !flow.readingDocument)
        #expect(flow.message?.isError == true)
        #expect(flow.importCoordinator.pending == nil)
        #expect(flow.store.sources.isEmpty)
    }

    @Test("Only a local permission failure offers another copy")
    func denied() {
        let file = URL(fileURLWithPath: "/fixture/閱讀設定.YUEDUSTYLE")
        let denied = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        let wrapped = NSError(domain: "provider", code: 1, userInfo: [NSUnderlyingErrorKey: denied])
        #expect(SharedImportQueueDrainer.canRequestCopy(of: file, after: wrapped))
        #expect(SharedImportQueueDrainer.canRequestCopy(of: file, after: CocoaError(.fileReadNoPermission)))
        #expect(!SharedImportQueueDrainer.canRequestCopy(of: file, after: CocoaError(.fileReadCorruptFile)))
        #expect(!SharedImportQueueDrainer.canRequestCopy(of: file, after: CocoaError(.fileReadNoSuchFile)))
        #expect(!SharedImportQueueDrainer.canRequestCopy(of: file.appendingPathExtension("epub"), after: denied))
    }

    @Test("An immediate Inbox sweep and duplicate open cannot consume the first handoff")
    func reserveBeforeTask() async throws {
        let inbox = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: inbox) }
        let file = inbox.appendingPathComponent("本地測試.json")
        try json.write(to: file)
        let drainer = SharedImportQueueDrainer(defaults: nil, openInInboxURL: inbox)
        let first = drainer.receiveOpenIn(file)
        let duplicate = drainer.receiveOpenIn(file)
        drainer.removeOpenInCopies()
        #expect(FileManager.default.fileExists(atPath: file.path))
        let a = await first.value
        let b = await duplicate.value
        #expect(a.failureCount == 0 && b.failureCount == 0)
        #expect(a.importedCount == 0 && b.importedCount == 0)
        #expect(drainer.bookSourceReviewRequests.count == 1)
        #expect(drainer.activeImportCount == 0)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(drainer.lastOutcome == nil)
    }

    @Test("Cancel review and reopen a read-only JSON, then commit only once")
    func cancelThenConfirm() async throws {
        let root = try temporaryFolder()
        let file = root.appendingPathComponent("測試.json")
        try json.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        let store = BookSourceStore(directory: root.appendingPathComponent("library"))
        defer {
            store.waitForQueuedWrites()
            try? FileManager.default.removeItem(at: root)
        }
        let flow = BookSourceAddFlow(store: store)
        await flow.handleImportFile(.success(file))
        #expect(!flow.readingDocument)
        #expect(flow.importCoordinator.pending != nil)
        flow.importCoordinator.cancel()
        #expect(store.sources.isEmpty)
        #expect(flow.importCoordinator.pending == nil)
        flow.showsImport = true
        await flow.handleImportFile(.success(file))
        #expect(flow.importCoordinator.pending == nil)
        flow.afterImportSheetDismissal()
        let id = try #require(flow.importCoordinator.pending?.id)
        flow.afterImportSheetDismissal()
        #expect(flow.importCoordinator.pending?.id == id)
        flow.commitImportReview()
        let first = flow.message?.text
        flow.commitImportReview()
        #expect(flow.message?.text == first)
        #expect(store.sources.count == 1)
        #expect(try Data(contentsOf: file) == json)
    }

    @Test("Picked and opened settings agree; the layout still requires confirmation")
    func styleFromBothRoutes() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("閱讀設定.yuedustyle")
        let bundle = ReaderSettingsBundle(layoutConfig: Data(#"{"textSize":23}"#.utf8),
                                          chapterTitleStyle: nil, regexHighlights: nil)
        let payload = try ReaderStylePackagePayload.encode(bundle, kind: .readerSettings, assetIDs: [])
        let archive = try await ReaderStylePackage.export(payload, assetStore: .shared)
        try archive.write(to: file)
        let drainer = SharedImportQueueDrainer(defaults: nil, openInInboxURL: root)
        await drainer.importChosenCopy(file)
        #expect(try Data(contentsOf: file) == archive)
        let direct = try await ReaderSettingsImportService.loadReaderSettings(from: file)
        #expect(direct.layout?.fontSize == 23)
        drainer.enqueueNativeStyle(try await ReadingPackageBytes.load(file))
        let result = await drainer.receiveOpenIn(file).value
        #expect(result.failureCount == 0)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(drainer.customizationRequests.count == 3)
        for request in drainer.customizationRequests {
            let plan = try await SharedCustomizationImportService.load(request)
            #expect(plan.prompt != nil)
            guard case .reader(let settings) = plan else { Issue.record("Misrouted as appearance"); return }
            #expect(settings.layout?.fontSize == 23)
        }
    }

    @Test("Damaged archives and oversized native files cannot be applied")
    func badArchives() async throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("broken.yuedustyle")
        try Data("not an archive".utf8).write(to: file)
        do {
            _ = try await ReaderSettingsImportService.loadReaderSettings(from: file)
            Issue.record("Broken native archive accepted")
        } catch ReaderStylePackageError.malformedManifest {}
        do {
            _ = try await ReaderLayoutPresetImporter.importPreset(data: Data("broken".utf8), fileExtension: "zip")
            Issue.record("Broken layout ZIP accepted")
        } catch is ReaderLayoutPresetImportError {}
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(ReaderStylePackage.maximumExpandedBytes + 1))
        try handle.close()
        do {
            _ = try await ReadingPackageBytes.load(file)
            Issue.record("Oversized native file accepted")
        } catch ReaderStylePackageError.expandedDataTooLarge(let n) {
            #expect(n == ReaderStylePackage.maximumExpandedBytes + 1)
        }
    }

    private func temporaryFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }
}
