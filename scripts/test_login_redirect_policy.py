#!/usr/bin/env python3
"""Offline Foundation policy regression: real Swift on macOS, bounded model elsewhere."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import urlsplit

# Verified upstream STV/Music/MusicLoginViews.swift:11, commit
# 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5 (parent SOURCE_FINDING.json).
EXPECTED_ALLOWED_SCHEMES = ("http", "https", "about", "data", "blob", "javascript")
EXPECTED_BLOCKED_HOSTS = frozenset((
    "a.app.qq.com", "apps.apple.com", "itunes.apple.com", "android.myapp.com",
    "sj.qq.com", "durl.kugou.com", "dl.kugou.com", "down.kugou.com",
    "download.kugou.com", "t.kugou.com", "m.kugou.com", "lf-luna.douyin.com",
    "d.douyin.com", "v.douyin.com", "zlink.fqnovel.com",
))
EXPECTED_BLOCKED_PATH_FRAGMENTS = (
    "/m/applink", "/applink", "/openapp", "/appdownload", "/download/app",
    "/download_app", "/luna/download", "/qishui/download", "/store/app",
    "/m/down", "/r/redirect", "/client/download", "openinapp",
)
POLICY_RELATIVE = Path(
    "Packages/IDJNativeUI/Sources/IDJNativeUI/Adapters/"
    "IDJPluginLoginRedirectPolicy.swift"
)
CANONICAL_BODY = '''
    guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return false }
    if !allowedSchemes.contains(scheme) { return true }
    guard scheme == "http" || scheme == "https" else { return false }
    let host = (url.host ?? "").lowercased()
    if blockedHosts.contains(host) { return true }
    let lowerAbs = url.absoluteString.lowercased()
    if blockedPathFragments.contains(where: { lowerAbs.contains($0) }) { return true }
    return false
'''
SWIFT_MAIN = '''import Foundation

struct InvalidFixtureURL: Error { let value: String }
do {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let strings = try JSONDecoder().decode([String].self, from: input)
    let results = try strings.map { raw -> Bool? in
        guard let url = URL(string: raw) else {
            // Some Foundation versions reject only the empty input fixture.
            // Do not call or change the production policy for a non-URL.
            if raw.isEmpty { return nil }
            throw InvalidFixtureURL(value: raw)
        }
        return IDJPluginLoginRedirectPolicy.shouldBlock(url: url)
    }
    let output = try JSONEncoder().encode(results)
    FileHandle.standardOutput.write(output)
    FileHandle.standardOutput.write(Data([10]))
} catch {
    FileHandle.standardError.write(Data("fixture error: \\(error)\\n".utf8))
    exit(2)
}
'''

# This is a narrow lexer/contract checker, NOT a Swift interpreter. Strings are
# preserved as tokens; comments/formatting alone cannot change the contract.
_COMMENT_OR_STRING = re.compile(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/')
_TOKEN = re.compile(r'"(?:\\.|[^"\\])*"|[A-Za-z_][A-Za-z_0-9]*|[0-9]+|\S')


def without_comments(text):
    return _COMMENT_OR_STRING.sub(
        lambda m: " " if m.group().startswith(("//", "/*")) else m.group(), text
    )


def tokens(text):
    return _TOKEN.findall(without_comments(text))


def declaration_pattern(name, swift_type):
    return (r'\bprivate\s+static\s+let\s+' + re.escape(name)
            + r'\s*:\s*' + swift_type + r'\s*=\s*\[([^\]]*)\]')


def literal_collection(clean_source, name, swift_type):
    """Parse only a literal Set<String>/[String]; reject escapes/expressions."""
    pattern = declaration_pattern(name, swift_type)
    matches = list(re.finditer(pattern, clean_source))
    if len(matches) != 1:
        raise AssertionError(
            "fail_closed: %s requires exactly one literal declaration; found %d"
            % (name, len(matches))
        )
    body = matches[0].group(1).strip()
    values = []
    while body:
        match = re.match(r'"([^"\\\r\n]*)"\s*', body)
        if match is None:
            raise AssertionError("fail_closed: unsupported Swift literal in " + name)
        value = match.group(1)
        if not value or not value.isascii() or not value.isprintable():
            raise AssertionError("fail_closed: non-plain ASCII value in " + name)
        values.append(value)
        body = body[match.end():]
        if not body:
            break
        if not body.startswith(","):
            raise AssertionError("fail_closed: nonliteral expression in " + name)
        body = body[1:].strip()  # A single trailing comma is valid Swift.
    if not values or len(values) != len(set(values)):
        raise AssertionError("fail_closed: empty/duplicate literals in " + name)
    return tuple(values)


def should_block_body(source):
    parts = tokens(source)
    signature = tokens("static func shouldBlock(url: URL) -> Bool {")
    starts = [i for i in range(len(parts) - len(signature) + 1)
              if parts[i:i + len(signature)] == signature]
    if len(starts) != 1:
        raise AssertionError("fail_closed: shouldBlock signature absent/ambiguous")
    start = starts[0] + len(signature)
    depth = 1
    for end in range(start, len(parts)):
        if parts[end] == "{":
            depth += 1
        elif parts[end] == "}":
            depth -= 1
        if depth == 0:
            return parts[start:end]
    raise AssertionError("fail_closed: unterminated shouldBlock body")


def verified_contract(source):
    clean = without_comments(source)
    # Read every collection even if provenance is not yet bound. A missing
    # allowedSchemes must NEVER turn a source-derived model into a green result.
    allowed = literal_collection(clean, "allowedSchemes", r'Set\s*<\s*String\s*>')
    hosts = literal_collection(clean, "blockedHosts", r'Set\s*<\s*String\s*>')
    fragments = literal_collection(clean, "blockedPathFragments", r'\[\s*String\s*\]')
    if EXPECTED_ALLOWED_SCHEMES is None:
        raise AssertionError(
            "fail_closed: EXPECTED_ALLOWED_SCHEMES is None; parent must bind "
            "verified provenance, not the current/broken policy or a guess"
        )
    if not isinstance(EXPECTED_ALLOWED_SCHEMES, (tuple, list, set, frozenset)):
        raise AssertionError("expected whitelist must be an explicit string collection")
    expected = frozenset(EXPECTED_ALLOWED_SCHEMES)
    if len(expected) != len(EXPECTED_ALLOWED_SCHEMES) or not expected:
        raise AssertionError("expected whitelist is empty or contains duplicates")
    if any(not isinstance(s, str) or not re.fullmatch(r'[a-z][a-z0-9+.-]*', s)
           for s in expected):
        raise AssertionError("expected whitelist must contain lowercase URL schemes")
    if not {"http", "https"} <= expected:
        raise AssertionError("verified whitelist must include http and https")
    if not expected - {"http", "https"}:
        raise AssertionError("no verified non-web scheme: requested branch cannot be covered")
    if frozenset(allowed) != expected:
        raise AssertionError("allowedSchemes differs from verified original: %r != %r"
                             % (sorted(allowed), sorted(expected)))
    if len(hosts) != 15 or frozenset(hosts) != EXPECTED_BLOCKED_HOSTS:
        raise AssertionError("blockedHosts must be the exact original 15 literals")
    if fragments != EXPECTED_BLOCKED_PATH_FRAGMENTS or len(fragments) != 13:
        raise AssertionError("blockedPathFragments must be the exact original 13 literals")
    if should_block_body(source) != tokens(CANONICAL_BODY):
        raise AssertionError("shouldBlock body differs from normalized canonical contract")
    skeleton = clean
    for name, swift_type in (("allowedSchemes", r'Set\s*<\s*String\s*>'),
                             ("blockedHosts", r'Set\s*<\s*String\s*>'),
                             ("blockedPathFragments", r'\[\s*String\s*\]')):
        skeleton = re.sub(declaration_pattern(name, swift_type), "", skeleton)
    canonical_file = ("import Foundation enum IDJPluginLoginRedirectPolicy { "
                      "static func shouldBlock(url: URL) -> Bool { "
                      + CANONICAL_BODY + " } }")
    if tokens(skeleton) != tokens(canonical_file):
        raise AssertionError("fail_closed: unsupported extra code/conditional compilation")
    return frozenset(allowed), frozenset(hosts), fragments


def input_vectors():
    """Deterministic ASCII-only inputs, generated from PINNED expectations, not source."""
    if EXPECTED_ALLOWED_SCHEMES is None:
        raise AssertionError("fail_closed: verified whitelist must be bound before vectors")
    cases = []

    def add(label, url, blocked):
        cases.append((label, url, blocked))

    for raw in ("", "relative/path", "/OPENAPP", "//APPS.APPLE.COM/openapp",
                "?next=/openapp", "#openinapp"):
        add("no-scheme:" + raw, raw, False)
    for scheme in ("http", "https", "HTTP", "hTtPs"):
        for raw in ("example.invalid/", "example.invalid/login?code=offline#ok",
                    "example.invalid/app", "example.invalid/download",
                    "example.invalid/open-app"):
            add("ordinary-web", scheme + "://" + raw, False)
    for host in sorted(EXPECTED_BLOCKED_HOSTS):
        for scheme in ("http", "https"):
            for spelling in (host, host.upper()):
                add("exact-blocked-host", scheme + "://" + spelling + ":443/login", True)
        add("host-not-suffix-match", "https://" + host + ".example.invalid/", False)
        add("subdomain-not-exact-match", "https://sub." + host + "/", False)
        add("userinfo-is-not-host", "https://" + host + "@example.invalid/", False)
    for fragment in EXPECTED_BLOCKED_PATH_FRAGMENTS:
        for scheme in ("http", "https"):
            add("blocked-path", scheme + "://example.invalid" + (
                fragment if fragment.startswith("/") else "/" + fragment), True)
            add("uppercase-blocked-path", scheme + "://example.invalid" + (
                fragment.upper() if fragment.startswith("/") else "/" + fragment.upper()), True)
        add("embedded-path-substring", "https://example.invalid/prefix" + fragment + "suffix", True)
        add("query-absoluteString-substring", "https://example.invalid/?next=" + fragment.upper(), True)
        add("fragment-absoluteString-substring", "https://example.invalid/#" + fragment, True)
    add("prefix-is-still-substring", "https://example.invalid/m/downstream", True)
    for scheme in sorted(EXPECTED_ALLOWED_SCHEMES):
        if scheme in ("http", "https"):
            continue
        for spelling in (scheme, scheme.upper()):
            add("allowed-non-web-host-path-bypass",
                spelling + "://APPS.APPLE.COM/OPENAPP?next=/download/app", False)
            add("allowed-non-web-opaque", spelling + ":openinapp", False)
    # Select by exclusion; do NOT assume any familiar app scheme is disallowed.
    disallowed = [s for s in ("readcc-regression-denied", "javascript", "data", "file",
                              "ftp", "tel", "unknown-login-app")
                  if s not in EXPECTED_ALLOWED_SCHEMES]
    if not disallowed:
        raise AssertionError("fail_closed: no disallowed scheme vector")
    for scheme in disallowed:
        add("unlisted-scheme", scheme + "://example.invalid/login", True)
        add("uppercase-unlisted-scheme", scheme.upper() + "://APPS.APPLE.COM/OPENAPP", True)
    return cases


def bounded_python_model(raw, contract):
    """Source-derived model for ONLY our ASCII vectors; not Foundation URL parity."""
    allowed, hosts, fragments = contract
    if not raw.isascii():
        raise AssertionError("model deliberately excludes non-ASCII URLs")
    url = urlsplit(raw)
    scheme = url.scheme.lower()
    if not scheme:
        return False
    if scheme not in allowed:
        return True
    if scheme not in ("http", "https"):
        return False
    if (url.hostname or "").lower() in hosts:
        return True
    return any(part in raw.lower() for part in fragments)


def run_checked(command, **kwargs):
    try:
        result = subprocess.run(command, capture_output=True, text=True,
                                check=False, timeout=120, **kwargs)
    except (OSError, subprocess.TimeoutExpired) as error:
        raise AssertionError("required command failed: %r: %s" % (command, error)) from error
    if result.returncode != 0:
        raise AssertionError("required command failed (%d): %r\nstdout:\n%s\nstderr:\n%s"
                             % (result.returncode, command, result.stdout, result.stderr))
    return result


class LoginRedirectPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.native = platform.system() == "Darwin"
        print("REAL_SWIFT_POLICY_REQUIRED" if cls.native
              else "NON_NATIVE_SOURCE_AND_MODEL_ONLY platform=" + platform.system(),
              flush=True)
        root_override = os.environ.get("READCC_LOGIN_POLICY_ROOT")
        if root_override is not None:
            root = Path(root_override)
            if not root.is_absolute() or not root.is_dir():
                raise AssertionError("READCC_LOGIN_POLICY_ROOT must be an existing absolute source root")
        else:
            root = Path(__file__).resolve().parents[1]
        cls.policy = (root / POLICY_RELATIVE).resolve(strict=True)
        cls.source = cls.policy.read_text(encoding="utf-8")
        cls.source_sha256 = hashlib.sha256(cls.policy.read_bytes()).hexdigest()
        print("policy_file=%s sha256=%s" % (cls.policy, cls.source_sha256), flush=True)

    def assert_unchanged(self):
        self.assertEqual(hashlib.sha256(self.policy.read_bytes()).hexdigest(),
                         self.source_sha256, "policy changed during regression run")

    def test_01_exact_source_contract(self):
        contract = verified_contract(self.source)
        self.assertEqual(len(contract[1]), 15)
        self.assertEqual(len(contract[2]), 13)
        self.assert_unchanged()
        print("SOURCE_CONTRACT_PASS hosts=15 path_fragments=13 allowed_schemes=%d"
              % len(contract[0]), flush=True)

    def test_02_policy_vectors(self):
        if not self.native:
            contract = verified_contract(self.source)  # No model success on broken source.
            cases = input_vectors()
            for label, raw, expected in cases:
                with self.subTest(label=label, url=raw):
                    self.assertIs(bounded_python_model(raw, contract), expected)
            self.assert_unchanged()
            print("NON_NATIVE_SOURCE_AND_MODEL_ONLY vectors=%d; NOT_SWIFT_EXECUTED"
                  % len(cases), flush=True)
            return
        # Compile the EXACT production file, never a patched/generated policy.
        # Do this before contract validation so the broken baseline also exposes
        # Swift's real 'cannot find allowedSchemes' diagnostic when run on macOS.
        tool = run_checked(["xcrun", "--sdk", "macosx", "--find", "swiftc"]).stdout.strip()
        if not tool or not Path(tool).is_absolute() or not Path(tool).is_file():
            self.fail("xcrun --sdk macosx --find swiftc did not return an existing absolute executable")
        sdk = run_checked(["xcrun", "--sdk", "macosx", "--show-sdk-path"]).stdout.strip()
        if not sdk or not Path(sdk).is_absolute() or not Path(sdk).is_dir():
            self.fail("xcrun --sdk macosx --show-sdk-path did not return an existing absolute SDK")
        target_info = json.loads(run_checked([tool, "-print-target-info", "-sdk", sdk]).stdout)
        target = target_info.get("target", {}).get("triple")
        if not isinstance(target, str) or re.fullmatch(
                r"(?:arm64|x86_64)-apple-macosx[0-9]+(?:\.[0-9]+){0,2}", target) is None:
            self.fail("selected Swift compiler did not report a supported macOS host target")
        with tempfile.TemporaryDirectory(prefix="readcc-login-policy-") as temp:
            main = Path(temp) / "main.swift"
            fixture = Path(temp) / "fixture"
            main.write_text(SWIFT_MAIN, encoding="utf-8")
            run_checked([tool, "-sdk", sdk, "-target", target,
                         str(self.policy), str(main), "-o", str(fixture)])
            self.assert_unchanged()
            verified_contract(self.source)
            cases = input_vectors()
            payload = json.dumps([raw for _, raw, _ in cases], ensure_ascii=True)
            completed = run_checked([str(fixture)], input=payload)
            if completed.stderr:
                self.fail("fixture unexpectedly wrote stderr: " + completed.stderr)
            try:
                actual = json.loads(completed.stdout)
            except (ValueError, TypeError) as error:
                self.fail("fixture stdout is not a JSON array: %s; %r"
                          % (error, completed.stdout))
            self.assertIs(type(actual), list, "fixture must emit JSON array")
            self.assertEqual(len(actual), len(cases), "fixture result count mismatch")
            invalid_empty = 0
            for (label, raw, expected), result in zip(cases, actual):
                with self.subTest(label=label, url=raw):
                    if result is None:
                        self.assertEqual(raw, "", "only the empty fixture may be an invalid URL")
                        self.assertEqual(label, "no-scheme:")
                        self.assertIs(expected, False)
                        invalid_empty += 1
                    else:
                        self.assertIs(type(result), bool, "fixture must emit actual JSON booleans")
                        self.assertIs(result, expected)
            self.assertLessEqual(invalid_empty, 1)
            self.assert_unchanged()
            if all((result is None and raw == "" and label == "no-scheme:" and expected is False)
                   or (type(result) is bool and result is expected)
                   for (label, raw, expected), result in zip(cases, actual)):
                print("REAL_SWIFT_POLICY_COMPILE_AND_VECTORS_PASS vectors=%d compile_count=1 "
                      "policy_executed=%d invalid_empty=%d"
                      % (len(cases), len(cases) - invalid_empty, invalid_empty), flush=True)


def main():
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--root", help="absolute source root; same role as READCC_LOGIN_POLICY_ROOT")
    parser.add_argument("--transaction-probe", action="store_true",
                        help="read-only identical test suite; emit a machine-readable stdout result")
    args, unittest_args = parser.parse_known_args()
    if args.root is not None:
        prior = os.environ.get("READCC_LOGIN_POLICY_ROOT")
        if prior is not None and Path(prior).resolve() != Path(args.root).resolve():
            parser.error("--root and READCC_LOGIN_POLICY_ROOT disagree")
        os.environ["READCC_LOGIN_POLICY_ROOT"] = args.root
    if not args.transaction_probe:
        unittest.main(argv=[sys.argv[0]] + unittest_args, verbosity=2)
        return
    if unittest_args not in ([], ["-v"]):
        parser.error("--transaction-probe accepts only --root and optional -v")
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(LoginRedirectPolicyTests)
    result = unittest.TextTestRunner(stream=sys.stdout, verbosity=2).run(suite)
    vector_count = None
    vector_sha = None
    if EXPECTED_ALLOWED_SCHEMES is not None:
        cases = input_vectors()
        vector_count = len(cases)
        vector_sha = hashlib.sha256(json.dumps(cases, ensure_ascii=True).encode()).hexdigest()
    print("TRANSACTION_PROBE " + json.dumps({
        "read_only": True,
        "status": "PASS" if result.wasSuccessful() else "FAIL",
        "mode": "REAL_SWIFT" if platform.system() == "Darwin" else "NON_NATIVE_SOURCE_AND_MODEL_ONLY",
        "tests_run": result.testsRun, "failures": len(result.failures),
        "errors": len(result.errors), "skips": len(result.skipped),
        "vectors": vector_count, "vectors_sha256": vector_sha,
        "policy_file": str(getattr(LoginRedirectPolicyTests, "policy", "")),
        "policy_sha256": getattr(LoginRedirectPolicyTests, "source_sha256", None),
    }, sort_keys=True), flush=True)
    sys.exit(0 if result.wasSuccessful() else 1)


if __name__ == "__main__":
    main()
