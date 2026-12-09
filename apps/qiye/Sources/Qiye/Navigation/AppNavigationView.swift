import SwiftUI

@MainActor
struct AppNavigationView: View {
    @State private var selectedSection: SiteSection = {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--tab"), arguments.indices.contains(index + 1) {
            return SiteSection(rawValue: arguments[index + 1]) ?? .home
        }
        return .home
    }()
    @State private var photos: PhotoLibraryStore
    @State private var dashboard = DashboardStore()
    @State private var repository: GitHubRepository
    @State private var pending: PendingChangesStore
    @State private var library: ContentLibraryStore
    @State private var blog: BlogStore
    @State private var talks: TalksStore
    @State private var directory: SiteDirectoryStore
    @State private var offlineWebsite: OfflineWebsite?
    @State private var offlineError: String?
    @State private var isSyncingOffline = false
    @State private var offlineSyncProgress: OfflineSyncProgress?
    @State private var syncDismissTask: Task<Void, Never>?
    @State private var offlineSync = OfflineWebsiteSync()
    @State private var showingStudio = false
    @State private var showingLoginSheet = false
    @State private var account: AccountStore
    @State private var showingAccount = ProcessInfo.processInfo.arguments.contains("--account")
    @State private var photoLightbox = PhotoLightboxCoordinator()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canShowContent: Bool {
        account.isSignedIn || AppLaunchMode.allowsDemoContent
    }

    init() {
        let account = AccountStore()
        let pending = PendingChangesStore()
        let repository = GitHubRepository()
        let photos = PhotoLibraryStore(repository: repository)
        let blog = BlogStore(repository: repository)
        let talks = TalksStore(repository: repository)
        let directory = SiteDirectoryStore(repository: repository)
        let shouldLoadLocal = account.isSignedIn || AppLaunchMode.allowsDemoContent
        let offlineWebsite = shouldLoadLocal ? OfflineWebsite.current() : nil
        if let offlineWebsite {
            photos.useOfflineSnapshot(offlineWebsite, authoritative: false)
            blog.useOfflineSnapshot(offlineWebsite)
            talks.useOfflineSnapshot(offlineWebsite, authoritative: false)
            directory.useOfflineSnapshot(offlineWebsite)
        }
        _account = State(initialValue: account)
        _repository = State(initialValue: repository)
        _photos = State(initialValue: photos)
        _blog = State(initialValue: blog)
        _talks = State(initialValue: talks)
        _directory = State(initialValue: directory)
        _offlineWebsite = State(initialValue: offlineWebsite)
        _pending = State(initialValue: pending)
        let contentLibrary = ContentLibraryStore(pending: pending)
        if shouldLoadLocal {
            contentLibrary.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
        }
        _library = State(initialValue: contentLibrary)
    }

    var body: some View {
        Group {
            if #available(iOS 18, *) { modernTabs }
            else { legacyTabs }
        }
        .appPageBackground()
        .tint(.primary)
        .overlay {
            PhotoLightboxOverlay(coordinator: photoLightbox)
        }
        #if DEBUG
        .overlay {
            MotionTuningOverlay()
        }
        #endif
        .sheet(isPresented: $showingAccount) {
            AccountScreen(
                store: account,
                library: library,
                offlineError: offlineError,
                isSyncingOffline: isSyncingOffline,
                syncProgress: offlineSyncProgress,
                refreshOffline: { await refreshOfflineWebsite(silentWhenUpToDate: false) },
                openStudio: {
                    showingAccount = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        showingStudio = true
                    }
                }
            )
        }
        .sheet(isPresented: $showingLoginSheet) {
            NavigationStack {
                GitHubLoginScreen(store: account)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                showingLoginSheet = false
                            } label: {
                                ToolbarActionIcon("关闭", systemImage: "xmark")
                            }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(30)
        }
        .sheet(isPresented: $showingStudio) {
            NavigationStack {
                HomeScreen(store: dashboard, pending: pending, repository: repository, canPush: account.isSignedIn)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                showingStudio = false
                            } label: {
                                ToolbarActionIcon("关闭", systemImage: "xmark")
                            }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(30)
        }
        .task {
            if canShowContent {
                library.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
                library.syncPhotos(photos.photos, authoritative: photos.hasRemoteSnapshot)
                library.syncTalks(talks.posts, authoritative: false)
            }
            await account.restore()
        }
        .task(id: account.credentialRevision) {
            let token = account.currentToken()
            await repository.updateToken(token)
            dashboard.updateToken(token)
            if token != nil {
                showingLoginSheet = false
                if offlineWebsite == nil, let saved = OfflineWebsite.current() {
                    applySnapshot(saved, authoritative: false)
                }
                await refreshOfflineWebsite(silentWhenUpToDate: offlineWebsite != nil)
            } else if !AppLaunchMode.allowsDemoContent {
                syncDismissTask?.cancel()
                offlineWebsite = nil
                offlineError = nil
                offlineSyncProgress = nil
                blog.clear()
                talks.clear()
                photos.clearRemote()
                directory.clear()
                dashboard.clear()
            }
        }
        .onChange(of: pending.committedRevision) { _, _ in
            handleLocalCommitPublished()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await account.refreshAuthorization()
                    await refreshOfflineWebsite(silentWhenUpToDate: offlineWebsite != nil)
                }
            }
        }
        .environment(\.photoLightbox, photoLightbox)
        .environment(\.offlineWebsite, offlineWebsite)
        .environment(\.localMediaResolver, resolveLocalMediaURL)
    }

    private func resolveLocalMediaURL(_ url: URL) -> URL? {
        if url.isFileURL { return url }
        if let cached = offlineWebsite?.imageURL(for: url) { return cached }
        return library.localImageURL(for: url)
    }

    /// Immediately persists a freshly published commit (newly uploaded talk/blog/photo images
    /// and updated JSON/Markdown) into the local `OfflineWebsite` snapshot so newly published
    /// content never flashes "load failed" while waiting for GitHub Pages to deploy.
    private func handleLocalCommitPublished() {
        guard let committed = pending.lastCommittedSnapshot else { return }
        if let updated = try? OfflineWebsite.applyingLocalCommit(
            base: offlineWebsite,
            commitSHA: committed.commitSHA,
            files: committed.files,
            deletions: committed.deletions
        ) {
            applySnapshot(updated, authoritative: true)
        } else if account.currentToken() != nil {
            Task { await refreshOfflineWebsite() }
        }
    }

    private func applySnapshot(_ snapshot: OfflineWebsite, authoritative: Bool) {
        offlineWebsite = snapshot
        photos.useOfflineSnapshot(snapshot, authoritative: authoritative)
        blog.useOfflineSnapshot(snapshot, authoritative: authoritative)
        talks.useOfflineSnapshot(snapshot, authoritative: authoritative)
        directory.useOfflineSnapshot(snapshot)
        library.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
        library.syncPhotos(photos.photos, authoritative: photos.hasRemoteSnapshot)
        library.syncTalks(talks.posts, authoritative: talks.hasRemoteSnapshot)
    }

    private func refreshOfflineWebsite(silentWhenUpToDate: Bool = false) async {
        guard account.currentToken() != nil, !isSyncingOffline else { return }
        syncDismissTask?.cancel()
        isSyncingOffline = true
        offlineError = nil
        let startSilently = silentWhenUpToDate && offlineWebsite != nil
        if offlineSyncProgress == nil || offlineSyncProgress?.isFinished == true {
            offlineSyncProgress = OfflineSyncProgress(isSilentCheck: startSilently)
        }
        defer { isSyncingOffline = false }
        do {
            let snapshot = try await offlineSync.sync(
                repository: repository,
                silentWhenUpToDate: startSilently,
                onProgress: { progress in
                    Task { @MainActor in
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                            offlineSyncProgress = progress
                        }
                    }
                },
                onPartialUpdate: { payload in
                    Task { @MainActor in
                        switch payload {
                        case .siteMetadata(let syncedTalks, let syncedPhotos, let syncedProjects, let syncedFriends):
                            talks.applySyncedPosts(syncedTalks)
                            photos.applySyncedPhotos(syncedPhotos)
                            directory.applySynced(projects: syncedProjects, friends: syncedFriends)
                            library.syncTalks(syncedTalks, authoritative: true)
                            library.syncPhotos(syncedPhotos, authoritative: true)
                        case .blogs(let syncedBlogs):
                            blog.applySyncedPosts(syncedBlogs)
                            library.syncBlogs(syncedBlogs, authoritative: true)
                        }
                    }
                }
            )
            if let snapshot, snapshot.directory != offlineWebsite?.directory {
                applySnapshot(snapshot, authoritative: true)
            }
            if offlineSyncProgress?.isSilentCheck == true {
                offlineSyncProgress = nil
            } else {
                scheduleProgressDismiss()
            }
        } catch is CancellationError {
            if offlineSyncProgress?.isSilentCheck == true {
                offlineSyncProgress = nil
            }
        }
        catch let error as URLError where error.code == .cancelled {
            if offlineSyncProgress?.isSilentCheck == true {
                offlineSyncProgress = nil
            }
        }
        catch {
            if offlineSyncProgress?.isSilentCheck == true {
                offlineSyncProgress = nil
            }
            offlineError = "无法更新离线副本。\(error.localizedDescription)"
        }
    }

    private func scheduleProgressDismiss() {
        syncDismissTask?.cancel()
        syncDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_050_000_000)
            guard !Task.isCancelled, !isSyncingOffline, offlineError == nil else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                offlineSyncProgress = nil
            }
        }
    }

    @available(iOS 18, *)
    private var modernTabs: some View {
        TabView(selection: $selectedSection) {
            ForEach(SiteSection.allCases) { section in
                Tab(section.title, systemImage: section.symbolName, value: section) {
                    sectionContent(section)
                }
            }
        }
    }

    private var legacyTabs: some View {
        TabView(selection: $selectedSection) {
            ForEach(SiteSection.allCases) { section in
                sectionContent(section)
                    .tabItem { Label(section.title, systemImage: section.symbolName) }
                    .tag(section)
            }
        }
    }

    private func sectionContent(_ section: SiteSection) -> some View {
        NavigationStack {
            if !canShowContent {
                signedOutSection(for: section)
            } else {
                switch section {
                case .home:
                    CollectionsScreen(
                        dashboard: dashboard,
                        pending: pending,
                        repository: repository,
                        blog: blog,
                        photos: photos,
                        talks: talks,
                        library: library,
                        directory: directory,
                        isSignedIn: account.isSignedIn,
                        avatarURL: account.avatarURL,
                        authorName: account.name,
                        syncProgress: offlineSyncProgress,
                        syncError: offlineError,
                        retrySync: { Task { await refreshOfflineWebsite(silentWhenUpToDate: false) } },
                        open: { target in selectedSection = target },
                        showAccount: { showingAccount = true },
                        showStudio: { showingStudio = true }
                    )
                case .photos:
                    PhotosScreen(
                        store: photos,
                        repository: repository,
                        pending: pending,
                        library: library,
                        canPublish: account.isSignedIn,
                        syncProgress: offlineSyncProgress,
                        syncError: offlineError,
                        retrySync: { Task { await refreshOfflineWebsite(silentWhenUpToDate: false) } }
                    )
                case .blog:
                    BlogScreen(
                        store: blog,
                        pending: pending,
                        library: library,
                        canPublish: account.isSignedIn,
                        defaultAuthor: account.name,
                        syncProgress: offlineSyncProgress,
                        syncError: offlineError,
                        retrySync: { Task { await refreshOfflineWebsite(silentWhenUpToDate: false) } }
                    )
                case .talks:
                    TalksScreen(
                        store: talks,
                        pending: pending,
                        photos: photos,
                        library: library,
                        canPublish: account.isSignedIn,
                        authorName: account.name,
                        avatarURL: account.avatarURL,
                        syncProgress: offlineSyncProgress,
                        syncError: offlineError,
                        retrySync: { Task { await refreshOfflineWebsite(silentWhenUpToDate: false) } }
                    )
                }
            }
        }
    }

    private func signedOutSection(for section: SiteSection) -> some View {
        let title: String
        let symbol: String
        let subtitle: String
        switch section {
        case .home:
            title = "登录 GitHub 开始使用栖页"
            symbol = "person.crop.circle"
            subtitle = "未登录时不展示仓库内容。登录后将自动从 GitHub 分模块拉取并保存到本地。"
        case .blog:
            title = "登录后查看博客"
            symbol = "doc.text"
            subtitle = "登录 GitHub 后将自动拉取文章并缓存在本地，支持离线阅读与写作。"
        case .talks:
            title = "登录后查看说说"
            symbol = "text.bubble"
            subtitle = "登录 GitHub 后将自动拉取说说与配图到本地，发表时先存本地再推送。"
        case .photos:
            title = "登录后查看图片"
            symbol = "photo.on.rectangle"
            subtitle = "登录 GitHub 后将自动拉取相册与图片并保存在本地。"
        }

        return SignedOutGateView(
            title: title,
            symbol: symbol,
            subtitle: subtitle,
            onSignIn: { showingLoginSheet = true }
        )
        .appNavigationTitle(section == .home ? "栖页" : section.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAccount = true
                } label: {
                    ProfileAvatar(isSignedIn: false, avatarURL: nil)
                }
                .accessibilityLabel("个人中心")
                .accessibilityIdentifier("home-account-button")
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var offlineWebsite: OfflineWebsite? = nil
    @Entry var localMediaResolver: @MainActor (URL) -> URL? = { _ in nil }
}
