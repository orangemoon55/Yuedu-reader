#!/bin/bash
set -euo pipefail
ROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
RUNTIME="${READCC_PYTHON_RUNTIME:-$ROOT/build/ApplePython/iphoneos}"
if [ "$#" -gt 0 ]; then
 exec python3 -B "$ROOT/scripts/readcc_python_runtime.py" embed "$@"
fi
: "${TARGET_BUILD_DIR:?Xcode target build directory is required}"
: "${WRAPPER_NAME:?Xcode app wrapper name is required}"
exec python3 -B "$ROOT/scripts/readcc_python_runtime.py" embed --runtime "$RUNTIME" --app "$TARGET_BUILD_DIR/$WRAPPER_NAME"
