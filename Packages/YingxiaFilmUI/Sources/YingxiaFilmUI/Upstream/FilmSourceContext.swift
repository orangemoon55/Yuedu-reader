#if os(iOS)
import SwiftUI
import Perception
import YingxiaFilmCore

/// Preserve the original, in-memory CatalogClient, including already resolved
/// local/push plans. A TMDB response is metadata, never a playback address.
struct FilmSourceContext {
    let video: Video
    let client: CatalogClient
    let resume: PlaybackHistoryEntry?
    let preloaded: Video?
    let hint: MediaMetadataHint?
    let autoPlay: Bool
    let flag: String?
    let episodeID: String?
    let options: [LocalFilmSourceOption]
    let sourceID: String?
    let select: ((String) -> Void)?

    @MainActor @ViewBuilder func resources(width: CGFloat, choice: FilmEpisodeChoice?,
                                          bridge: FilmPlaybackBridge?, matched: MediaMetadataHint?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VideoDetailView(video: video, client: client, resume: resume, preloaded: preloaded,
                            metadataHint: matched ?? hint, autoPlayOnOpen: autoPlay,
                            preferredFlag: flag, preferredEpisode: episodeID,
                            embeddedResourcesOnly: true, catalogChoice: choice, playbackBridge: bridge)
                .id(SearchVideoResult(site: client.site, video: video).id)
            if let select, !options.isEmpty {
                LocalFilmResourcesView(options: options, selectedID: sourceID, width: width,
                                       selectResource: select, showsHeading: false)
            }
        }
    }
}

/// A separate, noninteractive preference: don't show the tab dock on a
/// full-bleed title. Hidden retained stacks must not hide the active dock.
struct FilmDetailChromeKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
#endif
