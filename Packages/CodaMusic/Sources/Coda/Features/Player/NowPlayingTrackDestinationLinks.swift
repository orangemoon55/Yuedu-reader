import Combine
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

/// The catalog identity, not the fallback/unblock audio transport, owns artist IDs.
enum NowPlayingArtistNavigationPolicy {
    static func provider(for track: Track) -> MusicProvider? {
        let identity = track.musicIdentity
        guard !track.isDeviceMedia, identity.deviceSourceID == nil,
              identity.customProvider == nil, !identity.songID.isEmpty else { return nil }
        if identity.provider == .netease {
            guard (track.platformSong?.id ?? track.id) > 0 else { return nil }
        } else {
            guard let source = track.platformSong?.source,
                  source.rawValue == identity.provider.rawValue else { return nil }
        }
        return identity.provider
    }

    static func artists(for track: Track) -> [ArtistRef] {
        guard let provider = provider(for: track) else { return [] }
        return track.artists.filter {
            (provider == .netease ? $0.id > 0 : $0.id != 0)
                && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// A receipt for the exact account commit. Do not log authenticationKey.
struct NowPlayingArtistNavigationSession: Equatable {
    let revision: UUID
    let provider: MusicProvider
    let ticket: UUID
    let authenticationKey: String?
    let authenticationEpoch: UUID
    let activationGeneration: UUID

    @MainActor static func current(revision: UUID? = nil) -> Self {
        let account = AccountStore.shared
        let context = MusicProviderContext.shared
        return Self(revision: revision ?? account.sessionRevision, provider: account.provider,
                    ticket: context.ticket, authenticationKey: context.authenticationKey,
                    authenticationEpoch: account.authenticationEpoch,
                    activationGeneration: MusicAccountManager.shared.searchActivationGeneration)
    }

    func isCommit(from origin: Self, to target: MusicProvider, ticket: UUID,
                  authenticationKey: String?) -> Bool {
        provider == target && provider != origin.provider && revision != origin.revision
            && self.ticket == ticket && ticket != origin.ticket
            && self.authenticationKey == authenticationKey
            && authenticationEpoch == origin.authenticationEpoch
            && activationGeneration == origin.activationGeneration
    }
}

/// Links current-track artists; old favorites can rehydrate missing native IDs.
struct NowPlayingTrackDestinationLinks: View {
    let track: Track
    let font: Font
    let color: Color
    let onOpenDestination: (Destination) -> Void
    private struct Request {
        let generation = UUID()
        let identity: MusicTrackIdentity
        let artist: ArtistRef?
        let origin: NowPlayingArtistNavigationSession
    }
    @ObservedObject private var accounts = MusicAccountManager.shared
    @State private var request: Request?
    @State private var recoveredArtists: [ArtistRef] = []
    @State private var recoveredSession: NowPlayingArtistNavigationSession?
    @State private var showingArtists = false

    private var artists: [ArtistRef] { NowPlayingArtistNavigationPolicy.artists(for: track) }
    private var canRecover: Bool {
        NowPlayingArtistNavigationPolicy.provider(for: track) == .netease
            && !track.artistNames.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 0) {
            if artists.isEmpty {
                if canRecover {
                    Button { begin(nil) } label: {
                        Text(track.artistNames).contentShape(Rectangle()).padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开歌手：\(track.artistNames)")
                    .accessibilityIdentifier("nowPlaying.resolveFavoriteArtist")
                } else {
                    Text(track.artistNames)
                }
            } else {
                ForEach(Array(artists.enumerated()), id: \.offset) { index, artist in
                    if index > 0 { Text(" / ") }
                    Button { begin(artist) } label: {
                        Text(artist.name).contentShape(Rectangle()).padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开歌手：\(artist.name)")
                }
            }
            if request != nil {
                ProgressView().controlSize(.mini).padding(.leading, 4)
                    .accessibilityLabel("正在打开歌手")
            }
        }
        .disabled(request != nil || accounts.isSwitching)
        .font(font)
        .foregroundStyle(color)
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .task(id: request?.generation) {
            guard let expected = request else { return }
            await openArtist(for: expected)
        }
        .onChange(of: track.musicIdentity) { _ in cancel() }
        // Observe every transition, including A -> B -> A before a lookup returns.
        .onReceive(PlayerService.shared.$currentTrack.dropFirst()) { updated in
            if updated?.musicIdentity != track.musicIdentity { cancel() }
        }
        .onDisappear { cancel() }
        .confirmationDialog("选择歌手", isPresented: $showingArtists, titleVisibility: .visible) {
            ForEach(recoveredArtists) { artist in
                Button(artist.name) { begin(artist, recovered: true) }
            }
        }
    }

    @MainActor private func cancel() {
        request = nil
        recoveredArtists = []
        recoveredSession = nil
        showingArtists = false
    }

    @MainActor private func begin(_ artist: ArtistRef?, recovered: Bool = false) {
        guard request == nil, !accounts.isSwitching,
              NowPlayingArtistNavigationPolicy.provider(for: track) != nil,
              PlayerService.shared.currentTrack?.musicIdentity == track.musicIdentity else { return }
        let origin = NowPlayingArtistNavigationSession.current()
        guard !recovered || recoveredSession == origin else { cancel(); return }
        request = Request(identity: track.musicIdentity, artist: artist, origin: origin)
        showingArtists = false
    }

    @MainActor private func check(_ expected: Request) throws {
        try Task.checkCancellation()
        guard request?.generation == expected.generation,
              track.musicIdentity == expected.identity,
              PlayerService.shared.currentTrack?.musicIdentity == expected.identity else {
            throw CancellationError()
        }
    }

    @MainActor private func activate(for expected: Request) async throws -> NowPlayingArtistNavigationSession {
        try check(expected)
        guard NowPlayingArtistNavigationSession.current() == expected.origin else { throw CancellationError() }
        let provider = expected.identity.provider
        if AccountStore.shared.provider == provider && MusicProviderContext.shared.current == provider {
            return expected.origin
        }
        guard !accounts.isSwitching else { throw MusicProviderError.unsupported }
        var committed: NowPlayingArtistNavigationSession?
        var observation: AnyCancellable?
        defer { observation?.cancel() }
        // The real saved-account/guest activation flow also preserves the audible deck.
        try await accounts.selectProvider(provider, activationCommitted: {
            let ticket = MusicProviderContext.shared.ticket
            let key = MusicProviderContext.shared.authenticationKey
            // @Published delivers willSet; authorize only the incoming first revision.
            observation = AccountStore.shared.$sessionRevision.dropFirst().prefix(1).sink { revision in
                let session = NowPlayingArtistNavigationSession.current(revision: revision)
                if session.isCommit(from: expected.origin, to: provider, ticket: ticket, authenticationKey: key) {
                    committed = session
                }
            }
        })
        try check(expected)
        guard let committed else {
            if NowPlayingArtistNavigationSession.current() != expected.origin { throw CancellationError() }
            throw MusicProviderError.unsupported
        }
        guard !accounts.isSwitching, MusicProviderContext.shared.current == provider,
              NowPlayingArtistNavigationSession.current() == committed else { throw CancellationError() }
        return committed
    }

    @MainActor private func validate(_ artist: ArtistRef, for expected: Request) throws {
        guard artist.id != 0 else { throw MusicProviderError.missingTrack }
        if expected.identity.provider == .netease {
            guard artist.id > 0 else { throw MusicProviderError.missingTrack }
            return
        }
        // Rehydrate only embedded native references through the existing adapter.
        // Keep the tapped route ID unchanged; never reuse it on another provider.
        let api = PlatformMusicAPI.shared
        api.restore(track)
        for credit in track.platformSong?.qqArtistReferences ?? [] where credit.source == .qq && !credit.id.isEmpty {
            api.restore(credit)
        }
        guard let credit = api.providerArtist(id: artist.id),
              credit.source.rawValue == expected.identity.provider.rawValue else { throw MusicProviderError.missingTrack }
    }

    @MainActor private func openArtist(for expected: Request) async {
        defer { if request?.generation == expected.generation { request = nil } }
        var authorizedSession = expected.origin
        do {
            try check(expected)
            if let artist = expected.artist { try validate(artist, for: expected) }
            let session = try await activate(for: expected)
            authorizedSession = session
            try check(expected)
            guard session == NowPlayingArtistNavigationSession.current() else { throw CancellationError() }
            if let artist = expected.artist {
                onOpenDestination(.artist(artist.id))
                return
            }
            guard canRecover else { throw MusicProviderError.missingTrack }
            let response = try await NeteaseAPI.songDetails(ids: [track.platformSong?.id ?? track.id])
            try check(expected)
            guard session == NowPlayingArtistNavigationSession.current() else { throw CancellationError() }
            let credits = NowPlayingArtistCredits.resolve(in: response.songs, for: expected.identity)
            guard !credits.isEmpty else {
                ToastCenter.shared.show("这首歌曲暂时没有可用的歌手资料")
                return
            }
            if credits.count == 1 { onOpenDestination(.artist(credits[0].id)) }
            else { recoveredArtists = credits; recoveredSession = session; showingArtists = true }
        } catch is CancellationError {
            // Dismissal, another tap/track, logout or a superseding account cannot navigate.
        } catch {
            guard (try? check(expected)) != nil,
                  authorizedSession == NowPlayingArtistNavigationSession.current() else { return }
            ToastCenter.shared.show("歌手页面打开失败：\(error.localizedDescription)")
        }
    }
}
