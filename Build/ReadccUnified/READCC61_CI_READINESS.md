# ReadCC61 fixture CI readiness

## 更改范围

- 新增 `readcc/scripts/run_readcc61_validation.py`：固定接线 13 套既有回归，真实导入并执行原测试；记录每个 unittest ID、状态和 SKIP 原因，不改现有断言。固定核对 9 个生产 Swift fixture ID，包括 decoder policy 的两个 fixture。
- 新增 `readcc/scripts/test_readcc61_validation_runner.py`：离线 synthetic 子 suite 协议测试，不重复执行产品回归，不作为原生执行证据。
- `readcc/scripts/build_trollstore_test.sh`：在既有 select-Xcode、`xcodebuild -version` 和 `swiftc` 可执行硬检查后调用 `--require-swift` runner。保留其他原生测试、依赖构建和签名步骤。
- `readcc/.github/workflows/trollstore-test.yml`：portable step 增加 runner 单测和主 agent 的 `test_readcc61_manifest.py`；保持 Tree-sitter 0.27.0 / Swift grammar 0.7.4 固定依赖；在原有 `if: always()` 日志 artifact 追加 `trollstore-output/readcc61-validation/summary.json`、`*.json`、`*.log`，不覆盖原日志路径。

## 验收约束

- 默认 / `--require-swift`：`swiftc` 必须存在、可执行且 `--version` 成功；缺失立即退出 1、0 suite 执行；任意 suite 失败、空 suite、导入失败、SKIP、expected failure、缺少关键 Swift ID 均失败。
- `--allow-missing-swift` 仅供本地；CI 明确拒绝。缺编译器只放行上述 9 个已知 Swift 方法的 SKIP，逐项打印；永不标记 native pass。
- summary 和各 suite JSON 绑定 `GITHUB_RUN_ID` / attempt、实际 HEAD、manifest SHA-256；执行前后重新核对身份；summary 包含 suite JSON / 日志 SHA-256。记录用例 ID、状态和 SKIP 原因。
- suite 日志保留 stdout/stderr 原文结构，仅过滤 URL 和 secret；未过滤的临时日志不在上传目录，子进程移除敏感环境变量。JSON 值先过滤后编码。
- 这是 source-contract + 生产 Swift fixture gate，不冒充完整 UIKit、iOS app 或设备验收；其他 agent 的组件 harness 尚由主 agent单独接线。

## 已完成本地验证

- `python3 -B -m unittest discover -s scripts -p test_readcc61_validation_runner.py -v`：16 tests PASS，0 skip。覆盖无编译器拒绝、失败 suite、成功但 SKIP、已知 / 未知 SKIP、allow 模式如实报告且有编译器也不标 native pass、CI 拒绝 allow、空 suite、缺 ID、xfail、subtest failure、导入错误、ID / hash、日志脱敏和带引号 URL 的 JSON 安全编码。
- 实跑 13 套 `--allow-missing-swift`：142 tests，133 passed、9 Swift fixture SKIP、0 failure；最终 `LOCAL_PARTIAL_NOT_NATIVE_PASS`。结果在 `/var/minis/workspace/readcc61-ci-validation/`，是本地证据，不是云端 / native PASS。
- 实跑 `--require-swift`：退出 1，0 tests / 0 suite，`swiftc_executable=false`，错误为 required swiftc missing；结果在 `/var/minis/workspace/readcc61-ci-required/`。
- `bash -n scripts/build_trollstore_test.sh` 和本次授权路径 `git diff --check` 通过。

## 剩余缺口

- 本机无 Swift / Xcode / iOS simulator，9 个生产 Swift fixture 的 Mac 编译运行尚未验证，真实 UIKit / XCTest、完整 iOS 构建和设备执行均未验证。
- 没有联网、启动云工作流、commit 或 push；没有改 manifest、scope、版本 / BUILD_METADATA、产品 Swift、既有断言或用户数据，原有未提交改动保留。当前 HEAD 仍为 `b7655d4cd725474db9b00b8a67d7a0427a6eb3b1`，分支 `feat/readcc-media-fixes-20261219`。
- 主 agent 继续负责最终 manifest / scope 纳入新增 runner 和单测、61 版本验收，以及独立组件 harness 接线；本地报告不能替代未来同 run/head/manifest 的真实 macOS CI 证据。
