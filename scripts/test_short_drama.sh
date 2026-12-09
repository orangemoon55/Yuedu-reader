#!/usr/bin/env bash
# Native package tests use a public synthetic fixture, never user subscriptions.
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ "${GITHUB_ACTIONS:-}" != true || "$(uname -s)" != Darwin ]]; then
  echo 'Native short-drama tests require the macOS Actions runner; local source checks are not a substitute.' >&2
  exit 1
fi
mkdir -p trollstore-output
export DEVELOPER_DIR="$(python3 scripts/prepare_trollstore_test.py select-xcode)"
PRIVATE="$(mktemp -d "${RUNNER_TEMP:-/tmp}/readcc-shortdrama-tests.XXXXXX")"
trap 'rm -rf "$PRIVATE"' EXIT
xcrun simctl list devices available --json >"$PRIVATE/devices.json"
DEVICE="$(python3 - "$PRIVATE/devices.json" <<'PY'
import json,sys
all=json.load(open(sys.argv[1]))['devices']
found=[(runtime,d['udid']) for runtime,devices in all.items() if 'iOS-' in runtime for d in devices if d.get('isAvailable') and d.get('name','').startswith('iPhone')]
if not found: raise SystemExit('No available iPhone iOS Simulator: native tests NOT RUN')
print(sorted(found,reverse=True)[0][1])
PY
)"
cd Packages/IDJShortDrama
xcodebuild -list -json >"$PRIVATE/schemes.json"
SCHEME="$(python3 - "$PRIVATE/schemes.json" <<'PY'
import json,sys
j=json.load(open(sys.argv[1])); box=j.get('workspace',j.get('project',{})); names=box.get('schemes',[])
for expected in ['IDJShortDrama','IDJShortDrama-Package']:
    if expected in names: print(expected); break
else: raise SystemExit('IDJShortDrama native scheme unavailable; tests NOT RUN')
PY
)"
xcodebuild test -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$DEVICE" \
  -derivedDataPath "$PRIVATE/DerivedData" \
  -resultBundlePath "$ROOT/trollstore-output/short-drama.xcresult" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= DEVELOPMENT_TEAM= \
  >"$ROOT/trollstore-output/short-drama-native.log" 2>&1
# The raw tool summary and entire xcresult must agree with the actual XCTest log.
xcrun xcresulttool get test-results summary \
  --path "$ROOT/trollstore-output/short-drama.xcresult" \
  >"$ROOT/trollstore-output/short-drama-summary.json"
python3 "$ROOT/scripts/native_test_evidence.py" seal --root "$ROOT"
printf '%s\n' 'Native IDJShortDrama package XCTest and xcresult evidence completed successfully.'
