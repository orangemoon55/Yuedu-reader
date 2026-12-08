// License: upstream declares GPL-3.0; original LICENSE/README retained.
// Adapted from my-name-is-alan/iDuanJu@8c7bea88f4dc6c8352c81f448fd6e86efa079bd5
// STV/Music/MusicSecondaryViews.swift: MusicSettingsView (dedicated page,
// quality, LX lifecycle, explicit expansion sections) and MusicImportLXSheet.
// STV/Music/MusicLXSource.swift: LXMusicSourceStore lifecycle semantics.
// Transforms: native Coda Form; reuse DeviceMedia/trust store and production
// player quality API; no duplicate upstream store, Router, player or credentials.
// MusicFree/idjplugin/NAS are explicitly unsupported, with no pretend actions.
// See ThirdPartyNotices/iDuanJu-8c7bea88/ for source provenance and GPL text.
import SwiftUI

/// Separate settings presentation only. Never replaces Readcc's stable 我的 stack.
struct IDJMusicSourcesSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var player = PlayerService.shared
    @StateObject private var presentation = CustomSourcesPresentation()
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("i短剧 · 音乐与音源设置")
                        .font(.headline)
                    Text("采用开源 i短剧的独立设置页与洛雪音源管理流程，接入 Readcc 现有本机音源库。原有脚本、信任记录、首选平台及播放队列保持不变，不内置或推荐第三方音源。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("始终优先最高可用音质", isOn: Binding(
                        get: { settings.alwaysHighestAudioQuality },
                        set: { enabled in
                            Task { await player.switchAudioQuality(to: nil, alwaysHighest: enabled) }
                        }
                    ))
                    .accessibilityIdentifier("music.settings.highestQuality")
                    Picker("首选播放音质", selection: Binding(
                        get: { settings.audioQuality },
                        set: { quality in
                            Task { await player.switchAudioQuality(to: quality, alwaysHighest: false) }
                        }
                    )) {
                        ForEach(AudioQuality.allCases) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .disabled(settings.alwaysHighestAudioQuality)
                    .accessibilityIdentifier("music.settings.preferredQuality")
                } header: { Text("全局首选播放音质") } footer: {
                    Text("音质使用现有播放器的实际切换接口。最高档不可用时按已声明档位降级；档位名称并不证明音频质量，最终以可播放音频检测为准。关闭最高优先后，可选择具体音质。")
                }
                .disabled(player.isSwitchingAudioQuality)
                CodaCustomSourceSection(importing: $importing, presentation: presentation)
                Section("本次移植范围") {
                    Text("MusicFree .js／订阅：尚未接入，不可导入为 LX 音源。")
                    Text(".idjplugin 音乐插件与通用账号：尚未接入。现有音乐账号仍由原设置页管理。")
                    Text("个人 NAS（Navidrome／Emby／飞牛音乐）：尚未接入。")
                    Text("i短剧均衡器、打断续播及 LRCLIB：未移植；本页不改变原播放器或缓存策略。")
                }
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("music.settings.unsupported")
                Section("开源来源") {
                    Text("iDuanJu · GPL-3.0\nmy-name-is-alan/iDuanJu\n固定版本：8c7bea88f4dc6c8352c81f448fd6e86efa079bd5")
                        .font(.caption).textSelection(.enabled)
                    Text("界面与洛雪生命周期流程经适配，保留 Readcc 的本机存储和信任策略，并非完整 i短剧音乐模块。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .pageFormStyle()
            .accessibilityIdentifier("music.settings.iduanju")
            // Import/confirmation hosts must stay on Form, outside transient rows.
            .modifier(CodaSourceFileImporter(presenting: $importing, presentation: presentation))
            .modifier(CustomSourcesPresenter(presentation: presentation))
            .navigationTitle("音乐与音源设置（i短剧）")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("music.settings.done")
                }
            }
        }
    }
}
