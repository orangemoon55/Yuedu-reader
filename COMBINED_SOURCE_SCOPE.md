# Readcc Music + Short Drama + Film: exact source scope

Base: `28d590a6813d2df7f8cc78389ec9f5e710349381`. Build context: `readcc-unified-20261207-2218`.
Historical paths below retain prior review. The 2026-12-08 sign-settings amendment is PENDING_MAIN_REVIEW, not source accepted. Music86 is preserved byte-for-byte.
Prior source review alone does not accept the new amendment. Main review is required before one native CI. Native XCTest, full App build, device use and runtime service availability are not implied.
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
