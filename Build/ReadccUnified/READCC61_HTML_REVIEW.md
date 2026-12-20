# HTML 移除最终只读审查

- **结论：无确认的 P1/P2 阻塞。** 这不是 native build 通过声明。
- 审查基线 HEAD：`b7655d4c`；工作树仍含其他未提交搜索/播放器改动，均未修改。
- `YingxiaFilmUI` target 排除的 6 个 `LocalHTMLHome*.swift` 文件及 SDK JS：对保留 Swift 源全量检索，未发现其定义符号被仍编译的 UI 代码引用；保留 Core 的 `LocalHTMLHomeStore` / `HTMLHomePlayback` 及 `MediaPush.Record` DTO 能满足存档类型引用。
- 启动偏好 `lastHTML` 被 `LocalHomeDestination` 解码为 `.home`，且不在可选 `allCases`；`LocalNavigation` 仅自动恢复 `lastSite` / `lastPython`。全仓生产调用检索未见调用 `LocalHTMLHomeStore.load/html/restoreStartup`，也未见遗留 HTML bridge/browser 的其他可达入口。
- 历史回放：`resume`、`resumeHistory` 和 `historyClient` 均先拒绝 HTML 记录；识别 `html-media-` ID，并以本地 Record 的 `requiresHTMLSelection` / `htmlHome` 覆盖旧 DTO 缺字段情形。拒绝前不会再走网页解析或旧地址播放；记录/DTO仍保留供兼容读取。
- 普通路径未被上述排除命中：订阅 website 的 `ConfigCenterView` 入口仍在，普通本地 URL/网页嗅探仍走 `LocalMediaLibrary`，应用内通用 WKWebView 亦未排除。
- 未运行 build / 测试；只做静态引用与入口审查，不能据此断言 native 编译通过。
