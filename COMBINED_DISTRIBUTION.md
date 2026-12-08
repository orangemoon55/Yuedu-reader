# Readcc Music + Short Drama + Film — free personal sideload build

## Scope and source

The immutable source base is Readcc commit
`28d590a6813d2df7f8cc78389ec9f5e710349381`, not the live dirty worktree and not
an assumption that the local `origin` is GitHub. The verified publish target is
`https://github.com/orangemoon55/Yuedu-reader` (public, default branch `main`).
A separate non-force branch is created only after the exact source allowlist,
feature coverage, provenance and tests have passed the pre-build acceptance.

The original 86-path iDuanJu Music installation is pinned by
`Build/ReadccCombined/MUSIC86.json`, SHA256
`c1d84e83f9b6aedfa50b12c4741184fd57ccef02e1fe33ffb902b9737d9a87a2`.
Any additional prerequisite or navigation fix must be individually listed and
justified in `COMBINED_SOURCE_MANIFEST.json`. No whole-WIP or blanket prefix
upload is authorized. The original live worktree, HEAD, index, original Music
archive and historical transaction evidence are not overwritten.

The Short Drama input is the public fixed iDuanJu commit
`8c7bea88f4dc6c8352c81f448fd6e86efa079bd5`. All 116 selected Git blobs were
recovered and independently reverified. The historical 94-file copy was not a
buildable package and contained additional cross-role dependencies; it is not
copied wholesale. iDuanJu Manga, Novel and Telegram implementations and private
subscriptions are excluded. `Packages/IDJShortDrama/PROVENANCE.json` describes
the files actually adapted into the independent module.

## Applicable licenses

This is a free, source-accompanied personal sideload combination, not App Store
or paid distribution and not a legal compatibility certification. The Short Drama
module retains the original GPL-3.0 license text and upstream attribution/README
declarations. Where the available project grant does not explicitly authorize
later versions, adapted files conservatively state GPL-3.0-only. The upstream
README's no-paid-distribution declaration is retained verbatim; its interaction
with GPLv3 section 10 is recorded as an interpretive issue, not silently amended
or treated as a new restriction in the GPL license text. Readcc MPL-2.0,
Coda AGPL-3.0-or-later, QuickJS MIT and all separate file-specific terms remain
in force; the combination is not falsely described as exclusively GPL-3.0 with
other obligations removed. Complete corresponding source, modifications,
license notices, precise manifest and build/install information accompany any
binary delivery. These records are not a blanket legal or trademark license
certification. Do not charge for this derivative distribution.

## Signature form and installation

The final pipeline policy is `UNSIGNED_NO_TEAM`, stricter than merely having no
real Apple team signature. The old pipeline's `codesign --sign -` created an
ad-hoc signature. The combination pipeline removes that operation, clears the
application project's development-team setting, passes empty signing identity
and profile settings to Xcode, removes any pre-existing nested signature/profile,
and checks that **every Mach-O has zero LC_CODE_SIGNATURE commands**.

No team identity, keychain import, signing certificate, private key or
provisioning profile is used or provided. The output is a strictly unsigned IPA
for the user's own lawful sideload/signing method. An unsigned IPA is not
promised to install directly on ordinary iOS, and App Groups, widgets, account,
iCloud/push and real-device playback are not certified by archive validation.

## Build and tests

The sole workflow is manually dispatched once on the one immutable branch.
It verifies the source manifest, runs portable unsigned/packaging fixtures,
runs the real `IDJShortDrama` package XCTest scheme on an iOS Simulator, then
builds the combined iOS application and produces the unsigned IPA. Failures
stop packaging; no automatic redispatch, rerun or old-IPA substitution occurs.
Native XCTest/Apple SDK results only exist after the actual workflow executes;
iSH source checks or syntax parsing must never be relabeled native PASS.
Source acceptance means only that the reviewed exact source is permitted to enter
this CI; native validation remains PENDING until that same workflow actually
passes its tests. The build must not require a pre-existing native PASS before
it is allowed to run the only native test environment.

## Film integration and corresponding source

Film is a separate production destination alongside Music and Short Drama, not
an alias for the short-drama menu. Existing book-video playback and the original
Music86 remain protected. Film source/engine changes, fixed dependency revisions,
local patches, ticket cancellation and audio-owner wiring must be individually
recorded in the exact unified manifest and the film provenance records; no
wholesale old worktree or failed YingxiaMusic replacement is permitted.

The delivered source archive must contain the exact full application source used
for this build, all modified local packages, licenses/notices, dependency pins
and scripts needed to reproduce it. A small delta patch alone is not complete
corresponding source. Binary dependencies are separately identified with their
upstream source/version and applicable notices; the presence of an xcframework
path or symlink is not evidence that its binaries were built or inspected here.

No private subscription is read for build acceptance. Synthetic fixtures exercise
source contracts and native package behavior; real service availability, private
account flows, App Store suitability, all-upstream-feature equivalence, TrollStore
installation and on-device music/video playback are not inferred from a successful
archive or compile. Unimplemented upstream capabilities must be listed, not
presented as tested or silently substituted.

The completed historical Music-only run `47670538631` and its IPA are a separate
checkpoint, not this combination's final output. No old run is recollected.
The delivery report must distinguish implemented behavior, unsupported upstream
features, tests actually run and device/network playback not run.
