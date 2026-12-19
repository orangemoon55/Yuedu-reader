import SwiftUI
import Perception
import YingxiaFilmCore

/// Place above an external video surface and BELOW its playback controls.
/// The host remains the sole owner of playback and audio. Titles are sent only
/// to the existing, enabled Film danmaku catalogs; no new provider is installed.
@MainActor public struct FilmEmbeddedDanmaku: View {
    private let title: String
    private let episodeTitle: String
    private let episodeNumber: Int?
    private let position: Double
    private let isPlaying: Bool
    private let rate: Double
    @Binding private var isEnabled: Bool
    @Binding private var showsSettings: Bool
    @State private var model = FilmEmbeddedDanmakuModel()
    @State private var clock = FilmEmbeddedDanmakuClock()
    @State private var configurationRevision = 0
    @AppStorage("danmakuEnabled", store: YingxiaFilmStorage.defaults) private var sharedEnabled = true
    @AppStorage("danmakuAutoMatch", store: YingxiaFilmStorage.defaults) private var automatic = true
    @AppStorage(DanmakuStyle.opacityKey, store: YingxiaFilmStorage.defaults) private var opacity = DanmakuStyle.standardOpacity

    public init(title: String, episodeTitle: String, episodeNumber: Int?, position: Double,
                isPlaying: Bool, isEnabled: Binding<Bool>, showsSettings: Binding<Bool>, rate: Double = 1) {
        self.title = title; self.episodeTitle = episodeTitle; self.episodeNumber = episodeNumber
        self.position = position; self.isPlaying = isPlaying; self.rate = rate
        _isEnabled = isEnabled; _showsSettings = showsSettings
    }
    private var identity: String {
        [title, episodeTitle, episodeNumber.map(String.init) ?? ""].map { "\($0.utf8.count):\($0)" }.joined(separator: "|")
    }
    private struct Request: Equatable {
        let identity: String, enabled: Bool, automatic: Bool, revision: Int
    }
    private struct Sample: Equatable {
        let identity: String, position: Double, playing: Bool, rate: Double
    }
    public var body: some View {
        WithPerceptionTracking {
            let request = Request(identity: identity, enabled: isEnabled && sharedEnabled, automatic: automatic, revision: configurationRevision)
            let sample = Sample(identity: identity, position: position.isFinite ? position : 0, playing: isPlaying, rate: rate.isFinite ? rate : 1)
            ZStack {
                if request.enabled, model.mediaKey == identity {
                    DanmakuOverlay(external: clock, comments: model.comments, opacity: opacity,
                                   revision: model.revision, sourceID: model.revision)
                }
            }
            .defaultAppStorage(YingxiaFilmStorage.defaults)
            .allowsHitTesting(false)
            .task(id: request) {
                guard !Task.isCancelled else { return }
                model.configure(key: identity, title: title, episode: episodeTitle, number: episodeNumber,
                                enabled: request.enabled, automatic: automatic)
            }
            .onChange(of: sample, initial: true) { _, value in
                clock.update(identity: value.identity, position: value.position, isPlaying: value.playing, rate: value.rate)
            }
            .onAppear { isEnabled = sharedEnabled }
            .onChange(of: isEnabled) { _, value in sharedEnabled = value }
            .onChange(of: sharedEnabled) { _, value in isEnabled = value }
            .onReceive(NotificationCenter.default.publisher(for: LocalDanmakuPreferences.changed)) { _ in configurationRevision += 1 }
            .sheet(isPresented: $showsSettings) {
                FilmEmbeddedDanmakuSettings(model: model, isEnabled: $isEnabled, sharedEnabled: $sharedEnabled,
                                            automatic: $automatic, opacity: $opacity, refresh: { configurationRevision += 1 })
                    .defaultAppStorage(YingxiaFilmStorage.defaults)
            }
            .onDisappear {
                model.stop()
                clock.update(identity: identity, position: position, isPlaying: false, rate: rate)
            }
        }
    }
}

@MainActor private struct FilmEmbeddedDanmakuSettings: View {
    let model: FilmEmbeddedDanmakuModel
    @Binding var isEnabled: Bool
    @Binding var sharedEnabled: Bool
    @Binding var automatic: Bool
    @Binding var opacity: Double
    var refresh: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DanmakuStyle.fontSizeKey, store: YingxiaFilmStorage.defaults) private var fontSize = DanmakuStyle.standardFontSize
    @AppStorage("danmakuDelay", store: YingxiaFilmStorage.defaults) private var delay = 0.0
    @AppStorage(DanmakuArea.key, store: YingxiaFilmStorage.defaults) private var area = DanmakuArea.standard
    @State private var episodeQuery = ""
    private var visibleEpisodes: [NativeDanmakuCatalogEpisode] {
        model.episodes.filter { episodeQuery.isEmpty || $0.title.localizedCaseInsensitiveContains(episodeQuery) }
    }
    var body: some View {
        WithPerceptionTracking {
            NavigationStack {
                Form {
                    Section {
                        Toggle(L10n.text("Show Danmaku"), isOn: Binding(get: { isEnabled && sharedEnabled }, set: { isEnabled = $0; sharedEnabled = $0 }))
                            .accessibilityIdentifier("reader.danmaku.enabled")
                        Toggle(L10n.text("Automatically match the current episode"), isOn: $automatic)
                        Text(model.status).accessibilityIdentifier("reader.danmaku.status")
                        if model.busy { ProgressView() }
                        Button(L10n.text("Retry automatic matching"), action: refresh).disabled(!isEnabled || !sharedEnabled)
                        Button(L10n.text("Clear Danmaku"), role: .destructive) { model.clearTrack() }
                    } footer: {
                        Text(L10n.text("Matching comments appear automatically. If none match or the service is unavailable, the video stays clear."))
                    }
                    Section(L10n.text("Search")) {
                        TextField(L10n.text("Search"), text: Binding(get: { model.keyword }, set: { model.keyword = $0 })).onSubmit { model.search() }
                        Button(L10n.text("Search")) { model.search() }.disabled(model.busy || !isEnabled || !sharedEnabled)
                        ForEach(model.sources) { source in
                            Toggle(source.name, isOn: Binding(get: { source.enabled }, set: { value in
                                do { try NativeDanmakuCatalog.setEnabled(value, source: source); refresh() }
                                catch { model.showError(error) }
                            }))
                        }
                        if model.sources.isEmpty {
                            Text(L10n.text("Embedded danmaku has no enabled sources. Configure sources in Film settings."))
                        }
                        ForEach(model.results) { result in
                            Button(result.title + " · " + result.source.name) { model.choose(result) }.disabled(model.busy)
                        }
                    }
                    if let chosen = model.chosen {
                        Section(chosen.title) {
                            TextField(L10n.text("Search"), text: $episodeQuery)
                            ForEach(visibleEpisodes) { episode in
                                Button(episode.title) { model.load(episode, result: chosen) }.disabled(model.busy || !isEnabled || !sharedEnabled)
                            }
                        }
                    }
                    Section(L10n.text("Danmaku")) {
                        Picker(L10n.text("Text Size"), selection: $fontSize) {
                            ForEach(DanmakuStyle.fontSizes(including: fontSize), id: \.self) { value in Text("\(Int(value))").tag(value) }
                        }
                        Picker(L10n.text("Opacity"), selection: $opacity) {
                            ForEach(DanmakuStyle.opacities(including: opacity), id: \.self) { value in Text("\(Int(value * 100))%").tag(value) }
                        }
                        Picker(L10n.text("Danmaku"), selection: $area) {
                            ForEach(DanmakuArea.allCases, id: \.self) { value in Text(value.title).tag(value) }
                        }
                        Stepper(value: $delay, in: -300...300, step: 0.5) { Text(L10n.text("Time Offset: %@ s", String(format: "%+.1f", delay))) }
                    }
                }
                .navigationTitle(L10n.text("Danmaku"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark").accessibilityHidden(true) }
                        .accessibilityLabel(L10n.text("Close"))
                } }
            }
        }
    }
}

#Preview {
    FilmEmbeddedDanmaku(title: "", episodeTitle: "", episodeNumber: nil, position: 0,
                         isPlaying: false, isEnabled: .constant(false), showsSettings: .constant(false))
}
