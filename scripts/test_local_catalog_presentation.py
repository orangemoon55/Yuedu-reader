#!/usr/bin/env python3
"""Local-only regression for the production bounded presentation helper.

Run: python3 scripts/test_local_catalog_presentation.py
Only the Foundation helper + real Video/TMDB bridge extensions are compiled. No
SwiftPM, dependency resolution, xcodebuild, installation, signing, or networking.
The tiny Core stand-ins test the production bridge without an iOS SDK. With no
swiftc, structural checks still run and the executable Swift case reports SKIP.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream"
HELPER = UI / "LocalCatalogBoundedPresentation.swift"
PRESENTATION = UI / "LocalCatalogPresentation.swift"
FIXTURE = ROOT / "scripts/fixtures/local_catalog_presentation/main.swift"


class LocalCatalogPresentationTests(unittest.TestCase):
    def test_sendable_cache_contract(self):
        helper = HELPER.read_text()
        bridge = PRESENTATION.read_text()
        for name in ("LocalCatalogSourceMetadata", "LocalCatalogDetailPresentation", "LocalCatalogMatchedPresentation"):
            self.assertIn(f"struct {name}: Sendable, Equatable", helper)
        self.assertIn("let metadata: LocalCatalogSourceMetadata", helper)
        self.assertIn("let boundedSynopsis: String", helper)
        self.assertIn("init(video: Video)", bridge)
        self.assertIn("func merging(details: TMDBMatch.Details?)", bridge)
        self.assertNotIn("struct LocalCatalogSourceMetadata {", bridge)

    def test_raw_cap_before_normalization_and_no_source_regex(self):
        helper = HELPER.read_text()
        body = helper.split("static func normalized(_ raw: String)", 1)[1]
        self.assertLess(body.index("cut(raw, limit: LocalCatalogPresentationLimits.rawText)"), body.index("decodeEntities(text)"))
        self.assertIn("static let rawText = 32_768", helper)
        self.assertIn("static let synopsis = 4_096", helper)
        self.assertIn("value.utf16.prefix(limit + 1)", helper)
        self.assertNotIn(".regularExpression", helper)
        self.assertNotIn("NSRegularExpression(", helper)
        self.assertNotIn("import SwiftUI", helper)

    def test_runtime_uses_nontrapping_conversion(self):
        helper = HELPER.read_text()
        bridge = PRESENTATION.read_text()
        self.assertIn("value.isFinite, value > 0", helper)
        self.assertIn("Int(exactly: value.rounded(.towardZero))", helper)
        self.assertIn("LocalCatalogBoundedText.runtimeMinutes(info?.runtime)", bridge)
        self.assertNotIn("Int(runtime)", bridge)

    @unittest.skipUnless(shutil.which("swiftc"), "swiftc unavailable; executable Swift fixtures NOT run")
    def test_executable_production_swift_fixtures(self):
        # Extract the actual adapters, not a reimplementation of them.
        text = PRESENTATION.read_text()
        adapters = re.search(r"extension LocalCatalogSourceMetadata \{.*?(?=/// The same portrait paint)", text, re.S)
        self.assertIsNotNone(adapters)
        stubs = """import Foundation
struct Video: Sendable {
    let name: String; let synopsis: String; let year: String?; let area: String?
    let category: String?; let remarks: String; let director: String?; let actor: String?
}
enum TMDBMatch {
    struct Details: Sendable { let name: String; let originalName: String; let overview: String }
}
func fixtureVideo() -> Video {
    Video(name: "桥接标题", synopsis: "<p>桥接剧情</p>", year: "年份：2026", area: "中国大陆",
          category: "剧情", remarks: "更新中", director: "导演", actor: "甲 / 乙")
}
"""
        with tempfile.TemporaryDirectory(prefix="readcc-presentation-fixtures-") as directory:
            directory = Path(directory)
            bridge = directory / "VideoBridge.swift"
            bridge.write_text(stubs + adapters.group(0))
            binary = directory / "fixtures"
            command = [shutil.which("swiftc"), "-parse-as-library", "-swift-version", "6",
                       "-strict-concurrency=complete", "-warnings-as-errors", str(HELPER), str(bridge), str(FIXTURE), "-o", str(binary)]
            compiled = subprocess.run(command, capture_output=True, text=True, timeout=180)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("PASS: LocalCatalog presentation Swift fixtures", result.stdout)
            print(result.stdout, end="")


if __name__ == "__main__":
    unittest.main(verbosity=2)
