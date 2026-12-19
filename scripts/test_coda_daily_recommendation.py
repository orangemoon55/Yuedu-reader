#!/usr/bin/env python3
"""Offline daily-recommendation regression; no app build or network requests.

Run: python3 scripts/test_coda_daily_recommendation.py [--require-swift]
Static checks run everywhere. Without swiftc, execution is explicitly SKIPped;
--require-swift makes that condition a failure for macOS CI. With swiftc, compile
unaltered production functions/response declarations against small test doubles.
This is not an Xcode/manifest check, real transport/auth test, or integration test
of PlatformMusicAPI, Track, or provider-session cancellation.
"""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
API = Path("Packages/CodaMusic/Sources/Coda/Core/API")
FIXTURE = Path(__file__).resolve().parent / "fixtures/coda_daily_recommendation.swift"


def masked_swift(text):
    """Preserve offsets while hiding comments and strings from brace scanning."""
    result = list(text)
    i = 0
    while i < len(text):
        start = i
        if text.startswith("//", i):
            end = text.find("\n", i)
            i = len(text) if end < 0 else end
        elif text.startswith("/*", i):
            depth = 1
            i += 2
            while i < len(text) and depth:
                if text.startswith("/*", i):
                    depth += 1
                    i += 2
                elif text.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            if depth:
                raise ValueError("Unclosed Swift block comment")
        elif text[i] == '"':
            delimiter = '"""' if text.startswith('"""', i) else '"'
            i += len(delimiter)
            while i < len(text):
                if text[i] == "\\":
                    i += 2
                elif text.startswith(delimiter, i):
                    i += len(delimiter)
                    break
                else:
                    i += 1
            else:
                raise ValueError("Unclosed Swift string")
        else:
            i += 1
            continue
        for position in range(start, min(i, len(text))):
            if text[position] != "\n":
                result[position] = " "
    return "".join(result)


def declaration(text, pattern):
    masked = masked_swift(text)
    matches = list(re.finditer(pattern, masked))
    if len(matches) != 1:
        raise ValueError(f"Expected exactly one declaration {pattern!r}; found {len(matches)}")
    start = matches[0].start()
    opening = masked.find("{", matches[0].end())
    if opening < 0:
        raise ValueError(f"Missing body for {pattern!r}")
    depth = 0
    for end in range(opening, len(masked)):
        depth += (masked[end] == "{") - (masked[end] == "}")
        if depth == 0:
            return text[start:end + 1]
    raise ValueError(f"Unclosed body for {pattern!r}")


def production_declarations(root):
    host = (root / API / "NeteaseAPI.swift").read_text(encoding="utf-8")
    discovery = (root / API / "NeteaseHomeDiscovery.swift").read_text(encoding="utf-8")
    owner = declaration(host, r"\benum\s+NeteaseAPI\b")
    extension = declaration(discovery, r"\bextension\s+NeteaseAPI\b")
    daily = declaration(owner, r"\bstatic\s+func\s+dailyRecommendSongs\s*\(")
    top = declaration(extension, r"\bstatic\s+func\s+homeTopSongs\s*\(")
    if re.search(r"\bNeteaseHomeDiscovery\s*\.", masked_swift(host)):
        raise ValueError("Host references nonexistent NeteaseHomeDiscovery type (build 50451176751)")
    if not re.search(r"\bNeteaseAPI\s*\.\s*homeTopSongs\s*\(", masked_swift(daily)):
        raise ValueError("dailyRecommendSongs must call NeteaseAPI.homeTopSongs")
    response = declaration(owner, r"\bstruct\s+RecommendSongsResponse\b")
    top_response = declaration(extension, r"\bstruct\s+HomeTopSongsResponse\b")
    # Keep the actual production bytes; only recreate their owning containers.
    return ("enum NeteaseAPI {\n" + response + "\n" + daily + "\n}\n"
            + "extension NeteaseAPI {\n" + top_response + "\n" + top + "\n}\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="repository root")
    parser.add_argument("--require-swift", action="store_true", help="fail rather than skip without swiftc")
    args = parser.parse_args()
    try:
        extracted = production_declarations(args.root.resolve())
        print("PASS static: production declarations, extension owner, and qualified guest call", flush=True)
        swiftc = shutil.which("swiftc")
        if not swiftc:
            message = "Swift compile/runtime: swiftc not found; static PASS is not runtime coverage"
            print(("FAIL " if args.require_swift else "SKIP ") + message, flush=True)
            return 1 if args.require_swift else 0
        fixture = FIXTURE.read_text(encoding="utf-8")
        marker = "// INSERT_PRODUCTION_DECLARATIONS"
        if fixture.count(marker) != 1:
            raise ValueError("Expected exactly one production insertion marker")
        with tempfile.TemporaryDirectory(prefix="coda-daily-regression-") as directory:
            source = Path(directory) / "Regression.swift"
            binary = Path(directory) / "regression"
            source.write_text(fixture.replace(marker, extracted), encoding="utf-8")
            subprocess.run([swiftc, "-swift-version", "5", "-parse-as-library", str(source),
                            "-o", str(binary)], check=True, timeout=120)
            # A recursive guest fallback must fail/crash/time out, never hang CI.
            subprocess.run([str(binary)], check=True, timeout=15)
        print("PASS Swift: extracted production dailyRecommendSongs + homeTopSongs; offline stubs only")
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"FAIL daily recommendation regression: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
