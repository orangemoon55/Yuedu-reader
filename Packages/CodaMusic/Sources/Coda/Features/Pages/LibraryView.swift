import SwiftUI

// The same library page is used by phone tabs and compact windows.

struct LibraryView: View {
    @Binding var showLogin: Bool
    @Environment(\.openDestination) private var openDestination
    @EnvironmentObject private var account: AccountStore
    @State private var showSettings = false
    @State private var importingLocalAudio = false
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""
    @ObservedObject private var localLibrary = LocalMusicLibrary.shared
    @ObservedObject private var localFiles = CodaDeviceMediaLibrary.shared
    @State private var localPresentation: CodaLibraryPresentation?
    @State private var sortCollectionsByName = false
    @StateObject private var profileDetail = PanelResource<NeteaseAPI.UserDetailResponse?>(nil)

    var phoneLayout = PhonePageLayout()
    private var isPhone: Bool { phoneLayout.isEnabled }

    private var phoneCreatedPlaylists: [PlaylistSummary] {
        guard let liked = account.likedSongsPlaylist else { return account.createdPlaylists }
        return [liked] + account.createdPlaylists.filter { $0.id != liked.id }
    }

    var body: some View {
        Group {
            if isPhone {
                phonePage
            } else {
                tabletPage
            }
        }
        .textCase(nil)
        .modifier(CodaAudioFileImporter(presenting: $importingLocalAudio))
        #if os(iOS)
        .background(MusicPaper())
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        #else
        .appRootNavigationTitle(String(localized: "我的"))
        #endif
        .panelRefresh(key: "ios-library:\(account.sessionRevision):\(account.libraryRevision):\(SidebarResources.playbackRevision)") { force in
            guard account.provider.supports(.profileStatistics), let uid = account.authenticatedAccountID else {
                profileDetail.reset()
                await account.refreshLibrary(force: force)
                if account.provider.supports(.collectionArtists) { await account.refreshSublists(force: force) }
                return
            }
            await profileDetail.load(lifetime: 60,
                                     key: "\(account.libraryRevision):\(SidebarResources.playbackRevision)",
                                     force: force) {
                try await NeteaseAPI.userDetail(uid: uid)
            }
            if isPhone {
                await account.refreshSublists(force: force)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("设置")
                .accessibilityIdentifier("codaLibrary.settings")
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("设置")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") {
                                showSettings = false
                            }
                        }
                    }
            }
            .environment(\.openDestination, { destination in
                showSettings = false
                openDestination(destination)
            })
        }
        .sheet(item: $localPresentation) { presentation in
            switch presentation {
            case .createLocal:
                CodaLocalCreatePlaylistSheet(library: localLibrary)
            case .codes(let collection):
                CodaLocalCollectionCodes(collection: collection, library: localLibrary)
            }
        }
        .alert("新建歌单", isPresented: $showNewPlaylist) {
            TextField("歌单名称", text: $newPlaylistName)
            Button("创建") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespaces)
                newPlaylistName = ""
                guard !name.isEmpty else { return }
                Task {
                    do {
                        try await NeteaseAPI.createPlaylist(name: name, isPrivate: false)
                        await account.refreshLibrary()
                        ToastCenter.shared.show(String(localized: "歌单已创建"))
                    } catch {
                        ToastCenter.shared.show(error.localizedDescription)
                    }
                }
            }
            Button("取消", role: .cancel) { newPlaylistName = "" }
        }
    }

    private var phonePage: some View {
        ScenePreservingScrollView {
            VStack(alignment: .leading, spacing: 22) {
                collectionPageHeader
                Text("收藏的歌单").font(.headline).foregroundStyle(.secondary)
                if account.hasAuthCookie {
                    if account.subscribedPlaylists.isEmpty {
                        emptyNote("暂无收藏歌单")
                    } else {
                        ForEach(sortedPlaylists(account.subscribedPlaylists)) { playlist in
                            remoteCollectionCard(playlist, subtitle: "\(account.provider.name) · \(playlist.creator?.nickname ?? "未知创作者")")
                        }
                    }
                } else {
                    Button { showLogin = true } label: {
                        CodaCollectionCard(title: "登录后同步平台收藏", subtitle: "本机收藏无需登录", symbol: "person.crop.circle")
                    }.buttonStyle(.plain)
                }
                localCollectionRows
                importedAudioRows
                DisclosureGroup("\(account.provider.name)账号音乐") {
                    VStack(alignment: .leading, spacing: 14) {
                        if account.provider.supports(.accountSync) { SyncedLoginButtons() }
                        if let profile = account.profile {
                            Text(profile.nickname).font(.headline)
                            Text(profileMetadata).font(.caption).foregroundStyle(.secondary)
                            profileActions
                        } else {
                            Button("登录\(account.provider.name)") { showLogin = true }
                        }
                        if account.hasAuthCookie {
                            Text("平台歌单（与本机歌单分开）").font(.subheadline).foregroundStyle(.secondary)
                            ForEach(sortedPlaylists(phoneCreatedPlaylists)) { playlist in
                                remoteCollectionCard(playlist, subtitle: "\(account.provider.name) · \(playlist.trackCount) 首歌曲")
                            }
                            if account.provider.supports(.playlistCreation) {
                                Button("新建平台歌单") { showNewPlaylist = true }
                                    .accessibilityIdentifier("codaLibrary.createRemotePlaylist")
                            }
                            if account.provider.supports(.collectionAlbums) {
                                Button("收藏的专辑") { openDestination(.librarySection(.albums)) }
                            }
                            if account.provider.supports(.collectionArtists) {
                                Button("收藏的歌手") { openDestination(.librarySection(.artists)) }
                            }
                        }
                    }.padding(.top, 12)
                }
                .foregroundStyle(.primary)
                PlayerClearanceSpacer()
            }
            .padding(.horizontal, 16).padding(.top, 14)
        }
        .background(Color.primary.opacity(0.025))
    }

    private var collectionPageHeader: some View {
        HStack(spacing: 8) {
            Text("收藏").font(.largeTitle.bold())
            Spacer(minLength: 0)
            Menu {
                Button("添加顺序") { sortCollectionsByName = false }
                Button("歌单名称") { sortCollectionsByName = true }
            } label: { collectionControl("arrow.up.arrow.down") }
                .accessibilityLabel("歌单排序")
            Button { localPresentation = .codes(.favorites) } label: { collectionControl("qrcode.viewfinder") }
                .accessibilityLabel("本机歌曲编号二维码")
            Button { importingLocalAudio = true } label: { collectionControl("square.and.arrow.down") }
                .accessibilityLabel("导入本地音频文件")
                .accessibilityIdentifier("coda.localAudio.import")
            Button { localPresentation = .createLocal } label: { collectionControl("plus") }
                .accessibilityLabel("新建本机歌单")
                .accessibilityIdentifier("coda.localPlaylist.new")
        }
        .buttonStyle(.plain)
    }

    private func collectionControl(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20, weight: .bold))
            .frame(width: 40, height: 44)
            .background(.background, in: RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
    }

    private func sortedPlaylists(_ items: [PlaylistSummary]) -> [PlaylistSummary] {
        sortCollectionsByName ? items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : items
    }

    private func remoteCollectionCard(_ playlist: PlaylistSummary, subtitle: String) -> some View {
        NavigationLink(value: Destination.playlist(playlist.id)) {
            CodaCollectionCard(title: playlist.name, subtitle: subtitle,
                               artwork: playlist.coverURL.flatMap(URL.init(string:)))
        }
        .buttonStyle(.plain)
    }

    private var orderedLocalPlaylists: [LocalMusicLibrary.Playlist] {
        let items = localLibrary.playlists
        return sortCollectionsByName ? items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : items
    }

    private var localCollectionRows: some View {
        Group {
            HStack {
                Text("我的歌单").font(.headline).foregroundStyle(.secondary)
                Spacer()
                if !isPhone {
                    Button { localPresentation = .createLocal } label: {
                        Image(systemName: "plus").frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("新建本机歌单")
                }
            }
            NavigationLink(value: Destination.localCollection(.favorites)) {
                CodaCollectionCard(title: "我喜欢", subtitle: "\(localLibrary.favorites.count) 首歌曲 · 本机",
                    artwork: localLibrary.favorites.first?.providerSong.coverURL, symbol: "heart.fill")
            }
            .buttonStyle(.plain).accessibilityIdentifier("coda.localLibrary.favorites")
            ForEach(orderedLocalPlaylists) { playlist in
                NavigationLink(value: Destination.localCollection(.playlist(playlist.id))) {
                    CodaCollectionCard(title: playlist.name, subtitle: "\(playlist.songs.count) 首歌曲 · 本机",
                        artwork: playlist.songs.first?.providerSong.coverURL)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("coda.localLibrary.playlist.\(playlist.id.uuidString)")
                .contextMenu {
                    Button("删除本机歌单", role: .destructive) {
                        do { try localLibrary.deletePlaylist(playlist.id) }
                        catch { ToastCenter.shared.show(error.localizedDescription) }
                    }
                }
            }
            if !localLibrary.favoritePlaylists.isEmpty {
                Text("本机收藏歌单").font(.headline).foregroundStyle(.secondary)
                ForEach(localLibrary.favoritePlaylists) { saved in
                    let playlist = saved.providerPlaylist
                    HStack(spacing: Theme.Spacing.small) {
                        NavigationLink(value: Destination.savedPlaylist(playlist)) {
                            CodaCollectionCard(title: playlist.name,
                                subtitle: "\(playlist.source.name) · \(playlist.trackCount) 首歌曲",
                                artwork: playlist.coverURL)
                        }
                        .buttonStyle(.plain)
                        LocalEntityFavoriteButton(entity: .playlist(playlist))
                    }
                }
            }
            if !localLibrary.favoriteArtists.isEmpty {
                Text("本机收藏歌手").font(.headline).foregroundStyle(.secondary)
                ForEach(localLibrary.favoriteArtists) { saved in
                    let artist = saved.providerArtist
                    HStack(spacing: Theme.Spacing.small) {
                        NavigationLink(value: Destination.savedArtist(artist)) {
                            HStack(spacing: Theme.Spacing.small) {
                                CachedAsyncImage(url: artist.coverURL?.absoluteString.resizedImageURL(256))
                                    .frame(width: 56, height: 56)
                                    .clipShape(Circle())
                                VStack(alignment: .leading) {
                                    Text(artist.name).font(.headline).foregroundStyle(.primary)
                                    Text(artist.source.name).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        LocalEntityFavoriteButton(entity: .artist(artist))
                    }
                }
            }
            if let error = localLibrary.loadError { Text(error).font(.caption).foregroundStyle(.red) }
        }
    }

    private var importedAudioRows: some View {
        Group {
            if let error = localFiles.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            if !localFiles.audio.isEmpty {
                Text("本机音频文件").font(.headline).foregroundStyle(.secondary)
                ForEach(localFiles.audio) { audio in
                    HStack {
                        Button {
                            let track = audio.makeTrack()
                            PlayerService.shared.play(tracks: localFiles.audio.map { $0.makeTrack() }, source: .none, startAt: track)
                        } label: {
                            HStack {
                                Image(systemName: "play.circle").font(.title2)
                                VStack(alignment: .leading) {
                                    Text(audio.title).font(.headline).lineLimit(1)
                                    Text(audio.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                            }.frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Button(role: .destructive) {
                            do { try localFiles.removeAudio(audio.id) }
                            catch { ToastCenter.shared.show(error.localizedDescription) }
                        } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel("删除本机文件 \(audio.title)")
                    }
                }
            }
        }
    }

    private var profileSubtitle: String {
        if account.provider.supports(.profileStatistics) {
            return "Lv.\(profileDetail.value?.level.map(String.init) ?? "—") · 累计听歌 \(profileDetail.value?.listenSongs?.formatted() ?? "—") 首"
        }
        return account.provider.name
    }

    private var profileMetadata: String {
        if account.provider.supports(.profileStatistics) {
            return "\(profileDetail.value?.profile?.follows?.formatted() ?? "—") 关注 · \(profileDetail.value?.profile?.followeds?.formatted() ?? "—") 粉丝 · \(profileDetail.value?.profile?.playlistCount?.formatted() ?? "—") 歌单"
        }
        return String(localized: "\(account.userPlaylists.count) 个歌单")
    }

    private var profileActions: some View {
        let hasHistory = account.provider.supports(.recentPlays)
        return PlaylistPrimaryActions(
            isSaved: false, canSave: account.provider.supports(.cloud),
            canPlay: hasHistory || account.likedSongsPlaylist != nil || !account.hasAuthCookie, isSaving: false,
            onToggleSaved: { openPhoneShortcut(.cloud) },
            onPlayAll: {
                if hasHistory { openPhoneShortcut(.recents) }
                else if let liked = account.likedSongsPlaylist { openPhoneShortcut(.playlist(liked.id)) }
                else { showLogin = true }
            },
            leadingIcon: "icloud.fill", primaryTitle: hasHistory ? "最近" : "我喜欢的音乐",
            primaryIcon: hasHistory ? "clock.fill" : "heart.fill",
            showsSaveButton: account.provider.supports(.cloud),
            saveAccessibilityLabel: String(localized: "云盘"),
            saveAccessibilityIdentifier: "profileCloud"
        ) {
            Menu { profileMoreActions } label: { PlaylistMoreLabel() }
                .accessibilityLabel("更多操作")
        }
    }

    private func openPhoneShortcut(_ destination: Destination, requiresLogin: Bool = true) {
        if requiresLogin && !account.hasAuthCookie {
            showLogin = true
        } else {
            openDestination(destination)
        }
    }

    private var tabletPage: some View {
        List {
            // Profile / Login header
            Section {
                if account.provider.supports(.accountSync) { SyncedLoginButtons() }
                if let profile = account.profile {
                    profileHeader(profile)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))
                        .listRowBackground(Color.clear)
                } else {
                    Button {
                        showLogin = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .font(.system(size: 32))
                                .foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("登录\(account.provider.name)")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("同步我喜欢的音乐、歌单与收藏")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    guestProfileShortcuts
                        .font(.system(size: 16, weight: .semibold))
                        .buttonStyle(.pressable)
                        .listRowSeparator(.hidden)
                }
            }

            if account.hasAuthCookie {
                Section("我的音乐") {
                    if let liked = account.likedSongsPlaylist {
                        NavigationLink(value: Destination.playlist(liked.id)) {
                            Label("我喜欢的音乐", systemImage: "heart.fill")
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }

            if account.hasAuthCookie {
                if !account.createdPlaylists.isEmpty || account.provider.supports(.playlistCreation) {
                    Section {
                        if account.createdPlaylists.isEmpty {
                            Text("还没有创建歌单").foregroundStyle(.secondary)
                        } else {
                            playlistShelf(account.createdPlaylists)
                        }
                    } header: {
                        HStack {
                            SectionHeader(title: LocalizedStringKey(account.provider.playlistSectionTitle), action: {
                        openDestination(.librarySection(.createdPlaylists))
                    })
                            Spacer()
                            Button {
                                showNewPlaylist = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .accessibilityLabel("新建歌单")
                            .disabled(!account.provider.supports(.playlistCreation))
                        }
                    }
                }

                if account.provider.supports(.playlistSubscriptions) || !account.subscribedPlaylists.isEmpty {
                    Section {
                        if account.subscribedPlaylists.isEmpty {
                            emptyNote("暂无收藏歌单")
                        } else {
                            playlistShelf(account.subscribedPlaylists)
                        }
                    } header: {
                        SectionHeader(title: "收藏的歌单", action: {
                        openDestination(.librarySection(.subscribedPlaylists))
                    })
                    }
                }

                if isPhone {
                    if account.provider.supports(.collectionAlbums) || !account.likedAlbums.isEmpty {
                        Section {
                            if account.likedAlbums.isEmpty {
                                emptyNote(collectionEmptyMessage("还没有收藏专辑"))
                            } else {
                            collectionShelf(count: account.likedAlbums.count) { visibleCount in
                                ForEach(account.likedAlbums.prefix(visibleCount)) { album in
                                    NavigationLink(value: Destination.album(album.id)) {
                                        CoverCardBody(coverURL: album.picUrl?.resizedImageURL(384),
                                                      title: album.name, subtitle: album.artistName)
                                    }
                                    .buttonStyle(.interactiveCard)
                                }
                            }
                            }
                        } header: {
                            SectionHeader(title: "收藏的专辑", action: {
                        openDestination(.librarySection(.albums))
                    })
                        }
                    }

                    if account.provider.supports(.collectionArtists) || !account.likedArtists.isEmpty {
                        Section {
                            if account.likedArtists.isEmpty {
                                emptyNote(collectionEmptyMessage("还没有收藏歌手"))
                            } else {
                            collectionShelf(count: account.likedArtists.count) { visibleCount in
                                ForEach(account.likedArtists.prefix(visibleCount)) { artist in
                                    NavigationLink(value: Destination.artist(artist.id)) {
                                        ProfileDetailArtistCardBody(artist: artist)
                                    }
                                    .buttonStyle(.interactiveCard)
                                }
                            }
                            }
                        } header: {
                            SectionHeader(title: "收藏的歌手", action: {
                        openDestination(.librarySection(.artists))
                    })
                        }
                    }
                }
            }

            Section {
                localCollectionRows
                Button("导入本地音频文件") { importingLocalAudio = true }
                    .accessibilityIdentifier("coda.localAudio.import")
                importedAudioRows
            } header: { Text("本机收藏与歌单") }
            Section {
                PlayerClearanceSpacer()
                    .listRowBackground(Color.clear)
            }
        }
    }

    /// A load failure (such as an expired login) replaces the plain empty message.
    private func collectionEmptyMessage(_ empty: String.LocalizationValue) -> String {
        account.sublistsError ?? String(localized: empty)
    }

    private func emptyNote(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typography.secondary)
            .foregroundStyle(.secondary)
            .padding(.vertical, Theme.Spacing.control)
    }

    private func emptyNote(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Theme.Typography.secondary)
            .foregroundStyle(.secondary)
            .padding(.vertical, Theme.Spacing.control)
    }

    private func collectionShelf<Content: View>(count: Int, @ViewBuilder content: @escaping (Int) -> Content) -> some View {
        ProfileDetailCoverShelf(itemCount: count, content: content)
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func playlistShelf(_ playlists: [PlaylistSummary]) -> some View {
        ProfileDetailCoverShelf(itemCount: playlists.count, resetKey: playlists.first?.id) { visibleCount in
            ForEach(playlists.prefix(visibleCount)) { playlist in
                NavigationLink(value: Destination.playlist(playlist.id)) {
                    PlaylistCoverCard(playlist: playlist, subtitle: "\(playlist.trackCount) 首")
                }
                .buttonStyle(.interactiveCard)
            }
        }
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func profileHeader(_ profile: UserProfile) -> some View {
        MusicLibraryHeaderLayout(title: profile.nickname, icon: nil, coverURL: profile.avatarUrl,
                                 circularCover: true, usesPlaylistActions: true) {
            EmptyView()
        } metadata: {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { listeningStatistics }
                    VStack(alignment: .leading, spacing: 4) { listeningStatistics }
                }
                Text("用户 ID \(account.displayUserID)")
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                Text(profileMetadata)
                    .fixedSize(horizontal: false, vertical: true)
                if profileDetail.error != nil {
                    Button("账户统计加载失败，点此重试") {
                        Task {
                            await profileDetail.load(lifetime: 1800, force: true) {
                                try await NeteaseAPI.userDetail(uid: profile.userId)
                            }
                        }
                    }
                    .font(.caption)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        } actions: {
            profileActions
        }
    }

    private var guestProfileShortcuts: some View {
        profileActions
    }

    @ViewBuilder
    private var profileMoreActions: some View {
        if (account.provider.supports(.collectionAlbums) || account.provider.supports(.collectionArtists)), !isPhone {
            Button { openPhoneShortcut(.collections) } label: {
                Label("我的收藏", systemImage: "star")
            }
        }
        if account.provider.supports(.playRanking), isPhone {
            Button { openPhoneShortcut(.playRanking) } label: {
                Label("播放排行", image: "ProfilePlayRanking")
            }
        }
        if account.provider.supports(.downloads) {
        Button { openPhoneShortcut(.downloaded, requiresLogin: false) } label: {
            if isPhone {
                Label("我的下载", image: "ProfileDownloads")
            } else {
                Label("下载", systemImage: "arrow.down.circle.fill")
            }
        }
        }
        if account.isLoggedIn {
            Button(role: .destructive) {
                Task {
                    do { try await account.logout() }
                    catch { ToastCenter.shared.show(error.localizedDescription) }
                }
            } label: {
                Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
            }
        }
    }

    @ViewBuilder
    private var listeningStatistics: some View {
        if account.provider.supports(.profileStatistics) {
            Text("Lv.\(profileDetail.value?.level.map(String.init) ?? "—")")
            Text("累计听歌 \(profileDetail.value?.listenSongs?.formatted() ?? "—") 首")
        } else { Text(account.provider.name) }
    }

}
