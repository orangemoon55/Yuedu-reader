#!/usr/bin/env bash
# Run the real ChannelPanelSearchField XCTest in a temporary, dependency-free
# SwiftPM iOS package.  This script intentionally never runs a host swiftc test.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Simulator/UIKit execution is a macOS GitHub Actions operation only.  Linux is
# allowed to run the offline Python checks, but must fail before xcrun/simctl.
if [[ "${GITHUB_ACTIONS:-}" != true || "$(uname -s)" != Darwin ]]; then
  echo 'Channel search native tests require a macOS GitHub Actions runner; Linux performs no simulator execution.' >&2
  exit 1
fi

OUT="$ROOT/trollstore-output/channel-search-native"
mkdir -p "$ROOT/trollstore-output" "$OUT"
for artifact in \
  channel-search-native.log \
  channel-search-native-summary.json \
  channel-search-native.xcresult \
  channel-search-native-inputs.json \
  channel-search-native-metadata.json \
  channel-search-native-evidence.json \
  channel-search-native-schemes.json; do
  if [[ -e "$OUT/$artifact" ]]; then
    echo "Refusing to replace existing native evidence artifact: $OUT/$artifact" >&2
    exit 1
  fi
done

PRIVATE="$(mktemp -d "${RUNNER_TEMP:-/tmp}/readcc-channel-search-native.XXXXXX")"
trap 'rm -rf "$PRIVATE"' EXIT
PACKAGE_DIR="$PRIVATE/ChannelSearchNativeHarness"
FIELD_REL='Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/ChannelPanelSearchField.swift'
TEST_REL='Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift'
FIELD="$ROOT/$FIELD_REL"
TEST="$ROOT/$TEST_REL"
reject() {
  local message="$1"
  printf 'CHANNEL_SEARCH_NATIVE_REJECTED: %s\n' "$message" >&2
  printf '%s\n' "$message" > "$OUT/channel-search-native-failure.txt" 2>/dev/null || true
  exit 1
}
[[ -f "$FIELD" && ! -L "$FIELD" ]] || reject "real product field is not a regular file: $FIELD_REL"
[[ -f "$TEST" && ! -L "$TEST" ]] || reject "existing editing XCTest is not a regular file: $TEST_REL"

# Select the requested Xcode before asking xcrun for SDKs, runtimes, or devices.
DEVELOPER_DIR="$(python3 scripts/prepare_trollstore_test.py select-xcode)" || reject 'Xcode selection failed'
[[ -n "$DEVELOPER_DIR" && -d "$DEVELOPER_DIR" ]] || reject 'selected Xcode developer directory is invalid'
export DEVELOPER_DIR
command -v xcodebuild >/dev/null || reject 'xcodebuild is unavailable in selected Xcode'
command -v xcrun >/dev/null || reject 'xcrun is unavailable in selected Xcode'

ARCH="$(uname -m)"
[[ "$ARCH" == arm64 || "$ARCH" == x86_64 ]] || reject "unsupported simulator host architecture: $ARCH"
SDK_PATH="$(xcrun --sdk iphonesimulator --show-sdk-path)" || reject 'iOS Simulator SDK is unavailable'
SDK_VERSION="$(xcrun --sdk iphonesimulator --show-sdk-version)" || reject 'iOS Simulator SDK version is unavailable'
[[ -d "$SDK_PATH" && -n "$SDK_VERSION" ]] || reject 'invalid iOS Simulator SDK path/version'
xcrun simctl list devices available --json > "$PRIVATE/devices.json" || reject 'simctl available-device inventory failed'
python3 scripts/channel_search_native_evidence.py select-device \
  --json "$PRIVATE/devices.json" --output "$PRIVATE/device.json" || reject 'no available iPhone simulator'
DEVICE="$(python3 - "$PRIVATE/device.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1], encoding='utf-8'))['udid'])
PY
)"
DEVICE_NAME="$(python3 - "$PRIVATE/device.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1], encoding='utf-8'))['name'])
PY
)"
RUNTIME="$(python3 - "$PRIVATE/device.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1], encoding='utf-8'))['runtime'])
PY
)"
[[ -n "$DEVICE" && -n "$DEVICE_NAME" && -n "$RUNTIME" ]] || reject 'selected simulator metadata is incomplete'

# The temporary package has exactly one source file and one test source.  The
# two cp operations are intentional: they preserve the real files byte-for-byte.
mkdir -p "$PACKAGE_DIR/Sources/IDJNativeUI" "$PACKAGE_DIR/Tests/ChannelPanelSearchEditingTests"
cp "$FIELD" "$PACKAGE_DIR/Sources/IDJNativeUI/ChannelPanelSearchField.swift"
cp "$TEST" "$PACKAGE_DIR/Tests/ChannelPanelSearchEditingTests/ChannelPanelSearchEditingTests.swift"
cmp "$FIELD" "$PACKAGE_DIR/Sources/IDJNativeUI/ChannelPanelSearchField.swift" >/dev/null || reject 'product field copy is not byte-identical'
cmp "$TEST" "$PACKAGE_DIR/Tests/ChannelPanelSearchEditingTests/ChannelPanelSearchEditingTests.swift" >/dev/null || reject 'editing XCTest copy is not byte-identical'

cat > "$PACKAGE_DIR/Package.swift" <<'SWIFT'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ChannelSearchNativeHarness",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "IDJNativeUI", targets: ["IDJNativeUI"])
    ],
    targets: [
        .target(
            name: "IDJNativeUI",
            path: "Sources/IDJNativeUI",
            sources: ["ChannelPanelSearchField.swift"]
        ),
        .testTarget(
            name: "ChannelPanelSearchEditingTests",
            dependencies: ["IDJNativeUI"],
            path: "Tests/ChannelPanelSearchEditingTests",
            sources: ["ChannelPanelSearchEditingTests.swift"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
SWIFT

python3 scripts/channel_search_native_evidence.py inputs \
  --root "$ROOT" --output "$OUT/channel-search-native-inputs.json" || reject 'input SHA snapshot failed'

# Discover the generated package scheme from xcodebuild JSON; never guess it.
(
  cd "$PACKAGE_DIR"
  xcodebuild -list -json > "$OUT/channel-search-native-schemes.json"
) || reject 'xcodebuild -list -json failed for temporary package'
SCHEME="$(python3 scripts/channel_search_native_evidence.py select-scheme \
  --json "$OUT/channel-search-native-schemes.json" --package-name ChannelSearchNativeHarness)" \
  || reject 'generated package scheme was not found in -list JSON'
python3 scripts/channel_search_native_evidence.py metadata \
  --output "$OUT/channel-search-native-metadata.json" \
  --scheme "$SCHEME" --device-udid "$DEVICE" --device-name "$DEVICE_NAME" \
  --runtime "$RUNTIME" --sdk-path "$SDK_PATH" --sdk-version "$SDK_VERSION" --arch "$ARCH" \
  || reject 'native run metadata could not be written'

LOG="$OUT/channel-search-native.log"
RESULT="$OUT/channel-search-native.xcresult"
set +e
(
  cd "$PACKAGE_DIR"
  python3 -B "$ROOT/scripts/channel_search_native_evidence.py" run-logged --output "$LOG" -- \
    xcodebuild test \
    -scheme "$SCHEME" \
    -destination "platform=iOS Simulator,id=$DEVICE" \
    -sdk iphonesimulator \
    -derivedDataPath "$PRIVATE/DerivedData" \
    -resultBundlePath "$RESULT" \
    -disableAutomaticPackageResolution \
    -only-testing:ChannelPanelSearchEditingTests/ChannelPanelSearchEditingTests/testParentRedrawKeepsSameEditorAndDoesNotEndEditing \
    -only-testing:ChannelPanelSearchEditingTests/ChannelPanelSearchEditingTests/testMarkedDraftSurvivesModelRedrawAndCommitsOnce \
    -only-testing:ChannelPanelSearchEditingTests/ChannelPanelSearchEditingTests/testNativeClearKeepsResponderAndDoneEndsIt \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= DEVELOPMENT_TEAM= \
    ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES
)
XCODEBUILD_STATUS=$?
set -e
if (( XCODEBUILD_STATUS != 0 )); then
  printf 'xcodebuild test exited with status %s; no PASS evidence was sealed.\n' "$XCODEBUILD_STATUS" > "$OUT/channel-search-native-failure.txt"
  exit "$XCODEBUILD_STATUS"
fi
[[ -d "$RESULT" ]] || reject 'xcodebuild reported success but produced no xcresult bundle'

xcrun xcresulttool get test-results summary --path "$RESULT" \
  > "$OUT/channel-search-native-summary.json" \
  || reject 'xcresulttool standard test-results summary extraction failed'
python3 scripts/channel_search_native_evidence.py seal --root "$ROOT" \
  || reject 'standard xcresult/input/log evidence validation failed'
printf '%s\n' 'Real UIKit ChannelPanelSearchField XCTest evidence completed: exactly 3 tests passed.'
