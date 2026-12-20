# ReadCC61 构建准备最终只读审查

审查基线：仓库 HEAD `b7655d4c`；未修改仓库源码、配置、版本，也未读取 secret 值。审查范围为 ReadCC61 runner/manifest gate、TrollStore 构建接线及最新 Channel Search UIKit harness；没有 Mac/Xcode/Simulator，因此以下不构成 native PASS。

## P1/P2 结论

### P2（代码事实；实际 secret 值泄露未在本环境证实）：原生 xcodebuild 原始日志直接进入上传 artifact，未经过统一脱敏

- `scripts/test_channel_search_native.sh:132-149` 将 `xcodebuild test` 的 stdout/stderr 直接重定向到 `trollstore-output/channel-search-native/channel-search-native.log`。
- `.github/workflows/trollstore-test.yml:88-101` 在 `always()` artifact 步骤上传整个 `trollstore-output/channel-search-native/` 目录。
- `scripts/build_trollstore_test.sh:21-32` 的 `prepare_trollstore_test.py redact` 只过滤外层 `$PRIVATE/raw.log` 到 `trollstore-output/build.log`；没有过滤上述 native log。`run_readcc61_validation.py` 的 `scrub()` 也只作用于 ReadCC61 suite log，未覆盖 native harness。

因此 native compiler/Xcode 输出中的 URL、构建环境值或意外打印的 credential 不受该门禁的脱敏路径保护。这是发布日志卫生的高置信 P2；本次 Linux 只读审查没有实际 Mac 日志，不能断言已经出现某个具体 secret/URL 泄露。建议在 artifact 前对 native log 使用同一套 redaction（并在失败路径同样处理）。

## 未升级为已确认 P1/P2 的限制

- `Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift:9-12,56-72` 中名为 `testMarkedDraftSurvivesModelRedrawAndCommitsOnce` 的测试只断言最终 `model.query`，没有计数/记录发布回调，因此不能单独证明“commits once”；这是覆盖缺口，未能从任务约束确认其为本次 P2 门禁要求。
- 该测试仍然使用真实 `ChannelPanelSearchField` 源文件；`scripts/test_channel_search_native.sh:68-84` 对产品 field 和 XCTest 做字节复制，临时 SwiftPM target 只编译该 field，随后 `xcodebuild test` 使用完整 `Target/Class/Method` 选择器（当前 `:142-146`）。这不是“未编译真实 field/测试”的缺陷。

## 已核对的安全门禁与离线结果

- `run_readcc61_validation.py`：默认 `--require-swift` 在 swiftc 缺失/不可执行/版本探测失败时先失败；`--allow-missing-swift` 仅允许已知 Swift fixture skip、输出 `LOCAL_PARTIAL_NOT_NATIVE_PASS`，且 CI 禁止；空 suite、失败/error、expected failure、未知 skip 均不能通过。runner 身份绑定 HEAD/manifest，并在结束时再次核对。
- `verify_combined_manifest.py`：exact BASE28 delta、Node24 transport/restore、固定 Music_CURRENT hash、历史 Music/prerequisite hash、ReadCC61 review input delta/hash 和 review/build identity 仍在；native 状态保持 pending，没有把 source review 冒充 native PASS。
- 最新 harness 的 scheme 只从 `xcodebuild -list -json` 实际列出的 package/package-`-Package`/`IDJNativeUI` 候选中选；设备只选已存在且 available 的 iPhone Simulator，不创建、删除或擦除 simulator；summary 要求恰好 3 tests、3 passed、0 failed/skip/expected failure；xcresult/input/log/head/manifest 在 seal/verify 时重新绑定。
- 本地离线执行：`test_channel_search_native.py` 7 tests PASS；`test_readcc61_validation_runner.py` 16 tests PASS；`test_readcc61_manifest.py` 9 tests PASS；shell 语法检查 PASS。
- 当前接线：`scripts/build_trollstore_test.sh:47-55` 在选定 Xcode 后先运行 ReadCC61 require-swift，再运行 native harness 和 `channel_search_native_evidence.py verify`；workflow portable tests 已包含 native offline test，artifact 已包含 `trollstore-output/channel-search-native/`。

## 最终限制

未发现 P1，也未发现可证明“编译器缺失误报通过、fixture skip 冒充通过、BASE/Node/Music 被削弱、身份/hash 循环、模拟器不安全删除、0 测试假通过或显然错误 Mac 接口”的源码证据。上述 P2 是唯一高置信门禁/发布卫生问题。由于没有 Mac 环境，未审成品的真实 `xcodebuild -list` 输出、实际 scheme、XCTest testCount、xcresult 内容及 native log，也不能声称 UIKit native tests passed。
