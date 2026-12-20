# ReadCC61 channel search native component harness — readiness, not native PASS

## Purpose and scope

The full app links device-only media dependencies, so this separate dependency-free iOS Swift package compiles the byte-identical production `ChannelPanelSearchField.swift` and the existing `ChannelPanelSearchEditingTests.swift`. It does not copy a mock implementation, import unrelated app targets, or claim a complete app/keyboard test.

`scripts/test_channel_search_native.sh` runs only on a macOS GitHub Actions runner. It selects the configured Xcode, discovers an already available iPhone simulator from simctl JSON and a declared package/product scheme from `xcodebuild -list -json`, copies both real input files and verifies byte equality, and uses explicit unsigned iOS Simulator settings. It never creates, erases or deletes simulators; its EXIT trap removes only its own mktemp directory.

## Three intended XCTest methods

1. `testParentRedrawKeepsSameEditorAndDoesNotEndEditing`
2. `testMarkedDraftSurvivesModelRedrawAndCommitsOnce`
3. `testNativeClearKeepsResponderAndDoneEndsIt`

Each selector includes target/class/method, not an invalid target/method shortcut. The native step must actually produce exactly three passed tests, zero failures/skips, a matching literal xcodebuild invocation/log, a standard xcresult summary and a complete hashed xcresult bundle. The evidence is bound to the actual CI run/attempt/HEAD/manifest and reverified before the main build continues. Missing tools, schemes, devices, empty results or mismatched inputs are failures, not skipped acceptance.

## Completed locally

- Ten portable helper/negative tests passed. In addition to scheme/selector/count/input/device/shell checks, they verify credential environment isolation, failure-path log filtering and refusal to overwrite a log. They are NOT simulator execution evidence. The original raw-log audit finding and its source-level fix are recorded separately in `READCC61_BUILD_REVIEW.md` and `READCC61_LOG_REDACTION_FIX.md`.
- `bash -n` passed for both this helper and its main build-script caller.
- The real helper invocation on Linux exited 1 at its macOS guard, before invoking xcrun/simctl or creating native evidence. This is the expected refusal, NOT a native pass.
- The helper plus verifier is now called after Xcode/required-Swift checks by `build_trollstore_test.sh`. The existing workflow archives the entire `trollstore-output/channel-search-native/` directory even when the job fails.

## Still pending

No Xcode, iOS SDK, Swift compiler or simulator exists in this Linux environment. No native component test has run here, and no commit/push/workflow dispatch has been performed. Real IME keyboard animation, parent-sheet presentation, navigation, the full app and physical-device editing remain pending even if this isolated harness later passes. The helper must not be used to claim those broader behaviours are verified.
