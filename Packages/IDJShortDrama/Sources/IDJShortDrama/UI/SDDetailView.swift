// SPDX-License-Identifier: GPL-3.0-only
// Adapted from iDuanJu 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5,
// STV/Views/DramaDetailView.swift:4-31 (30/50/60 episode grouping) and
// Author record instead cites :675-755 for selection behavior; :75-125 was an inaccurate range.
// Rechecked upstream inputs/ranges and this discrepancy are retained in package PROVENANCE.json.
// Fixed-facade SwiftUI layout and revocation handling rewritten for Readcc. See ui-report/PROVENANCE.json.
// Provenance qualification: author-declared adaptation/reference; see package PROVENANCE.json
// for actual hashes, observed symbol evidence and limits; not a verified whole-file upstream port.
import SwiftUI

private struct SDEpisodeGroup: Identifiable {
    let start: Int
    let end: Int
    var id: Int { start }
    var label: String { start == end ? "\(start + 1)" : "\(start + 1)–\(end + 1)" }
    static func groups(total: Int) -> [Self] {
        guard total > 0 else { return [] }
        let size = total <= 300 ? 30 : (total <= 600 ? 50 : 60)
        var result: [Self] = []; var index = 0
        while index < total {
            result.append(Self(start: index, end: min(index + size - 1, total - 1)))
            index += size
        }
        return result
    }
}

@MainActor
struct SDDetailView: View {
    @ObservedObject var store: SDStore
    let item: SDItem
    let onClose: () -> Void
    @StateObject private var playback = SDPlaybackController()
    @State private var detail: SDDetail?
    @State private var loading = false
    @State private var message: String?
    @State private var lineID: String?
    @State private var episodeID: String?
    @State private var groupID = 0
    @State private var ascending = true
    @State private var autoNext = false
    @State private var nativePlaybackAcknowledged = false
    @State private var managing = false
    @State private var detailTask: Task<Void, Never>?
    @State private var generation = UUID()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    init(store: SDStore, item: SDItem, onClose: @escaping () -> Void) {
        self.store = store; self.item = item; self.onClose = onClose
    }

    private var line: SDLine? {
        detail?.lines.first(where: { $0.id == lineID }) ?? detail?.lines.first
    }
    private var episodes: [SDEpisode] { line?.episodes ?? [] }
    private var selectedEpisode: SDEpisode? { episodes.first(where: { $0.id == episodeID }) }
    private var groups: [SDEpisodeGroup] { SDEpisodeGroup.groups(total: episodes.count) }
    private var visibleEpisodes: [SDEpisode] {
        guard let group = groups.first(where: { $0.id == groupID }) ?? groups.first else { return [] }
        let slice = Array(episodes[group.start...group.end])
        return ascending ? slice : Array(slice.reversed())
    }
    private var canAdvance: Bool {
        guard let episodeID, let index = episodes.firstIndex(where: { $0.id == episodeID }) else { return false }
        return episodes.indices.contains(index + 1)
    }
    private var sourceEnabled: Bool {
        store.sources.contains { $0.id == item.sourceID && $0.enabled } && store.selectedSourceID == item.sourceID
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(item.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                SDCoverView(store: store, item: item, maxPixel: 512)
                    .frame(width: 160, height: 224).clipShape(RoundedRectangle(cornerRadius: 12))
                if !item.subtitle.isEmpty { Text(item.subtitle).foregroundStyle(.secondary) }
                playerSection
                if loading { ProgressView("正在加载详情…").frame(maxWidth: .infinity, minHeight: 60) }
                if let message {
                    SDStatusView(title: "详情未能加载", message: message, action: loadDetail)
                }
                if let detail {
                    DisclosureGroup("剧情简介") {
                        Text(detail.description.isEmpty ? "片源未提供简介。" : detail.description)
                            .font(.body).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                    }.frame(minHeight: 44)
                    if detail.lines.isEmpty {
                        SDStatusView(title: "暂无可播放剧集", message: "片源没有提供线路，可重试详情或更换片源。", symbol: "film", action: loadDetail)
                    } else {
                        episodeSection(detail)
                    }
                }
            }
            .padding().frame(maxWidth: 900).frame(maxWidth: .infinity)
        }
        .navigationTitle("短剧详情").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("返回阅读") { cancelDetail(); playback.stop(); onClose() }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("shortDrama.detail.close")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("刷新详情", systemImage: "arrow.clockwise") { playback.stop(); loadDetail() }.disabled(loading)
                    Button("管理片源", systemImage: "slider.horizontal.3") { managing = true }
                } label: {
                    Label("详情操作", systemImage: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .sheet(isPresented: $managing) { SDSourceManagerView(store: store) }
        .onAppear { if detail == nil { loadDetail() } }
        .onDisappear { cancelDetail(); playback.stop() }
        .onChange(of: store.authorizationRevision) { _, _ in
            cancelDetail(); playback.stop(); detail = nil
            message = "片源权限已变化。请返回首页重新选择片源，或点按重试。"
        }
        .onChange(of: store.selectedSourceID) { _, id in
            if id != item.sourceID { cancelDetail(); playback.stop(); detail = nil; message = "当前片源已切换，请返回首页。" }
        }
        .onChange(of: nativePlaybackAcknowledged) { _, allowed in
            if !allowed { playback.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelDetail(); playback.stop() }
        }
        .accessibilityIdentifier("shortDrama.detail")
    }

    private var playerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("实验性原生播放：目前只核对初始媒体地址。重定向及 HLS 播放列表、密钥和分段请求尚未受片源白名单逐项约束；此构建不满足完整媒体安全契约，请勿用于不可信片源。", systemImage: "exclamationmark.shield")
                .font(.footnote).fixedSize(horizontal: false, vertical: true)
            Toggle("我了解限制，允许实验性原生播放", isOn: $nativePlaybackAcknowledged)
                .frame(minHeight: 44).accessibilityIdentifier("shortDrama.play.experimentalConsent")
            if let player = playback.player {
                SDNativePlayer(player: player)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .background(.black).accessibilityLabel("短剧系统播放器")
            }
            if let selectedEpisode {
                Text("当前：\(selectedEpisode.title)").font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if playback.isWorking { ProgressView().accessibilityHidden(true) }
                Text(playback.status).font(.body).fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently)
            if let message = playback.message { Text(message).foregroundStyle(.secondary) }
            if !playback.streams.isEmpty {
                Picker("播放源 / 清晰度", selection: Binding(get: { playback.selectedStreamID ?? "" }, set: { playback.selectStream($0) })) {
                    ForEach(Array(playback.streams.enumerated()), id: \.element.id) { entry in
                        Text(entry.element.quality.isEmpty ? "播放源 \(entry.offset + 1)" : entry.element.quality).tag(entry.element.id)
                    }
                }.pickerStyle(.menu).frame(minHeight: 44)
            }
            if let selectedEpisode {
                ViewThatFits(in: .horizontal) {
                    HStack { playbackButtons(selectedEpisode) }
                    VStack(alignment: .leading) { playbackButtons(selectedEpisode) }
                }
            }
            Toggle("本集播完自动播放下一集", isOn: $autoNext).frame(minHeight: 44)
            Text("连播按片源剧集顺序；离开详情、进入后台或撤销权限会释放播放器，不会在后台继续播放。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func playbackButtons(_ episode: SDEpisode) -> some View {
        Button("重试本集") { play(episode) }.frame(minWidth: 44, minHeight: 44)
            .buttonStyle(.bordered).disabled(!sourceEnabled || !nativePlaybackAcknowledged)
            .accessibilityIdentifier("shortDrama.play.retry")
        Button(playback.isWorking ? "取消解析 / 缓冲" : "停止播放") { playback.stop() }
            .frame(minWidth: 44, minHeight: 44).buttonStyle(.bordered)
            .accessibilityIdentifier("shortDrama.play.stop")
        Button("下一集", action: advance).frame(minWidth: 44, minHeight: 44)
            .buttonStyle(.bordered).disabled(!canAdvance || !sourceEnabled || !nativePlaybackAcknowledged)
            .accessibilityIdentifier("shortDrama.play.next")
    }

    private func episodeSection(_ detail: SDDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("播放线路", selection: Binding(get: { line?.id ?? "" }, set: { id in
                playback.stop(); lineID = id; episodeID = nil; groupID = 0
            })) {
                ForEach(detail.lines) { Text($0.name).tag($0.id) }
            }.pickerStyle(.menu).frame(minHeight: 44)
                .accessibilityIdentifier("shortDrama.line")
            Text("选集（\(episodes.count) 集）").font(.headline)
            if episodes.isEmpty {
                Text("此线路没有剧集，请选择其他线路。").foregroundStyle(.secondary)
            } else {
                if groups.count > 1 {
                    Picker("剧集范围", selection: $groupID) {
                        ForEach(groups) { Text($0.label).tag($0.id) }
                    }.pickerStyle(.menu).frame(minHeight: 44)
                }
                Button(ascending ? "倒序显示剧集" : "正序显示剧集") { ascending.toggle() }
                    .frame(minWidth: 44, minHeight: 44)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 110), spacing: 12)], spacing: 12) {
                    ForEach(visibleEpisodes) { episode in
                        Button { play(episode) } label: {
                            VStack(spacing: 6) {
                                if episode.id == episodeID { Image(systemName: "play.fill").accessibilityHidden(true) }
                                Text(episode.title.isEmpty ? "未命名剧集" : episode.title)
                                    .font(.body).fixedSize(horizontal: false, vertical: true)
                            }.padding(8).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered).disabled(!sourceEnabled || !nativePlaybackAcknowledged)
                        .accessibilityLabel(episode.title.isEmpty ? "未命名剧集" : episode.title)
                        .accessibilityValue(episode.id == episodeID ? "当前选中" : "未选中")
                        .accessibilityHint("解析并播放此集")
                        .accessibilityIdentifier("shortDrama.episode.\(episode.id)")
                    }
                }
            }
        }
    }

    private func loadDetail() {
        cancelDetail(); playback.stop(); detail = nil; message = nil
        guard sourceEnabled, scenePhase == .active else {
            message = "片源尚未启用或已切换，请返回首页选择已启用的片源。"; return
        }
        let token = generation, revision = store.authorizationRevision
        loading = true
        detailTask = Task { @MainActor in
            do {
                let result = try await store.detail(item)
                try Task.checkCancellation()
                guard generation == token, store.authorizationRevision == revision,
                      sourceEnabled, result.item.sourceID == item.sourceID, result.item.id == item.id else { return }
                detail = result; lineID = result.lines.first?.id; episodeID = nil; groupID = 0
                loading = false; detailTask = nil
            } catch {
                guard !Task.isCancelled, generation == token, store.authorizationRevision == revision else { return }
                loading = false; detailTask = nil; message = sdErrorMessage(error)
            }
        }
    }

    private func cancelDetail() {
        generation = UUID(); detailTask?.cancel(); detailTask = nil; loading = false
    }

    private func play(_ episode: SDEpisode) {
        guard nativePlaybackAcknowledged, sourceEnabled, scenePhase == .active, episodes.contains(episode) else { playback.stop(); return }
        episodeID = episode.id
        if let index = episodes.firstIndex(where: { $0.id == episode.id }),
           let group = groups.first(where: { $0.start <= index && index <= $0.end }) { groupID = group.id }
        playback.start(store: store, item: item, episode: episode) {
            if autoNext, scenePhase == .active { advance() }
        }
    }

    private func advance() {
        guard sourceEnabled, scenePhase == .active, let episodeID,
              let index = episodes.firstIndex(where: { $0.id == episodeID }),
              episodes.indices.contains(index + 1) else { return }
        play(episodes[index + 1])
    }
}
