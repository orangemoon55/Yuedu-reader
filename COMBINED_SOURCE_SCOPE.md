# Readcc Music + Short Drama + Film: exact source scope

Base: `28d590a6813d2df7f8cc78389ec9f5e710349381`. Build context: `readcc-unified-20261207-2218`.
Historical sections below retain their dated decisions and are not the current61 acceptance. The current candidate is ReadCC 1.0.3(61), reviewed for native validation only; see the final 2026-12-21 section and READCC61_SOURCE_REVIEW.json. Music86 and existing approved Music exceptions remain unchanged.
Source acceptance does not imply Swift/iOS test success, App/device usability, or permission to spend on CI; remote dispatch requires separate user approval.
This scope file has no self-digest; its exact digest is stored in the manifest. The manifest digest is sealed in external transaction/CI receipts.

| Path | Category | Owner | Reason |
|---|---|---|---|
| `.github/workflows/trollstore-test.yml` | build | AA1FBEC3-3B20-492D-ABD7-E5924788B744 | Combined-source workflow; fetch-depth: 0 preserves BASE28 history for the exact source gate before native tests and unsigned build. |
| `Build/ReadccCombined/MUSIC86.json` | provenance | historical-combined-reviewed | Immutable original Music86 and verified upstream116 input manifests. |
| `Build/ReadccCombined/PREREQUISITES17.json` | provenance | historical-combined-reviewed | Exact historical prerequisite source member hashes. |
| `Build/ReadccCombined/UPSTREAM_116_INPUTS.json` | provenance | historical-combined-reviewed | Immutable original Music86 and verified upstream116 input manifests. |
| `Build/ReadccUnified/Film/LICENSE-NODE` | film-license | 90AEA6B8/CF4F20EF | Exact official NodeMobile v18.20.4 arm64 dependency and complete unabridged upstream component notices; replaces unknown IPA-derived runtime |
| `Build/ReadccUnified/Film/NODE-FIRSTPARTY-MIT.txt` | film-license | A47F4C8A | Full MIT text; explicitly not full bundled third-party LICENSE |
| `Build/ReadccUnified/Film/NODE_PROVENANCE.json` | film-license | 90AEA6B8/CF4F20EF | Exact official NodeMobile v18.20.4 arm64 dependency and complete unabridged upstream component notices; replaces unknown IPA-derived runtime |
| `Build/ReadccUnified/Film/NodeMobile.framework/Headers/NodeMobile.h` | film | A47F4C8A | Existing arm64 CatVod runtime payload; downstream strips Mach-O signature before unsigned conveyance |
| `Build/ReadccUnified/Film/NodeMobile.framework/Info.plist` | film | A47F4C8A | Existing arm64 CatVod runtime payload; downstream strips Mach-O signature before unsigned conveyance |
| `Build/ReadccUnified/Film/NodeMobile.framework/LICENSE-NODE` | film-license | 90AEA6B8/CF4F20EF | Exact official NodeMobile v18.20.4 arm64 dependency and complete unabridged upstream component notices; replaces unknown IPA-derived runtime |
| `Build/ReadccUnified/Film/NodeMobile.framework/Modules/module.modulemap` | film | A47F4C8A | Existing arm64 CatVod runtime payload; downstream strips Mach-O signature before unsigned conveyance |
| `Build/ReadccUnified/Film/NodeMobile.framework/NodeMobile` | film | 90AEA6B8/CF4F20EF | Exact official NodeMobile v18.20.4 arm64 dependency and complete unabridged upstream component notices; replaces unknown IPA-derived runtime |
| `Build/ReadccUnified/Film/PROVENANCE.json` | film-license | A47F4C8A | Exact binary transformation and input provenance; no legal/native pass claim |
| `Build/ReadccUnified/Film/README.md` | film-license | 90AEA6B8/CF4F20EF | Exact official NodeMobile v18.20.4 arm64 dependency and complete unabridged upstream component notices; replaces unknown IPA-derived runtime |
| `Build/ReadccUnified/SOURCE_REVIEW.json` | provenance | CF4F20EF | Main-reviewed unified distribution/provenance and explicit film ownership regression; no native PASS inference |
| `COMBINED_DISTRIBUTION.md` | license | CF4F20EF | Main-reviewed unified distribution/provenance and explicit film ownership regression; no native PASS inference |
| `COMBINED_SOURCE_SCOPE.md` | license | CF4F20EF | Generated explicit path/ownership scope; own hash sealed externally by final manifest |
| `Modules/Core/Video/VideoChapterLink.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Features/CatVod/CatVodMoviePage.swift` | film | A47F4C8A | Complete film-only source/catalog/detail/episode/player path; no upstream branded assets |
| `Modules/Features/CatVod/FilmCatalogView.swift` | film | A47F4C8A | Complete film-only source/catalog/detail/episode/player path; no upstream branded assets |
| `Modules/Features/CatVod/FilmHubRootView.swift` | film | A47F4C8A | Complete film-only source/catalog/detail/episode/player path; no upstream branded assets |
| `Modules/Features/CatVod/FilmPlayerView.swift` | film | A47F4C8A | Complete film-only source/catalog/detail/episode/player path; no upstream branded assets |
| `Modules/Features/CatVod/YingxiaCatVodPlaybackSession.swift` | film | A47F4C8A | Complete film-only source/catalog/detail/episode/player path; no upstream branded assets |
| `Modules/Features/Music/CodaMusicDestination.swift` | integration | A47F4C8A | Coda/TTS/short-drama takeover closes film; music packages untouched |
| `Modules/Features/Music/MediaHubKind.swift` | integration | A47F4C8A | Retain music and independent short drama; add film to home/library quick menus |
| `Modules/Features/Music/MediaHubRootView.swift` | integration | A47F4C8A | Existing navigation owner remains unchanged |
| `Modules/Features/Reader/Video/KSVideoSurface.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Features/Reader/Video/NativeKSVideoKernel.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Features/Reader/Video/VideoPlaybackController.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Features/Reader/Video/VideoPlayerView.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Features/Reader/Video/YingxiaReadccSubtitleInfo.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/CatVod/CatVodCatalog.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/CatVod/CatVodContent.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/CatVod/CatVodHostScript.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/CatVod/CatVodRuntime.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/CatVod/MediaHubLibrary.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/CatVod/MediaPreferences.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/Md5Sources/Md5Source.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Modules/Services/Md5Sources/Md5SourceImportModel.swift` | film | A47F4C8A | Minimal CatVod production dependency import; old source unchanged |
| `Packages/CodaMusic/Package.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Core/API/PlatformMusicAPI.swift` | required-navigation-fix | historical-combined-reviewed | 历史Collections/PlaylistDetail依赖providerArtist/providerPlaylist/restore/routeID |
| `Packages/CodaMusic/Sources/Coda/Core/API/Providers/ProviderModels.swift` | required-navigation-fix | historical-combined-reviewed | 历史PlatformMusicAPI及Collections依赖ProviderPlaylist.isChart |
| `Packages/CodaMusic/Sources/Coda/Core/Player/Unblock/CustomSource/CustomSourceStore.swift` | required-music-prerequisite | historical-combined-reviewed | 原86媒体库:207/221调用scriptURL；HEAD未定义 |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaCustomSourceRuntime.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaDeviceMediaLibrary.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaDeviceMediaStore.swift` | required-music-prerequisite | historical-combined-reviewed | 原86媒体库:200/213/222需要remoteScriptDownloadLimit、bindSourceURL、refreshSource |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaLXImportValidation.swift` | required-music-prerequisite | historical-combined-reviewed | 上述历史DeviceMediaStore.validateScript调用新验证器 |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaPinnedHTTP.swift` | required-music-prerequisite | historical-combined-reviewed | 原86Runtime:55需要perform(...timeout:)；HEAD无timeout参数 |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaScriptHTTPResponse.swift` | required-music-prerequisite | historical-combined-reviewed | 历史PinnedHTTP使用CodaScriptHTTPResponse.Stream |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaSourceCryptoBudget.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/CodaSourceNetworkPolicy.swift` | required-music-prerequisite | historical-combined-reviewed | 历史PinnedHTTP需allowedRequestURL/allowedRequestMethod/requestMethodAllowsBody/validateRequestHeaders |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/LocalMusicLibrary.swift` | required-navigation-fix | historical-combined-reviewed | 历史LibraryView/Collections依赖favoriteArtists/favoritePlaylists及收藏实体方法 |
| `Packages/CodaMusic/Sources/Coda/Core/Storage/SettingsManager.swift` | required-music-prerequisite | historical-combined-reviewed | 原86媒体库:32调用迁移方法；HEAD无此方法 |
| `Packages/CodaMusic/Sources/Coda/DesignSystem/ButtonStyles.swift` | required-navigation-fix | historical-combined-reviewed | 历史本机详情调用codaTouchTarget；HEAD未定义 |
| `Packages/CodaMusic/Sources/Coda/Features/Detail/CodaLocalPlaylistDetailView.swift` | required-navigation-fix | historical-combined-reviewed | 确认过的系统返回及固定工具条，取消自定义pop挂载 |
| `Packages/CodaMusic/Sources/Coda/Features/Detail/PlaylistDetailView.swift` | required-navigation-fix | historical-combined-reviewed | 确认过的在线歌单取消自定义pop挂载 |
| `Packages/CodaMusic/Sources/Coda/Features/Navigation.swift` | required-navigation-fix | historical-combined-reviewed | 确认过的绑定path/localCollection及系统Back路由 |
| `Packages/CodaMusic/Sources/Coda/Features/Pages/CodaCustomSourceSection.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Features/Pages/CustomSourcesSection.swift` | required-music-prerequisite | historical-combined-reviewed | 原86设置Section:45/99/104需要beginLinkImport、beginBinding、refresh |
| `Packages/CodaMusic/Sources/Coda/Features/Pages/IDJMusicSourcesSettingsView.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Features/Pages/LibraryView.swift` | required-navigation-fix | historical-combined-reviewed | 确认过的NavigationLink(value:)本机收藏路径 |
| `Packages/CodaMusic/Sources/Coda/Features/Pages/LocalMusicCollections.swift` | required-navigation-fix | historical-combined-reviewed | Navigation/LibraryView/PlaylistDetail依赖ProviderSaved*、LocalEntityFavoriteButton及本机实体类型 |
| `Packages/CodaMusic/Sources/Coda/Features/Pages/SettingsView.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Resources/CodaLegal/ThirdPartyNotices/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Resources/CodaLegal/ThirdPartyNotices/iDuanJu-8c7bea88/PROVENANCE.json` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Resources/CodaLegal/ThirdPartyNotices/iDuanJu-8c7bea88/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Resources/CodaLegal/ThirdPartyNotices/iDuanJu-8c7bea88/UPSTREAM-LICENSE` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Resources/CodaLegal/ThirdPartyNotices/iDuanJu-8c7bea88/UPSTREAM-README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Sources/Coda/Resources/CodaLegal/ThirdPartyNotices/iDuanJu-8c7bea88/UPSTREAM-THIRD_PARTY_NOTICES.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/Tests/CodaCoreTests/CodaLXBridgeCompletionTests.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/ThirdPartyNotices/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/ThirdPartyNotices/iDuanJu-8c7bea88/PROVENANCE.json` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/ThirdPartyNotices/iDuanJu-8c7bea88/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/ThirdPartyNotices/iDuanJu-8c7bea88/UPSTREAM-LICENSE` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/ThirdPartyNotices/iDuanJu-8c7bea88/UPSTREAM-README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/CodaMusic/ThirdPartyNotices/iDuanJu-8c7bea88/UPSTREAM-THIRD_PARTY_NOTICES.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/LICENSE` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/PROVENANCE.json` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Package.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/IDJBoundedZlib.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/IDJCrypto.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/IDJEngine.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/IDJHostBridge.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/IDJSourceRuntime.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/Resources/CodaCompatibility.js` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Sources/IDJMusicSources/Resources/LXBootstrap.js` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/THIRD_PARTY_NOTICES.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/Tests/IDJMusicSourcesTests/IDJSourceRuntimeTests.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/UPSTREAM_QUICKJS.patch` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/LICENSE` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/LICENSE-quickjs-ng.txt` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Package.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/builtin-array-fromasync.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/cutils.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/cutils.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/dirent_compat.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/idj_sandbox.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/include/idj_sandbox.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/libregexp-opcode.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/libregexp.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/libregexp.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/libunicode-table.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/libunicode.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/libunicode.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/list.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/quickjs-atom.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/quickjs-c-atomics.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/quickjs-opcode.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/quickjs.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/quickjs.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/xsum.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/Packages/QuickJS/Sources/CQuickJS/xsum.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/STV/Music/MusicLXSource.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/STV/Music/MusicSecondaryViews.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/STV/Plugins/PluginCrypto.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJMusicSources/originals/THIRD_PARTY_NOTICES.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/IDJShortDrama/LICENSE` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/NOTICE.md` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/PROVENANCE.json` | provenance | CF4F20EF | Main-reviewed unified distribution/provenance and explicit film ownership regression; no native PASS inference |
| `Packages/IDJShortDrama/Package.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDBuiltinVideo.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDCMS.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDContentFilter.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDHTML.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDHTTPWire.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDHostCodec.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDImporter.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDModels.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDNetworking.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDPersistence.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDPinnedHTTP.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDPluginPrelude.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDPluginProvider.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDPluginRuntime.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDPolicy.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDStore.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDTVBoxBootstrap.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDTVBoxEngine.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDTVBoxProvider.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Core/SDVideoManifest.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Resources/GPL-3.0.txt` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Resources/MPL-2.0.txt` | license | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Resources/NOTICE.md` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/Resources/PROVENANCE.json` | provenance | CF4F20EF | Main-reviewed unified distribution/provenance and explicit film ownership regression; no native PASS inference |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/IDJShortDramaAudioHost.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/IDJShortDramaView.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDCheckedMediaPolicy.swift` | test | historical-combined-reviewed | HLS VOD 子 URI重写和Range边界策略。 |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDCoverView.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDDetailView.swift` | short-drama-gpl | 90AEA6B8 | Preserve upstream grants and actual per-file attribution; not a legal certification |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDMediaAssetSession.swift` | test | historical-combined-reviewed | 独立 AVAssetResourceLoader，以 session bound local URL 阻断 direct remote media。 |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDPlayback.swift` | short-drama-gpl | historical-combined-reviewed | 播放器改用受控资源Session，stop/revoke 同步取消加载器。 |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDSourceViews.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Sources/IDJShortDrama/UI/SDUIComponents.swift` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/README.md` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/cms-detail.json` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/cms-import.json` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/cms-list-page1.json` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/cms-list-page2.json` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/cms-rss.xml` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/Fixtures/video.idjplugin` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/SDMediaLoaderTests.swift` | test | historical-combined-reviewed | 公共合成HLS/key/range fail-closed XCTest 源，不含真实媒体。 |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/SDPolicyTests.swift` | short-drama-gpl | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `Packages/IDJShortDrama/Tests/IDJShortDramaTests/SDStoreTests.swift` | short-drama-gpl | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `Packages/IDJShortDrama/UpstreamNotices/LICENSE` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/UpstreamNotices/README.md` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/IDJShortDrama/UpstreamNotices/THIRD_PARTY_NOTICES.md` | short-drama-gpl | historical-combined-reviewed | Independent GPL video module implementation/test/notice, provisional until author review. |
| `Packages/KSPlayer/LICENSE` | film-license | A47F4C8A | Preserve pinned upstream license/provenance |
| `Packages/KSPlayer/Package.swift` | film | A47F4C8A | Deterministic local package; exact existing FFmpegKit revision; no cwd fallback |
| `Packages/KSPlayer/README.md` | film-license | A47F4C8A | Preserve pinned upstream license/provenance |
| `Packages/KSPlayer/Sources/DisplayCriteria/DisplayCriteria.m` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/DisplayCriteria/include/AVDisplayCriteriaKS.h` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/KSAVPlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/KSOptions.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/KSPictureInPictureController.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/KSPlayerLayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/KSVideoPlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/MediaPlayerProtocol.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/AVPlayer/PlayerDefines.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Audio/AudioPlayerView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Core/AppKitExtend.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Core/PlayerToolBar.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Core/PlayerView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Core/UIKitExtend.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Core/UXKit.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Core/Utility.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/AVFFmpegExtension.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/AVFoundationExtension.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/AudioEnginePlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/AudioGraphPlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/AudioRendererPlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/AudioUnitPlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/CircularBuffer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/EmbedDataSouce.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/FFmpegAssetTrack.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/FFmpegDecode.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/Filter.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/KSMEPlayer.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/MEPlayerItem.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/MEPlayerItemTrack.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/MetalPlayView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/Model.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/Resample.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/SubtitleDecode.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/ThumbnailController.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/MEPlayer/VideoToolboxDecode.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Metal/DisplayModel.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Metal/MetalRender.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Metal/MotionSensor.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Metal/PixelBufferProtocol.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Metal/Shaders.metal` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Metal/Transforms.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Subtitle/AudioRecognize.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Subtitle/KSParseProtocol.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Subtitle/KSSubtitle.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Subtitle/SubtitleDataSouce.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/SwiftUI/AirPlayView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/SwiftUI/KSVideoPlayerView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/SwiftUI/KSVideoPlayerViewBuilder.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/SwiftUI/LiveTextImage.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/SwiftUI/Slider.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/BrightnessVolume.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/IOSVideoPlayerView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/KSMenu.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/KSPlayerItem.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/MacVideoPlayerView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/PlayerFullScreenViewController.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/PlayerTransitionAnimator.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/SeekView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/KSPlayer/Sources/KSPlayer/Video/VideoPlayerView.swift` | film | A47F4C8A | Vendored KSPlayer pinned bdfa2da + reviewed instance subtitle patch |
| `Packages/QuickJS/LICENSE-quickjs-ng.txt` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Package.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/README.md` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/builtin-array-fromasync.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/cutils.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/cutils.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/dirent_compat.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/idj_sandbox.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/include/idj_sandbox.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/libregexp-opcode.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/libregexp.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/libregexp.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/libunicode-table.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/libunicode.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/libunicode.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/list.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/quickjs-atom.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/quickjs-c-atomics.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/quickjs-opcode.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/quickjs.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/quickjs.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/xsum.c` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Packages/QuickJS/Sources/CQuickJS/xsum.h` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Tests/iOS/yuedu appTests/AddedFilmRemovalTests.swift` | test | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `Tests/iOS/yuedu appTests/FilmPlaybackOwnershipTests.swift` | test | CF4F20EF | Main-reviewed unified distribution/provenance and explicit film ownership regression; no native PASS inference |
| `Tests/iOS/yuedu appTests/MediaTabMenuTests.swift` | test | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `Tests/iOS/yuedu appTests/ReadccCodaLXBridgeCompletionTests.swift` | music86 | historical-combined-reviewed | Exact original installed Music path; protected bytes and mode. |
| `Tests/iOS/yuedu appTests/RemovedVideoUIBoundaryTests.swift` | test | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `Yuedu-Reader.xcodeproj/project.pbxproj` | integration | A47F4C8A | Local KS package/product and actual Node CopyFiles phase; strict signing settings preserved; build 52 |
| `Yuedu-Reader.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` | film | A47F4C8A | Retain all unified pins; add exact existing FFmpegKit pin; local KS has no remote pin |
| `scripts/build_trollstore_test.sh` | build | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `scripts/native_test_evidence.py` | build | skip-gate-fix-main | Classify skips from XCTest result records rather than compiler Metadata extraction warnings; keep strict xcresult counts, run identity and evidence verification |
| `scripts/test_native_test_evidence.py` | test | skip-gate-fix-main | 20 portable parser regressions for the observed AppIntents false positive and rejection of skipped, failed, empty, ambiguous and mismatched native evidence; not a native test result |
| `scripts/prepare_trollstore_test.py` | build | historical-combined-reviewed | Strict unsigned policy, actual fixture tests and mandatory pre-build/native-test gates. |
| `scripts/test_short_drama.sh` | build | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |
| `scripts/test_trollstore_packaging.py` | build | historical-combined-reviewed | Strict unsigned policy, actual fixture tests and mandatory pre-build/native-test gates. |
| `scripts/test_unsigned_policy.py` | build | historical-combined-reviewed | Strict unsigned policy, actual fixture tests and mandatory pre-build/native-test gates. |
| `scripts/unsigned_policy.py` | build | historical-combined-reviewed | Strict unsigned policy, actual fixture tests and mandatory pre-build/native-test gates. |
| `scripts/verify_combined_manifest.py` | build | B2219B72 | Actual disabled-import regressions, media routing assertions and same-run native-to-unsigned build contract |

## Excluded source versions

No whole live WIP, private subscriptions, signing credentials or unrelated Manga/Novel/Telegram implementation is included.
Excluded live-WIP version decisions remain as recorded in the manifest. A separately reviewed same-path adaptation is NOT a grant to copy that live version.
Original live candidate, old combined branch, original Music installation and historical role evidence are not modified.

## Claims and limitations

GPL/MPL/AGPL/MIT notices and per-file source records accompany the source. Unknown exact origination remains explicitly unknown; this is not legal certification.
The exact final full source archive must accompany the new IPA; an 87-path historical patch alone is not corresponding full source.
Native results are supplied by this build only. Old Music-only and failed Yingxia builds are not substituted.

## 2026-12-08 sign-settings amendment (PENDING_MAIN_REVIEW)

- `scripts/prepare_trollstore_test.py`: exact three-field absent-as-empty fix and allowlisted state-only diagnostics.
- `scripts/test_trollstore_packaging.py`: eight additional portable regression methods; never native PASS evidence.
- `Build/ReadccUnified/SOURCE_ACCEPTANCE.json`: amendment evidence and explicit main-review block; old SOURCE_REVIEW.json remains unchanged.
- Existing build trap and workflow already preserve the redacted diagnostic in always-uploaded build.log; neither is modified.
- Old run48024667490 actual identity value remains UNKNOWN. No absence or nonempty value is retrospectively asserted.

## 2026-12-08 explicitly approved music-symbol amendment

Only CodaDeviceMediaLibrary.swift is amended to resolve the two actual Xcode errors. The other85 original Music paths remain byte/mode exact. MUSIC86_ORIGINAL.json preserves the original ownership manifest; MUSIC86_AMENDMENT.json pins the one old/new entry. Existing sign-settings acceptance and prior results remain historical, not current native PASS. No player UI/navigation or media policy redesign is included. Exactly one new source snapshot and CI are authorized.

## 2026-12-09 approved CatVod subtitle compile correction

Only CatVodContent.safeExternalSubtitles is amended in three lines: explicit optional compactMap result and Foundation NSString path members. All source-declared subtitle URL/host/filter/deduplication policies remain unchanged. Build/ReadccUnified/CATVOD_SUBTITLE_ACCEPTANCE.json pins the old/new bytes and prior failing run. Previous native PASS is historical; this new source still requires real XCTest and App build. No paid runner or automatic redispatch is authorized.

## 2026-12-09 approved copied shaderc framework identifier correction

A final application build phase, after framework copying and before Xcode validation, normalizes only the copied libshaderc_combined.framework Info.plist CFBundleIdentifier from com.kintan.ksplayer.libshaderc_combined to com.kintan.ksplayer.libshaderc-combined. The helper is limited to the reviewed unsigned Debug iphoneos target, preserves other semantic plist values and executable SHA, and rejects unexpected identifiers or symbolic links. The existing dependency revision, binaries, signing policy, and Xcode validation remain unchanged. Seven portable regression tests run before real native package tests; portable tests do not prove native success. Build/ReadccUnified/SHADERC_BUNDLE_ID_ACCEPTANCE.json records the exact amendment. Exactly one new source snapshot and CI are permitted, without paid runners or failure redispatch.

## 2026-12-09 17:46 all-category long-press amendment

User requests that each content category can switch to every other category on long press. Reading, Music, Short Drama and Film share the same native context-menu contents, excluding the current category. Both reading home and bookshelf offer all three media destinations. Music's recommendation/explore/library bottom controls and its sidebar rows receive host-owned menu content without replacing their normal tap handlers. Film and Short Drama add a visible category menu in their existing toolbar with the same native long-press menu. The existing full-screen host changes its selected media in place; reading stacks, audio handover, provider rights and network-source policies are unchanged. Only two pre-existing Music UI files outside the protected Music86 set are amended; original MUSIC86 and previous provenance remain unchanged, with exact before/after UI overrides separately pinned in CATEGORY_SWITCH_ACCEPTANCE.json and the combined source manifest. The original source verifier remains byte-identical. No CI, device automation or installation is authorized by this source-only amendment; native verification remains pending. The already-delivered successful IPA is preserved, not relabeled as this revision.

2026-12-09 18:14 continuation: the bookshelf uses the same all-other-category menu with titles 书架/音乐库/短剧库/影视库. Library context is passed into the existing short-drama screen for its title and menu; ordinary taps, source management and playback authorization remain unchanged. This amendment does not add or claim a separate short-drama favorites/history storage feature.

## 2026-12-15 ReadCC 56 source amendment (native validation pending)

The user requested all four iPhone floating module docks to use the film dock's icon-only, enlarged-icon presentation; removal of the independent short-drama bottom search while retaining home and Find search; top-channel selection following horizontal page changes; automatic approval of plugin access without repeated prompts; direct in-app CatPaw configuration entry; and investigation of a configuration page that did not accept input. User messages and evidence are preserved in the handoff notes with their originating session IDs.

Included changes are limited to the exact path records in `COMBINED_SOURCE_MANIFEST.json`: icon size/visibility wiring and tests, short-drama navigation/search compatibility and source-following checks, CatPaw configuration routing using the current loopback port, event-only WebKit lifecycle/navigation diagnostics, the isolated Python namespace repair and offline regression, and plugin-scoped exact-host grants. Public host grants remain subject to IP-literal, scheme, port and private-address checks; the plugin request path now does an uncached DNS validation before each request, fails closed for empty DNS answers and mixed public/private results, and only tolerates the narrowly recognized all-synthetic RFC2544/Fake-ULA proxy response. URLSession still resolves separately, so DNS validation cannot eliminate connection-time rebinding (TOCTOU); this limitation is disclosed rather than treated as a security guarantee.

The screenshot/recording shows an HTML Quark Cookie form, not a JavaScript `prompt`. The cause of the missing keyboard / subsequent blank reload remains unproven. The changes add event-only lifecycle/navigation diagnostics and do not log URL, page text, form values, cookies, or credentials, nor inject script or force focus. A native CI build and real-device input/navigation test remain required. The unsigned IPA is a test artifact, not evidence of installation, playback, or runtime success.
## 2026-12-20 ReadCC 60 media-fix continuation (native validation pending)

The user requested fixes across reading, short drama and film: a stable single owner for a repeating 书山 login sheet; reading Search's original mixed rank/list plus large-cover presentation below an unchanged top bar; removal of the extra source-action strip; an independent film Discover tab that owns site browsing; real playback-source grouping on film search and poster detail pages; removal of the extra poster info strip; stable mixed short-drama search cells and an IME-safe channel search field; matching music dock glyphs; unified video-player gestures with reading's ±15 s transport in short drama; built-in reading video danmaku; tighter progress/badge spacing; and a bounded FFmpeg packet fix. The film toolbar line was not removed: the user later said "这条新增去掉" and the only newly added item was the source-action strip, which was removed from both discovery layouts. The exact requested controls in the film poster header have not been proven field-by-field.

Included changes are limited to the exact path records in `COMBINED_SOURCE_MANIFEST.json`. `MUSIC86_ORIGINAL.json` and the other 85 original music paths remain byte/mode exact; only the two previously approved UI files (`CodaMusicDestination.swift`, `GlassTabBar.swift`) were refreshed in `MUSIC_CURRENT.json` for the dock glyph/size alignment. The three new `ReadccMediaChrome` files are a value-only seek policy and 44 pt track; they do not own a player, audio session or transport.

Offline source contracts passed; there was no `swiftc`, Xcode build, simulator or device run in this container. The new Swift fixtures and the real short-drama XCTest remain for the workflow. The unsigned IPA is a test artifact and does not prove installation, IME behaviour, gesture arbitration, playback, danmaku matching or the user-reported mid-play decode failure is fixed.

## 2026-12-21 ReadCC61 reviewed source candidate (native pending)

The user requested Rex-inspired search, stable 46pt channel input, removal of book genre controls, native discover site selection and measured player glyphs/bounded decoder recovery. The later instruction removes HTML entirely from active UI/runtime targets: only cat/Python remain. Existing HTML storage/DTO files are retained, but startup/history do not instantiate their retired UI or cold resolver. Ordinary website configuration/login/URL playback is preserved.

The required-Swift CI runner and native UIKit component harness are NEW AND NOT EXECUTED ON THIS LINUX DEVICE. Their future results must be same-run/head/manifest evidence. The component harness does not cover the full App sheet or physical keyboard/IME behaviour. Full App simulator UI, real media decode/network recovery and device validation remain pending; old60 XCTest/build results are not reused. The local evidence explicitly distinguishes pass/skip and portable helper tests.

| Path | Category | Review owner | Current reason |
|---|---|---|---|
| `.github/workflows/trollstore-test.yml` | build | main61 source executor | ReadCC61 exact build/test wiring: trollstore-test.yml; retain unsigned policy, full source gate and same-run evidence. |
| `.gitignore` | build | main61 source executor | Exclude generated Python bytecode and CI artifact outputs, never product inputs, from source membership. |
| `Build/ReadccUnified/BUILD_METADATA.json` | build | main61 source executor | ReadCC61 exact build/test wiring: BUILD_METADATA.json; retain unsigned policy, full source gate and same-run evidence. |
| `Build/ReadccUnified/READCC61_BUILD_REVIEW.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_BUILD_REVIEW.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_CI_READINESS.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_CI_READINESS.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_HTML_REVIEW.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_HTML_REVIEW.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_LOCAL_TESTS.json` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_LOCAL_TESTS.json; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_LOG_REDACTION_FIX.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_LOG_REDACTION_FIX.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_NATIVE_COMPONENT_READINESS.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_NATIVE_COMPONENT_READINESS.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_PLAYER_REVIEW.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_PLAYER_REVIEW.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_SEARCH_REVIEW.md` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_SEARCH_REVIEW.md; never substitutes historical or future native results. |
| `Build/ReadccUnified/READCC61_SOURCE_REVIEW.json` | provenance | main61 source executor | Current source-only61 review/evidence READCC61_SOURCE_REVIEW.json; never substitutes historical or future native results. |
| `COMBINED_SOURCE_SCOPE.md` | provenance | main61 source executor | Append current reviewed61 ownership and precise native/device coverage boundaries; retain historical records. |
| `Modules/Features/Explore/Home/DiscoveryFiveCategoryPage.swift` | integration | main61 source executor | Remove the book-source genre strip and its dedicated vertical slot; keep real source search. |
| `Modules/Features/Explore/Home/DiscoverySourceControls.swift` | integration | main61 source executor | Remove the unused book-search classification control while keeping source controls. |
| `Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/ChannelPanelSearchField.swift` | short-drama-gpl | main61 source executor | Add production UIKit channel editor with marked-text preservation and native clear/Done. |
| `Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/HomeView.swift` | short-drama-gpl | main61 source executor | Use stable channel-search ownership and a 46pt UIKit field without keyboard-dependent view identity. |
| `Packages/YingxiaFilmUI/Package.swift` | film | main61 source executor | Exclude six retired HTML-only UI/runtime files and SDK JS from the actual linked film target. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/LocalHomeDestination.swift` | integration | main61 source executor | Hide lastHTML startup choice and decode the retired saved raw value as native home. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/PlaybackDecoderPolicy.swift` | integration | main61 source executor | Bound automatic hardware-to-software attempts; preserve fixed manual choice and deny non-codec failures. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/PlaybackDropRecovery.swift` | integration | main61 source executor | Use structured normalized native IO causes and platform POSIX network values for bounded recovery. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Resources/en.lproj/Localizable.strings` | film | main61 source executor | Add decoder labels and state text for the existing language resource without changing its other keys. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Resources/ja.lproj/Localizable.strings` | film | main61 source executor | Add decoder labels and state text for the existing language resource without changing its other keys. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Resources/zh-Hans.lproj/Localizable.strings` | film | main61 source executor | Add decoder labels and state text for the existing language resource without changing its other keys. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/Resources/zh-Hant.lproj/Localizable.strings` | film | main61 source executor | Add decoder labels and state text for the existing language resource without changing its other keys. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverDetailView.swift` | integration | main61 source executor | Use real optional dates/ratings in detail metadata without fabricating values. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverHomeSearchView.swift` | integration | main61 source executor | Separate idle people, recently opened catalog items and historical terms in the Rex-inspired layout. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverSearchView.swift` | integration | main61 source executor | Wire compact bottom search, result groups and IME-safe committed input. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverView.swift` | integration | main61 source executor | Keep real film/person grouping and search presentation routing. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/IOSPlaybackSession.swift` | integration | main61 source executor | Integrate manual and bounded automatic decoder switching with generation and resume-state protection. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/KSPlaybackEngine.swift` | integration | main61 source executor | Apply explicit decoder choice and normalize actual KS native error wrappers at the engine boundary. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalCatalogSearchPolicy.swift` | integration | main61 source executor | Provide real typed catalog grouping/history/metadata search policy. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalDiscoverSourcePicker.swift` | integration | main61 source executor | Provide glass native site picker for cat/Python only with visible-anchor ownership. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalDiscoverSourcePolicy.swift` | integration | main61 source executor | Limit runtime choices to cat/Python and safely fall back retired saved HTML values. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalFilmSearchHub.swift` | integration | main61 source executor | Own catalog cover presentation and current source-search routing without reopen loops. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalHomeSourcePanel.swift` | integration | main61 source executor | Remove HTML source segments/import/management while retaining ordinary website configuration. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalHomeSourcePicker.swift` | integration | main61 source executor | Keep once-only selection lifecycle and only native cat/Python runtime actions. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalNavigation.swift` | integration | main61 source executor | Use native home and retained cat/Python discover stacks; remove HTML mounting and implicit startup restore. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalSettingsView.swift` | integration | main61 source executor | Remove HTML settings and identify this candidate as build61; preserve ordinary configuration/login. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/MobilePlayer.swift` | integration | main61 source executor | Use measured toolbar glyphs and expose actual decoder choices in embedded and failure controls. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/PlaybackFailureDiagnostics.swift` | integration | main61 source executor | Classify known normalized numeric error causes without logging media URLs. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/PlayerDecoderMenu.swift` | integration | main61 source executor | Expose real automatic/VideoToolbox/FFmpeg choice with availability and accessibility state. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/PlayerToolbarGlyph.swift` | integration | main61 source executor | Normalize actual symbol graphic boxes separately from 44pt hit targets. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/PlayerView.swift` | integration | main61 source executor | Use the shared five-glyph toolbar and manual decoder entry in fullscreen/failure views. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/RootView.swift` | integration | main61 source executor | Route the film search tab through the owned native search hub while preserving source-search intent. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/SitesView.swift` | integration | main61 source executor | Use site capsule, current-site search, cat/Python runtime selector and existing action sheet; remove four-grid. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/Store.swift` | integration | main61 source executor | Reject legacy HTML history before resolution and preserve true source-search intent and ordinary local playback. |
| `Packages/YingxiaFilmUI/Vendor/KSPlayer/Sources/KSPlayer/AVPlayer/KSOptions.swift` | integration | main61 source executor | Allow the film session to disable implicit fallback while preserving defaults for other consumers. |
| `Packages/YingxiaFilmUI/Vendor/KSPlayer/Sources/KSPlayer/AVPlayer/KSPlayerErrorNormalization.swift` | integration | main61 source executor | Preserve actual Swift AVError numeric causes before bridging to NSError with depth/cycle bounds. |
| `Packages/YingxiaFilmUI/Vendor/KSPlayer/Sources/KSPlayer/MEPlayer/FFmpegAssetTrack.swift` | integration | main61 source executor | Expose existing read-only native-backend requirements for decoder availability policy. |
| `Packages/YingxiaFilmUI/Vendor/KSPlayer/Sources/KSPlayer/MEPlayer/MEPlayerItemTrack.swift` | integration | main61 source executor | Respect explicit backend choice and report structured decoder errors without hidden fallback. |
| `Tests/iOS-UI/ChannelPanelSearchUITests.swift` | test | main61 source executor | Add App UI scenarios for channel search; full App simulator execution remains pending. |
| `Tests/iOS-UI/DiscoveryFiveCategoryUITests.swift` | test | main61 source executor | Update App discovery UI expectations for the removed book genre strip; execution pending. |
| `Tests/iOS/yuedu appTests/ChannelPanelSearchEditingTests.swift` | test | main61 source executor | Exercise the actual UIKit field for redraw/responder, marked draft, clear and Done. |
| `Yuedu-Reader.xcodeproj/project.pbxproj` | build | main61 source executor | ReadCC61 exact build/test wiring: project.pbxproj; retain unsigned policy, full source gate and same-run evidence. |
| `scripts/build_trollstore_test.sh` | build | main61 source executor | ReadCC61 exact build/test wiring: build_trollstore_test.sh; retain unsigned policy, full source gate and same-run evidence. |
| `scripts/channel_search_native_evidence.py` | build | main61 source executor | ReadCC61 exact build/test wiring: channel_search_native_evidence.py; retain unsigned policy, full source gate and same-run evidence. |
| `scripts/fixtures/player_decoder_policy.swift` | test | main61 source executor | Compile the production player_decoder_policy.swift fixture in required-Swift CI; local Linux skip is not PASS. |
| `scripts/fixtures/player_native_error_wrapper.swift` | test | main61 source executor | Compile the production player_native_error_wrapper.swift fixture in required-Swift CI; local Linux skip is not PASS. |
| `scripts/fixtures/rex_search_policy.swift` | test | main61 source executor | Compile the production rex_search_policy.swift fixture in required-Swift CI; local Linux skip is not PASS. |
| `scripts/run_readcc61_validation.py` | build | main61 source executor | ReadCC61 exact build/test wiring: run_readcc61_validation.py; retain unsigned policy, full source gate and same-run evidence. |
| `scripts/test_channel_panel_search.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_channel_panel_search.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_channel_search_native.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_channel_search_native.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_channel_search_native.sh` | build | main61 source executor | ReadCC61 exact build/test wiring: test_channel_search_native.sh; retain unsigned policy, full source gate and same-run evidence. |
| `scripts/test_discover_page_ui.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_discover_page_ui.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_film_source_navigation.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_film_source_navigation.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_html_history_removal.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_html_history_removal.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_html_settings_removal.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_html_settings_removal.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_media_feedback_fixes.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_media_feedback_fixes.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_player_decoder_policy.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_player_decoder_policy.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_player_ui58.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_player_ui58.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_player_ui59.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_player_ui59.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_readcc61_manifest.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_readcc61_manifest.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_readcc61_validation_runner.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_readcc61_validation_runner.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_readcc_56.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_readcc_56.py; preserves negative cases and records source-vs-native limits. |
| `scripts/test_rex_search_ui.py` | test | main61 source executor | ReadCC61 reviewed regression entry test_rex_search_ui.py; preserves negative cases and records source-vs-native limits. |
| `scripts/tests/book_search_layout_contract_test.py` | test | main61 source executor | ReadCC61 reviewed regression entry book_search_layout_contract_test.py; preserves negative cases and records source-vs-native limits. |
| `scripts/verify_combined_manifest.py` | build | main61 source executor | ReadCC61 exact build/test wiring: verify_combined_manifest.py; retain unsigned policy, full source gate and same-run evidence. |
| `xcconfig/Yuedu-reader_version.xcconfig` | build | main61 source executor | ReadCC61 exact build/test wiring: Yuedu-reader_version.xcconfig; retain unsigned policy, full source gate and same-run evidence. |
## ReadCC61 local Node representation correction after run50659733793

The single approved run at a0b0b577 failed after real Node restore/check PASS and before any native tests. The source-only correction retains pinned content and receipt checks and normalizes only an unchanged baseline/HEAD/index Node gzip object restored to its verified raw representation. No broad path exclusion, dirty-tree omission or ignore change is allowed. 23 local gate tests pass; 12 actual payload probes complete with one additional symbolic-link case explicitly unavailable, not passed. Product rerun is 133 pass/9 Swift skip. This does not authorize another public push or cloud run.

| Path | Follow-up purpose |
|---|---|
| `scripts/verify_combined_manifest.py` | Owned local Node-gate fix/negative tests/evidence; native pending |
| `scripts/test_readcc61_manifest.py` | Owned local Node-gate fix/negative tests/evidence; native pending |
| `Build/ReadccUnified/READCC61_LOCAL_TESTS.json` | Owned local Node-gate fix/negative tests/evidence; native pending |
| `Build/ReadccUnified/READCC61_NODE_GATE_CHECKS.json` | Owned local Node-gate fix/negative tests/evidence; native pending |
| `Build/ReadccUnified/READCC61_NODE_GATE_FIX.md` | Owned local Node-gate fix/negative tests/evidence; native pending |

## ReadCC62 source-only candidate

Current candidate: ReadCC 1.0.3(62), based on frozen61 commit 90e236b3ced53dc8b084bc61137ff2b921aa7fcc. Historical61 records above remain historical. See READCC62_BUILD_REVIEW.md and READCC62_SOURCE_REVIEW.json. PiP black-video resolution, Swift type checking, native fixtures and device playback remain unverified. No older native result is reused.

| Path | Category | Current62 purpose |
|---|---|---|
| `Build/ReadccUnified/BUILD_METADATA.json` | build | Set unsigned ReadCC 1.0.3(62) identity. |
| `Build/ReadccUnified/READCC62_BUILD_REVIEW.md` | provenance | Current62 source-only scope/review/test evidence; native and device acceptance remain pending. |
| `Build/ReadccUnified/READCC62_LOCAL_TESTS.json` | provenance | Current62 source-only scope/review/test evidence; native and device acceptance remain pending. |
| `Build/ReadccUnified/READCC62_SOURCE_REVIEW.json` | provenance | Current62 source-only scope/review/test evidence; native and device acceptance remain pending. |
| `COMBINED_SOURCE_SCOPE.md` | provenance | Current62 source-only scope/review/test evidence; native and device acceptance remain pending. |
| `Modules/Features/Reader/Video/VideoPlayerView.swift` | integration | Scale AirPlay image inside its existing native control. |
| `Modules/Features/Search/DiscoverySourcePickerList.swift` | integration | Show selected source highlight and checkmark. |
| `Modules/Features/Settings/ProfileView.swift` | integration | Simplify About title without dropping navigation. |
| `Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views/HomeComponents.swift` | short-drama-gpl | Expand channel-title hit area without changing channel action. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/CloudDriveRoutePolicy.swift` | integration | Keep CatPawOpen source-owned login while honoring known drive credential rules. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/CustomTMDBService.swift` | integration | Use bounded custom birthplace request with captured service configuration. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/FilmResourceResolution.swift` | integration | Index display labels into resolution groups, preserving unknowns and source/resource identity. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/PlaybackQualityRegistry.swift` | integration | Auto restores original source selection; unknown explicit IDs fail. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/TMDBCatalog.swift` | integration | Resolve bounded birthplace candidates separately, cache evidence, stop canceled fan-out. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/TMDBCatalogSearch.swift` | integration | Restore built-in profile mode/id/language and sanitize timeout. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/TMDBDomesticPeoplePolicy.swift` | integration | Conservatively classify mainland birthplace evidence; not nationality identification. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverDetailView.swift` | integration | Restore iOS title sharing. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/DiscoverView.swift` | integration | Load people independently; reject stale people and delayed hero-page updates by generation. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/IOSPlaybackSession.swift` | integration | Load actual DASH quality options before URL preprocessing, preserving virtual master. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/KSCompositedPictureInPicture.swift` | integration | Candidate PiP color fix: tone-map only transfer-function-marked PQ/HLG input; device fix unproven. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalDiscoverSourcePicker.swift` | integration | Show current source count and selected state. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalFilmGroupDestination.swift` | integration | Share the resolution/resource screen rather than duplicate old capsule UI. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalFilmPosterResources.swift` | integration | Bound category parsing and filter only explicit movie/TV conflicts. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalFilmResourcesView.swift` | integration | Display resolution filters over real cross-source resources; never auto-select playback. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalNavigation.swift` | integration | Size the source selector to current viewport without keyboard identity changes. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/LocalSettingsView.swift` | integration | Identify About as revision62. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/MobilePlayer.swift` | integration | Use real quality selector only with multiple choices and adjust existing native controls. |
| `Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream/SitesView.swift` | integration | Reduce mobile header gap while retaining safe area; preserve source-owned cloud login. |
| `RESOLUTION-GROUPING-ALGORITHM.md` | provenance | Document display-only cross-source resolution grouping and limitations. |
| `Yuedu-Reader.xcodeproj/project.pbxproj` | build | Synchronize all target build numbers to 62. |
| `scripts/fixtures/film_metadata_safety/main.swift` | test | Current62 regression/build gate: main.swift; keep fail-closed cases and distinguish source from native tests. |
| `scripts/fixtures/film_resource_resolution.swift` | test | Current62 regression/build gate: film_resource_resolution.swift; keep fail-closed cases and distinguish source from native tests. |
| `scripts/run_readcc61_validation.py` | build | Current62 regression/build gate: run_readcc61_validation.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_book_source_file_import.py` | test | Current62 regression/build gate: test_book_source_file_import.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_discover_page_ui.py` | test | Current62 regression/build gate: test_discover_page_ui.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_film_metadata_safety.py` | test | Current62 regression/build gate: test_film_metadata_safety.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_film_resource_resolution.py` | test | Current62 regression/build gate: test_film_resource_resolution.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_film_search_ui.py` | test | Current62 regression/build gate: test_film_search_ui.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_film_source_navigation.py` | test | Current62 regression/build gate: test_film_source_navigation.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_media_feedback_fixes.py` | test | Current62 regression/build gate: test_media_feedback_fixes.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_player_ui59.py` | test | Current62 regression/build gate: test_player_ui59.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_readcc61_manifest.py` | test | Current62 regression/build gate: test_readcc61_manifest.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_readcc61_validation_runner.py` | test | Current62 regression/build gate: test_readcc61_validation_runner.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_readcc_232.py` | test | Current62 regression/build gate: test_readcc_232.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_readcc_56.py` | test | Current62 regression/build gate: test_readcc_56.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_reading_player_ui.py` | test | Current62 regression/build gate: test_reading_player_ui.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/test_website_links.py` | test | Current62 regression/build gate: test_website_links.py; keep fail-closed cases and distinguish source from native tests. |
| `scripts/verify_combined_manifest.py` | build | Current62 regression/build gate: verify_combined_manifest.py; keep fail-closed cases and distinguish source from native tests. |
| `xcconfig/Yuedu-reader_version.xcconfig` | build | Synchronize App and extension version source to 62. |
