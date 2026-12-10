import Foundation
import Testing
@testable import yuedu_app

struct MediaTabMenuTests {
    @Test("home quick menu preserves music, short drama and film in the reviewed order")
    func discoveryMenuOrder() {
        #expect(MediaHubKind.quickActionKinds(for: .explore) == [.music, .shortDrama, .film])
        #expect(MediaHubSelection.route(.shortDrama, isLibrary: false)?.id == "shortDrama.hub")
        #expect(MediaHubSelection.route(.shortDrama, isLibrary: true)?.id == "shortDrama.library")
        #expect(MediaHubSelection.route(.film, isLibrary: false)?.id == "film.hub")
    }

    @Test("bookshelf quick menu offers every media category")
    func bookshelfMenuOrder() {
        #expect(MediaHubKind.quickActionKinds(for: .bookshelf) == [.music, .shortDrama, .film])
    }

    @Test("each content category offers all three other categories, without itself or duplicates")
    func allCategorySwitches() {
        let categories: [MediaHubKind?] = [nil, .music, .shortDrama, .film]
        let allNames: Set<String> = ["reading", "music", "shortDrama", "film"]
        for tab in [RootTabItem.explore, .bookshelf] {
            for current in categories {
                let media = MediaHubKind.quickActionKinds(for: tab, excluding: current)
                let targets = media.map(\.rawValue) + (current == nil ? [] : ["reading"])
                #expect(targets.count == 3)
                #expect(Set(targets) == allNames.subtracting([current?.rawValue ?? "reading"]))
                #expect(Set(targets).count == targets.count)
            }
        }
    }

    @Test("library category titles stay aligned with the bookshelf switch menu")
    func libraryCategoryTitles() {
        #expect(MediaHubKind.music.libraryTitleKey == "音乐库")
        #expect(MediaHubKind.film.libraryTitleKey == "影视库")
        #expect(MediaHubKind.shortDrama.libraryTitleKey == "短剧库")
        #expect(MediaHubKind.shortDrama.titleKey == "短剧")
    }

    @Test("other root tabs do not receive a media menu")
    func nonTargetTabsHaveNoMenu() {
        #expect(MediaHubKind.quickActionKinds(for: .settings).isEmpty)
        #expect(MediaHubKind.quickActionKinds(for: .search).isEmpty)
        #expect(MediaHubKind.quickActionKinds(for: .library).isEmpty)
        #expect(MediaHubKind.quickActionKinds(for: .rss).isEmpty)
    }

    @Test("home and library media routes keep separate stable identities")
    func mediaRouteIdentities() {
        for kind in MediaHubKind.allCases {
            let home = MediaHubRoute(kind: kind, isLibrary: false)
            let library = MediaHubRoute(kind: kind, isLibrary: true)
            #expect(home.id == "\(kind.rawValue).hub")
            #expect(library.id == "\(kind.rawValue).library")
            #expect(home != library)
            #expect(home.id != library.id)
        }
    }

    @Test("route updates execute immediately without a guessed dismissal delay")
    @MainActor func immediateMenuSelection() {
        let coordinator = RootTabMediaActionCoordinator()
        var selected: [String] = []
        coordinator.perform { selected.append("music") }
        #expect(selected == ["music"])
        coordinator.perform { selected.append("reading") }
        #expect(selected == ["music", "reading"])
    }
}
