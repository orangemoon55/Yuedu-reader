// Native Readcc settings presentation adapted from Yingxia's screenshot-era music settings.
// Backend and lyric source provenance is recorded in settings-evidence/PROVENANCE.md.
import SwiftUI
import YingxiaMusic

/// Own sheet only: never replaces Readcc's stable 我的 navigation, player UI or local data.
struct YingxiaMusicSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = YingxiaMusicSettings.shared
    @StateObject private var presentation = CustomSourcesPresentation()
    @State private var importing = false
    @State private var editingMirror = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("音质", selection: $settings.quality) {
                        Text("无损优先").tag(MusicQualityPreference.losslessPreferred)
                        Text("仅限无损").tag(MusicQualityPreference.losslessOnly)
                    }
                    .accessibilityIdentifier("music.yingxia.quality")
                } footer: {
                    Text("无损优先会在所有渠道都没有无损音频时，播放最佳的有损音频并标明音质。仅限无损则会停止播放。最终以实际音频检测为准，不以链接或档位名称认定无损。设置用于下一次音频解析；不会修改本地文件。")
                }

                Section {
                    ForEach(YingxiaMusicChannel.allCases) { channel in
                        Toggle(isOn: Binding(
                            get: { settings.isEnabled(channel) },
                            set: { settings.setEnabled(channel, $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(channel.title)
                                Text(channel.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("music.yingxia.channel.\(channel.rawValue)")
                    }
                    SecureField("HYW 密钥", text: $settings.hywKey)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .accessibilityIdentifier("music.yingxia.hywKey")
                    if settings.isEnabled(.hyw), settings.hywKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("HYW 尚未启用：请填入你有权使用的密钥。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("播放渠道")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("填入 HYW 公开脚本中的密钥后才会启用。GD 音乐台（music.gdstudio.xyz）仅限个人非商业使用，每 5 分钟最多 50 次请求。")
                        Text("星海（yy.zddyr.top）要求注明来源且勿滥用，因此只在其他通道失败时使用。关闭通道后，不再向该通道解析音频。")
                    }
                }

                Section {
                    Toggle("在线 TTML 歌词", isOn: $settings.onlineTTML)
                        .accessibilityIdentifier("music.yingxia.onlineTTML")
                    Button { editingMirror = true } label: {
                        HStack {
                            Text("AMLL TTML DB 地址")
                            Spacer()
                            Text(settings.mirrorTemplate.isEmpty ? "AMLL 官方服务" : "自定义镜像")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("music.yingxia.lyrics.address")
                    Link("AMLL TTML DB", destination: URL(string: "https://github.com/amll-dev/amll-ttml-db")!)
                } header: {
                    Text("TTML 歌词")
                } footer: {
                    Text("自动从 AMLL TTML DB 获取逐字歌词，未找到匹配时使用原有歌词。手动导入和选择的歌词优先。\n\n启用后，会向歌词提供方发送歌曲 ID。官方服务还可能接收歌曲标题以查找匹配歌词；自定义镜像仅接收歌曲 ID。默认关闭。")
                }

                // Real existing file/link/clipboard import + approve/enable/select/update/delete.
                // The importer and confirmation hosts stay on this Form, outside transient rows.
                CodaCustomSourceSection(importing: $importing, presentation: presentation)
            }
            .pageFormStyle()
            .accessibilityIdentifier("music.settings.yingxia")
            .modifier(CodaSourceFileImporter(presenting: $importing, presentation: presentation))
            .modifier(CustomSourcesPresenter(presentation: presentation))
            .navigationTitle("音乐设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("music.settings.done")
                }
            }
            .sheet(isPresented: $editingMirror) { YingxiaLyricsMirrorEditor() }
        }
    }
}

private struct YingxiaLyricsMirrorEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = YingxiaMusicSettings.shared
    @State private var draft = ""
    private var valid: Bool { MusicOnlineTTMLSettings.isValidMirrorTemplate(draft) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("镜像地址（留空使用官方服务）", text: $draft)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .accessibilityIdentifier("music.yingxia.lyrics.mirror")
                    if !valid {
                        Text("请输入包含 %s 的 HTTPS 地址，或留空。不可包含账号、密码或片段标识。")
                            .font(.footnote).foregroundStyle(.red)
                    }
                } footer: {
                    Text("留空使用 AMLL 官方服务。自定义镜像须使用 HTTPS，%s 代表歌曲 ID，可选的 %p 代表 ncm-lyrics 或 qq-lyrics。镜像仅按歌曲 ID 查找，不会自动改用官方服务。")
                }
                Section {
                    Button("保存") { save() }
                        .disabled(!valid).accessibilityIdentifier("music.yingxia.lyrics.save")
                    Button("使用官方服务") { draft = ""; save() }
                        .accessibilityIdentifier("music.yingxia.lyrics.official")
                }
            }
            .pageFormStyle()
            .navigationTitle("AMLL TTML DB 地址")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            .onAppear { draft = settings.mirrorTemplate }
        }
    }
    private func save() {
        guard settings.saveMirrorTemplate(draft) else { return }
        dismiss()
    }
}
