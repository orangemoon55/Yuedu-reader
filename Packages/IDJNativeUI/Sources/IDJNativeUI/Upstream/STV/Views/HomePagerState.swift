/// Only the outer home pager uses this ID type. Feed/category/hero IDs cannot become source selections.
struct HomePagerPageID<Page: Hashable>: Hashable, Identifiable {
    let page: Page
    var id: Self { self }
}

/// Value-only paging state, independent of SwiftUI so command/observation ordering can be tested.
/// The index is rebuilt only when the source catalogue changes, never on a scroll callback or per cell.
struct HomePagerState<Page: Hashable> {
    private(set) var pages: [Page]
    private(set) var pageIDs: [HomePagerPageID<Page>]
    private var indices: [Page: Int]
    private(set) var selection: Page?
    private(set) var position: HomePagerPageID<Page>?
    private(set) var pendingSelection: Page?
    private(set) var revision: UInt64 = 0
    private(set) var commandSerial: UInt64 = 0

    private static func stableUnique(_ input: [Page]) -> [Page] {
        var seen = Set<Page>()
        return input.filter { seen.insert($0).inserted }
    }

    init(pages proposedPages: [Page], selection proposed: Page?) {
        let pages = Self.stableUnique(proposedPages)
        let index = Dictionary(uniqueKeysWithValues: pages.enumerated().map { ($0.element, $0.offset) })
        self.pages = pages
        self.pageIDs = pages.map { HomePagerPageID(page: $0) }
        self.indices = index
        let selected = proposed.flatMap { index[$0] == nil ? nil : $0 } ?? pages.first
        self.selection = selected
        self.position = selected.map { HomePagerPageID(page: $0) }
        self.pendingSelection = selected
    }

    func contains(_ page: Page) -> Bool { indices[page] != nil }

    func isNeighbor(_ page: Page) -> Bool {
        guard let selection, let current = indices[selection], let target = indices[page] else { return false }
        return abs(current - target) <= 1
    }

    /// Header/menu intent: update the one selected value and command the scroll position once.
    @discardableResult
    mutating func select(_ page: Page) -> Bool {
        guard contains(page), selection != page else { return false }
        selection = page
        position = HomePagerPageID(page: page)
        pendingSelection = page
        commandSerial &+= 1
        return true
    }

    func accepts(_ id: HomePagerPageID<Page>?, revision expectedRevision: UInt64) -> Bool {
        guard expectedRevision == revision, let id, contains(id.page) else { return false }
        // Animated commands may report the old or intermediate pages. They are not new user intent.
        return pendingSelection == nil || pendingSelection == id.page
    }

    /// Scroll feedback never issues a scroll command. Nil, foreign and obsolete catalogue reports are ignored.
    mutating func receive(_ id: HomePagerPageID<Page>?, revision expectedRevision: UInt64) {
        guard accepts(id, revision: expectedRevision), let id else { return }
        pendingSelection = nil
        position = id
        selection = id.page
    }

    /// A real horizontal drag can interrupt a command, including an initial position with no acknowledgement.
    mutating func beginUserInteraction() {
        pendingSelection = nil
        commandSerial &+= 1
    }

    /// SwiftUI transaction completion, not a timer: release the guard even if the same ID emits no setter call.
    mutating func finishCommand(_ serial: UInt64) {
        guard serial == commandSerial else { return }
        pendingSelection = nil
    }

    /// Layout changes are commands even when the selected identity did not change (reorder/resize).
    mutating func reanchor() -> HomePagerPageID<Page>? {
        commandSerial &+= 1
        pendingSelection = selection
        position = selection.map { HomePagerPageID(page: $0) }
        return position
    }

    /// Preserve identity on reorder; if removed, use its former slot (or the new final slot).
    /// An empty catalogue has no selection; repopulating it selects the first page.
    @discardableResult
    mutating func replacePages(_ proposedNext: [Page]) -> Bool {
        let next = Self.stableUnique(proposedNext)
        guard next != pages else { return false }
        let oldIndex = selection.flatMap { indices[$0] } ?? 0
        let index = Dictionary(uniqueKeysWithValues: next.enumerated().map { ($0.element, $0.offset) })
        let retained = selection.flatMap { index[$0] == nil ? nil : $0 }
        pages = next
        pageIDs = next.map { HomePagerPageID(page: $0) }
        indices = index
        selection = retained ?? (next.isEmpty ? nil : next[min(oldIndex, next.count - 1)])
        revision &+= 1
        _ = reanchor()
        return true
    }
}
