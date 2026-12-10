#!/usr/bin/env python3
"""Normalize only the copied shaderc framework bundle identifier."""
from pathlib import Path
import copy, hashlib, os, plistlib, stat, subprocess, sys

OLD_ID = "com.kintan.ksplayer.libshaderc_combined"
NEW_ID = "com.kintan.ksplayer.libshaderc-combined"
PLISTBUDDY = "/usr/libexec/PlistBuddy"
PLUTIL = "/usr/bin/plutil"


def _fail(message):
    raise ValueError(message)


def validate_phase_environment(env):
    expected = {"CONFIGURATION": "Debug", "PLATFORM_NAME": "iphoneos",
                "CODE_SIGNING_ALLOWED": "NO", "CODE_SIGNING_REQUIRED": "NO"}
    if any(env.get(key) != value for key, value in expected.items()):
        _fail("build phase is restricted to the reviewed unsigned Debug iphoneos build")


def normalize(framework, plistbuddy=PLISTBUDDY, plutil=PLUTIL):
    framework = Path(framework)
    if framework.name != "libshaderc_combined.framework":
        _fail("only the reviewed libshaderc framework is permitted")
    expected_root = Path(os.environ.get("TARGET_BUILD_DIR", "")) / os.environ.get("FRAMEWORKS_FOLDER_PATH", "")
    if not expected_root.is_absolute() or framework.absolute().parent != expected_root.absolute():
        _fail("framework is outside the exact current target Frameworks folder")
    if framework.is_symlink() or not framework.is_dir():
        _fail("framework missing, symlinked, or not a directory")
    info = framework / "Info.plist"
    if info.is_symlink() or not info.is_file():
        _fail("framework Info.plist missing or symlinked")
    try:
        before = plistlib.loads(info.read_bytes())
    except Exception:
        _fail("framework Info.plist is malformed")
    if not isinstance(before, dict):
        _fail("framework Info.plist root is not a dictionary")
    old_id = before.get("CFBundleIdentifier")
    if old_id not in (OLD_ID, NEW_ID):
        _fail("framework identifier is not the exact reviewed old or normalized value")
    executable = before.get("CFBundleExecutable")
    if not isinstance(executable, str) or not executable or Path(executable).name != executable or executable in (".", ".."):
        _fail("framework executable name is unsafe")
    binary = framework / executable
    if binary.is_symlink() or not binary.is_file():
        _fail("framework executable is missing or symlinked")
    binary_digest = hashlib.sha256(binary.read_bytes()).hexdigest()
    mode = stat.S_IMODE(info.stat().st_mode)
    expected = copy.deepcopy(before)
    expected["CFBundleIdentifier"] = NEW_ID
    if old_id == OLD_ID:
        try:
            result = subprocess.run([plistbuddy, "-c", "Set :CFBundleIdentifier " + NEW_ID, str(info)],
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
        except OSError:
            _fail("PlistBuddy could not be executed")
        if result.returncode != 0:
            _fail("PlistBuddy rejected the reviewed framework plist")
    try:
        after = plistlib.loads(info.read_bytes())
    except Exception:
        _fail("framework Info.plist became malformed")
    if after != expected:
        _fail("framework plist changed beyond the single reviewed identifier value")
    if stat.S_IMODE(info.stat().st_mode) != mode:
        _fail("framework plist file mode changed")
    try:
        lint = subprocess.run([plutil, "-lint", str(info)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    except OSError:
        _fail("plutil could not be executed")
    if lint.returncode != 0:
        _fail("normalized framework plist failed plutil validation")
    if hashlib.sha256(binary.read_bytes()).hexdigest() != binary_digest:
        _fail("framework executable bytes changed")
    return {"framework": str(framework), "old_identifier": old_id, "identifier": NEW_ID,
            "plist_mode": mode, "executable_sha256_unchanged": binary_digest}


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if len(argv) != 1:
        print("Usage: normalize_shaderc_bundle_id.py <copied-framework>", file=sys.stderr)
        return 2
    try:
        validate_phase_environment(os.environ)
        normalize(argv[0])
    except ValueError as error:
        print("FRAMEWORK_ID_REJECTED: " + str(error), file=sys.stderr)
        return 1
    print("FRAMEWORK_ID_NORMALIZED " + NEW_ID)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
