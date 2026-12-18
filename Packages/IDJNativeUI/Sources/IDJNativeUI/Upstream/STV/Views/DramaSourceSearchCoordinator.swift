import Foundation

struct DramaSourceSearchBatchResult {
    let index: Int
    let source: DramaSource
    let requestPage: Int
    let requestCursor: String?
    let page: HGPage?
}

/// A query owns this state. Cursors, completion and failures belong to individual
/// sources, never to the merged list. No global result ceiling can hide a late source.
@MainActor
final class DramaSourceSearchState {
    let sources: [DramaSource]
    private(set) var nextPage: [String: Int] = [:]
    private(set) var cursors: [String: String] = [:]
    private(set) var finished: Set<String> = []
    private(set) var failed: Set<String> = []
    private(set) var attempted: Set<String> = []
    private(set) var completed: Set<String> = []
    private var pages: [String: [HGSeries]] = [:]
    private var seen: Set<String> = []
    private var usedCursors: [String: Set<String>] = [:]
    private var emptyRounds: [String: Int] = [:]

    init(sources: [DramaSource]) {
        var keys = Set<String>()
        self.sources = sources.filter { keys.insert($0.rawValue).inserted }
        for source in self.sources { nextPage[source.rawValue] = 1 }
    }

    var totalCount: Int { sources.count }
    var attemptedCount: Int { attempted.count }
    var completedCount: Int { completed.count }
    var failuresCount: Int { failed.count }
    var hasMore: Bool { sources.contains { !finished.contains($0.rawValue) } }

    /// Interleave sources so hundreds of matches at an early source cannot bury
    /// the first match of another source. Keep every accepted result, including >600.
    var items: [HGSeries] {
        let lists = sources.map { pages[$0.rawValue] ?? [] }
        var out: [HGSeries] = []
        for row in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where row < list.count { out.append(list[row]) }
        }
        return out
    }

    func request(for source: DramaSource) -> (page: Int, cursor: String?) {
        (nextPage[source.rawValue] ?? 1, cursors[source.rawValue])
    }

    func begin(_ source: DramaSource) { attempted.insert(source.rawValue) }

    func accept(_ result: DramaSourceSearchBatchResult) {
        let key = result.source.rawValue
        guard !finished.contains(key) else { return }
        completed.insert(key)
        guard let page = result.page else {
            failed.insert(key)
            finished.insert(key)
            return
        }
        let fresh = page.items.filter { seen.insert($0.id).inserted }
        pages[key, default: []].append(contentsOf: fresh)
        emptyRounds[key] = fresh.isEmpty ? (emptyRounds[key] ?? 0) + 1 : 0
        // Stop a broken provider looping forever, without clipping another source.
        if !page.hasMore || page.items.isEmpty {
            finished.insert(key)
        } else if (emptyRounds[key] ?? 0) >= 2 {
            failed.insert(key)
            finished.insert(key)
        } else if let cursor = page.nextCursor, !cursor.isEmpty {
            var used = usedCursors[key] ?? []
            if !used.insert(cursor).inserted {
                failed.insert(key)
                finished.insert(key)
            } else {
                usedCursors[key] = used
                cursors[key] = cursor
                nextPage[key] = result.requestPage + 1
            }
        } else {
            cursors.removeValue(forKey: key)
            nextPage[key] = result.requestPage + 1
        }
        if finished.contains(key) { cursors.removeValue(forKey: key) }
    }
}

/// Sliding window: one slow provider does not stall an entire batch. Cancellation
/// prevents new launches and publication; the provider also receives cancellation.
@MainActor
enum DramaSourceSearchRunner {
    static let maximumConcurrentSources = 6
    typealias Fetch = @MainActor (DramaSource, Int, String?) async throws -> HGPage

    static func run(
        state: DramaSourceSearchState,
        fetch: @escaping Fetch,
        progress: @MainActor () -> Void = {}
    ) async {
        let active = state.sources.enumerated().filter { !state.finished.contains($0.element.rawValue) }
        guard !active.isEmpty, !Task.isCancelled else { return }
        await withTaskGroup(of: DramaSourceSearchBatchResult.self) { group in
            var next = 0
            var running = 0
            while next < active.count || running > 0 {
                guard !Task.isCancelled else { group.cancelAll(); break }
                while next < active.count && running < maximumConcurrentSources {
                    let (index, source) = active[next]
                    let request = state.request(for: source)
                    state.begin(source)
                    next += 1
                    running += 1
                    group.addTask {
                        do {
                            try Task.checkCancellation()
                            let page = try await fetch(source, request.page, request.cursor)
                            try Task.checkCancellation()
                            return DramaSourceSearchBatchResult(index: index, source: source,
                                requestPage: request.page, requestCursor: request.cursor, page: page)
                        } catch {
                            return DramaSourceSearchBatchResult(index: index, source: source,
                                requestPage: request.page, requestCursor: request.cursor, page: nil)
                        }
                    }
                }
                progress()
                guard let result = await group.next(), !Task.isCancelled else { group.cancelAll(); break }
                running -= 1
                state.accept(result)
            }
            if !Task.isCancelled { progress() }
        }
    }
}
