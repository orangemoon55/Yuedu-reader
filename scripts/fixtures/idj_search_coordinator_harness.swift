import Foundation

// Only transport models are mocked. The coordinator is compiled from its production file.
struct DramaSource: Hashable { let rawValue: String }
struct HGSeries { let id: String }
struct HGPage {
    var items: [HGSeries]
    var hasMore: Bool
    var nextCursor: String? = nil
}
enum MockError: Error { case failed }

@MainActor final class Probe {
    var running = 0
    var peak = 0
    var calls: [(String, Int, String?)] = []
    func fetch(_ source: DramaSource, _ page: Int, _ cursor: String?) async throws -> HGPage {
        calls.append((source.rawValue, page, cursor))
        running += 1; peak = max(peak, running)
        defer { running -= 1 }
        try await Task.sleep(nanoseconds: source.rawValue == "0" ? 4_000_000 : 1_000_000)
        if source.rawValue == "2" { throw MockError.failed }
        let count = source.rawValue == "0" ? 700 : 1
        return HGPage(items: (0..<count).map { HGSeries(id: "\(source.rawValue)-\(page)-\($0)") },
                      hasMore: page == 1, nextCursor: page == 1 ? "cursor-\(source.rawValue)" : nil)
    }
}

@main struct Check {
    @MainActor static func main() async {
        let sources = (0..<19).map { DramaSource(rawValue: String($0)) }
        let state = DramaSourceSearchState(sources: sources + [sources[0]])
        let probe = Probe()
        await DramaSourceSearchRunner.run(state: state, fetch: probe.fetch)
        precondition(state.totalCount == 19 && state.attemptedCount == 19 && state.completedCount == 19)
        precondition(state.failuresCount == 1 && probe.peak <= 6 && probe.peak > 1)
        precondition(state.items.count == 717 && state.items.contains { $0.id == "18-1-0" })
        precondition(state.items.prefix(18).contains { $0.id == "18-1-0" })
        await DramaSourceSearchRunner.run(state: state, fetch: probe.fetch)
        precondition(!state.hasMore && state.attemptedCount == 19 && state.failuresCount == 1)
        precondition(probe.calls.count == 37)
        for call in probe.calls where call.1 == 2 { precondition(call.2 == "cursor-\(call.0)") }
        let cancelled = DramaSourceSearchState(sources: sources)
        var started = 0
        var delivered = 0
        let job = Task { @MainActor in
            await DramaSourceSearchRunner.run(state: cancelled, fetch: { _, _, _ in
                started += 1
                try await Task.sleep(nanoseconds: 2_000_000_000)
                return HGPage(items: [HGSeries(id: "late")], hasMore: false)
            }, progress: { delivered += 1 })
        }
        while started < 6 { await Task.yield() }
        job.cancel()
        await job.value
        precondition(started == 6 && cancelled.items.isEmpty && cancelled.completedCount == 0)
        precondition(cancelled.failuresCount == 0 && delivered == 1)
        // Empty scope remains empty; repeated cursors terminate only that source.
        let empty = DramaSourceSearchState(sources: [])
        precondition(!empty.hasMore && empty.items.isEmpty)
        let looping = DramaSourceSearchState(sources: [sources[0]])
        for _ in 0..<2 {
            await DramaSourceSearchRunner.run(state: looping, fetch: { _, page, _ in
                HGPage(items: [HGSeries(id: "item-\(page)")], hasMore: true, nextCursor: "same")
            })
        }
        precondition(!looping.hasMore && looping.failuresCount == 1)
        print("Production coordinator: 19 sources, tail, >600 fairness, failure, cursors, cancellation, empty scope and loop protection passed")
    }
}
