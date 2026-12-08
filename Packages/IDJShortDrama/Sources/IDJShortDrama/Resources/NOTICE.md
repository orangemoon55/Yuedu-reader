# Readcc · iDuanJu Short Drama attribution and distribution

This independent video module adapts public iDuanJu sources from
https://github.com/my-name-is-alan/iDuanJu at the immutable commit
`8c7bea88f4dc6c8352c81f448fd6e86efa079bd5`.

The upstream project identifies its source license as GPL-3.0. This package
uses `GPL-3.0-only` conservatively: an affirmative project-specific later-version
grant was not found in the examined origins. The illustrative GPL appendix
is not treated as such a grant. Existing MPL-2.0 files remain MPL-2.0. The original
LICENSE, README and third-party notices are retained under `UpstreamNotices/`.
The actual delivered Swift-file hashes, source/reference classifications,
observed excerpt ranges, author evidence and explicit unknowns are recorded in
`PROVENANCE.json`. The input manifest blob checks are evidence,
not an instruction to compile or distribute every input. In particular, the
historical 94-file staging set still contained cross-role dependencies and is
not a safe implementation allowlist.

New Short Drama implementation is isolated under `Packages/IDJShortDrama`.
iDuanJu Manga, Novel and Telegram implementations are excluded from the new
module. Existing Music is a separate, preserved installation; the 86 protected
Music paths must match its installed manifest byte-for-byte. The shared
QuickJS C target retains its existing upstream notices and is not duplicated
or relicensed by this module.

## Free sideload distribution only

This combination is for free GPL-compatible source-open sideload distribution,
not App Store or paid distribution. Upstream README additionally states
“本项目完全免费、开源，禁止任何形式的付费分发 / 售卖。” That declaration is
preserved as upstream text; it is not rewritten into the GPL license text and
no legal compatibility certification is made.

The complete corresponding combination source, adaptations, build scripts,
license notices, exact branch manifest and install/build information must be
provided with a distributed executable. This new module does not erase the
Readcc MPL-2.0 notice, Coda AGPL-3.0-or-later, or file-specific GPL/MIT/other
terms. The whole combination must not be advertised as exclusively GPL-3.0
with every other applicable obligation removed.

## Packaging and capabilities

The requested final artifact policy is **UNSIGNED_NO_TEAM**: no real team
signature, no ad-hoc signature and no provisioning profile. Disabling Xcode
signing alone does not establish that policy; every Mach-O is inspected after
signature removal. A strictly unsigned IPA is an input to the user's chosen
lawful sideload/signing method, not a guarantee of direct installation on an
ordinary iOS device. Account/iCloud/push and extension App Group operation are
not certified. No team identity, certificate, private key or signing material
is supplied.

Source/fixture checks are distinct from Apple SDK compilation, native XCTest,
real provider requests and device playback. The delivery report must list the
actually observed results and any unported or unsupported video behavior.
No private subscription data is bundled or used as a test fixture. No source
or network access rights, DRM bypass, paid entitlement or media copyright is
granted by these software licenses.

## File-specific provenance limits

`SDPinnedHTTP.swift` is a generic Readcc transport adaptation and
`SDHTTPWire.swift` is a new Readcc parser; both retain MPL-2.0. The full MPL
text is bundled as `Resources/MPL-2.0.txt`. No upstream copyright is invented
for newly authored Readcc integration/tests or later checked-HLS files.
The final core per-file author map referenced by old headers is absent;
actual available author notes/extraction records were read, not executed.
Unknown exact origination remains explicitly unknown. Behavioral references
and author-selected source ranges are not verified whole-file copying.
The UI detail-view range discrepancy is preserved in the provenance evidence.

The original upstream LICENSE, README (including its free-distribution note)
and THIRD_PARTY_NOTICES are unchanged. Their retention does not establish
that every component mentioned in upstream notices is linked here. Native
Apple SDK compilation and XCTest were not run by this correction and remain
pending real CI. This correction does not certify legal compatibility.
