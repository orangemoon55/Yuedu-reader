#if os(iOS)
import SwiftUI
import YingxiaFilmCore

/// Confirmed, manual episode marks only. A tap on a catalog card is not proof of viewing.
struct FilmProgressSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    let title: FilmShelfTitle
    let number: Int
    let episodes: [TMDBMatch.EpisodeInfo]
    let fallback: URL?
    let anchor: Int?
    @State private var draft: FilmSeasonDraft
    @State private var discard = false
    @State private var problem: String?

    init(item: TMDBCatalog.Item, number: Int, episodes: [TMDBMatch.EpisodeInfo], marked: Set<Int>,
         fallback: URL?, selected: FilmEpisodeChoice?) {
        self.title = FilmShelfTitle(item)
        self.number = number
        self.episodes = episodes
        self.fallback = fallback
        let value = FilmSeasonDraft(episodes: episodes.map(\.number), marked: marked)
        _draft = State(initialValue: value)
        if let selected, selected.season == number, value.available.contains(selected.episode) {
            anchor = selected.episode
        } else {
            anchor = episodes.first { !marked.contains($0.number) }?.number
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.17), lineWidth: 3)
                    Circle().trim(from: 0, to: CGFloat(draft.selected.count) / CGFloat(max(1, episodes.count)))
                        .stroke(Color.indigo, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }.frame(width: 26, height: 26).frame(width: 44).accessibilityHidden(true)
                VStack(spacing: 3) {
                    Text("追剧进度").font(.headline)
                    Text("第 \(number) 季 · \(draft.selected.count) / \(episodes.count) 集")
                        .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                Button {
                    if draft.changed { discard = true } else { dismiss() }
                } label: {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .background(.thinMaterial, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("关闭").accessibilityIdentifier("film.progress.close")
            }.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 10)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(episodes, id: \.number) { episode in
                            row(episode).id(episode.number)
                        }
                    }.padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 8)
                }.onAppear {
                    if let anchor { proxy.scrollTo(anchor, anchor: .center) }
                }
            }
            Divider()
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Button("全选") { draft.selectAll() }.disabled(draft.selected == draft.available)
                        .frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("film.progress.all")
                    Button("取消全选") { draft.clear() }.disabled(draft.selected.isEmpty)
                        .frame(minHeight: 44).accessibilityIdentifier("film.progress.none")
                    Spacer(minLength: 0)
                    Button("保存", action: save).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .disabled(!draft.changed).accessibilityIdentifier("film.progress.save")
                }.font(.subheadline.weight(.semibold))
                Text("只更新本季手动标记，不影响续播位置。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 18).padding(.vertical, 8)
        }.background { FilmBoardBackground() }
            .interactiveDismissDisabled(draft.changed)
            .confirmationDialog("放弃未保存的标记？", isPresented: $discard, titleVisibility: .visible) {
                Button("放弃修改", role: .destructive) { dismiss() }
                Button("继续编辑", role: .cancel) {}
            }
            .alert("未能保存", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(problem ?? "") }
    }

    private func row(_ episode: TMDBMatch.EpisodeInfo) -> some View {
        let checked = draft.selected.contains(episode.number)
        return Button { draft.toggle(episode.number) } label: {
            HStack(spacing: 10) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? Color.indigo : Color.secondary).font(.title3)
                if !type.isAccessibilitySize {
                    PosterImage(url: episode.still ?? fallback).frame(width: 114, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(episode.name.isEmpty ? "第 \(episode.number) 集" : episode.name)
                        .font(.subheadline.bold()).lineLimit(2)
                    HStack(spacing: 6) {
                        if !episode.name.isEmpty { Text("第 \(episode.number) 集") }
                        if let value = episode.runtime, value.isFinite,
                           let minutes = Int(exactly: value.rounded(.towardZero)), minutes > 0 {
                            Text("\(minutes) 分钟")
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                    if !episode.overview.isEmpty {
                        Text(episode.overview).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
                }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 64).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
            .accessibilityValue(checked ? "已看" : "未标记").accessibilityAddTraits(checked ? .isSelected : [])
            .accessibilityIdentifier("film.progress.episode.\(episode.number)")
    }

    private func save() {
        guard draft.changed else { return }
        do {
            try store.filmShelf.update { $0.save(draft, title: title, season: number) }
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
#endif
