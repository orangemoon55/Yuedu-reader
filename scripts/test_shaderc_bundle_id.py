from pathlib import Path
from unittest.mock import patch
import plistlib
import tempfile
import unittest

import normalize_shaderc_bundle_id as helper


class NormalizeShadercBundleIdTests(unittest.TestCase):
    def fixture(self, root, identifier=helper.OLD_ID, executable=b"unchanged framework image"):
        framework = Path(root) / "libshaderc_combined.framework"
        framework.mkdir(parents=True)
        binary = framework / "libshaderc_combined"
        binary.write_bytes(executable)
        info = framework / "Info.plist"
        values = {"CFBundleExecutable": binary.name, "CFBundlePackageType": "FMWK",
                  "Custom": ["kept", 42]}
        if identifier is not ...:
            values["CFBundleIdentifier"] = identifier
        info.write_bytes(plistlib.dumps(values))
        return framework, info, binary

    def normalize_in_test(self, framework, side_effect=None):
        if side_effect is None:
            def side_effect(cmd, **kw):
                if cmd[0] == helper.PLISTBUDDY:
                    info = Path(cmd[-1])
                    values = plistlib.loads(info.read_bytes())
                    values["CFBundleIdentifier"] = helper.NEW_ID
                    info.write_bytes(plistlib.dumps(values))
                return type("Result", (), {"returncode": 0, "stdout": b"", "stderr": b""})()
        with patch.dict(helper.os.environ, CONFIGURATION="Debug", PLATFORM_NAME="iphoneos",
                        CODE_SIGNING_ALLOWED="NO", CODE_SIGNING_REQUIRED="NO",
                        TARGET_BUILD_DIR=str(framework.parent.parent),
                        FRAMEWORKS_FOLDER_PATH=framework.parent.name):
            with patch.object(helper.subprocess, "run", side_effect=side_effect):
                return helper.normalize(framework)

    def test_normalizes_exact_old_id_and_preserves_every_other_value_and_binary(self):
        with tempfile.TemporaryDirectory() as tmp:
            framework, info, binary = self.fixture(tmp)
            before = plistlib.loads(info.read_bytes())
            binary_before = binary.read_bytes()
            result = self.normalize_in_test(framework)
            after = plistlib.loads(info.read_bytes())
            expected = dict(before, CFBundleIdentifier=helper.NEW_ID)
            self.assertEqual(after, expected)
            self.assertEqual(binary.read_bytes(), binary_before)
            self.assertEqual(result["identifier"], helper.NEW_ID)
            self.assertEqual(result["executable_sha256_unchanged"], __import__("hashlib").sha256(binary_before).hexdigest())

    def test_is_idempotent_for_exact_normalized_id(self):
        with tempfile.TemporaryDirectory() as tmp:
            framework, info, binary = self.fixture(tmp, helper.NEW_ID)
            before = info.read_bytes()
            self.normalize_in_test(framework, side_effect=lambda cmd, **kw:
                                   type("Result", (), {"returncode": 0, "stdout": b"", "stderr": b""})())
            self.assertEqual(info.read_bytes(), before)

    def test_phase_rejects_signed_or_wrong_configuration(self):
        valid = {"CONFIGURATION": "Debug", "PLATFORM_NAME": "iphoneos",
                 "CODE_SIGNING_ALLOWED": "NO", "CODE_SIGNING_REQUIRED": "NO"}
        helper.validate_phase_environment(valid)
        for key, value in (("CONFIGURATION", "Release"), ("PLATFORM_NAME", "iphonesimulator"),
                           ("CODE_SIGNING_ALLOWED", "YES"), ("CODE_SIGNING_REQUIRED", "YES")):
            bad = dict(valid, **{key: value})
            with self.subTest(key=key), self.assertRaises(ValueError):
                helper.validate_phase_environment(bad)

    def test_rejects_unexpected_identifier_without_writes(self):
        for value in ("com.other.bundle", "com.kintan.ksplayer.libshaderc_combined.extra", ..., ""):
            with self.subTest(value=value), tempfile.TemporaryDirectory() as tmp:
                framework, info, binary = self.fixture(tmp, value)
                before, image = info.read_bytes(), binary.read_bytes()
                with self.assertRaises(ValueError):
                    self.normalize_in_test(framework)
                self.assertEqual(info.read_bytes(), before)
                self.assertEqual(binary.read_bytes(), image)

    def test_rejects_symlink_framework_plist_or_executable(self):
        with tempfile.TemporaryDirectory() as tmp:
            framework, info, binary = self.fixture(Path(tmp) / "plist")
            outside = Path(tmp) / "outside.plist"
            outside.write_bytes(info.read_bytes())
            info.unlink()
            info.symlink_to(outside)
            with self.assertRaises(ValueError): self.normalize_in_test(framework)
        with tempfile.TemporaryDirectory() as tmp:
            framework, info, binary = self.fixture(Path(tmp) / "binary")
            outside = Path(tmp) / "outside.bin"
            outside.write_bytes(binary.read_bytes())
            binary.unlink()
            binary.symlink_to(outside)
            with self.assertRaises(ValueError): self.normalize_in_test(framework)

    def test_fails_closed_on_tool_error_or_invalid_plist_after_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            framework, info, binary = self.fixture(tmp)
            with self.assertRaises(ValueError):
                self.normalize_in_test(framework, side_effect=lambda cmd, **kw:
                                       type("Result", (), {"returncode": 1, "stdout": b"", "stderr": b""})())
        with tempfile.TemporaryDirectory() as tmp:
            framework, info, binary = self.fixture(tmp)
            calls = []
            def fail_lint(cmd, **kw):
                calls.append(cmd[0])
                if cmd[0] == helper.PLISTBUDDY:
                    values = plistlib.loads(info.read_bytes())
                    values["CFBundleIdentifier"] = helper.NEW_ID
                    info.write_bytes(plistlib.dumps(values))
                return type("Result", (), {"returncode": int(cmd[0] == helper.PLUTIL), "stdout": b"", "stderr": b""})()
            with self.assertRaisesRegex(ValueError, "failed plutil"):
                self.normalize_in_test(framework, side_effect=fail_lint)
            self.assertEqual(calls, [helper.PLISTBUDDY, helper.PLUTIL])

    def test_rejects_binary_tamper_or_extra_plist_changes(self):
        for change_binary in (False, True):
            with self.subTest(binary=change_binary), tempfile.TemporaryDirectory() as tmp:
                framework, info, binary = self.fixture(tmp)
                def tamper(cmd, **kw):
                    if cmd[0] == helper.PLISTBUDDY:
                        values = plistlib.loads(info.read_bytes())
                        values["CFBundleIdentifier"] = helper.NEW_ID
                        if not change_binary: values["Custom"] = "tampered"
                        info.write_bytes(plistlib.dumps(values))
                        if change_binary: binary.write_bytes(b"tampered")
                    return type("Result", (), {"returncode": 0, "stdout": b"", "stderr": b""})()
                with self.assertRaises(ValueError): self.normalize_in_test(framework, side_effect=tamper)


if __name__ == "__main__":
    unittest.main()
