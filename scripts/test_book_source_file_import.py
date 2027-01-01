#!/usr/bin/env python3
"""Offline import checks; native coordinated-read fixtures run only on macOS.

Run: python3 -B scripts/test_book_source_file_import.py
No network, dependency resolution, private source fixtures, signing or packaging.
Python checks are structural; they do not substitute for iOS provider tests.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
STORE = ROOT / "Modules/Core/BookSource/BookSourceStore.swift"
FLOW = ROOT / "Modules/Features/BookSource/BookSourceAddFlow.swift"
SHARED = ROOT / "Modules/Core/BookSource/SharedImportQueueDrainer.swift"
FIXTURE = ROOT / "scripts/fixtures/book_source_file_import/main.swift"


def reader_code():
    text = STORE.read_text()
    return text[text.index("    nonisolated static let maxImportBytes"):
                text.index("    /// Parses without writing anything")]


def gate_code():
    src = (ROOT / 'Modules/SharedUI/Components/ReadingFileImporter.swift').read_text()
    return src[src.index('struct ReadingPickerGate {'):src.index('extension View {')]


class ReadOnlySourceImportTests(unittest.TestCase):
    def test_picker_event_order_replay(self):
        # Portable model check, not Swift execution. Interpret only the production
        # gate's simple Boolean guards/assignments; reject unknown instructions.
        import itertools
        import re
        body = gate_code()
        initial = dict(re.findall(r'private\(set\) var (\w+) = (true|false)', body))
        self.assertEqual(initial, dict(received='false', closed='false', delivered='false'))
        actions = {}
        for name in ('receive', 'close', 'consume'):
            method = body.split('mutating func ' + name + '()', 1)[1].split('mutating func', 1)[0]
            instructions = method.split('{', 1)[1].rstrip(' \n}').strip().splitlines()
            ops = []
            for statement in map(str.strip, instructions):
                if m := re.fullmatch(r'guard ([!, a-z]+) else \{ return false \}', statement):
                    ops.append(('guard', m[1].split(', ')))
                elif m := re.fullmatch(r'(\w+) = true', statement):
                    ops.append(('set', m[1]))
                elif statement == 'return true':
                    ops.append(('return', True))
                else:
                    self.fail('Unknown picker operation: ' + statement)
            actions[name] = ops

        def step(state, name):
            for op, value in actions[name]:
                if op == 'guard':
                    if not all(state[k.lstrip('!')] != k.startswith('!') for k in value):
                        return False
                elif op == 'set':
                    state[value] = True
                else:
                    return value

        for trace in itertools.product(('pick', 'cancel', 'close'), repeat=7):
            state = dict.fromkeys(initial, False)
            accepted, consumed, closed = None, 0, False
            for event in trace:
                if event == 'close':
                    step(state, 'close')
                    closed = True
                else:
                    self.assertEqual(step(state, 'receive'), accepted is None, trace)
                    accepted = accepted or event
                consumed += int(step(state, 'consume'))
                self.assertEqual(consumed, int(closed and accepted is not None), trace)
                self.assertFalse(step(state, 'consume'), trace)

    def test_generic_provider_and_cancel_cleanup(self):
        picker = (ROOT / 'Modules/SharedUI/Components/ReadingFileImporter.swift').read_text()
        for token in ('if isPresented || context.coordinator.hasSession',
                      'guard !invalid, controller === picker, gate.receive()',
                      'guard let result else', 'scopedURL?.stopAccessingSecurityScopedResource()',
                      'defer { lease?.stopAccessingSecurityScopedResource() }',
                      'gate = ReadingPickerGate()', 'coordinator.invalidate()'):
            self.assertIn(token, picker)
        flow = FLOW.read_text()
        self.assertIn('.data,', flow.split('static let importContentTypes:', 1)[1].split('// MARK:', 1)[0])
        self.assertIn('guard importCoordinator.pending != nil', flow)
        self.assertIn('guard showsImport, !readingDocument', flow)
        self.assertIn('fileImportSequence.consumeAfterDismissal()', flow)

    def test_inbox_cold_launch_and_picked_copy_are_distinct(self):
        code = SHARED.read_text().split('func receiveOpenIn(', 1)[1]
        self.assertLess(code.index('openingURLs.insert(url)'), code.index('return Task'))
        self.assertIn('importReservedFile(url, removeInboxCopy: false)', code)
        self.assertIn('if removeInboxCopy,', code)
        self.assertIn('current.domain == NSCocoaErrorDomain', code)
        self.assertIn('current.domain == NSPOSIXErrorDomain', code)
        self.assertIn('current.userInfo[NSUnderlyingErrorKey]', code)
        self.assertIn('capturedJSON: &snapshot', code)
        self.assertIn('if let snapshot { return .bookSource(snapshot,', code)

    def test_native_layout_assets_wait_for_confirmation(self):
        reader = (ROOT / 'Modules/Features/Reader/ReaderSettingsImportService.swift').read_text()
        shared = (ROOT / 'Targets/Yuedu/SharedApp/SharedCustomizationImportService.swift').read_text()
        for src in (reader, shared):
            self.assertIn('assetStore: nil', src)
            self.assertIn('nativePlan(from: payload, archive:', src)
        apply = reader.split('static func apply(_ plan:', 1)[1]
        self.assertLess(apply.index('plan.pendingAssetPackage'), apply.index('assetStore: .shared'))
        self.assertLess(apply.index('assetStore: .shared'), apply.index('writeReadingSettings('))
        self.assertIn('try await ReaderSettingsImportService.apply(plan)', shared)
        package = (ROOT / 'Modules/Core/ReaderCore/Customization/ReaderStylePackage.swift').read_text()
        self.assertLess(package.index('try validateManifest('), package.index('assetStore?.importValidatedPackageAssets('))
        self.assertIn('archiveData.count <= maximumExpandedBytes', package)
        self.assertIn('expandedBytes <= UInt64(maximumExpandedBytes)', package)

    def test_provider_reads_are_scoped_coordinated_and_read_only(self):
        code = reader_code()
        self.assertIn("coordinate(readingItemAt: url, options: .withoutChanges", code)
        self.assertIn("startAccessingSecurityScopedResource()", code)
        self.assertIn("defer { if scoped { url.stopAccessingSecurityScopedResource() } }", code)
        self.assertEqual(code.count("FileHandle(forReadingFrom: coordinatedURL)"), 2)
        for forbidden in ("writingItemAt:", "try Data(contentsOf:", "mappedIfSafe", "forUpdating:",
                          "write(to:", "copyItem", "moveItem", "setAttributes"):
            self.assertNotIn(forbidden, code)

    def test_limit_is_checked_before_open_and_during_read(self):
        code = reader_code()
        self.assertIn("512 * 1024 * 1024", code)
        self.assertLess(code.index("size > maxImportBytes"), code.index("FileHandle(forReadingFrom:"))
        self.assertIn("guard chunk.count <= maxImportBytes - data.count", code)
        self.assertIn("maxImportBytes - data.count + 1", code)
        self.assertIn("defer { try? handle.close() }", code)

    def test_picker_and_share_use_common_reader(self):
        flow = FLOW.read_text()
        shared = SHARED.read_text()
        self.assertIn("@concurrent\n    nonisolated static func readImportData", reader_code())
        self.assertIn("try await BookSourceStore.readImportData(contentsOf: url)", flow)
        self.assertEqual(flow.count(".readingFileImporter("), 2)
        self.assertEqual(flow.count("await flow.handleImportFile(result)"), 2)
        self.assertNotIn("Task { await flow.handleImportFile", flow)
        self.assertIn('isPresented: $flow.showsFirstLevelImportFile', flow)
        self.assertIn('try await store.parseDocument(', flow)
        self.assertNotIn('func parseDocument(', flow)
        self.assertIn('@concurrent\n    nonisolated func parseDocument(', STORE.read_text())
        self.assertIn('try await BookSourceStore.shared.parseDocument(', shared)
        self.assertEqual(shared.count('try await importBookSources('), 4)
        self.assertIn('guard !readingDocument else', flow)
        self.assertNotIn('store.importFromData(', flow)
        self.assertIn('Button {\n                    flow.requestFileImport()\n                } label:', flow)
        self.assertIn('Label(localized("從文件選取 .json")', flow)
        self.assertIn('isPresented: $flow.showsImportFile', flow)
        self.assertEqual(flow.count("allowedContentTypes: BookSourceAddFlow.importContentTypes"), 2)
        self.assertIn("        .json,", flow)
        self.assertIn("try BookSourceStore.importSample(contentsOf: url)", shared)
        self.assertIn(".bookSource(try BookSourceStore.importData(contentsOf: url)", shared)
        self.assertIn("@concurrent\n    private nonisolated static func readFilePayload", shared)
        self.assertIn("bookSourceReviewRequests.append", shared)
        self.assertIn("queuedImportSources = sources", flow)
        self.assertIn("onDismiss: flow.afterImportSheetDismissal", flow)

    def test_copy_mode_uses_the_owning_window_and_finishes_once(self):
        src = (ROOT / 'Modules/SharedUI/Components/ReadingFileImporter.swift').read_text()
        for token in ('window.rootViewController', 'asCopy: true', '.overFullScreen',
                      'host.presentedViewController == nil', 'controller === picker',
                      'documentPickerWasCancelled', 'transition.animate(', 'gate.consume()',
                      'gate.close()', 'lease?.stopAccessingSecurityScopedResource()',
                      'await snapshot.onCompletion(result)', 'files.allowsMultipleSelection = false'):
            self.assertIn(token, src)
        for token in ('asyncAfter', 'Task.sleep', 'removeItem(', 'connectedScenes', 'UIWindow('):
            self.assertNotIn(token, src)
        self.assertLess(src.index('url.startAccessingSecurityScopedResource()'), src.index('choice = .success(url)'))

    def test_external_handoff_scope_precedes_task_and_denial_requires_user_choice(self):
        app = (ROOT / 'Targets/Yuedu/SharedApp/yuedu_appApp.swift').read_text()
        screen = (ROOT / 'Targets/Yuedu/SharedApp/ContentView.swift').read_text()
        self.assertIn('importer.receiveOpenIn(incomingURL)', app)
        self.assertNotIn('Task { await importer.openFile(incomingURL)', app)
        src = SHARED.read_text().split('func receiveOpenIn(', 1)[1]
        self.assertLess(src.index('startAccessingSecurityScopedResource'), src.index('return Task'))
        self.assertIn('defer { if scoped { url.stopAccessingSecurityScopedResource() } }', src)
        self.assertIn('outcome.canChooseCopy = Self.canRequestCopy', src)
        self.assertIn('if outcome.canChooseCopy', screen)
        self.assertIn('guard ReadingPackageBytes.supports(url)', screen)

    def test_appearance_and_reader_have_no_direct_theme_reads(self):
        appearance = (ROOT / 'Modules/Features/Settings/AppearanceThemeView.swift').read_text()
        reader = (ROOT / 'Modules/Features/Reader/ReaderSettingsImportService.swift').read_text()
        package = (ROOT / 'Modules/Core/ReaderCore/Customization/ReadingPackageBytes.swift').read_text()
        self.assertNotIn('Data(contentsOf: url)', appearance + reader)
        self.assertIn('ReadingPackageBytes.read(url, native:', SHARED.read_text())
        self.assertIn('ReaderStylePackage.maximumExpandedBytes', package)
        self.assertIn('BookSourceStore.boundedImportData', package)
        self.assertIn('enqueueNativeStyle(data)', appearance)
        self.assertIn('SharedCustomizationDocument', SHARED.read_text())
        self.assertIn('pendingPlan = PendingPlan(', (ROOT / 'Modules/Features/Reader/ReaderStyleImportPresentation.swift').read_text())
        self.assertIn('if let prompt = plan.prompt', (ROOT / 'Modules/Features/Settings/SharedCustomizationImportFlow.swift').read_text())

    @unittest.skipUnless(sys.platform == "darwin" and shutil.which("swiftc"),
                         "macOS Swift required; native Foundation fixtures NOT executed")
    def test_native_production_reader(self):
        # Compile the actual production read methods, with a smaller limit solely to
        # exercise size/race guards without allocating 512 MB in the test process.
        code = reader_code().replace("512 * 1024 * 1024", "64 * 1024")
        stub = """import Foundation
@MainActor final class BookSourceStore {
    enum ImportError: Error { case tooLarge(Int), invalidData }
"""
        with tempfile.TemporaryDirectory(prefix="readcc-source-read-") as folder:
            folder = Path(folder)
            source = folder / "Reader.swift"
            source.write_text(stub + code + "\n}\n" + gate_code())
            binary = folder / "checks"
            command = [shutil.which("swiftc"), "-parse-as-library", "-swift-version", "6",
                       "-strict-concurrency=complete", str(source), str(FIXTURE), "-o", str(binary)]
            built = subprocess.run(command, capture_output=True, text=True, timeout=90)
            self.assertEqual(built.returncode, 0, built.stdout + built.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("PASS: read-only source file fixtures", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
