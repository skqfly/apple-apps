import SwiftUI
import PhotosUI

@MainActor
struct CollectionsScreen: View {
    let dashboard: DashboardStore
    let pending: PendingChangesStore
    let repository: GitHubRepository
    let blog: BlogStore
    let photos: PhotoLibraryStore
    let talks: TalksStore
    let library: ContentLibraryStore
    let directory: SiteDirectoryStore
    let isSignedIn: Bool
    let avatarURL: URL?
    var authorName: String = "skqfly"
    var syncProgress: OfflineSyncProgress? = nil
    var syncError: String? = nil
    var retrySync: (() -> Void)? = nil
    let open: (SiteSection) -> Void
    let showAccount: () -> Void
    let showStudio: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.toastStore) private var toastStore

    @State private var newEntry: DirectoryKind?
    @State private var showingBlogComposer = false
    @State private var showingComposer = false
    @State private var showingPhotoPicker = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    #if DEBUG
    @State private var screenshotDestination: DirectoryKind?
    #endif

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: QiyeSpacing.xl) {
                headerPulseSection
                    .padding(.horizontal, AppPageLayout.horizontalInset)
                    .motionStaggeredEntrance(index: 0)

                if let latest = latestBlog {
                    featuredEssaySection(latest)
                        .padding(.horizontal, AppPageLayout.horizontalInset)
                        .motionStaggeredEntrance(index: 1)
                }

                RexQuickCreateDock(
                    onNewBlog: { showingBlogComposer = true },
                    onNewTalk: { showingComposer = true },
                    onNewPhoto: { showingPhotoPicker = true }
                )
                .padding(.horizontal, AppPageLayout.horizontalInset)
                .motionStaggeredEntrance(index: 2)

                if let talk = latestTalk {
                    RexLatestTalkCard(talk: talk) {
                        open(.talks)
                    }
                    .padding(.horizontal, AppPageLayout.horizontalInset)
                    .motionStaggeredEntrance(index: 3)
                }

                if !allVisiblePhotos.isEmpty {
                    RexPhotoRailSection(
                        photos: allVisiblePhotos,
                        totalCount: allVisiblePhotos.count,
                        photoStore: photos,
                        library: library,
                        onOpenPhotosTab: { open(.photos) }
                    )
                    .motionStaggeredEntrance(index: 4)
                }

                RexDirectoryStackGrid(store: directory, canEdit: isSignedIn)
                    .padding(.horizontal, AppPageLayout.horizontalInset)
                    .motionStaggeredEntrance(index: 5)
            }
            .padding(.top, QiyeSpacing.pageTop)
            .padding(.bottom, QiyeSpacing.pageBottom)
            .frame(maxWidth: QiyeSize.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .appPageBackground()
        .appNavigationTitle("栖页")
        .toolbar { headerToolbar }
        .liveWorkActivityUnderTitle(
            publishProgress: pending.publishProgress,
            syncProgress: syncProgress,
            syncError: syncError,
            preferredModule: nil,
            onRetrySync: retrySync
        )
        .sheet(item: $newEntry) { kind in
            DirectoryEditor(store: directory, kind: kind)
        }
        .sheet(isPresented: $showingBlogComposer) {
            BlogEditorSheet(
                post: nil,
                library: library,
                existingCategories: Array(Set(library.visibleBlogs().compactMap(\.category))).sorted(),
                existingTags: BlogPost.normalizeTags(library.visibleBlogs().flatMap(\.tags)).sorted(),
                defaultAuthor: authorName
            ) { _, state in
                presentToast(
                    title: state == .published ? "文章已加入待推送队列" : "已保存为未发表草稿",
                    message: state == .published
                        ? "随时可一键推送到 GitHub Pages。"
                        : "可在博客页「未发表」继续编辑。",
                    kind: .success,
                    action: state == .published ? ToastAction(title: "去推送", handler: showStudio) : nil
                )
            }
        }
        .sheet(isPresented: $showingComposer) {
            TalkEditorSheet(
                post: nil,
                library: library,
                existingTags: BlogPost.normalizeTags(library.visibleTalks().flatMap(\.tags)).sorted()
            ) {
                presentToast(
                    title: "说说已保存",
                    message: "可立即推送到线上网站，或前往说说页查看。",
                    kind: .success,
                    action: ToastAction(title: "去推送", handler: showStudio)
                )
            }
        }
        .photosPicker(
            isPresented: $showingPhotoPicker,
            selection: $pickedPhotos,
            maxSelectionCount: 10,
            matching: .images
        )
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task { await importSelectedPhotos(items) }
        }
        .task {
            if isSignedIn || AppLaunchMode.allowsDemoContent {
                async let loadDashboard: Void = refreshDashboardIfNeeded()
                if offlineWebsite == nil {
                    async let loadBlog: Void = blog.loadIfNeeded()
                    async let loadPhotos: Void = photos.refreshIfNeeded()
                    async let loadTalks: Void = talks.loadIfNeeded()
                    _ = await (loadBlog, loadPhotos, loadTalks, loadDashboard)
                    await directory.refresh()
                } else {
                    _ = await loadDashboard
                }
                library.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
                library.syncPhotos(photos.photos, authoritative: photos.hasRemoteSnapshot)
                library.syncTalks(talks.posts, authoritative: talks.hasRemoteSnapshot)
            }
        }
        .refreshable {
            if let retrySync {
                retrySync()
            }
            async let rBlog: Void = blog.refresh()
            async let rDir: Void = directory.refresh()
            async let rPhotos: Void = photos.refresh()
            async let rTalks: Void = talks.refresh()
            async let rDash: Void = dashboard.refresh()
            _ = await (rBlog, rDir, rPhotos, rTalks, rDash)
            library.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
            library.syncPhotos(photos.photos, authoritative: photos.hasRemoteSnapshot)
            library.syncTalks(talks.posts, authoritative: talks.hasRemoteSnapshot)
        }
        #if DEBUG
        .navigationDestination(item: $screenshotDestination) { kind in
            SiteDirectoryScreen(store: directory, kind: kind, canEdit: isSignedIn)
        }
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--projects") { screenshotDestination = .projects }
            if arguments.contains("--friends") { screenshotDestination = .friends }
        }
        #endif
    }

    // MARK: - Official iOS 26 Navigation Bar Chrome

    @ToolbarContentBuilder
    private var headerToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(action: showAccount) {
                ProfileAvatar(isSignedIn: isSignedIn, avatarURL: avatarURL)
            }
            .accessibilityLabel("个人中心")
            .accessibilityIdentifier("home-account-button")

            if !pending.changes.isEmpty {
                Button {
                    Haptics.light()
                    showStudio()
                } label: {
                    ToolbarActionIcon(
                        "发布工作台，\(pending.changes.count) 项待推送",
                        systemImage: "arrow.up.circle.fill"
                    )
                }
                .accessibilityLabel("发布工作台，\(pending.changes.count) 项待推送")
                .accessibilityIdentifier("home-pending-publish-button")
            }

            createMenu
        }
    }

    private var createMenu: some View {
        Menu {
            Section("新建内容") {
                Button {
                    showingBlogComposer = true
                } label: {
                    Label("写文章", systemImage: "doc.badge.plus")
                }
                Button {
                    showingComposer = true
                } label: {
                    Label("写说说", systemImage: "plus.bubble")
                }
                Button {
                    showingPhotoPicker = true
                } label: {
                    Label("传照片", systemImage: "photo.badge.plus")
                }
            }

            Section("站点目录") {
                if isSignedIn {
                    Menu {
                        Button {
                            newEntry = .projects
                        } label: {
                            Label("添加项目", systemImage: DirectoryKind.projects.symbol)
                        }
                        Button {
                            newEntry = .friends
                        } label: {
                            Label("添加友链", systemImage: DirectoryKind.friends.symbol)
                        }
                    } label: {
                        Label("管理目录", systemImage: "square.grid.2x2")
                    }
                } else {
                    Button(action: showAccount) {
                        Label("登录 GitHub 管理目录", systemImage: "person.crop.circle")
                    }
                }
            }
        } label: {
            ToolbarActionIcon("新建", systemImage: "plus")
        }
        .accessibilityLabel("新建")
        .accessibilityIdentifier("home-create-menu")
    }

    // MARK: - 1. Whisper-Quiet Live Header & Conditional ProcessPlate Publish Hero

    private var headerPulseSection: some View {
        let bannerKey = pending.isCommitting
            ? "committing"
            : (pending.changes.isEmpty ? "idle" : "pending-\(pending.changes.count)")
        return VStack(alignment: .leading, spacing: QiyeSpacing.sectionInnerGap) {
            editorialPulseHeader

            if !pending.isCommitting && !pending.changes.isEmpty {
                oneTapPublishHero
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .animation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion), value: bannerKey)
    }

    private var editorialPulseHeader: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))

        return layout {
            Button {
                Haptics.light()
                showStudio()
            } label: {
                ViewThatFits(in: .horizontal) {
                    pulseMetadataRow(includeLatency: true)
                    pulseMetadataRow(includeLatency: false)
                }
                .frame(minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(pulseAccessibilityLabel)

            if !typeSize.isAccessibilitySize {
                Spacer(minLength: 6)
            }

            Button {
                Haptics.light()
                showStudio()
            } label: {
                pulseStatusCapsule
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressPlateStyle(pressedScale: 0.96, compressesShadow: false))
            .accessibilityLabel(pulseStatusAccessibilityLabel)
            .accessibilityIdentifier("home-studio-button")
        }
        .padding(.horizontal, 2)
    }

    private func pulseMetadataRow(includeLatency: Bool) -> some View {
        HStack(spacing: 6) {
            Text(Date.now, format: .dateTime.month().day().weekday(.wide))
                .foregroundStyle(.secondary)

            Text("·")
                .foregroundStyle(.tertiary)

            HStack(spacing: 5) {
                pulseDot
                Text(pulseHostText)
                    .foregroundStyle(.primary.opacity(0.86))
                if includeLatency, let latency = pulseLatencyText {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(latency)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        }
        .font(.footnote.weight(.medium))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var pulseDot: some View {
        if let health = dashboard.website.value {
            let dotColor = health.isReachable ? DashboardStyle.liveOnlineDot(colorScheme) : Color.orange
            ZStack {
                Circle()
                    .fill(dotColor.opacity(0.14))
                    .frame(width: 13, height: 13)
                Circle()
                    .fill(dotColor.opacity(0.28))
                    .frame(width: 9, height: 9)
                Circle()
                    .fill(dotColor)
                    .frame(width: 5.5, height: 5.5)
            }
            .accessibilityHidden(true)
        } else {
            Circle()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 5.5, height: 5.5)
                .accessibilityHidden(true)
        }
    }

    private var pulseHostText: String {
        if let health = dashboard.website.value, !health.isReachable {
            return "站点异常"
        }
        return DashboardService.websiteURL.host ?? "mmddskq.top"
    }

    private var pulseLatencyText: String? {
        guard let health = dashboard.website.value, health.isReachable else { return nil }
        return "\(Int(health.duration * 1_000)) ms"
    }

    private var pulseAccessibilityLabel: String {
        if let health = dashboard.website.value {
            return health.isReachable
                ? "站点在线，响应 \(Int(health.duration * 1_000)) 毫秒，轻点查看发布工作台"
                : "站点响应异常，轻点查看发布工作台"
        }
        return "查看站点与发布工作台"
    }

    private var isWorking: Bool {
        pending.isCommitting || (syncProgress.map { !$0.isSilentCheck && !$0.isFinished } ?? false)
    }

    private var pulseStatusAccessibilityLabel: String {
        if pending.isCommitting {
            return "正在推送改动，查看发布工作台"
        }
        if !pending.changes.isEmpty {
            return "\(pending.changes.count) 项待推送，打开发布工作台"
        }
        if syncError != nil { return "同步未完成，打开发布工作台" }
        if isWorking { return "正在同步，打开发布工作台" }
        return "内容已同步，打开发布工作台"
    }

    @ViewBuilder
    private var pulseStatusCapsule: some View {
        if !pending.changes.isEmpty && !pending.isCommitting {
            HStack(spacing: 4) {
                Text("\(pending.changes.count) 项待推")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(onAccent)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(onAccent.opacity(0.75))
            }
            .padding(.horizontal, 10.5)
            .padding(.vertical, 5.5)
            .background(accent, in: Capsule())
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.10), radius: 6, y: 2)
        } else {
            HStack(spacing: 4) {
                Text(syncError != nil ? "同步未完成" : isWorking ? "发布工作台" : "已同步")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10.5)
            .padding(.vertical, 5.5)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.095 : 0.05),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.055),
                        lineWidth: QiyeStroke.hairline
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    private var oneTapPublishHero: some View {
        HStack(spacing: QiyeSpacing.md) {
            Button(action: showStudio) {
                HStack(spacing: 11) {
                    Text("\(pending.changes.count)")
                        .font(.footnote.weight(.bold).monospacedDigit())
                        .foregroundStyle(onAccent)
                        .frame(width: 30, height: 30)
                        .background(accent, in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(pending.changes.count) 项改动待推送")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(pendingPreviewSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSignedIn {
                Button {
                    Haptics.medium()
                    Task { await pushPendingChanges() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                        Text("一键推送")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 13.5)
                    .padding(.vertical, 8.5)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(PressPlateStyle(pressedScale: 0.96, compressesShadow: false))
                .disabled(pending.isCommitting)
                .accessibilityIdentifier("home-one-tap-push")
            } else {
                Button(action: showAccount) {
                    Text("去登录")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06),
                            in: Capsule()
                        )
                }
                .buttonStyle(PressPlateStyle(pressedScale: 0.96, compressesShadow: false))
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .materialBackdrop(level: .elevated, radius: QiyeRadius.card)
    }

    private var pendingPreviewSummary: String {
        let labels = pending.changes.prefix(2).map(\.kind.label)
        let suffix = pending.changes.count > 2 ? " 等" : ""
        return labels.joined(separator: " · ") + suffix
    }

    // MARK: - 2. Content Resolvers & Featured Essay Section

    private var latestBlog: BlogPost? {
        let managed = library.blogs(in: .published)
        if !managed.isEmpty { return managed.first }
        let visible = library.visibleBlogs()
        if !visible.isEmpty { return visible.first }
        if library.blogs(in: .deleted).isEmpty {
            return blog.posts.first
        }
        return nil
    }

    private var latestTalk: TalkPost? {
        library.visibleTalks()
            .filter { !$0.description.isEmpty || !$0.images.isEmpty }
            .sorted { $0.date > $1.date }
            .first
    }

    private var allVisiblePhotos: [WebsitePhoto] {
        let published = library.photos(in: .published)
        if !published.isEmpty { return published }
        let unpublished = library.photos(in: .unpublished)
        if !unpublished.isEmpty { return unpublished }
        if library.photos(in: .deleted).isEmpty {
            return photos.photos
        }
        return []
    }

    private func featuredEssaySection(_ post: BlogPost) -> some View {
        NavigationLink {
            BlogDetailScreen(
                post: post,
                library: library,
                canPublish: isSignedIn,
                existingCategories: Array(Set(library.visibleBlogs().compactMap(\.category))).sorted(),
                existingTags: BlogPost.normalizeTags(library.visibleBlogs().flatMap(\.tags)).sorted(),
                defaultAuthor: authorName
            )
        } label: {
            RexBackdropFeatureHeroCard(
                post: post,
                excerpt: essayExcerpt(for: post)
            )
        }
        .buttonStyle(PressPlateStyle(pressedScale: 0.982))
        .accessibilityIdentifier("home-latest-blog")
    }

    private func essayExcerpt(for post: BlogPost) -> String {
        let trimmedDescription = post.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDescription.isEmpty { return trimmedDescription }
        let lines = post.body
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("![") && !$0.hasPrefix("```") && !$0.hasPrefix(">") }
        return lines.first ?? ""
    }

    // MARK: - Actions & Global Toast Feedback

    private func refreshDashboardIfNeeded() async {
        if dashboard.lastRefreshedAt == nil && !dashboard.isRefreshing {
            await dashboard.refresh()
        }
    }

    private func pushPendingChanges() async {
        do {
            let sha = try await pending.commitAll(repository: repository)
            Haptics.success()
            presentToast(
                title: "已推送到 GitHub",
                message: "提交 \(String(sha.prefix(7)))，GitHub Pages 部署完成后生效。",
                kind: .success
            )
            await dashboard.refresh()
        } catch {
            Haptics.error()
            presentToast(
                title: "推送未完成",
                message: error.localizedDescription,
                kind: .failure,
                duration: 4.5,
                action: ToastAction(title: "查看", handler: showStudio)
            )
        }
    }

    private func importSelectedPhotos(_ items: [PhotosPickerItem]) async {
        let result = await photos.importPhotos(items)
        pickedPhotos = []
        var failures: [String] = []
        for draft in photos.drafts {
            do {
                try await library.importPhoto(draft: draft, url: photos.fileURL(for: draft))
                _ = await photos.removeDraft(id: draft.id)
            } catch {
                failures.append("\(draft.title)：\(error.localizedDescription)")
            }
        }
        if failures.isEmpty {
            Haptics.success()
            presentToast(
                title: result.message,
                message: result.importedCount > 0 ? "已保存至本地相册，可随时推送至网站。" : nil,
                kind: result.importedCount > 0 ? .success : .information,
                action: result.importedCount > 0 ? ToastAction(title: "去推送", handler: showStudio) : nil
            )
        } else {
            Haptics.error()
            presentToast(
                title: "部分照片导入失败",
                message: failures.joined(separator: "；"),
                kind: .warning,
                duration: 4.5
            )
        }
        if result.importedCount > 0 {
            open(.photos)
        }
    }

    private func presentToast(
        title: String,
        message: String? = nil,
        kind: ToastKind = .neutral,
        duration: TimeInterval = 3.8,
        action: ToastAction? = nil
    ) {
        toastStore?.show(
            title: title,
            message: message,
            kind: kind,
            duration: duration,
            action: action
        )
    }
}

extension View {
    func plannerSurface(tint: Color = .clear, radius: CGFloat = 19) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(tint, in: shape)
            .collectionSurface(radius: radius)
            .contentShape(shape)
    }
}
