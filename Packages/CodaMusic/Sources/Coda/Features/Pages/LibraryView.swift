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
            LazyVStack(alignment: .leading, spacing: 18) {
                localCollectionRows
                importedAudioRows
                platformSection
                PlayerClearanceSpacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
        #if os(iOS)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        #endif
    }

    private var sectionBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color.primary.opacity(0.05)
        #endif
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.title3.weight(.semibold)).foregroundStyle(.primary)
            .accessibilityAddTraits(.isHeader)
    }

    private func libraryGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 14)
            .background(sectionBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var playlistHeader: some View {
        HStack(spacing: 0) {
            sectionTitle("我的歌单")
            Spacer(minLength: 4)
            Button { localPresentation = .createLocal } label: {
                Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("新建本机歌单")
            .accessibilityIdentifier("coda.localPlaylist.new")
            if isPhone {
                Menu {
                    Menu {
                        Picker("歌单排序", selection: $sortCollectionsByName) {
                            Text("添加顺序").tag(false)
                            Text("歌单名称").tag(true)
                        }
                    } label: { Label("歌单排序", systemImage: "arrow.up.arrow.down") }
                    Button { localPresentation = .codes(.favorites) } label: {
                        Label("本机歌曲编号二维码", systemImage: "qrcode.viewfinder")
                    }
                    Button { importingLocalAudio = true } label: {
                        Label("导入本地音频文件", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("coda.localAudio.import")
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("更多歌单操作")
                .accessibilityIdentifier("codaLibrary.more")
            }
        }
        .font(.system(size: 17, weight: .medium))
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
    }

    @ViewBuilder private var platformSection: some View {
        if account.hasAuthCookie {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("收藏的歌单")
                if account.subscribedPlaylists.isEmpty {
                    emptyNote("暂无收藏歌单")
                } else {
                    let items = sortedPlaylists(account.subscribedPlaylists)
                    libraryGroup {
                        ForEach(items) { playlist in
                            if playlist.id != items.first?.id { rowDivider }
                            remoteCollectionCard(playlist, subtitle: "\(account.provider.name) · \(playlist.creator?.nickname ?? "未知创作者")")
                        }
                    }
                }
            }
        } else {
            libraryGroup {
                Button { showLogin = true } label: {
                    libraryRow("登录后同步平台收藏", subtitle: "本机收藏无需登录", artwork: nil, symbol: "person.crop.circle")
                }.buttonStyle(.plain)
            }
        }
        if account.hasAuthCookie || account.provider.supports(.accountSync) || account.profile != nil {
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
            .padding(16)
            .background(sectionBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var rowDivider: some View { Divider().padding(.leading, 60) }

    private func libraryRow(_ title: String, subtitle: String, artwork: URL?,
                            symbol: String = "music.note.list", chevron: Bool = true) -> some View {
        HStack(spacing: 12) {
            CodaCollectionArtwork(url: artwork, symbol: symbol).frame(width: 48, height: 48)
            rowText(title, subtitle: subtitle)
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 10).contentShape(Rectangle())
    }

    private func rowText(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
            Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func sortedPlaylists(_ items: [PlaylistSummary]) -> [PlaylistSummary] {
        sortCollectionsByName ? items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : items
    }

    private func remoteCollectionCard(_ playlist: PlaylistSummary, subtitle: String) -> some View {
        NavigationLink(value: Destination.playlist(playlist.id)) {
            libraryRow(playlist.name, subtitle: subtitle,
                               artwork: playlist.coverURL.flatMap(URL.init(string:)))
        }
        .buttonStyle(.plain)
    }

    private var orderedLocalPlaylists: [LocalMusicLibrary.Playlist] {
        let items = localLibrary.playlists
        return sortCollectionsByName ? items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : items
    }

    @ViewBuilder private var localCollectionRows: some View {
        VStack(alignment: .leading, spacing: 4) {
            playlistHeader
            libraryGroup {
                NavigationLink(value: Destination.localCollection(.favorites)) {
                    libraryRow("我喜欢", subtitle: "\(localLibrary.favorites.count) 首歌曲 · 本机",
                        artwork: localLibrary.favorites.first?.providerSong.coverURL, symbol: "heart.fill")
                }
                .buttonStyle(.plain).accessibilityIdentifier("coda.localLibrary.favorites")
                ForEach(orderedLocalPlaylists) { playlist in
                    rowDivider
                    NavigationLink(value: Destination.localCollection(.playlist(playlist.id))) {
                        libraryRow(playlist.name, subtitle: "\(playlist.songs.count) 首歌曲 · 本机",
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
            }
        }
        if !localLibrary.favoritePlaylists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("本机收藏歌单")
                libraryGroup {
                    ForEach(localLibrary.favoritePlaylists) { saved in
                        let playlist = saved.providerPlaylist
                        if saved.id != localLibrary.favoritePlaylists.first?.id { rowDivider }
                        HStack(spacing: 4) {
                            NavigationLink(value: Destination.savedPlaylist(playlist)) {
                                libraryRow(playlist.name, subtitle: "\(playlist.source.name) · \(playlist.trackCount) 首歌曲",
                                           artwork: playlist.coverURL, chevron: false)
                            }
                            .buttonStyle(.plain)
                            LocalEntityFavoriteButton(entity: .playlist(playlist))
                        }
                    }
                }
            }
        }
        if !localLibrary.favoriteArtists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("收藏歌手")
                libraryGroup {
                    ForEach(localLibrary.favoriteArtists) { saved in
                        let artist = saved.providerArtist
                        if saved.id != localLibrary.favoriteArtists.first?.id { rowDivider }
                        HStack(spacing: 4) {
                            NavigationLink(value: Destination.savedArtist(artist)) {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(url: artist.coverURL?.absoluteString.resizedImageURL(256))
                                        .frame(width: 48, height: 48)
                                        .clipShape(Circle()).accessibilityHidden(true)
                                    rowText(artist.name, subtitle: artist.source.name)
                                }
                                .padding(.vertical, 8).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            LocalEntityFavoriteButton(entity: .artist(artist))
                        }
                    }
                }
            }
        }
        if let error = localLibrary.loadError { Text(error).font(.caption).foregroundStyle(.red) }
    }

    private var importedAudioRows: some View {
        Group {
            if let error = localFiles.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            if !localFiles.audio.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("本机音频文件")
                    libraryGroup {
                        ForEach(localFiles.audio) { audio in
                            if audio.id != localFiles.audio.first?.id { Divider() }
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
