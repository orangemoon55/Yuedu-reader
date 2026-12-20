# 播放器控件与解码修复报告（最终）

基线：`b7655d4c`。已完成源码接线、独立审查P1修复及离线回归。未 commit/push，未改 manifest/build/version，未发布、云构建或付费操作。未修改搜索、首页、海报 toolbar；共享工作树其他 agent 的改动不计入本报告。

## 一、定位与根因

- 截图实际路径：影视 iOS `PlayerView → MobilePlayerView → IOSPlaybackSession → KSPlaybackEngine → KSMEPlayer`。Xcode链接的是 `Packages/YingxiaFilmUI` 导出的 KSPlayer，源码在其 `Vendor/KSPlayer`，不是顶层同名旧包。全屏及内嵌共用影视会话。
- 阅读视频另用 `Modules/Features/Reader/Video/VideoPlaybackController + NativeKSVideoKernel`；短剧另用 `IDJNativeUI/STV/Playback/PlaybackCoordinator` 的 AVPlayer/MPV引擎及线路阶梯。它们不共享截图五按钮/影视会话，本次不盲改独立回退。
- 原五按钮虽同字体/44pt frame，AirPlay和气泡与圆形SF Symbols实际图形边界不同。仅统一frame不能解决视觉大小。
- 原首开 `KSPlaybackFailure` 不换后端，曾出画面才原样重建一次；其他错误却笼统恢复。auto/hardware同配置且底层隐式转FFmpeg，无法保证手动固定或避免重复尝试。
- 原setDecoder没有UI消费者，“请切换解码方式”失败页却只有重试与关闭。

## 二、实现

### 五按钮视觉与交互

新增 `PlayerToolbarGlyph.swift`，对实际symbol使用 `resizable + scaledToFit`，统一24pt图形盒、44×44pt目标、regular/monochrome。投屏、弹幕、比例、音轨、更多全部使用同一组件，保持顺序与8pt间距、原功能、选中反馈、无障碍标签及identifier；装饰图形不单独朗读。原标题/换行及清晰度、选集、倍速等保留。

### 解码政策与手动入口

- 新纯Foundation `PlaybackDecoderPolicy.swift`：自动偏好与真实硬件/软件后端分离。自动先硬解，仅确证解码失败才换未尝试、可用软解；每媒体每后端一次，ready/成功不清计数，无自动切回或无限重试。
- 手动硬解/软解固定；重新选择同一项可主动重开，选择自动明确开启新一轮。新媒体、换集、换画质、碟片换标题清轮次，保留用户偏好。
- 不匹配本地化错误文案。仅结构化终止解码回调或明确codec代码触发轮换；取消/HTTP/网络/受保护内容优先否决。未知、demux/read、音轨/字幕、仅无画面超时不当作解码兼容失败。
- 影视关闭底层隐式VT→FFmpeg切换，由会话统一记账；手动硬解不可用明确失败，反交错不得偷偷改成软解。其他KS消费者保持默认行为。Native-only Dolby排除普通软解，未进行DRM/加密绕过。
- 新 `PlayerDecoderMenu.swift` 实际接入横屏更多、竖屏/内嵌面板栏、全屏及内嵌失败页，提供自动/VideoToolbox/FFmpeg、勾选、不可用状态和无障碍当前值；不是将画质/视轨冒充解码器。补齐该包现有en、ja、zh-Hans、zh-Hant资源。

### 会话安全

保留 `pendingResume ?? position`、轨道、速度及暂停意图；另存失败前暂停状态，避免手动恢复继承错误层强制暂停。重开作废generation及旧恢复/准备/cache任务，保留openID、核心identity、mediaID、音频lease隔离；会话ready/finished校验当前mediaID。采样触发新打开后立即return，失败核心重复结束不触发下一集。

## 三、独立审查P1与修复

已读取 `PLAYER-INDEPENDENT-REVIEW.md` 并确认问题成立：实际 `.formatOpenInput/.readFrame` 的NSError underlying是KSPlayer Swift struct `AVError`，原生数值在 `.code`，直接桥接NSError会丢失。先前只在解码帧失败分支规范化，输入/读帧不经过，导致分类器及drop gate均漏识别真实断网；原Linux errno字面量也不适用于Apple。

修复：

1. 新vendored `AVPlayer/KSPlayerErrorNormalization.swift`，在 `KSPlaybackEngine.finish` 的KS→会话边界递归规范化；先识别Swift AVError，再桥接NSError，保留外层错误与metadata，将原生cause写为 `KSPlayer.NativeIO/code`。有深度/循环保护，不把输入错误标为codec错误。
2. `PlaybackDecoderFailurePolicy` 和 `PlaybackDropRecovery.isDrop` 消费同一规范化原因，共用平台 `POSIXErrorCode` 网络集合（Apple超时/重置值不是Linux数值），识别超时、重置、断连、拒绝连接、不可达等。HTTP、AVERROR_EXIT、ECANCELED仍否决；EIO本身不假定为网络。
3. 网络恢复仍经原有有界recoverPlayback，未恢复宽泛“任何错误都重试”。诊断只增加已知NativeIO域及数字，不输出媒体URL。
4. 新真实包装fixture由生产源码逐字提取 `AVError`、KSPlayerErrorCode及两个NSError构造器，实际用 `NSError(errorCode: .formatOpenInput/.readFrame, avErrorCode:)` 构造错误，经生产normalizer、classifier、drop gate验证；不是只手工造NativeCodec。仅av_strerror显示文案适配为stub，不改状态码/构造算法。

## 四、文件范围

- 影视UI/会话：`MobilePlayer.swift`、`PlayerView.swift`、`IOSPlaybackSession.swift`、`KSPlaybackEngine.swift`、`PlaybackFailureDiagnostics.swift`；新增 `PlayerToolbarGlyph.swift`、`PlayerDecoderMenu.swift`。
- 核心：新增 `PlaybackDecoderPolicy.swift`，修改 `PlaybackDropRecovery.swift`；四种现有语言 `Localizable.strings`。
- 实际vendored KS：`AVPlayer/KSOptions.swift`、新增 `KSPlayerErrorNormalization.swift`、`MEPlayer/MEPlayerItemTrack.swift`、`FFmpegAssetTrack.swift`。最后一项仅公开现有只读native需求能力。
- 测试：新增 `scripts/test_player_decoder_policy.py`、`fixtures/player_decoder_policy.swift`、`fixtures/player_native_error_wrapper.swift`；更新player58/59过时“引擎不得修改”UI-only断言为实际政策接线检查，其余布局检查保留。

## 五、真实回归证据

改前先跑：player59 8通过；阅读8通过/1 Swift SKIP；短剧11通过。

最后执行（含独立审查P1修复）：

| 命令 | 结果/证据范围 |
| --- | --- |
| `python3 scripts/test_player_decoder_policy.py` | 12项：10通过、2 Swift fixture SKIP |
| `python3 -m unittest discover -s scripts -p 'test_player*.py'` | 26项：24通过、2 SKIP（包含上述12项，不重复累计） |
| `python3 scripts/test_reading_player_ui.py` | 9项：8通过、1 Swift SKIP |
| `python3 scripts/test_shortdrama_player_ui.py` | 11项全部通过 |
| `python3 scripts/check_media_fixes_syntax.py` | 相对HEAD无新增Swift Tree-sitter诊断；`native_compilation: false` |
| `git diff --check` | 通过 |

本机没有swiftc/Xcode。生产policy和真实AVError包装fixture均明确SKIP，未编译/执行，未冒称native通过。源码契约/语法树检查不等于Swift类型检查、原生播放、SF Symbols视觉或VoiceOver验收。人工核对了实际包链接、改动回调全部消费者、原生错误真实包装、平台errno与只读轨道能力。

## 六、确证与未知

- 确证：真实三条player路径、截图源码根因、影视手动菜单完整接线、有限轮次/错误否决/代际防线，以及上述离线结果。独立审查指出的真实输入错误包装P1已修复并加真实构造器fixture。
- 未知：截图4K MKV的具体codec及实际底层错误；仅截图不能证明某后端必能播放。硬件支持、软解性能和恢复体验需设备媒体样本验证。
- 图形使用统一实际缩放/命中度量，但系统SF Symbols版本和光学重量仍需截图验收，不以静态检查代替肉眼结果。
- 阅读/短剧保持原独立回退，未声称它们也接了影视policy。无未接线的影视解码按钮；原生编译/设备行为是待验收边界，不是已通过项目。

## 七、验收步骤

1. 在Mac运行新Python测试，确认两个生产Swift fixture实际执行而非SKIP；使用既有sim.sh/xctest.sh解析当前可用Xcode/设备并编译目标，不改发布配置。
2. iPhone/iPad横屏影视比较投屏/弹幕/比例/音轨/更多图形边界、中心距离及44pt命中；验证窄屏/大字号换行和各原功能、选中态、VoiceOver标签。
3. 横屏更多、竖屏/内嵌栏及两种失败页都可找到解码方式；验证硬件/软件勾选与固定、重复选择主动重试、重新选自动开启新轮。
4. 普通未加密硬解不兼容/软解可播样本，从历史位置起播，只出现一次硬→软；验证位置、轨道、倍速和暂停保留，成功后不自行切回；两后端失败后稳定错误，不循环。
5. 重点P1：播放中断网/连接重置/超时，真实formatOpenInput/readFrame错误诊断保留NativeIO原生码并走既有有限网络恢复，不轮换解码器；HTTP403/404、AVERROR_EXIT/取消不重试，EIO未知错误不冒充网络。
6. 轮换/恢复期间快速换集、换画质、关闭/重新开，验证旧ready/error/seek不覆盖新媒体，关闭后不出声或重试；新媒体轮次清空、手动偏好保留。
7. Native-only Dolby不尝试普通软解；受保护内容不走兼容绕过；阅读/短剧回归原有正常播放与引擎/线路选择。
