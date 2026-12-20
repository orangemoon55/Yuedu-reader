# ReadCC61 native log publication P2 — main-executor resolution

The independent `READCC61_BUILD_REVIEW.md` correctly identified that the first native harness wrote raw xcodebuild stdout/stderr directly into an always-uploaded artifact. It did not establish an actual secret leak. The report is retained unchanged; the implementation was then changed as follows.

## Implemented protection

- The shell harness no longer redirects compiler output to the public log. Instead it invokes the restricted `run-logged` command in `channel_search_native_evidence.py`.
- The wrapper only accepts `xcodebuild test`, preserves the actual return code, captures both output streams in an anonymous/private `TemporaryFile`, and applies the existing runner's URL/secret scrubber before creating the public log. The success, compiler-failure, missing-executable and timeout paths all run the same final publication filter. A preexisting output file/symlink is refused, not replaced.
- The dependency-free compiler/test subprocess receives an allowlisted basic macOS/Xcode environment, not arbitrary CI/service variables. This keeps service credentials out of both compiler output and the unmodified original xcresult bundle. Run/attempt/HEAD/manifest sealing remains in the parent process and is not weakened by this environment restriction.
- The public log is hashed only after filtering; the literal test-count/selector checks and the complete original xcresult remain required. No hash or test requirement was disabled to implement redaction.

## Executed locally

`python3 -B scripts/test_channel_search_native.py`: 10 portable tests PASS, zero skip. Three added cases verify the environment allowlist, sanitized public output even when a simulated compiler returns exit 65, and refusal of other commands or an existing log. The fixtures use explicitly synthetic values and do not invoke Xcode. Shell syntax and diff whitespace checks also pass.

This resolves the reported raw-log publication path at source level; it is not a second independent audit, an actual macOS log inspection, a native XCTest PASS or evidence that secrets were previously leaked. Actual Mac/Simulator/full-app/device execution remains pending.

## Remaining coverage boundary from the audit

The existing marked-text XCTest checks the final model value but does not count every binding publication. Its method name containing `CommitsOnce` must not be cited as proof of exact callback cardinality. Real IME, sheet-lifecycle and physical-device validation remains required; no production test was replaced or weakened to hide this limitation.
