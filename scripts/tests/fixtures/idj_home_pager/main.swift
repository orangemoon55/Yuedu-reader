import Foundation

// Standalone native harness: swiftc HomePagerState.swift main.swift -o <temporary binary>.
// Intentionally no SwiftUI/SPM/app dependencies; the exact production state machine is compiled.
struct Fixture: Decodable {
    let name: String
    let pages: [String]?
    let count: Int?
    let selected: String?
    let steps: [Step]
}
struct Expected: Decodable {
    let selected: String?
    let position: String?
    let pending: String?
    let revision: UInt64
    let neighbors: [String]?
    let mounted: [String]?
}
struct Step: Decodable {
    let event: String
    let page: String?
    let pages: [String]?
    let revision: UInt64?
    let serial: UInt64?
    let expect: Expected
}

func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}
let fixturesURL = URL(fileURLWithPath: CommandLine.arguments[1])
let cases = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: fixturesURL))
var events = 0
for fixture in cases {
    let pages = fixture.pages ?? (0..<(fixture.count ?? 0)).map { "site:\($0)" }
    var state = HomePagerState(pages: pages, selection: fixture.selected)
    var visited = Set(state.selection.map { [$0] } ?? [])
    for (offset, step) in fixture.steps.enumerated() {
        switch step.event {
        case "observe":
            state.receive(step.page.map { HomePagerPageID(page: $0) }, revision: step.revision ?? state.revision)
        case "select":
            if let page = step.page { state.select(page) }
        case "drag": state.beginUserInteraction()
        case "layout": _ = state.reanchor()
        case "finish": state.finishCommand(step.serial ?? state.commandSerial)
        case "replace":
            let next = step.pages ?? []
            state.replacePages(next)
            visited.formIntersection(Set(next))
        default: fatalError("Unknown fixture event: \(step.event)")
        }
        if let selected = state.selection { visited.insert(selected) }
        let expected = step.expect
        let context = "\(fixture.name)[\(offset)] \(step.event)"
        require(state.selection == expected.selected, "\(context): selected")
        require(state.position?.page == expected.position, "\(context): position")
        require(state.pendingSelection == expected.pending, "\(context): pending")
        require(state.revision == expected.revision, "\(context): revision")
        require(state.pageIDs.map(\.page) == state.pages, "\(context): page IDs")
        if let neighbors = expected.neighbors {
            require(state.pages.filter { state.isNeighbor($0) } == neighbors, "\(context): neighbors")
        }
        if let mounted = expected.mounted {
            require(state.pages.filter { visited.contains($0) || state.isNeighbor($0) } == mounted, "\(context): mounted")
        }
        events += 1
    }
}
print("PASS native HomePagerState: \(cases.count) fixtures / \(events) events")
