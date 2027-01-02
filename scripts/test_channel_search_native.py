#!/usr/bin/env python3
"""Linux/offline checks for the channel-search native harness.

These tests inspect pure evidence helpers and shell safety only.  They never
invoke xcodebuild, xcrun, simctl, or a host Swift compiler.
"""
import json
import os
import pathlib as P
import re
import sys
import tempfile
import unittest
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(P.Path(__file__).parent))
import channel_search_native_evidence as evidence


ROOT = P.Path(__file__).resolve().parents[1]


class ChannelSearchNativeHarnessOfflineTests(unittest.TestCase):
    def test_native_command_environment_is_allowlisted(self):
        fake = {"PATH": "/usr/bin", "HOME": "/tmp/test-home", "LC_ALL": "en_US.UTF-8",
                "DEVELOPER_DIR": "/Applications/TestXcode.app/Contents/Developer",
                "GITHUB_TOKEN": "synthetic-not-a-real-token", "UNRECOGNIZED_SERVICE_VALUE": "synthetic-private"}
        with mock.patch.dict(os.environ, fake, clear=True):
            child = evidence.native_command_environment()
        self.assertEqual(set(child), {"PATH", "HOME", "LC_ALL", "DEVELOPER_DIR"})

    def test_native_log_is_scrubbed_even_when_xcodebuild_fails(self):
        synthetic = "synthetic-not-a-real-secret-value"
        def fake_run(command, **kwargs):
            self.assertNotIn("READCC_TEST_SECRET", kwargs["env"])
            kwargs["stdout"].write(("Compiler failed at https://invalid.example/private?token=example " + synthetic).encode())
            return SimpleNamespace(returncode=65)
        with tempfile.TemporaryDirectory() as tmp:
            log = P.Path(tmp) / "public.log"
            with mock.patch.dict(os.environ, {"READCC_TEST_SECRET": synthetic}), mock.patch.object(evidence.subprocess, "run", side_effect=fake_run):
                status = evidence.run_logged_xcodebuild(["xcodebuild", "test", "-scheme", "IDJNativeUI"], log)
            self.assertEqual(status, 65)
            public = log.read_text()
            self.assertNotIn("https://", public)
            self.assertNotIn(synthetic, public)
            self.assertTrue(public)

    def test_logged_runner_rejects_other_commands_and_existing_log(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(evidence.subprocess, "run") as spawn:
            log = P.Path(tmp) / "public.log"
            with self.assertRaises(ValueError):
                evidence.run_logged_xcodebuild(["swiftc", "--version"], log)
            log.write_text("keep existing log")
            with self.assertRaises(ValueError):
                evidence.run_logged_xcodebuild(["xcodebuild", "test"], log)
            self.assertEqual(log.read_text(), "keep existing log")
            spawn.assert_not_called()

    def test_real_inputs_are_present_and_hashed(self):
        snapshot = evidence.input_snapshot(ROOT)
        self.assertEqual(snapshot["project_name"], "ChannelSearchNativeHarness")
        self.assertEqual(snapshot["harness_kind"], "APP_HOSTED_UIKIT_XCTEST")
        self.assertEqual(snapshot["module_name"], "IDJNativeUI")
        self.assertEqual(snapshot["test_target"], "ChannelPanelSearchEditingTests")
        self.assertEqual(len(snapshot["expected_tests"]), 3)
        for key in ("product_field", "editing_test", "host_source", "project_generator", "runner", "evidence_helper", "manifest"):
            self.assertRegex(snapshot[key]["sha256"], r"^[0-9a-f]{64}$")
            self.assertGreater(snapshot[key]["bytes"], 0)

    def test_scheme_is_discovered_not_guessed(self):
        payload = {"project": {"name": evidence.PROJECT_NAME, "schemes": [evidence.PROJECT_NAME]}}
        self.assertEqual(evidence.choose_scheme(payload), evidence.PROJECT_NAME)
        for bad in (
            {"package": {"schemes": ["ChannelSearchNativeHarness-Package"]}},
            {"workspace": {"schemes": ["IDJNativeUI"]}},
            {"project": {"name": "Other", "schemes": [evidence.PROJECT_NAME]}},
            {"project": {"name": evidence.PROJECT_NAME, "schemes": ["IDJNativeUI"]}},
        ):
            with self.assertRaises(ValueError):
                evidence.choose_scheme(bad)

    def hosted_metadata(self):
        h = evidence.harness
        return dict(schema=2, harness_kind=h.HARNESS_KIND, project_name=h.PROJECT_NAME,
                    project_file=h.PROJECT_FILE, module_name=h.MODULE_NAME,
                    test_target=h.TEST_TARGET, scheme=h.PROJECT_NAME, host_target=h.HOST_NAME,
                    host_bundle_id=h.HOST_ID, test_host=h.TEST_HOST, bundle_loader="$(TEST_HOST)",
                    expected_tests=list(evidence.EXPECTED_TESTS), simulator_created=False,
                    device_udid="00000000-0000-0000-0000-000000000002", simulator_arch="arm64")

    def test_command_requires_target_class_method_not_two_components(self):
        meta = self.hosted_metadata()
        prefix = f"-only-testing:{evidence.TEST_TARGET}/{evidence.TEST_TARGET}/"
        command = "xcodebuild test -project " + evidence.harness.PROJECT_FILE
        command += " -scheme " + evidence.PROJECT_NAME + " -destination platform=iOS Simulator,id=" + meta["device_udid"]
        command += " -sdk iphonesimulator -parallel-testing-enabled NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO "
        command += " ".join(prefix + method for method in evidence.EXPECTED_TESTS)
        text = "Command line invocation:\n    " + command + "\n" + evidence.harness.HOST_MARKER + "\n"
        text += "\n".join("Test Case '" + method + "' passed." for method in evidence.EXPECTED_TESTS)
        text += "\nExecuted 3 tests, with 0 failures\n** TEST SUCCEEDED **\n"
        with tempfile.TemporaryDirectory() as directory:
            log = P.Path(directory) / "native.log"
            log.write_text(text, encoding="utf-8")
            self.assertEqual(evidence.command_and_log_checks(log, meta), command)
            log.write_text(text.replace(prefix, f"-only-testing:{evidence.TEST_TARGET}/"), encoding="utf-8")
            with self.assertRaises(ValueError):
                evidence.command_and_log_checks(log, meta)
            for bad_text in (
                text.replace(evidence.harness.HOST_MARKER, ""),
                text + "\nUIApp is nil\n",
                text.replace("-project " + evidence.harness.PROJECT_FILE, ""),
                text.replace("-parallel-testing-enabled NO", ""),
                text.replace("ARCHS=arm64", "TEST_HOST= ARCHS=arm64"),
                text.replace("** TEST SUCCEEDED **", "** TEST FAILED **"),
                text.replace("Executed 3 tests", "Executed 2 tests"),
                text + "\nTest Case 'unexpected' skipped\n",
            ):
                log.write_text(bad_text)
                with self.assertRaises(ValueError):
                    evidence.command_and_log_checks(log, meta)

    def test_metadata_rejects_unhosted_or_incomplete_identity(self):
        good = self.hosted_metadata()
        evidence.validate_host_metadata(good)
        for key in ("schema", "harness_kind", "test_host", "bundle_loader", "host_target",
                    "host_bundle_id", "project_file", "scheme", "expected_tests", "simulator_created"):
            for value in (None, "", "hostless"):
                with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                    evidence.validate_host_metadata(dict(good, **{key: value}))
        with self.assertRaises(ValueError):
            evidence.validate_host_metadata({"schema": 1, "package_name": "ChannelSearchNativeHarness"})

    def test_device_selection_is_existing_available_iphone_only(self):
        payload = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-2": [
                {"name": "iPad Pro", "udid": "00000000-0000-0000-0000-000000000001", "isAvailable": True},
                {"name": "iPhone 16", "udid": "00000000-0000-0000-0000-000000000002", "isAvailable": True},
                {"name": "iPhone 15", "udid": "00000000-0000-0000-0000-000000000003", "isAvailable": False},
            ]
        }}
        selected = evidence.choose_device(payload)
        self.assertEqual(selected["name"], "iPhone 16")
        self.assertFalse(selected["created_by_harness"])

    def test_summary_is_bound_to_exact_three_without_skip(self):
        self.assertEqual(
            evidence.summary_counts({
                "totalTestCount": 3, "passedTests": 3,
                "failedTests": 0, "skippedTests": 0, "expectedFailures": 0,
            })["executed_tests"], 3)
        for bad in (
            {"totalTestCount": 0, "passedTests": 0, "failedTests": 0, "skippedTests": 0},
            {"totalTestCount": 2, "passedTests": 2, "failedTests": 0, "skippedTests": 0},
            {"totalTestCount": 3, "passedTests": 2, "failedTests": 0, "skippedTests": 1},
        ):
            with self.assertRaises(ValueError):
                evidence.summary_counts(bad)

    def test_shell_is_macos_guarded_and_does_not_delete_simulators(self):
        script = (ROOT / "scripts/test_channel_search_native.sh").read_text(encoding="utf-8")
        self.assertIn('GITHUB_ACTIONS:-', script)
        self.assertIn('uname -s', script)
        self.assertIn('Darwin', script)
        self.assertIn('simctl list devices available --json', script)
        self.assertNotRegex(script, r"\bsimctl\s+(create|delete|erase)\b")
        self.assertNotRegex(script, r"(?m)^\s*swiftc(?:\s|$)")
        self.assertIn("trollstore-output/channel-search-native", script)

    def test_evidence_input_snapshot_rejects_symlink(self):
        with tempfile.TemporaryDirectory() as directory:
            root = P.Path(directory)
            target = root / "target"
            target.write_text("x", encoding="utf-8")
            link = root / "link"
            link.symlink_to(target)
            with self.assertRaises(ValueError):
                evidence.regular(root, "link")


if __name__ == "__main__":
    unittest.main(verbosity=2)
