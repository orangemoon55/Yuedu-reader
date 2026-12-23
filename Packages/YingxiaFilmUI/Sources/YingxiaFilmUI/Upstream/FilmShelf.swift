#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

extension FilmShelfTitle {
    init(_ item: TMDBCatalog.Item) {
        self.init(catalogID: item.id, series: item.mediaType == .tv, name: item.name,
                  year: item.year, poster: item.poster ?? item.backdrop)
    }
    var item: TMDBCatalog.Item {
        TMDBCatalog.Item(id: catalogID, mediaType: series ? .tv : .movie, name: name,
                         originalName: "", year: year, overview: "", poster: poster,
                         backdrop: nil, rating: nil, genreIDs: [])
    }
}

/// One store for all retained tabs. This local catalog list is distinct from
/// provider favorites and never changes marks in playback history or iCloud.
@MainActor @Perceptible final class FilmShelf {
    private static let key = "local.film.catalogShelf.v1"
    private static let limit = 512 * 1024
    private let defaults: UserDefaults
    private(set) var archive = FilmShelfArchive()
    private(set) var unreadable = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard defaults.object(forKey: Self.key) != nil else { return }
        guard let data = defaults.data(forKey: Self.key), data.count <= Self.limit,
              let decoded = try? JSONDecoder().decode(FilmShelfArchive.self, from: data), decoded.valid else {
            unreadable = true; return
        }
        archive = decoded
    }
    func update(_ change: (inout FilmShelfArchive) -> Void) throws {
        guard !unreadable else { throw Failure.unreadable }
        var next = archive
        change(&next)
        guard next.valid else { throw Failure.invalid }
        let data = try JSONEncoder().encode(next)
        guard data.count <= Self.limit else { throw Failure.full }
        defaults.set(data, forKey: Self.key)
        archive = next
    }
    enum Failure: LocalizedError {
        case unreadable, invalid, full
        var errorDescription: String? {
            switch self {
            case .unreadable: return "本机待看与追剧记录无法读取，原记录已保留。"
            case .invalid: return "影片或剧集信息不完整，未修改记录。"
            case .full: return "本机待看与追剧记录已满，请先整理后再保存。"
            }
        }
    }
}

private struct FilmShelfTicketPerforation: View {
    var body: some View { GeometryReader { g in Path { p in p.move(to: CGPoint(x: g.size.width / 2, y: 0)); p.addLine(to: CGPoint(x: g.size.width / 2, y: g.size.height)) }.stroke(.white.opacity(0.58), style: StrokeStyle(lineWidth: 1.2, dash: [2, 4])) } }
}
private struct FilmShelfTicketBarcode: View {
    let seed: String
    var body: some View { VStack(spacing: 3) { ForEach(Array([20,28,15,25,31,18,27,14].enumerated()), id: \.offset) { i, w in Rectangle().fill(.white.opacity(0.75)).frame(width: CGFloat(w), height: i.isMultiple(of: 4) ? 3 : 2) }; Text(String(seed.suffix(5))).font(.system(size: 6, design: .monospaced)).foregroundStyle(.white.opacity(0.58)) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
}
private struct FilmShelfTicketShape: InsettableShape {
    var insetAmount: CGFloat = 0
    func inset(by amount: CGFloat) -> some InsettableShape { var copy = self; copy.insetAmount += amount; return copy }
    func path(in rect: CGRect) -> Path {
        let b = rect.insetBy(dx: insetAmount, dy: insetAmount); let r = min(16, b.height / 5); var p = Path()
        p.addRoundedRect(in: b, cornerSize: CGSize(width: r, height: r)); return p
    }
}

struct FilmWatchButton: View {
    @Environment(Store.self) private var store
    let item: TMDBCatalog.Item
    @Binding var receipt: FilmShelfTitle?
    var body: some View {
        WithPerceptionTracking {
            let title = FilmShelfTitle(item)
            let queued = store.filmShelf.archive.record(title.id)?.queued == true
            Button {
                do {
                    try store.filmShelf.update { $0.toggle(title) }
                    receipt = store.filmShelf.archive.record(title.id)?.queued == true ? title : nil
                } catch { store.error = error.localizedDescription }
            } label: {
                Image(systemName: queued ? "heart.fill" : "heart")
                    .font(.headline).foregroundStyle(queued ? Color.pink : Color.primary)
                    .frame(width: 44, height: 44).background(.primary.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }.buttonStyle(.plain).disabled(title.catalogID <= 0 || title.name.isEmpty)
                .sensoryFeedback(.selection, trigger: queued)
                .accessibilityLabel(queued ? "移出待看" : "加入待看")
                .accessibilityAddTraits(queued ? .isSelected : [])
                .accessibilityIdentifier("discover.detail.watchlist")
        }
    }
}

/// Reuse the existing ticket drawing, not a provider FavoriteVideo with a made-up source.
struct FilmCatalogTicket: View {
    let title: FilmShelfTitle
    let caption: String
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        HStack(spacing: 12) {
            PosterImage(url: title.poster).frame(width: 60, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(caption).font(.caption2.bold()).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                Text(title.name).font(.headline.bold()).lineLimit(2).multilineTextAlignment(.leading)
                Text([title.series ? "剧集" : "电影", title.year.map(String.init)].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.caption).foregroundStyle(.white.opacity(0.75))
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.isAccessibilitySize {
                FilmShelfTicketPerforation().frame(width: 8, height: 86).accessibilityHidden(true)
                FilmShelfTicketBarcode(seed: title.id).frame(width: 28, height: 86).accessibilityHidden(true)
            }
        }.padding(.vertical, 12).padding(.leading, 18).padding(.trailing, 16).foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(red: 0.21, green: 0.08, blue: 0.13),
                                                Color(red: 0.42, green: 0.20, blue: 0.26)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(FilmShelfTicketShape()).contentShape(FilmShelfTicketShape())
            .shadow(color: .black.opacity(0.12), radius: 6, y: 4)
            .accessibilityElement(children: .combine)
    }
}

struct FilmWatchlistSection: View {
    @Environment(Store.self) private var store
    var body: some View {
        WithPerceptionTracking {
            let items = store.filmShelf.archive.records
            let waiting = items.filter(\.queued).count
            let tracking = items.filter { !$0.watched.isEmpty }.count
            VStack(alignment: .leading, spacing: 12) {
                RouteLink { FilmWatchlistPage() } label: {
                    HStack(spacing: 10) {
                        Text("待看 \(waiting)").font(.title3.bold())
                        Text("追剧 \(tracking)").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("film.shelf.all")
                if store.filmShelf.unreadable {
                    Text("本机记录无法读取，原记录已保留。").font(.footnote)
                } else if items.isEmpty {
                    Text("在影片详情轻点爱心加入待看，也可以在分季列表标记看过的剧集。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(items.prefix(3))) { row in FilmShelfLink(row: row) }
            }
        }
    }
}

private struct FilmShelfLink: View {
    let row: FilmShelfRecord
    private var caption: String {
        let progress = row.watched.isEmpty ? nil : "已标记 \(row.count) 集"
        return [row.queued ? "待看" : nil, progress].compactMap { $0 }.joined(separator: "  ·  ")
    }
    var body: some View {
        let item = row.title.item, season = row.lastSeason
        RouteLink { DiscoverDetailView(item: item, openingSeason: season) } label: {
            FilmCatalogTicket(title: row.title, caption: caption)
        }.buttonStyle(.plain).accessibilityIdentifier("film.shelf.ticket.\(row.id)")
    }
}

private struct FilmWatchlistPage: View {
    @Environment(Store.self) private var store
    @State private var tracking = false
    @State private var pending: FilmShelfTitle?
    var body: some View {
        WithPerceptionTracking {
            let items = store.filmShelf.archive.records
            let visible = items.filter { tracking ? !$0.watched.isEmpty : $0.queued }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Picker("查看", selection: $tracking) {
                        Text("待看 \(items.filter(\.queued).count)").tag(false)
                        Text("追剧 \(items.filter { !$0.watched.isEmpty }.count)").tag(true)
                    }.pickerStyle(.segmented)
                    Text("仅保存在本机。手动标记不改变实际播放进度。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if store.filmShelf.unreadable {
                        Text("本机记录无法读取，原记录已保留。")
                    } else if visible.isEmpty {
                        ContentUnavailableView(tracking ? "暂无追剧标记" : "还没有待看影片",
                                               systemImage: tracking ? "checkmark.circle" : "ticket")
                    }
                    ForEach(visible) { row in
                        VStack(spacing: 4) {
                            FilmShelfLink(row: row)
                            HStack {
                                Spacer()
                                Button(row.queued ? "移出待看" : "加入待看") {
                                    do { try store.filmShelf.update { $0.toggle(row.title) } }
                                    catch { store.error = error.localizedDescription }
                                }.frame(minHeight: 44)
                                if tracking {
                                    Button("清除追剧标记", role: .destructive) { pending = row.title }
                                        .frame(minHeight: 44)
                                }
                            }.font(.footnote.bold())
                        }
                    }
                }.padding(.leading, 18).padding(.trailing, 16).padding(.vertical, 16)
            }.background { FilmBoardBackground() }
                .navigationTitle("待看与追剧").navigationBarTitleDisplayMode(.inline)
                .onAppear { if !items.contains(where: \.queued) { tracking = true } }
                .confirmationDialog("清除这部剧所有季的手动标记？", isPresented: Binding(
                    get: { pending != nil }, set: { if !$0 { pending = nil } }),
                    titleVisibility: .visible, presenting: pending) { title in
                    Button("清除《\(title.name)》标记", role: .destructive) {
                        do { try store.filmShelf.update { $0.clearProgress(title) } }
                        catch { store.error = error.localizedDescription }
                    }
                    Button("取消", role: .cancel) {}
                } message: { _ in Text("保留待看票根、片源收藏和观看记录。") }
        }
    }
}
#endif
