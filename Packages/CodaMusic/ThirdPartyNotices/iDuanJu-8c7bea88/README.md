# iDuanJu music/LX source adoption

Upstream: my-name-is-alan/iDuanJu, fixed commit 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5.
Original GPL-3.0 LICENSE, README (including its additional distribution statements), and upstream THIRD_PARTY_NOTICES are retained verbatim under originals. Existing AGPL/LGPL/MIT and per-file notices are not replaced or relicensed. This source adoption is not legal clearance or App Store/distribution certification. No audio build or distribution was performed in this transaction.

## Actual adaptation
- STV/Music/MusicLXSource.swift: actual LX prelude and CQuickJS host semantics adapted into IDJMusicSources; no JavaScriptCore replacement or UI-only claim.
- STV/Plugins/PluginCrypto.swift: bounded public crypto helpers, no credentials or app storage exposed.
- STV/Music/MusicSecondaryViews.swift: dedicated music/source settings with real persistent Coda manifest, import/init/enable/disable/select/refresh/delete/reorder and live player quality calls; no second data store.
- Packages/QuickJS is vendored from the pinned source. Only idj_sandbox.c and include/idj_sandbox.h receive Readcc atomic cancellation and idle timer-pump additions. quickjs-ng engine and xsum source notices remain verbatim. Original package and precise patch retained.
- Readcc adds serial VM ownership on an 8-MiB worker, 64-MiB JS heap, 4-MiB JS stack, operation wall deadline, pinned HTTP, trust/revoke/cancel integration, declaration gates and existing CommonJS/Ceru/binary/body compatibility. DOM, credentials and ambient networking are not exposed.
- Existing Readcc bounded zlib bridge is retained for six stream formats; headers and licenses from the existing CodaCustomSource-22bc58e6 notice are preserved elsewhere in Coda's notice tree.

## Explicitly not ported
MusicFree/subscriptions, idjplugin/login, NAS, equalizer, upstream interruption resume and LRCLIB configuration, full upstream music application/player, official-failure/30-second-trial preferLXSource policy. The UI states these limits; no fake action buttons. Current source preference uses the existing persisted first-source/fallback policy, not an invented upstream toggle.

## Validation boundary
Unmodified upstream 13-fixture results and 1834-blob verification are reused only as upstream evidence. Actual changed C/JS have their own recorded build/20-case suite. Python host fixtures do NOT validate Swift Security/HTTP/zlib implementation, Apple SDK compilation, UI or real music playback.
