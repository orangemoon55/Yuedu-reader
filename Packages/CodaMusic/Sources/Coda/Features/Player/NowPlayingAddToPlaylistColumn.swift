import SwiftUI

/// Uses the same right-hand viewport as comments and the playback queue.
struct NowPlayingAddToPlaylistColumn: View {
    let track: Track
    let onClose: () -> Void

    var body: some View {
        AddToPlaylistContent(track: track, isPlayerPanel: true, onClose: onClose)
            .accessibilityIdentifier("nowPlayingAddToPlaylist")
    }
}

/// Shared by detail-page sheets and the player's responsive side panel.
struct AddToPlaylistContent: View {
    let track: Track
    var isPlayerPanel = false
    let onClose: () -> Void
    @EnvironmentObject private var account: AccountStore
    @ObservedObject private var localLibrary = LocalMusicLibrary.shared
    @Environment(\.nowPlayingFlushPanelEdges) private var flushPanelEdges
    @State private var query = ""
    @State private var newName = ""
    @State private var showsCreate = false
    private enum Field: Hashable { case search, name }
    private enum CreationDestination: Hashable { case local, account }
    @FocusState private var focusedField: Field?
    @State private var creationDestination: CreationDestination = .local
    // Retain a successfully created destination if adding the track fails.
    @State private var pendingLocalPlaylist: UUID?
    @State private var pendingAccountPlaylist: Int?
    @State private var pendingAccountEpoch: UUID?
    @State private var isSaving = false
    @State private var included: Set<Int> = []

    private var foreground: Color { isPlayerPanel ? .white : .primary }
    private var secondaryForeground: Color { isPlayerPanel ? .white.opacity(0.6) : .secondary }
    private var separator: Color { isPlayerPanel ? .white.opacity(0.08) : .primary.opacity(0.08) }

    private var playlists: [PlaylistSummary] {
        account.createdPlaylists.filter {
            query.isEmpty || $0.name.localizedStandardContains(query)
        }
    }

    private var canUseAccountPlaylists: Bool {
        account.provider == .netease && account.authenticatedAccountID != nil
            && track.musicProvider == .netease && !track.isDeviceMedia
    }

    private var localPlaylists: [LocalMusicLibrary.Playlist] {
        localLibrary.playlists.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                // The editor is deliberately not a lazy row. Keyboard and list
                // updates must not remount it or request focus from onAppear.
                VStack(alignment: .leading, spacing: Theme.Spacing.component) {
                    HStack {
                        Text("添加到歌单").font(Theme.Typography.sectionTitle.weight(.bold))
                        Spacer()
                        Button {
                            focusedField = nil
                            onClose()
                        } label: {
                            actionIcon("PlaylistClose", size: 22)
                                .frame(width: 36, height: 36)
                                .modifier(PlaylistControlSurface(isPlayerPanel: isPlayerPanel,
                                    playerFill: .white.opacity(0.08), shape: Circle(), interactive: true))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PlaylistCreationButtonStyle())
                        .accessibilityLabel("关闭添加歌单")
                        .disabled(isSaving)
                    }
                    HStack(spacing: Theme.Spacing.control) {
                        Image(systemName: "magnifyingglass")
                        TextField("搜索歌单", text: $query)
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .search)
                            #if os(iOS)
                            .submitLabel(.search)
                            #endif
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("清除搜索")
                        }
                    }
                    .foregroundStyle(secondaryForeground)
                    .padding(Theme.Spacing.control)
                    .modifier(PlaylistControlSurface(isPlayerPanel: isPlayerPanel,
                        playerFill: .black.opacity(0.18), shape: Capsule()))
                    if showsCreate && canUseAccountPlaylists {
                        Picker("新建歌单位置", selection: $creationDestination) {
                            Text("本机").tag(CreationDestination.local)
                            Text("平台账号").tag(CreationDestination.account)
                        }
                        .pickerStyle(.segmented)
                        .disabled(isSaving || pendingLocalPlaylist != nil || pendingAccountPlaylist != nil)
                    }
                    creationRow.id("playlistCreation")
                        .disabled(isSaving)
                    Divider().overlay(separator)
                    if track.isDeviceMedia {
                        Button(localLibrary.containsFavorite(track.musicIdentity) ? "从本机收藏移除" : "加入本机收藏") {
                            do { _ = try localLibrary.toggleFavorite(track) }
                            catch { ToastCenter.shared.show(error.localizedDescription) }
                        }
                        .accessibilityIdentifier("coda.localLibrary.toggleDeviceFavorite")
                        Text("仅保存本机引用，播放时按原音源解析，不写入平台账号。")
                            .foregroundStyle(secondaryForeground)
                    }
                    Text("本机歌单").font(Theme.Typography.secondary)
                    LazyVStack(spacing: 0) {
                        ForEach(localPlaylists) { playlist in
                            localPlaylistRow(playlist)
                            Divider().overlay(separator)
                        }
                        if localPlaylists.isEmpty {
                            Text(query.isEmpty ? "还没有本机歌单" : "没有匹配的本机歌单")
                                .foregroundStyle(secondaryForeground)
                                .frame(maxWidth: .infinity, minHeight: 56)
                        }
                        if canUseAccountPlaylists {
                            Text("平台歌单").font(Theme.Typography.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ForEach(playlists) { playlist in
                                playlistRow(playlist)
                                Divider().overlay(separator)
                            }
                        }
                    }
                    .disabled(isSaving)
                }
                .padding(.horizontal, isPlayerPanel && flushPanelEdges ? 0 : Theme.Layout.contentInset)
                .padding(.top, isPlayerPanel && flushPanelEdges ? 0 : Theme.Spacing.component)
                .padding(.bottom, Theme.Spacing.small)
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .task(id: showsCreate) {
                guard showsCreate else { return }
                // Wait for the conditional TextField to mount, exactly once for
                // this edit session. Cancellation/scrolling never reacquires focus.
                await Task.yield()
                guard !Task.isCancelled, showsCreate, !isSaving else { return }
                scroll.scrollTo("playlistCreation", anchor: .top)
                focusedField = .name
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(foreground)
        .overlay { if isSaving { ProgressView().tint(foreground) } }
        #if os(iOS)
        .modifier(NowPlayingKeyboardSafeViewport())
        #endif
        .task(id: account.authenticatedAccountID) { await loadMembership() }
        .onDisappear { focusedField = nil }
    }

    private var creationRow: some View {
        HStack(spacing: Theme.Spacing.component) {
            Button(action: beginPlaylistCreation) {
                Image(systemName: "plus")
                    .font(.system(size: 25, weight: .medium))
                    .frame(width: 48, height: 48)
                    .modifier(PlaylistControlSurface(isPlayerPanel: isPlayerPanel,
                        playerFill: Theme.accent.opacity(0.13),
                        shape: RoundedRectangle(cornerRadius: 10), interactive: true))
            }
            .accessibilityLabel("新建歌单")
            if showsCreate {
                TextField("歌单名称", text: $newName)
                    .foregroundStyle(foreground)
                    .tint(foreground)
                    .font(Theme.Typography.body.weight(.semibold))
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .name)
                    #if os(iOS)
                    .submitLabel(.done)
                    #endif
                    .onSubmit { save() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("newPlaylistName")
                    .disabled(pendingLocalPlaylist != nil || pendingAccountPlaylist != nil)
                Button {
                    focusedField = nil
                    showsCreate = false
                    newName = ""
                    pendingLocalPlaylist = nil
                    pendingAccountPlaylist = nil
                    pendingAccountEpoch = nil
                } label: {
                    actionIcon("PlaylistClose", size: 24)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("取消新建歌单")
                Button { save() } label: {
                    actionIcon("PlaylistConfirm", size: 24)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(pendingLocalPlaylist != nil || pendingAccountPlaylist != nil
                    ? "重试添加到已创建歌单" : "创建歌单并添加")
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button(action: beginPlaylistCreation) {
                    Text("新建歌单并添加")
                        .font(Theme.Typography.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
        .foregroundStyle(Theme.accent)
        .buttonStyle(PlaylistCreationButtonStyle())
        .padding(.vertical, Theme.Spacing.control)
    }

    private func beginPlaylistCreation() {
        guard !isSaving else { return }
        if showsCreate {
            focusedField = .name
        } else {
            newName = ""
            creationDestination = .local
            showsCreate = true
        }
    }

    private func localPlaylistRow(_ playlist: LocalMusicLibrary.Playlist) -> some View {
        let contains = playlist.songs.contains { $0.identity == track.musicIdentity }
        return Button { saveLocally(to: playlist.id) } label: {
            HStack(spacing: Theme.Spacing.component) {
                Image(systemName: "music.note.list")
                    .frame(width: 48, height: 48)
                    .background(separator, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text(playlist.name).font(Theme.Typography.body.weight(.semibold))
                    Text("本机 · \(playlist.songs.count) 首" + (contains ? " · 已包含这首歌" : ""))
                        .font(Theme.Typography.secondary).foregroundStyle(secondaryForeground)
                }
                Spacer(minLength: 4)
                if contains { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
            }
            .lineLimit(1)
            .padding(.vertical, Theme.Spacing.control)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("localPlaylist-\(playlist.id.uuidString)")
        .accessibilityValue(contains ? "已包含这首歌" : "未添加")
    }

    private func saveLocally(to playlistID: UUID? = nil) {
        guard !isSaving else { return }
        // Validate before creating an empty destination for an unsupported track.
        do { _ = try LocalLibrarySong(track: track) }
        catch { ToastCenter.shared.show(error.localizedDescription); return }
        focusedField = nil
        isSaving = true
        defer { isSaving = false }
        do {
            let id: UUID
            if let playlistID { id = playlistID }
            else if let pendingLocalPlaylist { id = pendingLocalPlaylist }
            else {
                id = try localLibrary.createPlaylist(named: newName).id
                pendingLocalPlaylist = id
            }
            let added = try localLibrary.add(track, to: id)
            let name = localLibrary.playlist(id)?.name ?? newName
            ToastCenter.shared.show(added ? "已添加到本机歌单「\(name)」" : "本机歌单已包含这首歌")
            onClose()
        } catch {
            let prefix = pendingLocalPlaylist == nil ? "本机保存失败：" : "歌单已创建，歌曲添加失败，可重试："
            ToastCenter.shared.show(prefix + error.localizedDescription)
        }
    }


    // actions on the same accent while the empty-name guard disables submission.
    private struct PlaylistCreationButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(Theme.accent)
                .opacity(configuration.isPressed ? 0.65 : 1)
        }
    }

    private func actionIcon(_ name: String, size: CGFloat) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(foreground)
    }

    private func playlistRow(_ playlist: PlaylistSummary) -> some View {
        let contains = included.contains(playlist.id)
        return Button {
            if contains {
                ToastCenter.shared.show("歌单已包含这首歌")
                onClose()
            } else {
                save(to: playlist)
            }
        } label: {
            HStack(spacing: Theme.Spacing.component) {
                PlaylistArtwork(playlist: playlist, pixelSize: 120, animated: false)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    Text(playlist.name).font(Theme.Typography.body.weight(.semibold))
                    Text("\(playlist.trackCount) 首" + (contains ? " · 已包含这首歌" : ""))
                        .font(Theme.Typography.secondary).foregroundStyle(secondaryForeground)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if contains {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 25, weight: .regular))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                }
            }
            .padding(.vertical, Theme.Spacing.control)
            .contentShape(Rectangle())
        }
        .accessibilityValue(contains ? "已包含这首歌" : "未收藏")
    }

    private func loadMembership() async {
        included = []
        guard canUseAccountPlaylists else { return }
        let scope = account.offlineScope
        for playlist in account.createdPlaylists {
            guard !Task.isCancelled, account.offlineScope == scope else { return }
            if let scope, let snapshot = await PlaylistSnapshotStore.shared.load(id: playlist.id, scope: scope),
               snapshot.detail.trackIds.contains(where: { $0.id == track.id }) {
                included.insert(playlist.id)
            }
            if let detail = try? await NeteaseAPI.playlistDetail(id: playlist.id).playlist {
                guard !Task.isCancelled, account.offlineScope == scope else { return }
                if detail.trackIds.contains(where: { $0.id == track.id }) { included.insert(playlist.id) }
                else { included.remove(playlist.id) }
            }
        }
    }

    private func save(to playlist: PlaylistSummary? = nil) {
        guard !isSaving else { return }
        if playlist == nil && creationDestination == .local {
            saveLocally()
            return
        }
        guard !track.isDeviceMedia else { ToastCenter.shared.show("本机文件与自定义音源不写入平台歌单"); return }
        guard canUseAccountPlaylists else {
            ToastCenter.shared.show("该平台收藏路径暂不可用；可选择本机歌单")
            return
        }
        guard pendingAccountPlaylist == nil || pendingAccountEpoch == account.authenticationEpoch else {
            ToastCenter.shared.show("账号会话已变化，请取消当前编辑后重试")
            return
        }
        let name = playlist?.name ?? newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            ToastCenter.shared.show("请输入歌单名称")
            return
        }
        focusedField = nil
        isSaving = true
        let savingTrack = track
        let accountID = account.authenticatedAccountID
        let authenticationEpoch = account.authenticationEpoch
        Task { @MainActor in
            defer { isSaving = false }
            do {
                let id: Int
                if let playlist { id = playlist.id }
                else if let pendingAccountPlaylist { id = pendingAccountPlaylist }
                else {
                    guard let created = try await NeteaseAPI.createPlaylist(name: name, isPrivate: false) else {
                        ToastCenter.shared.show("收藏失败：未能创建歌单")
                        return
                    }
                    id = created
                    pendingAccountPlaylist = id
                    pendingAccountEpoch = authenticationEpoch
                }
                guard canUseAccountPlaylists, account.authenticatedAccountID == accountID,
                      account.authenticationEpoch == authenticationEpoch else {
                    ToastCenter.shared.show("账号已切换，未继续添加歌曲")
                    return
                }
                try await NeteaseAPI.playlistTracks(op: "add", playlistID: id, trackIDs: [savingTrack.id])
                ToastCenter.shared.show("已收藏到「\(name)」")
                onClose()
                await account.refreshLibrary()
            } catch {
                let prefix = pendingAccountPlaylist == nil ? "收藏失败：" : "歌单已创建，歌曲添加失败，可重试："
                ToastCenter.shared.show(prefix + error.localizedDescription)
                await account.refreshLibrary()
            }
        }
    }
}


/// Player controls retain their original fills over the artwork backdrop.
/// Standalone sheets use the app's shared glass surfaces.
private struct PlaylistControlSurface<S: Shape>: ViewModifier {
    let isPlayerPanel: Bool
    let playerFill: Color
    let shape: S
    var interactive = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if isPlayerPanel {
            content.background(playerFill, in: shape)
        } else {
            content.compatGlass(interactive: interactive, in: shape)
        }
    }
}
