#!/usr/bin/env python3
"""Offline-safe evidence and input helpers for the UIKit channel-search harness.

This module deliberately knows the expected source/test paths and all three test
methods.  It is also used on macOS CI to seal a result only after xcresulttool's
summary, the literal xcodebuild command, and the complete xcresult agree.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pathlib as P
import plistlib
import re
import subprocess
import sys
import tempfile
from typing import Any

from run_readcc61_validation import scrub
import channel_search_native_project as harness

PROJECT_NAME = harness.PROJECT_NAME
MODULE_NAME = harness.MODULE_NAME
TEST_TARGET = harness.TEST_TARGET
FIELD_REL = harness.FIELD_REL
TEST_REL = harness.TEST_REL
MANIFEST_REL = "COMBINED_SOURCE_MANIFEST.json"
EXPECTED_TESTS = (
    "testParentRedrawKeepsSameEditorAndDoesNotEndEditing",
    "testMarkedDraftSurvivesModelRedrawAndCommitsOnce",
    "testNativeClearKeepsResponderAndDoneEndsIt",
)
OUT_DIR_REL = "trollstore-output/channel-search-native"
LOG_NAME = "channel-search-native.log"
SUMMARY_NAME = "channel-search-native-summary.json"
RESULT_NAME = "channel-search-native.xcresult"
INPUTS_NAME = "channel-search-native-inputs.json"
METADATA_NAME = "channel-search-native-metadata.json"
EVIDENCE_NAME = "channel-search-native-evidence.json"
HARNESS_NAME = "channel-search-native-harness.json"


def need(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def sha256(path: P.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def regular(root: P.Path, relative: str) -> P.Path:
    path = root / relative
    need(path.is_file() and not path.is_symlink(), f"required input is not a regular file: {relative}")
    return path


def file_record(root: P.Path, relative: str) -> dict[str, Any]:
    path = regular(root, relative)
    return {"path": relative, "bytes": path.stat().st_size, "sha256": sha256(path)}


def input_snapshot(root: P.Path) -> dict[str, Any]:
    """Bind the exact real sources, generator, runner and generated host project."""
    return {
        "schema": 2,
        "harness_kind": harness.HARNESS_KIND,
        "project_name": PROJECT_NAME,
        "module_name": MODULE_NAME,
        "test_target": TEST_TARGET,
        "expected_tests": list(EXPECTED_TESTS),
        "product_field": file_record(root, FIELD_REL),
        "editing_test": file_record(root, TEST_REL),
        "host_source": file_record(root, harness.HOST_REL),
        "project_generator": file_record(root, harness.GENERATOR_REL),
        "runner": file_record(root, "scripts/test_channel_search_native.sh"),
        "evidence_helper": file_record(root, "scripts/channel_search_native_evidence.py"),
        "generated_harness": harness.receipt(harness.expected_files(root)),
        "manifest": file_record(root, MANIFEST_REL),
    }


def native_command_environment() -> dict[str, str]:
    """This dependency-free UIKit host does not need CI/service credentials."""
    allowed = {"PATH", "HOME", "TMPDIR", "USER", "LOGNAME", "SHELL", "LANG", "TERM",
               "DEVELOPER_DIR", "TOOLCHAINS", "__CF_USER_TEXT_ENCODING"}
    return {key: value for key, value in os.environ.items()
            if key in allowed or key.startswith("LC_")}


def run_logged_xcodebuild(command: list[str], log_path: P.Path) -> int:
    """Keep raw compiler output anonymous/private; publish only scrubbed output."""
    need(command[:2] == ["xcodebuild", "test"], "only the native xcodebuild test command is allowed")
    need(not log_path.exists() and not log_path.is_symlink(), "refusing to replace native log")
    log_path.parent.mkdir(parents=True, exist_ok=True)
    status = 1
    with tempfile.TemporaryFile(mode="w+b") as raw:
        try:
            completed = subprocess.run(command, stdout=raw, stderr=subprocess.STDOUT,
                                       env=native_command_environment(), timeout=600)
            status = completed.returncode
        except (OSError, subprocess.TimeoutExpired) as error:
            raw.write(("\nXCODEBUILD_LOGGED_ERROR: " + str(error) + "\n").encode("utf-8"))
        finally:
            raw.seek(0)
            sanitized = scrub(raw.read().decode("utf-8", errors="replace"))
            with log_path.open("x", encoding="utf-8") as public:
                public.write(sanitized)
    return status


def _scheme_lists(value: Any) -> list[list[str]]:
    found: list[list[str]] = []
    if isinstance(value, dict):
        for key, child in value.items():
            if key == "schemes" and isinstance(child, list) and all(isinstance(x, str) for x in child):
                found.append(child)
            found.extend(_scheme_lists(child))
    elif isinstance(value, list):
        for child in value:
            found.extend(_scheme_lists(child))
    return found


def choose_scheme(payload: dict[str, Any]) -> str:
    """Require the exact shared app-hosted project scheme; reject SwiftPM schemes."""
    project = payload.get("project")
    need(isinstance(project, dict) and project.get("name") == PROJECT_NAME,
         "xcodebuild -list JSON is not the generated hosted project")
    schemes = project.get("schemes")
    need(isinstance(schemes, list) and PROJECT_NAME in schemes,
         "generated app-hosted scheme not found in xcodebuild -list JSON")
    return PROJECT_NAME


def validate_host_metadata(metadata: dict[str, Any]) -> None:
    need(metadata.get("schema") == 2 and metadata.get("harness_kind") == harness.HARNESS_KIND,
         "unhosted or legacy native metadata rejected")
    for key, expected in {
        "project_name": PROJECT_NAME, "project_file": harness.PROJECT_FILE,
        "module_name": MODULE_NAME, "test_target": TEST_TARGET,
        "scheme": PROJECT_NAME, "host_target": harness.HOST_NAME,
        "host_bundle_id": harness.HOST_ID, "test_host": harness.TEST_HOST,
        "bundle_loader": "$(TEST_HOST)", "expected_tests": list(EXPECTED_TESTS),
        "simulator_created": False,
    }.items():
        need(metadata.get(key) == expected, "hosted run metadata mismatch: " + key)


def _runtime_key(runtime: str) -> tuple[int, int, str]:
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    return (int(match.group(1)), int(match.group(2)), runtime) if match else (-1, -1, runtime)


def choose_device(payload: dict[str, Any]) -> dict[str, Any]:
    """Choose an already-installed available iPhone; never create or erase one."""
    devices = payload.get("devices")
    need(isinstance(devices, dict), "simctl device JSON has no devices object")
    candidates: list[dict[str, Any]] = []
    for runtime, entries in devices.items():
        if "iOS-" not in str(runtime) or not isinstance(entries, list):
            continue
        for device in entries:
            if not isinstance(device, dict):
                continue
            if device.get("isAvailable") is True and str(device.get("name", "")).startswith("iPhone"):
                udid = str(device.get("udid", ""))
                if re.fullmatch(r"[0-9A-Fa-f-]{36}", udid):
                    candidates.append({
                        "runtime": runtime,
                        "name": device["name"],
                        "udid": udid,
                        "state": device.get("state", "Shutdown"),
                        "created_by_harness": False,
                    })
    need(candidates, "no available iPhone iOS Simulator: native tests NOT RUN")
    candidates.sort(key=lambda item: (_runtime_key(str(item["runtime"])), str(item["name"]), str(item["udid"])), reverse=True)
    return candidates[0]


def load_json(path: P.Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json_new(path: P.Path, value: Any) -> None:
    need(not path.exists(), f"refusing to replace existing artifact: {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2, sort_keys=True)
        stream.write("\n")


def _summary_int(summary: dict[str, Any], *keys: str, default: int | None = None) -> int:
    for key in keys:
        if key in summary:
            value = summary[key]
            need(type(value) is int, f"xcresult summary field {key} is not an integer")
            return value
    need(default is not None, f"xcresult summary field missing: {'/'.join(keys)}")
    return default


def summary_counts(summary: dict[str, Any]) -> dict[str, int]:
    """Parse xcresulttool's standard result summary and bind it to exactly 3."""
    total = _summary_int(summary, "totalTestCount", "testsCount")
    passed = _summary_int(summary, "passedTests", "testsPassed")
    failed = _summary_int(summary, "failedTests", "testsFailed")
    skipped = _summary_int(summary, "skippedTests", "testsSkipped")
    expected_failures = _summary_int(summary, "expectedFailures", default=0)
    need(total == len(EXPECTED_TESTS), f"native test count must be exactly {len(EXPECTED_TESTS)}, got {total}")
    need(passed == total and failed == 0 and skipped == 0 and expected_failures == 0,
         "native tests are empty, failed, skipped, or expected-failing")
    return {"expected_tests": len(EXPECTED_TESTS), "executed_tests": total, "passed": passed,
            "failures": failed, "skipped": skipped, "expected_failures": expected_failures}


def command_and_log_checks(log_path: P.Path, metadata: dict[str, Any]) -> str:
    validate_host_metadata(metadata)
    text = log_path.read_text(encoding="utf-8", errors="replace")
    need(harness.HOST_MARKER in text, "actual UIApplication launch marker missing")
    need("UIApp is nil" not in text, "UIKit reports missing UIApplicationMain")
    lines = text.splitlines()
    invocations: list[str] = []
    for index, line in enumerate(lines[:-1]):
        if line.strip() == "Command line invocation:":
            candidate = lines[index + 1].strip()
            if re.search(r"\bxcodebuild\s+test\b", candidate):
                invocations.append(candidate)
    need(len(invocations) == 1, "literal native xcodebuild test command missing or ambiguous")
    command = invocations[0]
    scheme = str(metadata.get("scheme", ""))
    device = str(metadata.get("device_udid", ""))
    arch = str(metadata.get("simulator_arch", ""))
    need(f"-scheme {scheme}" in command, "xcodebuild command does not use discovered hosted scheme")
    need(f"-project {harness.PROJECT_FILE}" in command, "xcodebuild command does not select the hosted project")
    need("-parallel-testing-enabled NO" in command, "hosted XCTest must run serially")
    need(not re.search(r"\b(?:TEST_HOST|BUNDLE_LOADER)\s*=", command), "test host settings may not be overridden")
    need("platform=iOS Simulator" in command and f"id={device}" in command, "xcodebuild command is not the selected iPhone simulator")
    need("-sdk iphonesimulator" in command, "xcodebuild command does not select the iOS Simulator SDK")
    need(f"ARCHS={arch}" in command and "ONLY_ACTIVE_ARCH=YES" in command, "simulator architecture is not explicit")
    need("CODE_SIGNING_ALLOWED=NO" in command and "CODE_SIGNING_REQUIRED=NO" in command, "unsigned test settings missing")
    for method in EXPECTED_TESTS:
        token = f"-only-testing:{TEST_TARGET}/{TEST_TARGET}/{method}"
        need(token in command, f"expected test selection missing: {method}")
        passed_line = any(method in line and re.search(r"\bpassed\b", line, re.I) for line in lines)
        need(passed_line, f"xcodebuild log has no passed XCTest case line for {method}")
    need("** TEST SUCCEEDED **" in text and "** TEST FAILED **" not in text, "native success marker absent or failure marker present")
    need(not any(re.search(r"\b(?:Test Case|Test Suite)\b.*\bskipped\b", line, re.I) for line in lines),
         "skipped XCTest appears in native log")
    literal = re.findall(r"Executed\s+(\d+)\s+tests?,\s+with\s+(\d+)\s+failures?", text, re.I)
    need(literal and int(literal[-1][0]) == len(EXPECTED_TESTS) and int(literal[-1][1]) == 0,
         "literal XCTest count is not exactly three with zero failures")
    return command


def xcresult_inventory(bundle: P.Path) -> dict[str, dict[str, Any]]:
    need(bundle.is_dir() and not bundle.is_symlink() and bundle.name == RESULT_NAME, "complete xcresult bundle missing")
    info = bundle / "Info.plist"
    need(info.is_file() and not info.is_symlink(), "xcresult Info.plist missing")
    try:
        need(isinstance(plistlib.loads(info.read_bytes()), dict), "xcresult Info.plist invalid")
    except (plistlib.InvalidFileException, ValueError) as exc:
        raise ValueError(f"xcresult Info.plist invalid: {exc}") from exc
    records: dict[str, dict[str, Any]] = {}
    for path in sorted(bundle.rglob("*")):
        need(not path.is_symlink(), f"xcresult symlink forbidden: {path.relative_to(bundle)}")
        if path.is_file():
            relative = path.relative_to(bundle).as_posix()
            records[relative] = {"sha256": sha256(path), "bytes": path.stat().st_size}
    need(1 < len(records) <= 50000 and any(name.startswith("Data/") for name in records),
         "xcresult data store missing or unbounded")
    return records


def _git_head(root: P.Path) -> str:
    result = subprocess.run(["git", "rev-parse", "HEAD"], cwd=root, check=True, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return result.stdout.strip()


def build_evidence(root: P.Path) -> dict[str, Any]:
    out = root / OUT_DIR_REL
    inputs_path = out / INPUTS_NAME
    metadata_path = out / METADATA_NAME
    log_path = out / LOG_NAME
    summary_path = out / SUMMARY_NAME
    result_path = out / RESULT_NAME
    saved_inputs = load_json(inputs_path)
    current_inputs = input_snapshot(root)
    need(saved_inputs == current_inputs, "source, test, or manifest input hash changed during native run")
    metadata = load_json(metadata_path)
    validate_host_metadata(metadata)
    generated = load_json(out / HARNESS_NAME)
    need(generated == current_inputs["generated_harness"],
         "actual generated project/host/field/test inventory differs from current exact harness")
    need(choose_scheme(load_json(out / "channel-search-native-schemes.json")) == metadata["scheme"],
         "hosted scheme inventory does not match metadata")
    counts = summary_counts(load_json(summary_path))
    actual_command = command_and_log_checks(log_path, metadata)
    run_id_text = os.environ.get("GITHUB_RUN_ID", "")
    attempt_text = os.environ.get("GITHUB_RUN_ATTEMPT", "")
    head = os.environ.get("GITHUB_SHA", "").lower()
    need(run_id_text.isdigit() and int(run_id_text) > 0 and attempt_text.isdigit() and int(attempt_text) > 0,
         "CI run identity is missing or invalid")
    need(re.fullmatch(r"[0-9a-f]{40}", head or "") is not None, "GITHUB_SHA is not a full commit SHA")
    need(_git_head(root) == head, "GITHUB_SHA does not match checked-out HEAD")
    manifest_sha = current_inputs["manifest"]["sha256"]
    records = xcresult_inventory(result_path)
    return {
        "schema": 2,
        "kind": "REAL_XCODEBUILD_XCTEST_CHANNEL_SEARCH_EVIDENCE",
        "acceptance": "PASS",
        "run_id": int(run_id_text),
        "run_attempt": int(attempt_text),
        "head_sha": head,
        "manifest_sha256": manifest_sha,
        "harness": {"name": PROJECT_NAME, "kind": harness.HARNESS_KIND,
                    "module": MODULE_NAME, "test_target": TEST_TARGET, "host": harness.HOST_NAME},
        "generated_harness_sha256": sha256(out / HARNESS_NAME),
        "metadata": metadata,
        "inputs": current_inputs,
        "test_methods": list(EXPECTED_TESTS),
        "counts": counts,
        "actual_command": actual_command,
        "log_sha256": sha256(log_path),
        "summary_sha256": sha256(summary_path),
        "xcresult_path": RESULT_NAME,
        "xcresult_files": records,
    }


def seal(root: P.Path) -> None:
    need(os.environ.get("GITHUB_ACTIONS") == "true" and sys.platform == "darwin",
         "native evidence sealing requires macOS GitHub Actions")
    evidence = build_evidence(root)
    write_json_new(root / OUT_DIR_REL / EVIDENCE_NAME, evidence)
    print(json.dumps({"native_evidence": "SEALED", "counts": evidence["counts"],
                      "xcresult_files": len(evidence["xcresult_files"])}, sort_keys=True))


def verify(root: P.Path) -> None:
    need(os.environ.get("GITHUB_ACTIONS") == "true" and sys.platform == "darwin",
         "native evidence verification requires macOS GitHub Actions")
    out = root / OUT_DIR_REL
    saved = load_json(out / EVIDENCE_NAME)
    actual = build_evidence(root)
    need(saved == actual, "sealed native evidence identity/hash/xcresult inventory mismatch")
    print(json.dumps({"native_evidence": "VERIFIED", "counts": actual["counts"],
                      "xcresult_files": len(actual["xcresult_files"])}, sort_keys=True))


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)

    logged = sub.add_parser("run-logged")
    logged.add_argument("--output", required=True, type=P.Path)
    logged.add_argument("argv", nargs=argparse.REMAINDER)

    inputs = sub.add_parser("inputs")
    inputs.add_argument("--root", required=True, type=P.Path)
    inputs.add_argument("--output", required=True, type=P.Path)

    schemes = sub.add_parser("select-scheme")
    schemes.add_argument("--json", required=True, type=P.Path)

    devices = sub.add_parser("select-device")
    devices.add_argument("--json", required=True, type=P.Path)
    devices.add_argument("--output", required=True, type=P.Path)

    metadata = sub.add_parser("metadata")
    metadata.add_argument("--output", required=True, type=P.Path)
    metadata.add_argument("--scheme", required=True)
    metadata.add_argument("--device-udid", required=True)
    metadata.add_argument("--device-name", required=True)
    metadata.add_argument("--runtime", required=True)
    metadata.add_argument("--sdk-path", required=True)
    metadata.add_argument("--sdk-version", required=True)
    metadata.add_argument("--arch", required=True)

    for name in ("seal", "verify"):
        item = sub.add_parser(name)
        item.add_argument("--root", required=True, type=P.Path)

    args = parser.parse_args()
    if args.command == "run-logged":
        command = args.argv[1:] if args.argv[:1] == ["--"] else args.argv
        raise SystemExit(run_logged_xcodebuild(command, args.output))
    elif args.command == "inputs":
        write_json_new(args.output, input_snapshot(args.root.resolve()))
    elif args.command == "select-scheme":
        print(choose_scheme(load_json(args.json)))
    elif args.command == "select-device":
        write_json_new(args.output, choose_device(load_json(args.json)))
    elif args.command == "metadata":
        write_json_new(args.output, {
            "schema": 2, "project_name": PROJECT_NAME, "module_name": MODULE_NAME,
            "harness_kind": harness.HARNESS_KIND, "project_file": harness.PROJECT_FILE,
            "host_target": harness.HOST_NAME, "host_bundle_id": harness.HOST_ID,
            "test_host": harness.TEST_HOST, "bundle_loader": "$(TEST_HOST)",
            "test_target": TEST_TARGET, "scheme": args.scheme, "device_udid": args.device_udid,
            "device_name": args.device_name, "runtime": args.runtime,
            "sdk_path": args.sdk_path, "sdk_version": args.sdk_version,
            "simulator_arch": args.arch, "simulator_created": False,
            "expected_tests": list(EXPECTED_TESTS),
        })
    elif args.command == "seal":
        seal(args.root.resolve())
    elif args.command == "verify":
        verify(args.root.resolve())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.SubprocessError, json.JSONDecodeError) as exc:
        print(f"CHANNEL_SEARCH_NATIVE_REJECTED: {exc}", file=sys.stderr)
        raise SystemExit(1)
