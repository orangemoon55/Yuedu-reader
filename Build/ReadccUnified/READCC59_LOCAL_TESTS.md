# ReadCC 59 排查与本地回归记录

- 项目：`/var/minis/workspace/readcc`
- 基线：ReadCC 58，本地基线提交 `b0db55d98d731d94f091ae77bc12e2685a749107`
- 候选版本：1.0.3 (59)
- 此记录对应本地源码修改；提交和 IPA 成功与否另按 GitHub Actions 结果确认。

## 问题排查结论

- 用户报告影视搜索点作品会退出，但没有提供设备 IPS/crash report，也未能在本地设备复现。**根因仍未确诊。** 本次不把任何静态风险宣称为这次退出的既定根因。
- 排除了“搜索目标明显缺少 Store 注入”这一说法；已有路由外层注入同一个长期存活 Store。没有盲目创建第二个 Store 或更改 Perception/TaskLocal 兼容层。
- 找到并修复来源选择与 source-keyed 导航栈重建/弹层关闭交叠的源码顺序：稳定 owner 暂存选择，系统 sheet 真正 `onDismiss` 后才切换来源。
- 找到首屏和分页对 TMDB 结果身份处理不一致；改成共用稳定键、保序首项优先合并。
- 找到详情文本可过长且在视图派生属性中反复同步处理的风险；使用输入先限幅、一次归一化、Sendable 展示快照并放到 detached 任务。
- 找到有限但超 `Int` 范围的媒体 runtime 转换与远端剧集 offset/累计算术可能溢出的安全缺口；改用 exact 转换和 checked arithmetic。
- 找到短剧 pager 复用字符串/滚动位置反馈容易与横向内容、布局 ID 混淆；切换为 typed outer-page ID、单选中状态、滚动报告守卫、固定裁切页宽、目录变化与旋转重新锚定。输入目录重复项也稳定去重。
- 搜索 UI 以图示为参照改为全宽摘要列表和类型/分类/年份本地筛选；站点筛选、分组、失败/暂停状态和翻页均保留。筛选明确只作用于已返回数据，不额外发请求。
- 同片名聚合仅使用规范化精确标题（保留年份、标点、季号；不把 action/folder 合并为可播放标题），聚合仍保留源级独立 Video。用户选来源后使用返回的最高画质提示/对应剧集，并进入原有详情与播放器；未提供的分辨率/评分不编造。
- 保留 build 58 横屏片名艺术字、媒体徽章、宽松间距及原播放器内核行为。

## 本地回归

执行器：`python3 -B /var/minis/workspace/run_readcc59_local_tests.py`

- **13/13 测试套件通过**。逐套命令输出和记录在当前工作区 `/var/minis/workspace/readcc59-test-logs/`，汇总 `SUMMARY.md`。
- 包含：来源 picker 9项（8 pass、1 Swift owner harness skip）；短剧 pager 9项（8 pass、1 production Swift harness skip，另 96 组合与66显式事件 Python模拟通过）；影视搜索展示14项；数值安全7项（6 pass、1 Swift harness skip）；详情限幅4项（3 pass、1 Swift harness skip）；播放器 build58 兼容6项；播放器59 6项；ReadCC56集成8项；配置中心1项；Python导入1项；音乐导航1项；旧版readcc232 6项（1 Swift skip）；readcc55 9项（2 Swift skip）。
- 当前 iSH 无 `swiftc`，以上 Swift runtime harness 明确跳过；本地未执行 Swift 类型检查、iOS/Xcode 编译、UIKit/WebKit、短剧原生 XCTest 或设备复现。禁止把源码契约测试/模拟写成原生测试通过。
- `scripts/verify_combined_manifest.py` 精确BASE清单门禁已验证通过（2421 owned paths，Music86 86项基线未改变，native evidence仍 pending）。
- `bash -n scripts/build_trollstore_test.sh`、`git diff --check` 与Python脚本语法检查在提交前分别执行。

## 仍需 CI / 真机验收

- ReadCC workflow 同次执行中会使用 Xcode 27，运行能编译的 Swift fixtures 和真实短剧包 XCTest，然后编译完整 unsigned app、验证Mach-O/包/签名策略。只有同一 run 全部成功，才算 IPA 构建成功。
- 仍需真机观察短剧横滑选中、Python来源跳转、同名来源列表及自动播放画质、搜索筛选流式/翻页、作品点击后详情、详细IPS/crash若仍退出，以及横屏播放器徽章。
- 无设备日志前，点击闪退根因仍为 `UNCONFIRMED`。
- 产物为 `UNSIGNED_NO_TEAM`、不含团队证书、provisioning profile 或签名；不能承诺可安装在未侧载的原生设备。
