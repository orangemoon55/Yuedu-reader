# ReadCC 1.0.3(62) — source candidate, native pending

Baseline: `90e236b3ced53dc8b084bc61137ff2b921aa7fcc` (ReadCC61).
Distribution remains `UNSIGNED_NO_TEAM`. No installation or device test is implied.

## Scope and disposition

- PiP: only PQ/HLG transfer-function-marked frames request HDR-to-SDR tone mapping. This is a bounded candidate addressing a plausible PiP-only color-import issue. **The reported black video is not explained or confirmed fixed.**
- DASH: load real quality choices before URL preprocessing; Auto resolves to the original source choice and explicit unknown IDs fail.
- Resource screen: display-only resolution grouping with resource/source identity; no automatic resource switch. Preserve source-owned CatPawOpen authentication; retain known credential-based drive rules.
- Metadata: restore built-in person profile mode/id/language; capture one service configuration for evidence cache and requests. Bound profile concurrency to four/first12 candidates, with cancellation checks before scheduling, requests and caching. Filtering may underfill, is based on conservative birthplace text and is not nationality verification.
- UI: selected source highlight/count, native control sizing, mobile header spacing, About identity, and generation-bound hero fallback.

## Narrow independent reviews received

1. Built-in person query parameter follow-up: P0/P1 none; previous missing-query blocker resolved. Residual cancellation P2 was then changed locally; that final cancellation change is not independently runtime-tested.
2. Settings/discovery/channel review: P0/P1 none; P2 delayed hero swipe used an obsolete items snapshot. Locally fixed using captured generation plus current state.items start/target checks. Source-contract test passes; no real gesture test.
3. Film/PiP/player review: P0/P1 none, no concrete in-scope P2 established. Explicitly did not confirm PiP behavior or run native/network playback.
4. Earlier seal-design review ended without a final answer. **Do not represent it as an independent approval of the new gate.**

These are scoped static reviews, not proof that the whole application is defect-free.

## Seal design

Preserve ReadCC61 review bytes, validate its 80 historical input records against frozen61 Git objects, and separately seal every current62 delta file. Full BASE28 exact membership, original Music86 and documented exceptions, Node24 payload/receipt/source/index checks, and unsigned policy remain enforced. No general dirty-path exclusion is introduced. Node raw representation is normalized only after pinned bytes and external receipt validate and baseline/HEAD/index still contain the original executable gzip object.

The old-named `run_readcc61_validation.py` and artifact directory are retained as harness compatibility names. They run the current source, include the new resolution suite and require Swift/no skips in CI. Native XCTest and full application build remain mandatory in the existing workflow.

## Evidence boundaries

See READCC62_LOCAL_TESTS.json for actual portable counts and digests. Swift fixtures skipped locally are not passes. Tree-sitter is not Swift type checking. Grouped pre-seal outputs contain the old manifest identifier and are only local source evidence; they are not native acceptance for the new seal.

One macOS build was authorized by the user; no automatic retry. Native results must bind the new committed head, current manifest, run and attempt. No existing IPA is overwritten or re-labelled. Device PiP/playback and UI acceptance remain required after a successful build.
