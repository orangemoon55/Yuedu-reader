import SwiftUI

/// Accept credits only from the exact requested native song, never a name search.
enum NowPlayingArtistCredits {
    static func resolve(in songs: [Track], for identity: MusicTrackIdentity) -> [ArtistRef] {
        guard identity.provider == .netease, identity.deviceSourceID == nil,
              identity.customProvider == nil,
              let exact = songs.first(where: { !$0.isDeviceMedia && $0.musicIdentity == identity }) else { return [] }
        var seen = Set<Int>()
        return exact.artists.filter { $0.id > 0 && !$0.name.isEmpty && seen.insert($0.id).inserted }
    }
}

/// Links current-track artists; old favorites can rehydrate missing native IDs.
struct NowPlayingTrackDestinationLinks: View {
    let track: Track
    let font: Font
    let color: Color
    let onOpenDestination: (Destination) -> Void
    @State private var legacyRequest: MusicTrackIdentity?
    @State private var recoveredArtists: [ArtistRef] = []
    @State private var showingArtists = false

    private var artists: [ArtistRef] {
        track.artists.filter { $0.id != 0 && !$0.name.isEmpty }
    }
    private var canRecover: Bool {
        !track.isDeviceMedia && track.musicProvider == .netease && track.id > 0
            && !track.artistNames.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 0) {
            if artists.isEmpty {
                if canRecover {
                    Button { legacyRequest = track.musicIdentity } label: {
                        Text(track.artistNames).contentShape(Rectangle()).padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .disabled(legacyRequest != nil)
                    .accessibilityLabel("打开歌手：\(track.artistNames)")
                    .accessibilityIdentifier("nowPlaying.resolveFavoriteArtist")
                } else {
                    Text(track.artistNames)
                }
            } else {
                ForEach(Array(artists.enumerated()), id: \.offset) { index, artist in
                    if index > 0 { Text(" / ") }
                    Button { openArtist(artist) } label: {
                        Text(artist.name).contentShape(Rectangle()).padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开歌手：\(artist.name)")
                }
            }
        }
        .font(font)
        .foregroundStyle(color)
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .task(id: legacyRequest) {
            guard let expected = legacyRequest else { return }
            await resolveLegacyArtists(for: expected)
        }
        .onChange(of: track.musicIdentity) { _ in
            legacyRequest = nil
            recoveredArtists = []
            showingArtists = false
        }
        .confirmationDialog("选择歌手", isPresented: $showingArtists, titleVisibility: .visible) {
            ForEach(recoveredArtists) { artist in
                Button(artist.name) { openArtist(artist) }
            }
        }
    }

    @MainActor private func openArtist(_ artist: ArtistRef) {
        // Detail APIs are browse-provider scoped. Never route a native ID into
        // another provider, and never silently activate a different account.
        guard MusicProviderContext.shared.current == track.musicProvider else {
            ToastCenter.shared.show("请先切换到\(track.musicProvider.name)，再打开歌手页面")
            return
        }
        onOpenDestination(.artist(artist.id))
    }

    @MainActor private func resolveLegacyArtists(for expected: MusicTrackIdentity) async {
        defer { if legacyRequest == expected { legacyRequest = nil } }
        guard canRecover, track.musicIdentity == expected else { return }
        guard MusicProviderContext.shared.current == .netease else {
            ToastCenter.shared.show("请先切换到网易云音乐，再打开歌手页面")
            return
        }
        do {
            let response = try await NeteaseAPI.songDetails(ids: [track.id])
            try Task.checkCancellation()
            guard PlayerService.shared.currentTrack?.musicIdentity == expected,
                  MusicProviderContext.shared.current == .netease else { return }
            let credits = NowPlayingArtistCredits.resolve(in: response.songs, for: expected)
            guard !credits.isEmpty else {
                ToastCenter.shared.show("这首歌曲暂时没有可用的歌手资料")
                return
            }
            if credits.count == 1 { openArtist(credits[0]) }
            else { recoveredArtists = credits; showingArtists = true }
        } catch is CancellationError {
            // A track change or closing the player cancels the pending lookup.
        } catch {
            guard !Task.isCancelled,
                  PlayerService.shared.currentTrack?.musicIdentity == expected else { return }
            ToastCenter.shared.show("歌手资料加载失败，请稍后重试")
        }
    }
}
