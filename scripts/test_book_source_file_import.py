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


class ReadOnlySourceImportTests(unittest.TestCase):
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
        self.assertEqual(flow.count("Task { await flow.handleImportFile(result) }"), 2)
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
            source.write_text(stub + code + "\n}\n")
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
