#!/usr/bin/env bash
# 仅在 GitHub Actions 的临时 macOS checkout 中运行。
set -Eeuo pipefail
umask 077
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ "${GITHUB_ACTIONS:-}" != true || "$(uname -s)" != Darwin ]]; then
  echo '错误：本脚本仅供 GitHub Actions macOS 临时 checkout 使用；本地仅执行 bash -n 语法检查。' >&2
  exit 1
fi
OUT="$ROOT/trollstore-output"
mkdir -p "$OUT"
# 不复用旧产物，任何一步失败均不保留 IPA。
rm -f "$OUT"/*.ipa "$OUT/build.log"
PRIVATE="$(mktemp -d "${RUNNER_TEMP:-/tmp}/qingyun.XXXXXX")"
export TROLLSTORE_PRIVATE_DIR="$PRIVATE"
exec 3>&1 4>&2
exec >"$PRIVATE/raw.log" 2>&1
finish() {
  status=$?
  trap - EXIT
  set +e
  python3 scripts/prepare_trollstore_test.py redact "$PRIVATE/raw.log" "$OUT/build.log"
  filtered=$?
  if [[ "$filtered" != 0 ]]; then
    printf '%s\n' '日志过滤失败，原始日志未上传。' >"$OUT/build.log"
    status=1
  fi
  if [[ "$status" != 0 ]]; then
    rm -f "$OUT"/*.ipa
    printf '%s\n' '构建失败，未交付 IPA；请查看以下过滤后的日志。' >&3
  else
    printf '%s\n' '真实编译与签名复核完成，IPA 已生成；尚未进行真机安装验证。' >&3
  fi
  cat "$OUT/build.log" >&3
  rm -f "$ROOT/GoogleService-Info.plist"
  rm -rf "$PRIVATE"
  exit "$status"
}
trap finish EXIT
# Enforce the same run/head/manifest native result even if this script is invoked directly.
python3 -B scripts/native_test_evidence.py verify --root "$ROOT"
printf '%s\n' '开始准备Readcc身份、用户指定read图标及保留的本地配置。' >&3
READCC_FIREBASE_INPUT="${GOOGLE_SERVICE_INFO_BASE64:-}"
# 防止 Xcode 子进程或 Build Settings 输出继承原始 secret。
unset GOOGLE_SERVICE_INFO_BASE64
export DEVELOPER_DIR="$(python3 scripts/prepare_trollstore_test.py select-xcode)"
xcodebuild -version
# Run the iOS import and music regressions with the selected Xcode toolchain.
test -x "$(command -v swiftc)"
# ReadCC61: all 13 local suites, real production Swift fixtures, zero SKIP.
python3 -B scripts/run_readcc61_validation.py --require-swift --root "$ROOT" --output "$OUT/readcc61-validation"
# Compile the byte-identical channel UIKit field and its three existing XTests on iOS Simulator.
bash scripts/test_channel_search_native.sh
python3 -B scripts/channel_search_native_evidence.py verify --root "$ROOT"
python3 -B -m unittest discover -s scripts -p test_readcc_232.py -v
python3 -B -m unittest discover -s scripts -p test_readcc_55.py -v
python3 -B scripts/test_readcc_56.py
python3 -B scripts/test_film_source_navigation.py
python3 -B scripts/test_media_floating_bar.py
python3 -B scripts/test_book_source_file_import.py
python3 -B scripts/test_idj_source_search.py -v
python3 -B scripts/test_coda_daily_recommendation.py --require-swift
python3 -B scripts/tests/idj_home_pager_test.py
python3 -B scripts/test_film_search_ui.py
python3 -B scripts/test_film_metadata_safety.py
python3 -B scripts/test_local_catalog_presentation.py
python3 -B scripts/test_player_ui59.py
python3 -B scripts/test_player_ui58.py
python3 -B scripts/test_config_center56.py
python3 -B scripts/test_python56.py
python3 -B Packages/CodaMusic/Tests/PlayerRegression/test_local_collection_navigation.py
bash scripts/ensure_metal_toolchain.sh
# Build actual pinned frameworks and shared CPython before Xcode resolves binary targets.
python3 -B scripts/readcc_runtime_build.py build
GOOGLE_SERVICE_INFO_BASE64="$READCC_FIREBASE_INPUT" python3 scripts/prepare_trollstore_test.py prepare
unset READCC_FIREBASE_INPUT
printf '源码提交：%s\n' "$(git rev-parse HEAD)"
ARGS=(
  # CI 执行已核对的锁定宏依赖；两次调用共用，保留包插件及未签名产物校验。
  -skipMacroValidation
  -project Yuedu-Reader.xcodeproj
  -scheme Yuedu-Reader
  -configuration Debug
  -destination 'generic/platform=iOS'
  -derivedDataPath "$PRIVATE/DerivedData"
  CODE_SIGNING_ALLOWED=NO
  CODE_SIGNING_REQUIRED=NO
  CODE_SIGN_STYLE=Manual
  CODE_SIGN_IDENTITY=
  DEVELOPMENT_TEAM=
  PROVISIONING_PROFILE_SPECIFIER=
  ONLY_ACTIVE_ARCH=NO
  ENABLE_DEBUG_DYLIB=NO
  # 保留 Debug 条件及 Crashlytics 的跳过逻辑，只优化机器码和调试信息。
  SWIFT_OPTIMIZATION_LEVEL=-Osize
  GCC_OPTIMIZATION_LEVEL=s
  DEAD_CODE_STRIPPING=YES
  MTL_ENABLE_DEBUG_INFO=NO
  SWIFT_REFLECTION_METADATA_LEVEL=all
  # 禁止 Xcode 提前 strip；独立打包阶段在签名前以 Darwin -S -x 去 debug/local，
  # 保留全部全局符号并逐项核验 Swift/ObjC/代码/导出信息。
  COPY_PHASE_STRIP=NO
  STRIP_INSTALLED_PRODUCT=NO
  STRIP_STYLE=debugging
  STRIP_SWIFT_SYMBOLS=NO
)
# 先解析且不跳过宏校验；核对实际生成的提交/checkout 后才允许宏编译。
RESOLVE_ARGS=()
for arg in "${ARGS[@]}"; do
  if [[ "$arg" != '-skipMacroValidation' ]]; then RESOLVE_ARGS+=("$arg"); fi
done
xcodebuild "${RESOLVE_ARGS[@]}" -resolvePackageDependencies
python3 scripts/verify_macro_inputs.py \
  "$ROOT/Yuedu-Reader.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved" \
  "$PRIVATE/DerivedData/SourcePackages/checkouts"
# 已核对的解析结果不可在后两次调用中自动漂移。
ARGS+=(-disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile)
printf '%s\n' '正在解析依赖及读取构建设置；此步骤尚未完成编译。' >&3
xcodebuild "${ARGS[@]}" -showBuildSettings -json >"$PRIVATE/settings.json"
python3 scripts/prepare_trollstore_test.py locate "$PRIVATE/settings.json" "$PRIVATE/app-path.txt"
printf '%s\n' '正在进行完整 iOS 真机 Debug 配置编译（Swift -Osize / C -Os），编译错误将立即终止。' >&3
xcodebuild "${ARGS[@]}" build
printf '%s\n' '编译命令成功，开始复核 Mach-O、最低系统版本和嵌套签名。' >&3
python3 scripts/prepare_trollstore_test.py package "$PRIVATE/settings.json" "$PRIVATE/app-path.txt" "$OUT/readcc.ipa"
