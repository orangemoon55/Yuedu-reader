#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// Choosing a correction requires an explicit tap on a real title from the
/// configured catalog. Never promote an ambiguous source result by its rank.
struct FilmTitlePicker: View {
    let initial: String
    let candidates: [TMDBCatalog.Item]
    let choose: (TMDBCatalog.Item) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var matches: [TMDBCatalog.Item]
    @State private var query = ""
    @State private var request: UUID?
    @State private var busy = false
    @State private var failure: String?
    @State private var service = TMDBServiceSettings.identity

    init(initial: String, candidates: [TMDBCatalog.Item], choose: @escaping (TMDBCatalog.Item) -> Void) {
        self.initial = initial; self.candidates = candidates; self.choose = choose
        _draft = State(initialValue: initial)
        _matches = State(initialValue: candidates)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("输入影片或剧集名称", text: $draft)
                            .autocorrectionDisabled().submitLabel(.search).onSubmit(submit)
                        Button("搜索", action: submit).buttonStyle(.borderless)
                            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } footer: { Text("也可输入 TMDB 编号，如 tv:123 或 movie:123。请核对类型、年份和海报，匹配不会更换播放文件。") }
                if busy { ProgressView("正在查询 TMDB…") }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
                if !busy && failure == nil && matches.isEmpty && request != nil {
                    Text("未找到匹配作品，请换个片名试试。")
                }
                ForEach(matches, id: \.key) { candidate in
                    Button {
                        guard !busy, service == TMDBServiceSettings.identity, candidate.id > 0 else { return }
                        choose(candidate)
                    } label: {
                        DiscoverSearchRow(item: candidate).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("detail.match.\(candidate.key)")
                }
            }
            .navigationTitle("匹配 TMDB").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .task(id: request) { [request] in
                guard let request, !Task.isCancelled else { return }
                await search(query, id: request)
            }
            .onReceive(NotificationCenter.default.publisher(for: TMDBServiceSettings.changed)) { _ in
                request = nil; matches = []; busy = false; dismiss()
            }
        }
    }

    private func submit() {
        let name = LocalCatalogSearchPolicy.keyword(draft)
        guard !name.isEmpty, service == TMDBServiceSettings.identity else { return }
        query = name; matches = []; busy = true; failure = nil; request = UUID()
    }

    private func search(_ name: String, id: UUID) async {
        guard id == request, service == TMDBServiceSettings.identity else { return }
        defer { if id == request { busy = false } }
        do {
            let rows: [TMDBCatalog.Item]
            if let (kind, number) = FilmSearchRecovery.reference(name) {
                let work = try await TMDBMatch.details(kind, id: number, season: nil, refresh: true, expectedService: service)
                guard work.id == number, work.mediaType == kind, !work.name.isEmpty else { throw URLError(.cannotParseResponse) }
                rows = [TMDBCatalog.Item(id: work.id, mediaType: kind, name: work.name, originalName: work.originalName,
                    year: work.year, overview: work.overview, poster: work.poster, backdrop: work.backdrop,
                    rating: work.rating, genreIDs: [], date: work.date)]
            } else {
                do {
                    rows = try await TMDBMatch.search(name, expectedService: service).map(\.catalogItem)
                } catch {
                    guard service == "builtin", TMDBCatalog.canRecoverTitleSearch(error) else { throw error }
                    let fallback = try await FilmSearchRecovery.groups(name, service: service, session: FilmCatalogRace.session)
                    rows = fallback.rows
                }
            }
            guard !Task.isCancelled, id == request, service == TMDBServiceSettings.identity else { return }
            var seen = Set<String>()
            matches = rows.filter { $0.id > 0 && seen.insert($0.key).inserted }
        } catch {
            guard !Task.isCancelled, id == request, service == TMDBServiceSettings.identity else { return }
            failure = FilmQueryStatus.message(error)
        }
    }
}
#endif
