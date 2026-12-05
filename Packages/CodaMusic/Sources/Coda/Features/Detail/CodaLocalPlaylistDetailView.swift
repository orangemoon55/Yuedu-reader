import SwiftUI
import CoreGraphics
import CoreImage.CIFilterBuiltins

/// Local destinations carry durable identity, not an account playlist ID or a snapshot.
enum CodaLocalCollection: Hashable {
    case favorites
    case playlist(UUID)

    @MainActor func songs(in library: LocalMusicLibrary) -> [LocalLibrarySong] {
        switch self {
        case .favorites: return library.favorites
        case .playlist(let id): return library.playlist(id)?.songs ?? []
        }
    }
    @MainActor func title(in library: LocalMusicLibrary) -> String {
        switch self {
        case .favorites: return "我喜欢"
        case .playlist(let id): return library.playlist(id)?.name ?? "歌单已删除"
        }
    }
}

enum CodaLibraryPresentation: Identifiable, Equatable {
    case createLocal
    case codes(CodaLocalCollection)
    var id: String {
        switch self {
        case .createLocal: return "create-local-playlist"
        case .codes(.favorites): return "favorite-codes"
        case .codes(.playlist(let id)): return "playlist-codes-" + id.uuidString
        }
    }
}

/// Plan a queue for the tapped row without activating a different browse account.
/// Favorites may include multiple public providers; device media stays scoped.
@MainActor
enum CodaLocalPlaybackPlan {
    struct Plan {
        let tracks: [Track]
        let start: Track
        let omittedCount: Int
    }
    static func make(songs: [LocalLibrarySong], startAt identity: MusicTrackIdentity? = nil,
                     allowsMixedPublicProviders: Bool = false,
                     resolver: @MainActor (LocalLibrarySong) throws -> Track = { try $0.makeTrack() }) throws -> Plan {
        guard let first = identity.flatMap({ target in songs.first { $0.identity == target } }) ?? (identity == nil ? songs.first : nil) else {
            throw MusicProviderError.missingTrack
        }
        let compatibleSongs: [LocalLibrarySong]
        if first.deviceReference != nil {
            // Device media keeps its existing strict scope boundary.
            compatibleSongs = songs.filter { $0.queueScope == first.queueScope }
        } else if allowsMixedPublicProviders {
            // Favorite entries carry their own provider identity and playback resolver.
            // Keep every public-platform favorite in order; never mix in device sources.
            compatibleSongs = songs.filter { $0.deviceReference == nil }
        } else {
            compatibleSongs = songs.filter { $0.identity.provider == first.identity.provider && $0.queueScope == first.queueScope }
        }
        // A failed explicitly requested row must fail, never start a different song.
        let start = try resolver(first)
        guard start.musicIdentity == first.identity else { throw MusicProviderError.missingTrack }
        let tracks = compatibleSongs.compactMap { item -> Track? in
            if item.identity == first.identity { return start }
            return try? resolver(item)
        }
        _ = try MusicPlaybackRouting.validateQueue(tracks, startAt: start)
        return Plan(tracks: tracks, start: start, omittedCount: songs.count - tracks.count)
    }
}

/// A deliberate leftward page swipe, separate from vertical song scrolling.
enum CodaLocalCollectionBackGesture {
    static func shouldDismiss(translation: CGSize) -> Bool {
        translation.width <= -80 && -translation.width > abs(translation.height) * 1.8
    }
}

struct CodaLocalPlaylistDetailView: View {
    let collection: CodaLocalCollection
    @ObservedObject var library: LocalMusicLibrary = .shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var alphabetical = false
    @State private var selecting = false
    @State private var selected: Set<MusicTrackIdentity> = []
    @State private var showingCodes = false

    private var songs: [LocalLibrarySong] { collection.songs(in: library) }
    private var visibleSongs: [LocalLibrarySong] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = songs.filter { term.isEmpty || $0.providerSong.name.localizedStandardContains(term) || $0.providerSong.artists.localizedStandardContains(term) }
        return alphabetical ? filtered.sorted { $0.providerSong.name.localizedStandardCompare($1.providerSong.name) == .orderedAscending } : filtered
    }

    var body: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let error = library.loadError { Text(error).font(.caption).foregroundStyle(.red) }
                if songs.isEmpty {
                    Text("歌单暂无歌曲，可从歌曲菜单加入本机歌单。")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
                } else if visibleSongs.isEmpty {
                    Text("没有匹配的歌曲").foregroundStyle(.secondary).padding(.vertical, 32)
                }
                LazyVStack(spacing: 0) {
                    ForEach(visibleSongs) { item in
                        songRow(item)
                        Divider()
                    }
                }
                Text("仅保存在本机，与平台账号收藏分开。混合歌单按所选歌曲的来源播放，不切换当前浏览账号。")
                    .font(.caption).foregroundStyle(.secondary)
                PlayerClearanceSpacer()
            }
            .padding(.horizontal, 16).padding(.top, 12)
        }
        #if os(iOS)
        .background {
            CodaLocalCollectionBackSwipeObserver(
                contextID: AnyHashable(collection),
                enabled: !showingCodes,
                onDismiss: { dismiss() }
            )
        }
        #endif
        .safeAreaInset(edge: .top, spacing: 0) {
            fixedControls
        }
        .background(Color.primary.opacity(0.025))
        .navigationTitle("")
        .navigationBarBackButtonHidden(true)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .playerContentInset()
        #if !os(iOS)
        .appNavigationBarBackground()
        #endif
        .sheet(isPresented: $showingCodes) { CodaLocalCollectionCodes(collection: collection, library: library) }
        .accessibilityIdentifier("coda.localDetail")
    }

    /// Keep tools outside the song scroll view: visible controls must keep the
    /// same hit region while the list scrolls or decelerates underneath them.
    private var fixedControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            HStack {
                Button { play() } label: {
                    Label("播放全部", systemImage: "play.fill")
                        .font(.headline).padding(.horizontal, 18).frame(minHeight: 46)
                        .foregroundStyle(.white).background(Color.red, in: RoundedRectangle(cornerRadius: 16))
                        .codaTouchTarget()
                }
                .buttonStyle(.plain).disabled(collection == .favorites ? songs.isEmpty : visibleSongs.isEmpty)
                .accessibilityIdentifier("coda.localDetail.playAll")
                Spacer()
                if selecting {
                    Button(role: .destructive) { removeSelected() } label: {
                        Text("移除已选 (\(selected.count))").codaTouchTarget()
                    }
                    .disabled(selected.isEmpty)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("在歌单中搜索歌曲/歌手", text: $query).textFieldStyle(.plain)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("coda.localDetail.search")
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .background(.background, in: RoundedRectangle(cornerRadius: 15))
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background)
        .accessibilityIdentifier("coda.localDetail.fixedControls")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.title3.bold()).codaTouchTarget()
            }.buttonStyle(.plain).accessibilityLabel("返回收藏")
                .accessibilityIdentifier("coda.localDetail.back")
            VStack(alignment: .leading, spacing: 3) {
                Text(collection.title(in: library)).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.75)
                Text("\(songs.count) 首歌曲").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("添加顺序") { alphabetical = false }
                Button("歌曲名称") { alphabetical = true }
            } label: { Text("排序").font(.subheadline.bold()).codaTouchTarget() }
            .accessibilityIdentifier("coda.localDetail.sort")
            Button { selecting.toggle(); selected.removeAll() } label: {
                Text(selecting ? "完成" : "选择").font(.subheadline.bold()).codaTouchTarget()
            }
            .accessibilityIdentifier("coda.localDetail.select")
            Button { showingCodes = true } label: { Image(systemName: "qrcode").codaTouchTarget() }
                .accessibilityLabel("歌曲编号二维码")
                .accessibilityIdentifier("coda.localDetail.codes")
        }
        .buttonStyle(.plain)
    }

    private func songRow(_ item: LocalLibrarySong) -> some View {
        HStack(spacing: 4) {
            Button {
                if selecting {
                    if !selected.insert(item.identity).inserted { selected.remove(item.identity) }
                } else { play(startAt: item.identity) }
            } label: {
                HStack(spacing: 14) {
                    CodaCollectionArtwork(url: item.providerSong.coverURL, symbol: "music.note")
                        .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.providerSong.name).font(.headline).foregroundStyle(.primary).lineLimit(1)
                        Text(item.providerSong.artists).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Text(item.sourceName).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if selecting { Image(systemName: selected.contains(item.identity) ? "checkmark.circle.fill" : "circle") }
                }
                .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("\(item.providerSong.name)，\(item.providerSong.artists)")
            .accessibilityIdentifier("coda.localDetail.song.\(item.identity.provider.rawValue).\(item.identity.songID)")
            Button(role: .destructive) { remove(item) } label: {
                Image(systemName: "minus.circle").font(.title3).foregroundStyle(.secondary)
                    .frame(width: 44, height: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("移除 \(item.providerSong.name)")
            .contextMenu {
                ForEach(library.playlists) { playlist in
                    Button("加入 \(playlist.name)") {
                        do { _ = try library.add(item, to: playlist.id) }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                }
            }
        }
    }

    private func play(startAt identity: MusicTrackIdentity? = nil) {
        do {
            let queueSongs = collection == .favorites ? songs : visibleSongs
            let plan = try CodaLocalPlaybackPlan.make(songs: queueSongs, startAt: identity,
                allowsMixedPublicProviders: collection == .favorites)
            if plan.omittedCount > 0 {
                ToastCenter.shared.show("已加入 \(plan.tracks.count) 首可播放歌曲；另有 \(plan.omittedCount) 首不可用或来源不兼容")
            }
            PlayerService.shared.play(tracks: plan.tracks, source: .none, startAt: plan.start)
        } catch { ToastCenter.shared.show(error.localizedDescription) }
    }
    private func remove(_ item: LocalLibrarySong) {
        do {
            switch collection {
            case .favorites:
                if item.deviceReference != nil { _ = try library.removeFavorite(item) }
                else { _ = try library.removeFavorite(item.makeTrack()) }
            case .playlist(let id): try library.remove(item, from: id)
            }
            selected.remove(item.identity)
        } catch { ToastCenter.shared.show(error.localizedDescription) }
    }
    private func removeSelected() {
        for item in songs where selected.contains(item.identity) { remove(item) }
    }
}

struct CodaCollectionArtwork: View {
    let url: URL?
    var symbol = "heart.fill"
    var body: some View {
        AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: {
            RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.10))
                .overlay { Image(systemName: symbol).font(.title2).foregroundStyle(.red) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}

struct CodaCollectionCard: View {
    let title: String
    let subtitle: String
    var artwork: URL? = nil
    var symbol = "music.note.list"
    var body: some View {
        HStack(spacing: 14) {
            CodaCollectionArtwork(url: artwork, symbol: symbol).frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(.primary).lineLimit(2)
                Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(.tertiary)
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
        .contentShape(Rectangle())
    }
}

struct CodaLocalCreatePlaylistSheet: View {
    @ObservedObject var library: LocalMusicLibrary = .shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @State private var isSaving = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("歌单名称", text: $name).textFieldStyle(.plain)
                        .accessibilityIdentifier("coda.localPlaylist.name")
                        .onSubmit { create() }
                } footer: { Text("仅在本机保存，无需登录，不会创建平台账号歌单。") }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("新建本机歌单")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") { create() }
                        .disabled(isSaving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("coda.localPlaylist.create")
                }
            }
        }
        // No focus-on-appear, playback-derived .id, refresh task, or nested sheet.
        // The root owns presentation; synchronous atomic persistence finishes first.
        .accessibilityIdentifier("coda.localPlaylist.editor")
    }
    private func create() {
        guard !isSaving, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isSaving = true
        do { _ = try library.createPlaylist(named: name); dismiss() }
        catch { self.error = error.localizedDescription; isSaving = false }
    }
}

struct CodaLocalCollectionCodes: View {
    let collection: CodaLocalCollection
    @ObservedObject var library: LocalMusicLibrary = .shared
    @Environment(\.dismiss) private var dismiss
    private var payload: String {
        let identifiers = collection.songs(in: library).map { $0.identity.provider.rawValue + ":" + $0.identity.songID }
        return (["Coda 本机歌曲编号", collection.title(in: library)] + identifiers).joined(separator: "\n")
    }
    private var image: CGImage? {
        guard payload.utf8.count <= 1600 else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let image {
                        Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 280).padding(16).background(.white)
                    } else { Text("歌曲较多，请使用下方分享歌曲编号。") }
                    Text("仅分享平台与歌曲编号，不含账号、Cookie 或播放地址。这不是平台登录码或可导入歌单链接。")
                        .font(.callout).foregroundStyle(.secondary)
                    ShareLink(item: payload) { Label("分享歌曲编号", systemImage: "square.and.arrow.up") }
                }.padding(24)
            }
            .navigationTitle("歌曲编号二维码")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
