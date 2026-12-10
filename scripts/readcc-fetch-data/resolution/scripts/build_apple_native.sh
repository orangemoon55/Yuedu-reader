#!/bin/bash
# Run on an authorized Apple-toolchain builder, never dispatches CI / signs / installs / fetches accounts.
# All working/output paths remain within resolution. No changes to the app or the two UI stages.
set -euo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"
N="$R/stage/YingxiaNative"
[ "$(uname -s)" = Darwin ] || { echo 'REQUIRES_APPLE_TOOLCHAIN (not an empty-framework fallback)' >&2; exit 78; }
for tool in xcrun xcodebuild clang nm otool lipo vtool libtool make patch rg pkg-config rsync python3; do
 command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 78; }
done
xcrun --sdk iphoneos --show-sdk-path
# Refuse to write a restricted combined binary unless the caller explicitly acknowledges its
# build-only role. This is NOT redistribution permission. --enable-nonfree outputs cannot ship.
[ "${READCC_ACK_AV3A_NONREDISTRIBUTABLE:-}" = 1 ] || {
 echo 'AV3A + --enable-nonfree is NOT redistributable. For internal build verification only set READCC_ACK_AV3A_NONREDISTRIBUTABLE=1.' >&2; exit 77; }
python3 "$R/scripts/verify_inputs.py" --required-native
python3 "$R/scripts/materialize.py"
cd "$N"
export TVBOX_FFMPEG_SLICES=ios TVBOX_FFMPEG_CACHE="$N/build/FFmpeg/cache"
export NODE_MOBILE_DIR="$N/build/RuntimeDependencies/NodeMobile"
export APPLE_PYTHON_WORK="$N/build/apple-python"
# Native film paths: exact upstream builders keep FFmpeg8/Disc/ASR behavior, incl cancellation patches.
bash Scripts/build-ios-disc.sh 2>&1 | tee "$R/logs/apple-disc.log"
bash Scripts/build-apple-ffmpeg.sh 2>&1 | tee "$R/logs/apple-ffmpeg.log"
python3 Scripts/prepare-ios-asr.py 2>&1 | tee "$R/logs/apple-asr.log"
python3 - "$N" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);q=p/'Vendor/FFmpeg/FFmpeg.xcframework'
q.parent.mkdir(exist_ok=True)
if q.is_symlink():q.unlink()
if not q.exists():q.symlink_to('../../build/FFmpeg/FFmpeg.xcframework')
PY
# CPython interpreter/stdlib/native wheels are assembled with the original pinned scripts.
# Pure wheels/sdists already acquired in resolution are offered to pip without installation here.
export PIP_FIND_LINKS="$R/downloads" PIP_DISABLE_PIP_VERSION_CHECK=1
bash Scripts/build-apple-python.sh ios 2>&1 | tee "$R/logs/apple-python.log"
cd "$R"
python3 scripts/build_mpv_capsule.py 2>&1 | tee logs/apple-mpv-capsule.log
python3 scripts/verify_apple_outputs.py
# This validates host compiler QuickJS symbols/fixtures on the Mac; iOS app link is the main builder's job.
CC='xcrun clang' HOST_SOURCE="${HOST_SOURCE:?Set HOST_SOURCE to the host source copy}" python3 scripts/namespace_quickjs.py 2>&1 | tee logs/apple-quickjs.log
printf '%s\n' 'Native build preparation completed. No app sign/install/CI dispatch was performed.'
