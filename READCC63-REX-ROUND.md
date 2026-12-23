# ReadCC 63 · Rex 影视复刻继续轮次

时间：2026-12-24
工作树：`/var/minis/workspace/readcc63`
基线：`e29712d3`

## 本轮完成

- **搜索来源返回修复**：从站点榜单直接搜源时记录原页面；目录搜源和站点直达使用不同返回行为，不再回到旧的首页/搜索来源。
- **我的页根路由修复**：`去发现` 复用 `selectHome()`，会清理旧首页详情栈，不再显示上一次残留的影片详情。
- **人物页降级筛选修复**：资料请求失败时，已知作品仍按电影/剧集类型筛选；没有完整 credits 时不显示无效的贡献类型筛选。
- **续播竞态修复**：观看记录绑定页面 owner；页面离开、切 tab 或失去激活时取消对应请求。Store 增加 playback intent token，迟到的历史、正片、预告解析结果不能覆盖新播放意图。
- **详情页待看票根**：使用 TMDB catalog identity（`mediaType + id`）保存本机待看，不伪造 provider/source/playback identity；加入后有票根反馈。
- **Rex 风格追剧进度**：分季页显示真实 TMDB 集数、剧照、片名、时长和已看角标；进度弹层支持滚动定位、单集勾选、全选、取消全选、显式保存和未保存退出确认。仅保存本季标记 delta，不修改实际观看续播历史。
- **我的页待看与追剧入口**：本机数据独立于 provider favorites；可分开查看待看/追剧、回到上次标记季、清除追剧标记。

## 验证

- ReadCC 全量离线门禁：14 套，**162 tests，全部通过**；结果为 `LOCAL_PARTIAL_NOT_NATIVE_PASS`。
- Rex 影视复刻契约：**14/14 通过**。
- Swift Tree-sitter 结构检查：28 个改动 Swift 文件，`new_parser_diagnostics=false`。
- `git diff --check`：通过。
- 未完成：本环境无 `swiftc`、Xcode、iOS 模拟器，未做原生编译、真机 UI 和真机播放验收；不能把本轮称为 native pass。
- 播放器/KSPlayer/FFmpeg/Py 内核未改；只在播放请求提交层增加 token 保护。

## 关键文件

- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/FilmShelf.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/FilmShelfState.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/FilmProgressSheet.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/FilmSeasonRail.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverDetailView.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/Store.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalNavigation.swift`
- `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalFilmSearchHub.swift`
- `scripts/test_rex_film_replica.py`
