import Foundation
import Testing
@testable import yuedu_app

@Suite("Music remains independent when explicitly approved film is restored")
@MainActor
struct AddedFilmRemovalTests {
    @Test func menuContainsOnlyExplicitlyApprovedModules() {
        #expect(Set(MediaHubKind.allCases) == Set([.music, .shortDrama, .film]))
        #expect(MediaHubKind.discoveryMenuKinds == [.music, .shortDrama, .film])
        #expect(MediaHubKind.libraryMenuKinds == [.music, .shortDrama, .film])
        #expect(MediaHubSelection.route(.shortDrama, isLibrary: true)?.id == "shortDrama.library")
        #expect(MediaHubSelection.route(.film, isLibrary: false)?.id == "film.hub")
        #expect(MediaHubSelection.route(.film, isLibrary: true)?.id == "film.library")
    }

    @Test func retiredKindsCannotDecodeBackIntoTheMenu() {
        for value in ["video", "drama"] {
            #expect(MediaHubKind(rawValue: value) == nil)
        }
    }

    @Test func codaRoutesRemainSeparateForHomeAndLibrary() {
        let home = MediaHubSelection.route(.music, isLibrary: false)
        let library = MediaHubSelection.route(.music, isLibrary: true)
        #expect(home?.id != library?.id)
        #expect(MediaHubSelection.route(nil, isLibrary: false) == nil)
        #expect(MediaHubSelection.route(nil, isLibrary: true) == nil)
    }
}
