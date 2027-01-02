#!/usr/bin/env python3
"""Portable generated-project graph/copy checks; never launch Xcode or Swift."""
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).parent))
import channel_search_native_project as project

ROOT = Path(__file__).resolve().parents[1]


class ChannelSearchNativeProjectTests(unittest.TestCase):
    def setUp(self):
        self.files = project.expected_files(ROOT)
        self.pbx = plistlib.loads(self.files[project.PROJECT_FILE + "/project.pbxproj"])
        self.objects = self.pbx["objects"]

    def target(self, name):
        return self.objects[project.oid(name)]

    def settings(self, name):
        target = self.target(name)
        config_ids = self.objects[target["buildConfigurationList"]]["buildConfigurations"]
        return [self.objects[key]["buildSettings"] for key in config_ids]

    def test_exact_source_copies_and_dependency_free_file_set(self):
        self.assertEqual(len(self.files), 6)
        for copied, real in (("Sources/ChannelPanelSearchField.swift", project.FIELD_REL),
                             ("Tests/ChannelPanelSearchEditingTests.swift", project.TEST_REL),
                             ("Host/ChannelSearchNativeHost.swift", project.HOST_REL)):
            self.assertEqual(self.files[copied], (ROOT / real).read_bytes())
        self.assertNotIn("Package.swift", self.files)
        for obj in self.objects.values():
            self.assertNotIn("packageProductDependencies", obj)
            self.assertNotIn("packageReferences", obj)
            self.assertNotIn(obj["isa"], ("XCRemoteSwiftPackageReference", "PBXShellScriptBuildPhase"))

    def test_test_host_bundle_loader_and_all_target_dependencies(self):
        self.assertEqual(self.target(project.MODULE_NAME)["productType"], "com.apple.product-type.framework")
        self.assertEqual(self.target(project.HOST_NAME)["productType"], "com.apple.product-type.application")
        test = self.target(project.TEST_TARGET)
        self.assertEqual(test["productType"], "com.apple.product-type.bundle.unit-test")
        for settings in self.settings(project.TEST_TARGET):
            self.assertEqual(settings["TEST_HOST"], project.TEST_HOST)
            self.assertEqual(settings["BUNDLE_LOADER"], "$(TEST_HOST)")
        dependencies = {self.objects[key]["target"] for key in test["dependencies"]}
        self.assertEqual(dependencies, {project.oid(project.MODULE_NAME), project.oid(project.HOST_NAME)})
        host_deps = {self.objects[key]["target"] for key in self.target(project.HOST_NAME)["dependencies"]}
        self.assertEqual(host_deps, {project.oid(project.MODULE_NAME)})
        for settings in self.settings(project.MODULE_NAME):
            self.assertEqual(settings["DEFINES_MODULE"], "YES")
        for settings in self.settings("project"):
            self.assertEqual(settings["ENABLE_TESTABILITY"], "YES")
            self.assertEqual(settings["CODE_SIGNING_ALLOWED"], "NO")
            self.assertEqual(settings["SWIFT_VERSION"], "5.0")

    def test_framework_is_linked_and_embedded_in_the_host(self):
        framework_ref = project.oid(project.MODULE_NAME + ".product")
        for name in (project.HOST_NAME, project.TEST_TARGET):
            phases = [self.objects[key] for key in self.target(name)["buildPhases"]]
            links = [p for p in phases if p["isa"] == "PBXFrameworksBuildPhase"]
            self.assertEqual(len(links), 1)
            self.assertEqual([self.objects[key]["fileRef"] for key in links[0]["files"]], [framework_ref])
        embed = self.objects[project.oid("host.embed")]
        self.assertEqual(embed["dstSubfolderSpec"], "10")
        self.assertEqual([self.objects[key]["fileRef"] for key in embed["files"]], [framework_ref])
        for name, path in ((project.MODULE_NAME, "Sources/ChannelPanelSearchField.swift"),
                           (project.HOST_NAME, "Host/ChannelSearchNativeHost.swift"),
                           (project.TEST_TARGET, "Tests/ChannelPanelSearchEditingTests.swift")):
            sources = [self.objects[key] for key in self.target(name)["buildPhases"]
                       if self.objects[key]["isa"] == "PBXSourcesBuildPhase"]
            self.assertEqual(len(sources), 1)
            self.assertEqual(len(sources[0]["files"]), 1)
            self.assertEqual(self.objects[self.objects[sources[0]["files"][0]]["fileRef"]]["path"], path)

    def test_launch_scheme_expands_real_app_and_selects_existing_test_bundle(self):
        scheme = ET.fromstring(project.scheme())
        host = scheme.find("LaunchAction/BuildableProductRunnable/BuildableReference")
        macro = scheme.find("TestAction/MacroExpansion/BuildableReference")
        for ref in (host, macro):
            self.assertEqual(ref.attrib["BlueprintIdentifier"], project.oid(project.HOST_NAME))
            self.assertEqual(ref.attrib["BuildableName"], project.HOST_NAME + ".app")
        test = scheme.find("TestAction/Testables/TestableReference")
        self.assertEqual(test.attrib, {"skipped": "NO", "parallelizable": "NO"})
        self.assertEqual(test.find("BuildableReference").attrib["BlueprintIdentifier"], project.oid(project.TEST_TARGET))
        self.assertEqual(len(scheme.findall("TestAction/Testables/TestableReference")), 1)
        self.assertIsNone(scheme.find("TestAction/Testables/TestableReference/SkippedTests"))
        built = {entry.find("BuildableReference").attrib["BlueprintName"] for entry in scheme.findall("BuildAction/BuildActionEntries/BuildActionEntry")
                 if entry.attrib["buildForTesting"] == "YES"}
        self.assertEqual(built, {project.HOST_NAME, project.TEST_TARGET})

    def test_host_has_real_main_delegate_and_non_scene_lifecycle_plist(self):
        host = self.files["Host/ChannelSearchNativeHost.swift"].decode()
        self.assertIn("@main", host)
        self.assertIn("UIApplicationDelegate", host)
        self.assertIn("didFinishLaunchingWithOptions", host)
        self.assertIn(project.HOST_MARKER, host)
        info = plistlib.loads(self.files["Host/Info.plist"])
        self.assertEqual(info["CFBundlePackageType"], "APPL")
        self.assertNotIn("UIApplicationSceneManifest", info)

    def test_generator_is_deterministic_and_receipt_matches_actual_files(self):
        self.assertEqual(self.files, project.expected_files(ROOT))
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "harness"
            receipt = project.generate(ROOT, output)
            actual = {path.relative_to(output).as_posix(): path.read_bytes() for path in output.rglob("*") if path.is_file()}
            self.assertEqual(actual, self.files)
            self.assertEqual(receipt, project.receipt(actual))
            with self.assertRaises(ValueError):
                project.generate(ROOT, output)

    def test_generator_rejects_missing_sources_and_symlinks(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(ValueError):
                project.expected_files(root)
            target = root / "target"
            target.write_text("not a product source")
            link = root / "link"
            link.symlink_to(target)
            with self.assertRaises(ValueError):
                project.source_bytes(root, "link")

    def test_real_clear_cases_are_not_faked_or_skipped(self):
        test = self.files["Tests/ChannelPanelSearchEditingTests.swift"].decode()
        self.assertIn("@testable import IDJNativeUI", test)
        self.assertEqual(test.count("    func test"), 3)
        self.assertEqual(test.count("try requireApplicationHost()"), 3)
        self.assertIn("XCTUnwrap(UIApplication.shared.delegate", test)
        clear = test.split("func testNativeClearKeepsResponderAndDoneEndsIt", 1)[1]
        self.assertEqual(clear.count("clear.sendActions(for: .touchUpInside)"), 2)
        self.assertNotIn(".perform(", clear)
        self.assertNotIn("textFieldDidChangeSelection", clear)
        self.assertNotIn(".editingChanged", clear)
        self.assertNotIn("XCTSkip", test)
        self.assertIn('XCTAssertEqual(model.commits, commits + [""]', clear)
        self.assertIn('XCTAssertEqual(model.query, "")', clear)


if __name__ == "__main__":
    unittest.main(verbosity=2)
