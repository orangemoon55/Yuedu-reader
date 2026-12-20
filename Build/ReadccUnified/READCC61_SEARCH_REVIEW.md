# 搜索与发现 UI 独立复核

## 结论

**未发现可确认的新增阻塞项。** 在限定变更内，未发现确定性的 Swift 类型/API 编译错误，也未找到足够证据认定新增了来源/搜索路由中断、sheet 无限重开或父层导致输入无法打字的问题。此结论不等于已通过 Swift 编译或真机验证。

基线：`b7655d4c`；审计对象：指定的搜索、发现来源选择、`LocalNavigation` 新增 overlay/runtime 路径、`SitesView.mobileSiteHeader/discoveryRoot` 及 `Store` 搜索意图变更。只读查看必要的本地类型及调用方，未修改源码，未联网、提交、构建或检查 manifest；未审播放器。

## 关键核对

- **搜索标签与源搜索没有被简单替换掉。** `LocalFilmSearchHub.swift:25–59` 用独立 cover 承载目录搜索；`Store.swift:994–1004` 仍执行真实源搜索并发布 `sourceSearchIntent`。Hub 同时处理进入搜索标签及标签已激活时的新意图；关闭 cover 本身没有无条件再次展示的回调。`returnToTab`、`chooseSources` 也确实接入了 cover 内容。
- **新增类型和调用签名相符。** 核对了 `SiteView(discoveryRoot:)`、选择器 `Choice` 新分支、运行时环境值、sheet 的 `Identifiable` 类型，以及目录条目的 `date: String?`、`rating: Double?`、`Codable` 定义；未发现缺失成员、参数标签错误或明确不可用的新 API。
- **发现选择器未继承底层页面的禁用状态。** `LocalNavigation.swift:133–139` 的禁用/命中限制施加在 retained RouteStack；新增选择器挂在外层 `overlayPreferenceValue`，不在该禁用子树中。键盘状态也未加入 stack identity。两处 UIKit 输入桥均保留 marked-text 检查，未看到新增的父层强制失焦或按键盘状态重建输入路径。
- **覆盖层选择/取消存在闭环。** `closeDiscoverPicker` 先清除 presented，再隐藏 overlay；隐藏回调经 `completeSourceSelection` 消费选择、释放 `blocksInput` 后才切站点或打开管理页。没有发现循环 present 路径。目录 idle 只请求真实人物数据；输入后的电影/剧集/人物仍由真实分组结果生成，最近打开来自已持久化条目。

## 已执行检查

- `python3 -B scripts/test_rex_search_ui.py`：8 通过，1 跳过。
- `python3 -B scripts/test_discover_page_ui.py`：4 通过，1 跳过。
- 限定补丁的 `git diff --check`：无输出。

两项跳过均因本机无 `swiftc`。上述 Python 测试是静态契约检查，不是 Swift 类型检查或设备 UI 测试；本报告未将其当作编译通过证据，也未把缺少真机本身列为缺陷。
