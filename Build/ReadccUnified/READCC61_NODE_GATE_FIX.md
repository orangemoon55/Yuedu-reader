# ReadCC61 Node restore gate correction — local candidate, not native PASS

## Fixed failure reference

The one approved macOS run was `50659733793`, number 300, attempt 1, job `156319611490`, commit `a0b0b5774c96641cf1c110fae3f634fb17192339`, manifest `1883e90a182376ff357b818ab61586a27719251df7f90c13bedc65b83f35cd87`.

It failed before tool setup, Swift fixtures, UIKit XCTest or full application compilation. The literal log shows Node restore and check passing, then `ReadCC61 reviewed input set mismatch`. No new IPA exists. The single build authorization is consumed; no rerun or new dispatch is implied.

## Reproduced root cause

In an isolated detached worktree at the same commit, the checkout gate passed, real pinned Node restoration and receipt verification passed, and the unmodified gate reproduced the same input-set rejection. The 61 input delta had no Node path because baseline and candidate commits contain the same executable gzip object. Runtime restoration makes the worktree differ from that object. The old gate normalized content in the full BASE28 manifest but did not normalize this one representation change in the 61 review delta.

The cloud failure log does not enumerate every extra/missing path; the controlled local reproduction establishes this specific failure mechanism, not an assertion that no other cloud-side anomaly was possible.

## Minimal code correction

- Keep original raw worktree delta collection, untracked non-ignored membership checks and BASE28 exact scope unchanged.
- Only remove the exact Node path from the 61 candidate delta when the existing pinned raw-content, metadata, Mach-O and external receipt validator succeeds.
- Additionally require baseline, HEAD and stage-0 index to retain the same fixed executable gzip Git object. Reject staged or committed Node changes, a reviewed Node candidate, or any other extra/missing input.
- Require Node's exact `0755` mode and single link instead of only testing whether any execute bit is set. No Node hashes, sizes, notices, receipt fields, source baseline or Music86 exceptions were relaxed; no ignore rules were expanded.
- Include actual extra/missing paths in an input-set failure diagnostic.

## Executed local tests

The revised `test_readcc61_manifest.py` passes 23 tests: the existing 9, six constrained-normalization/negative tests, and eight tests using real temporary Git tree/index/worktree states with small synthetic blobs. The Git tests deliberately mock the raw-validation result and are not themselves evidence of real Node receipt validation; the separate integration probes exercise the actual pinned payload/helper.

All work occurs in the independent `readcc61-nodegate-fix` worktree. Actual pinned-payload probes completed twelve checks with no unexpected result: validated raw/receipt/source, missing/foreign/false receipt, exact permissions, altered content and size, extra hardlink, normalized actual Git delta, visible unowned source, and final intact-byte validation. An attempted symlink fixture was refused by this iSH filesystem; it is explicitly NOT executed/PASS and was not retried or bypassed. Product suites were rerun: 133 passed, 9 known Swift skips, zero failure; still `LOCAL_PARTIAL_NOT_NATIVE_PASS`. See `READCC61_NODE_GATE_CHECKS.json` for traceable hashes and limitations.

The original public branch and failed commit are frozen unchanged. No signing, device code execution, installation, extra cloud build, new public push or new commit has occurred for this follow-up. Native validation remains required and pending.
