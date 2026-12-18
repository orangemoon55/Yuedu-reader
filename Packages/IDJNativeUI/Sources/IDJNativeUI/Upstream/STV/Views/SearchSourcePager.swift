import Combine
import Foundation

/// Shared by SearchView and the source-switch sheet. A cancelled generation can
/// never change the next query's state, counts, items or cursor sequence.
@MainActor
final class SearchSourcePager: ObservableObject {
    @Published private(set) var items: [HGSeries] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasMore = false
    @Published private(set) var failureCount = 0
    @Published private(set) var attemptedCount = 0
    @Published private(set) var completedCount = 0
    @Published private(set) var totalCount = 0

    private var fetcher: DramaSourceSearchRunner.Fetch?
    private var state = DramaSourceSearchState(sources: [])
    private var token = UUID()
    private var worker: Task<Void, Never>?

    func reset(sources: [DramaSource], fetch: @escaping DramaSourceSearchRunner.Fetch) {
        cancel()
        state = DramaSourceSearchState(sources: sources)
        fetcher = fetch
        publish(state)
        loadMore()
    }

    func loadMore() {
        guard !isLoading, state.hasMore, let fetcher else { return }
        isLoading = true
        let active = token
        let queryState = state
        worker = Task { [weak self] in
            await DramaSourceSearchRunner.run(state: queryState, fetch: fetcher) { [weak self] in
                guard let self, self.token == active, !Task.isCancelled else { return }
                self.publish(queryState)
            }
            guard let self, !Task.isCancelled, self.token == active else { return }
            self.publish(queryState)
            self.isLoading = false
            self.worker = nil
        }
    }

    /// Keep accepted pages so a navigation round-trip can resume the unfinished
    /// sources, without restarting already completed pages.
    func cancel() {
        token = UUID()
        worker?.cancel()
        worker = nil
        isLoading = false
    }

    func clear() {
        cancel()
        fetcher = nil
        state = DramaSourceSearchState(sources: [])
        publish(state)
    }

    private func publish(_ state: DramaSourceSearchState) {
        items = state.items
        totalCount = state.totalCount
        attemptedCount = state.attemptedCount
        completedCount = state.completedCount
        failureCount = state.failuresCount
        hasMore = state.hasMore
    }
}
