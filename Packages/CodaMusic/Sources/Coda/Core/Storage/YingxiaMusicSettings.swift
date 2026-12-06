// Settings adapter for tvbox-silicon (Yingxia). No existing SettingsManager keys are migrated.
import Combine
import Foundation
import YingxiaMusic

/// Screenshot-era builtin channels. LX remains managed by CodaDeviceMediaLibrary.
enum YingxiaMusicChannel: String, CaseIterable, Identifiable {
    case migu, nianxin, vkeys, gd, xinghai, hyw
    var id: String { rawValue }
    var title: String {
        switch self {
        case .migu: return "咪咕"
        case .nianxin: return "念心"
        case .vkeys: return "VKeys"
        case .gd: return "GD 音乐台"
        case .xinghai: return "星海"
        case .hyw: return "HYW"
        }
    }
    var detail: String {
        switch self {
        case .migu: return "咪咕音乐"
        case .nianxin: return "酷我音乐和网易云音乐"
        case .vkeys: return "QQ 音乐"
        case .gd: return "网易云音乐"
        case .xinghai: return "酷我音乐和网易云音乐，其他通道失败时使用"
        case .hyw: return "QQ 音乐，VKeys 失败时使用"
        }
    }
    var providerID: MusicProviderID {
        switch self {
        case .migu: return .migu
        case .nianxin: return .nianxin
        case .vkeys: return .vkeys
        case .gd: return .gdstudio
        case .xinghai: return .xinghai
        case .hyw: return .hyw
        }
    }
}

extension Notification.Name {
    /// No credentials or other settings are carried in userInfo.
    static let yingxiaMusicConfigurationDidChange = Notification.Name("readcc.yingxia.music.configurationChanged")
    static let yingxiaOnlineLyricsSettingsDidChange = Notification.Name("readcc.yingxia.lyrics.settingsChanged")
}

/// The settings page and production resolver share this single configuration adapter.
/// Native/local media, old preferences and imported LX manifests are not rewritten.
@MainActor
final class YingxiaMusicSettings: ObservableObject {
    static let shared = YingxiaMusicSettings()

    enum Key {
        static let quality = "readcc.yingxia.music.quality"
        static let enabledChannels = "readcc.yingxia.music.enabledChannels"
        static let hywKey = "readcc.yingxia.music.hywKey"
        static let onlineTTML = "readcc.yingxia.lyrics.onlineTTML"
        static let mirrorTemplate = "readcc.yingxia.lyrics.mirrorTemplate"
    }

    private let defaults: UserDefaults
    @Published private(set) var configurationRevision: UInt64 = 0
    @Published private(set) var lyricsRevision: UInt64 = 0
    @Published var quality: MusicQualityPreference {
        didSet {
            guard quality != oldValue else { return }
            defaults.set(quality.rawValue, forKey: Key.quality)
            configurationChanged()
        }
    }
    @Published var enabledChannels: Set<YingxiaMusicChannel> {
        didSet {
            guard enabledChannels != oldValue else { return }
            defaults.set(enabledChannels.map(\.rawValue).sorted(), forKey: Key.enabledChannels)
            configurationChanged()
        }
    }
    /// Local user-owned key. Never include in logs, exported source manifests or notifications.
    @Published var hywKey: String {
        didSet {
            guard hywKey != oldValue else { return }
            defaults.set(hywKey, forKey: Key.hywKey)
            configurationChanged()
        }
    }
    @Published var onlineTTML: Bool {
        didSet {
            guard onlineTTML != oldValue else { return }
            defaults.set(onlineTTML, forKey: Key.onlineTTML)
            lyricsChanged()
        }
    }
    @Published private(set) var mirrorTemplate: String

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedQuality = defaults.string(forKey: Key.quality).flatMap(MusicQualityPreference.init(rawValue:))
        quality = savedQuality == .losslessOnly ? .losslessOnly : .losslessPreferred
        if let saved = defaults.stringArray(forKey: Key.enabledChannels) {
            // In particular, [] means all builtins are disabled, not "restore defaults".
            enabledChannels = Set(saved.compactMap(YingxiaMusicChannel.init(rawValue:)))
        } else {
            enabledChannels = Set(YingxiaMusicChannel.allCases)
        }
        hywKey = defaults.string(forKey: Key.hywKey) ?? ""
        onlineTTML = defaults.bool(forKey: Key.onlineTTML)
        let mirror = defaults.string(forKey: Key.mirrorTemplate) ?? ""
        // Invalid externally written values disable lookup (never silently contact official service).
        mirrorTemplate = mirror.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func isEnabled(_ channel: YingxiaMusicChannel) -> Bool { enabledChannels.contains(channel) }
    func setEnabled(_ channel: YingxiaMusicChannel, _ enabled: Bool) {
        if enabled { enabledChannels.insert(channel) } else { enabledChannels.remove(channel) }
    }

    var effectiveEnabledProviders: Set<MusicProviderID> {
        var result = Set(enabledChannels.map(\.providerID))
        if hywKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result.remove(.hyw) }
        // The existing library alone decides which LX scripts are trusted, enabled and selected.
        result.insert(.lx)
        return result
    }

    /// Read afresh for each resolve/prefetch; never map this back to old Coda quality toggles.
    var configuration: YingxiaMusicConfiguration {
        var result = YingxiaMusicConfiguration()
        result.quality = quality == .losslessOnly ? .losslessOnly : .losslessPreferred
        result.enabledProviders = effectiveEnabledProviders
        result.hywKey = hywKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    var onlineLyricsSettings: MusicOnlineTTMLSettings {
        MusicOnlineTTMLSettings(enabled: onlineTTML, mirrorTemplate: mirrorTemplate)
    }

    /// A custom template must be validated before saving; empty explicitly restores official AMLL.
    @discardableResult
    func saveMirrorTemplate(_ value: String) -> Bool {
        let template = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MusicOnlineTTMLSettings.isValidMirrorTemplate(template) else { return false }
        guard template != mirrorTemplate else { return true }
        mirrorTemplate = template
        defaults.set(template, forKey: Key.mirrorTemplate)
        lyricsChanged()
        return true
    }

    private func configurationChanged() {
        configurationRevision &+= 1
        NotificationCenter.default.post(name: .yingxiaMusicConfigurationDidChange, object: self)
    }
    private func lyricsChanged() {
        lyricsRevision &+= 1
        NotificationCenter.default.post(name: .yingxiaOnlineLyricsSettingsDidChange, object: self)
    }
}
