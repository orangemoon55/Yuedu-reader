#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// A progress entry is a last-update snapshot, not a viewing event. Never add up
/// seek positions and claim that the sum was the viewer's daily screen time.
struct FilmActivitySnapshot {
    let days: [Date]
    let groups: [Date: [PlaybackHistoryEntry]]
    init(entries: [PlaybackHistoryEntry], now: Date, calendar: Calendar) {
        let end = calendar.startOfDay(for: now)
        days = (-69...0).compactMap { calendar.date(byAdding: .day, value: $0, to: end) }
        groups = Dictionary(grouping: entries.filter { $0.context.readingProgress == nil }) {
            calendar.startOfDay(for: $0.updatedAt)
        }
    }
}

extension EnvironmentValues {
    @Entry var filmShowDiscoverRoot: (@MainActor () -> Void)? = nil
}

struct FilmViewingBoard: View {
    @Environment(\.filmShowDiscoverRoot) private var showDiscoverRoot
    @State private var resumeOwner = UUID()
    @Environment(Store.self) private var store
    @Environment(\.calendar) private var calendar
    @Environment(\.isLocalPageActive) private var active
    @AppStorage("film.board.showActivity") private var showActivity = true
    @AppStorage("film.board.showWatchlist") private var showWatchlist = true
    @State private var selected: Date?
    @State private var editing = false
    @State private var now = Date()

    var body: some View {
        WithPerceptionTracking {
            let snapshot = FilmActivitySnapshot(entries: store.visibleHistory, now: now, calendar: calendar)
            let day = selected ?? calendar.startOfDay(for: now)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if editing {
                        VStack(spacing: 12) {
                            Toggle("历史观看", isOn: $showActivity)
                            Toggle("待看票根", isOn: $showWatchlist)
                        }.padding(16).filmBoardTile()
                    }
                    week(snapshot, day: day)
                    dayCard(snapshot.groups[day] ?? [], day: day)
                    if showActivity { activity(snapshot, day: day) }
                    destinations
                    if showWatchlist { FilmWatchlistSection() }
                    if !store.favorites.titleVideos.isEmpty { tickets }
                }.padding(.leading, 18).padding(.trailing, 16).padding(.vertical, 16)
            }
            .navigationTitle("我的").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    RouteLink { LocalSourceSettingsView() } label: {
                        Label("当前订阅", systemImage: "person.crop.circle.fill").labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? "完成" : "编辑") { editing.toggle() }
                }
            }
            .background { FilmBoardBackground() }
            .onDisappear { store.cancelResume(owner: resumeOwner) }
            .appOnChange(of: active) { _, value in
                if value { now = Date() } else { store.cancelResume(owner: resumeOwner) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                now = Date(); selected = nil
            }
            .accessibilityIdentifier("film.profile.board")
        }
    }

    private func week(_ snapshot: FilmActivitySnapshot, day: Date) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(snapshot.days.suffix(7)), id: \.self) { date in
                Button { selected = date } label: {
                    VStack(spacing: 4) {
                        Text(date, format: .dateTime.day()).font(.headline.monospacedDigit())
                        Text(date, format: .dateTime.weekday(.narrow)).font(.caption)
                        Circle().fill(snapshot.groups[date] == nil ? Color.clear : Color.indigo).frame(width: 4, height: 4)
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                        .foregroundStyle(date == day ? Color.pink : Color.primary)
                        .background(Color.primary.opacity(date == day ? 0.065 : 0), in: Capsule())
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(date == day ? .isSelected : [])
            }
        }
    }

    private func dayCard(_ entries: [PlaybackHistoryEntry], day: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(day, format: .dateTime.year().month().day()).font(.subheadline.bold())
                Spacer()
                Text("\(entries.count) 条进度更新").font(.caption).foregroundStyle(.secondary)
            }
            if entries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tv").font(.title2).foregroundStyle(.secondary)
                    Text("这天没有更新的观看记录").font(.subheadline.weight(.medium))
                    Button("去发现") {
                        if let showDiscoverRoot { showDiscoverRoot() } else { store.section = .home }
                    }.font(.footnote)
                }.padding(.vertical, 16).frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(entries) { entry in
                            Button {
                                guard active else { return }
                                store.resume(entry, owner: resumeOwner)
                            } label: { HistoryCardLabel(entry: entry) }
                                .buttonStyle(.plain).accessibilityLabel("继续观看 " + entry.context.displayTitle)
                        }
                    }
                }
                Text("已看完 \(entries.filter(\.completed).count) · 继续观看 \(entries.filter { !$0.completed }.count)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(16).filmBoardTile()
    }

    private func activity(_ snapshot: FilmActivitySnapshot, day: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("历史观看").font(.subheadline.weight(.semibold))
                Spacer()
                Button("今天") { selected = nil }.font(.caption)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 14), spacing: 4) {
                ForEach(snapshot.days, id: \.self) { date in
                    let count = snapshot.groups[date]?.count ?? 0
                    Button { selected = date } label: {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(count == 0 ? Color.primary.opacity(0.055) : Color.indigo.opacity(min(1, 0.3 + Double(count) * 0.18)))
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(date == day ? Color.indigo : .clear, lineWidth: 1.5) }
                    }.buttonStyle(.plain)
                        .accessibilityLabel(Text(date, style: .date)).accessibilityValue("\(count) 条更新")
                        .accessibilityAddTraits(date == day ? .isSelected : [])
                }
            }
            Text("近 70 天 · 按每条记录最后更新时间统计").font(.caption2).foregroundStyle(.secondary)
        }.padding(16).filmBoardTile()
    }
    private var destinations: some View {
        HStack(spacing: 12) {
            RouteLink { PlaybackHistoryView() } label: {
                Label("观看记录", systemImage: "clock").frame(maxWidth: .infinity, minHeight: 52).filmBoardTile()
            }
            RouteLink { FavoritesView() } label: {
                Label("收藏", systemImage: "heart").frame(maxWidth: .infinity, minHeight: 52).filmBoardTile()
            }
        }.font(.subheadline.weight(.semibold)).buttonStyle(.plain)
    }
    private var tickets: some View {
        WithPerceptionTracking {
            let favorites = store.favorites.titleVideos
            VStack(alignment: .leading, spacing: 12) {
                RouteLink { FavoritesView() } label: {
                    HStack {
                        Text("片源收藏 · \(favorites.count)").font(.title3.bold())
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                    }.frame(minHeight: 40)
                }.buttonStyle(.plain)
                ForEach(Array(favorites.prefix(6)), id: \.self) { video in
                    WithPerceptionTracking { FavoriteFilmTicket(video: video) }
                }
            }
        }
    }
}
#endif
