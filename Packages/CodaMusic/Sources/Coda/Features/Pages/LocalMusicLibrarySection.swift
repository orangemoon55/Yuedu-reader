import SwiftUI

/// Device-local collection content. It never reads or mutates remote account state.
struct LocalMusicLibrarySection: View {
    @ObservedObject private var library = LocalMusicLibrary.shared
    @ObservedObject private var files = CodaDeviceMediaLibrary.shared
    @Binding var importingAudio: Bool
    @State private var showingCreate = false
    @State private var name = ""

    var body: some View {
        Section {
            Button { importingAudio = true } label: {
                Label("导入本地音频文件", systemImage: "square.and.arrow.down")
            }.accessibilityIdentifier("coda.localAudio.import")
            if let error = files.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            if !files.audio.isEmpty {
                Text("已导入的本机文件").font(.headline)
                ForEach(files.audio) { audio in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(audio.title).lineLimit(1)
                            Text(audio.artist.isEmpty ? audio.album : audio.artist)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button {
                            let track = audio.makeTrack()
                            PlayerService.shared.play(tracks: files.audio.map { $0.makeTrack() }, source: .none, startAt: track)
                        } label: { Image(systemName: "play.fill") }
                        .buttonStyle(.plain).accessibilityLabel("播放本机文件 \(audio.title)")
                        Button(role: .destructive) {
                            do { try files.removeAudio(audio.id) }
                            catch { ToastCenter.shared.show(error.localizedDescription) }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).accessibilityLabel("删除本机文件 \(audio.title)")
                    }
                }
            }
            Text("音频复制到 Coda 应用目录，可加入本机收藏和歌单，不写入平台账号。")
                .font(.caption).foregroundStyle(.secondary)
            if library.favorites.isEmpty {
                Text("还没有本机收藏").foregroundStyle(.secondary)
            } else {
                ForEach(library.favorites) { item in
                    localSongRow(item)
                }
            }
            HStack {
                Text("本机歌单").font(.headline)
                Spacer()
                Button { showingCreate = true } label: {
                    Image(systemName: "plus").frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新建本机歌单")
            }
            if library.playlists.isEmpty {
                Text("登录与否都可以在本机创建歌单").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(library.playlists) { playlist in
                    DisclosureGroup(playlist.name) {
                        if playlist.songs.isEmpty {
                            Text("歌单为空").font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(playlist.songs) { item in localSongRow(item, playlistID: playlist.id) }
                        }
                        Button("删除本机歌单", role: .destructive) {
                            try? library.deletePlaylist(playlist.id)
                        }
                    }
                }
            }
        } header: {
            Label("本机收藏与歌单", systemImage: "iphone")
        }
        .alert("新建本机歌单", isPresented: $showingCreate) {
            TextField("歌单名称", text: $name)
            Button("创建") {
                do { _ = try library.createPlaylist(named: name); name = "" }
                catch { ToastCenter.shared.show(error.localizedDescription) }
            }
            Button("取消", role: .cancel) { name = "" }
        }
    }

    @ViewBuilder private func localSongRow(_ item: LocalLibrarySong, playlistID: UUID? = nil) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.providerSong.name).lineLimit(1)
                Text("\(item.sourceName) · \(item.providerSong.artists)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button {
                do {
                    let collectionSongs = playlistID.flatMap { library.playlist($0)?.songs } ?? library.favorites
                    let plan = try CodaLocalPlaybackPlan.make(songs: collectionSongs, startAt: item.identity,
                        allowsMixedPublicProviders: playlistID == nil)
                    if plan.omittedCount > 0 {
                        ToastCenter.shared.show("已加入 \(plan.tracks.count) 首可播放歌曲；另有 \(plan.omittedCount) 首不可用或来源不兼容")
                    }
                    PlayerService.shared.play(tracks: plan.tracks, source: .none, startAt: plan.start)
                } catch { ToastCenter.shared.show(error.localizedDescription) }
            } label: { Image(systemName: "play.fill") }
            .buttonStyle(.plain)
            Menu {
                if library.containsFavorite(item) {
                    Button("从本机收藏移除", role: .destructive) {
                        do { _ = try library.removeFavorite(item) }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                } else {
                    Button("加入本机收藏") {
                        do { _ = try library.toggleFavorite(item) }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                }
                if let playlistID {
                    Button("从此歌单移除", role: .destructive) {
                        do { try library.remove(item, from: playlistID) }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                }
                ForEach(library.playlists.filter { $0.id != playlistID }) { playlist in
                    Button("加入 \(playlist.name)") {
                        do { _ = try library.add(item, to: playlist.id) }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .buttonStyle(.plain)
        }
    }
}
