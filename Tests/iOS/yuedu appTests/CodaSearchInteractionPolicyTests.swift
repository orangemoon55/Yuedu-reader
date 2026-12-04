import Foundation
import Testing
@testable import CodaCore

@Suite("Coda native search interaction source policy")
struct CodaSearchInteractionPolicyTests {
    @Test func onlyMatchingActiveProviderHasNativeActions() {
        for active in MusicProvider.allCases {
            for source in MusicProvider.allCases {
                #expect(CodaSearchInteractionPolicy.canUseNativePanel(
                    source: source, active: active, context: active,
                    fixture: false, switching: false) == (source == active))
            }
        }
    }
    @Test func transitionAndLocalFixturesAreAlwaysInert() {
        for provider in MusicProvider.allCases {
            #expect(!CodaSearchInteractionPolicy.canUseNativePanel(
                source: provider, active: provider, context: provider,
                fixture: true, switching: false))
            #expect(!CodaSearchInteractionPolicy.canUseNativePanel(
                source: provider, active: provider, context: provider,
                fixture: false, switching: true))
            let foreign = MusicProvider.allCases.first { $0 != provider }!
            #expect(!CodaSearchInteractionPolicy.canUseNativePanel(
                source: provider, active: provider, context: foreign,
                fixture: false, switching: false))
        }
    }
}


@Suite("Empty search recommendation isolation")
@MainActor
struct CodaEmptySearchRecommendationTests {
    @Test func fixtureNeverCallsAnyNetworkLoader() async {
        var calls = 0
        let model = CodaSearchRecommendationsModel(
            artists: { _, _ in calls += 1; return [] },
            playlists: { _ in calls += 1; return [] },
            charts: { _ in calls += 1; return [] })
        for tab in [SearchViewModel.Tab.songs, .artists, .playlists] {
            await model.load(key: tab.rawValue, tab: tab, providers: [.netease], current: nil, fixture: true)
        }
        #expect(calls == 0)
        #expect(model.charts.isEmpty && model.artists.isEmpty && model.playlists.isEmpty)
    }

    @Test func cancelledOldRecommendationCannotReplaceNewSource() async {
        var pending: CheckedContinuation<[ProviderPlaylist], Error>?
        let model = CodaSearchRecommendationsModel(playlists: { provider in
            if provider == .netease {
                return try await withCheckedThrowingContinuation { pending = $0 }
            }
            return [ProviderPlaylist(id: 2, name: "real injected QQ result", coverURL: nil, source: .qq)]
        })
        let old = Task { await model.load(key: "old", tab: .playlists, providers: [.netease], current: nil, fixture: false) }
        while pending == nil { await Task.yield() }
        await model.load(key: "new", tab: .playlists, providers: [.qq], current: nil, fixture: false)
        pending?.resume(returning: [ProviderPlaylist(id: 1, name: "stale", coverURL: nil, source: .netease)])
        await old.value
        #expect(model.key == "new")
        #expect(model.playlists.map(\.id) == [2])
        #expect(model.playlists.first?.source == .qq)
        #expect(!model.isLoading)
        model.cancel()
        #expect(model.key == nil && model.playlists.isEmpty)
    }

    @Test func cardSourcesAreIndependentWithoutChangingTheAccount() {
        let active = MusicProviderContext.shared.current
        let artist = SearchViewModel(query: "a", artistProvider: .qq)
        let playlist = SearchViewModel(query: "b", playlistProvider: .netease)
        artist.setProvider(.kugou)
        #expect(artist.provider == .kugou)
        #expect(playlist.provider == .netease)
        #expect(MusicProviderContext.shared.current == active)
    }
}
