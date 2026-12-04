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
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var newEntry: DirectoryKind?
    @State private var showingBlogComposer = false
    @State private var showingComposer = false
    @State private var showingPhotoPicker = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var feedbackMessage: String?
    @State private var showsFeedback = false
    @State private var showsCreateMenu = false
    @State private var showsDirectorySubmenu = false
    #if DEBUG
    @State private var screenshotDestination: DirectoryKind?
    #endif

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerPulseSection
                    .motionStaggeredEntrance(index: 0)

                if let syncProgress {
                    RepoSyncProgressCard(
                        progress: syncProgress,
                        errorMessage: syncError,
                        onRetry: retrySync
                    )
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
                }

                if hasEditorialSpotlight {
                    editorialSpotlightSection
                }

                quickCreateBar
                    .motionStaggeredEntrance(index: 4)

                siteDirectorySection
                    .motionStaggeredEntrance(index: 5)
            }
            .padding(.horizontal, AppPageLayout.horizontalInset)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appPageBackground()
        .appLargeNavigationTitle("栖页")
        .toolbar { headerToolbar }
        .overlay {
            MotionAnchoredMenuOverlay(
                isPresented: $showsCreateMenu,
                origin: .topTrailing,
                topInset: 6,
                horizontalInset: 16,
                width: 224
            ) {
                MotionMenuSectionHeader(title: "新建内容")
                MotionMenuRowButton(title: "写文章", systemImage: "doc.badge.plus") {
                    showsCreateMenu = false
                    showsDirectorySubmenu = false
                    showingBlogComposer = true
                }
                MotionMenuRowButton(title: "写说说", systemImage: "plus.bubble") {
                    showsCreateMenu = false
                    showsDirectorySubmenu = false
                    showingComposer = true
                }
                MotionMenuRowButton(title: "传照片", systemImage: "photo.badge.plus") {
                    showsCreateMenu = false
                    showsDirectorySubmenu = false
                    showingPhotoPicker = true
                }
                Divider().padding(.vertical, 3)
                if isSignedIn {
                    MotionMenuRowButton(
                        title: "站点目录",
                        systemImage: "square.grid.2x2",
                        trailingChevron: true,
                        chevronExpanded: showsDirectorySubmenu
                    ) {
                        Haptics.selection()
                        showsDirectorySubmenu.toggle()
                    }
                    MotionSubmenuReveal(isExpanded: showsDirectorySubmenu, opensToLeft: true) {
                        VStack(alignment: .leading, spacing: 2) {
                            MotionMenuRowButton(title: "添加项目", systemImage: DirectoryKind.projects.symbol) {
                                showsCreateMenu = false
                                showsDirectorySubmenu = false
                                newEntry = .projects
                            }
                            MotionMenuRowButton(title: "添加友链", systemImage: DirectoryKind.friends.symbol) {
                                showsCreateMenu = false
                                showsDirectorySubmenu = false
                                newEntry = .friends
                            }
                        }
                        .padding(.leading, 12)
                    }
                } else {
                    MotionMenuRowButton(title: "登录 GitHub 管理目录", systemImage: "person.crop.circle") {
                        showsCreateMenu = false
                        showAccount()
                    }
                }
            }
        }
        .onChange(of: showsCreateMenu) { _, open in
            if !open { showsDirectorySubmenu = false }
        }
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
                presentFeedback(
                    state == .published
                        ? "已保存文章并加入待推送队列，可在首页一键推送。"
                        : "已保存为未发表草稿，可在博客页「未发表」继续编辑。"
                )
            }
        }
        .sheet(isPresented: $showingComposer) {
            TalkEditorSheet(
                post: nil,
                library: library,
                existingTags: BlogPost.normalizeTags(library.visibleTalks().flatMap(\.tags)).sorted()
            ) {
                presentFeedback("已保存说说，可在首页一键推送或前往说说页查看。")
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
        .alert("操作提示", isPresented: $showsFeedback) {
            Button("好", role: .cancel) { }
        } message: {
            Text(feedbackMessage ?? "")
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
        ToolbarItem(placement: .topBarLeading) {
            Button(action: showAccount) {
                ProfileAvatar(isSignedIn: isSignedIn, avatarURL: avatarURL)
            }
            .accessibilityLabel("个人中心")
            .accessibilityIdentifier("home-account-button")
        }

        // Plan 1: Single symmetrical circular `+` when synced; add clean publish shortcut only when pending.
        if pending.changes.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                createMenu
            }
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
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

                createMenu
            }
        }
    }

    private var createMenu: some View {
        Button {
            Haptics.light()
            showsCreateMenu.toggle()
        } label: {
            ToolbarActionIcon("新建", systemImage: "plus")
        }
        .accessibilityLabel("新建")
        .accessibilityIdentifier("home-create-menu")
    }

    // MARK: - 1. Whisper-Quiet Live Header & Conditional Publish Hero

    private var headerPulseSection: some View {
        let bannerKey = pending.isCommitting ? "committing" : (pending.changes.isEmpty ? "idle" : "pending-\(pending.changes.count)")
        return VStack(alignment: .leading, spacing: 12) {
            editorialPulseHeader

            if let progress = pending.publishProgress, pending.isCommitting {
                PublishProgressBanner(progress: progress)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            } else if !pending.changes.isEmpty {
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
            .buttonStyle(CollectionPressStyle())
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
                    .foregroundStyle(.primary.opacity(0.82))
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
                    .fill(dotColor.opacity(0.22))
                    .frame(width: 10, height: 10)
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

    private var pulseStatusAccessibilityLabel: String {
        if pending.isCommitting {
            return "正在推送改动，查看发布工作台"
        }
        if !pending.changes.isEmpty {
            return "\(pending.changes.count) 项待推送，打开发布工作台"
        }
        return "内容已同步，打开发布工作台"
    }

    @ViewBuilder
    private var pulseStatusCapsule: some View {
        if pending.isCommitting {
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                    .tint(onAccent)
                Text("推送中")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(onAccent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent, in: Capsule())
        } else if !pending.changes.isEmpty {
            HStack(spacing: 4) {
                Text("\(pending.changes.count) 项待推")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(onAccent)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(onAccent.opacity(0.75))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent, in: Capsule())
        } else {
            HStack(spacing: 3.5) {
                Text("已同步")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.048),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055),
                        lineWidth: 0.5
                    )
                    .allowsHitTesting(false)
            }
        }
    }

    private var oneTapPublishHero: some View {
        HStack(spacing: 12) {
            Button(action: showStudio) {
                HStack(spacing: 11) {
                    Text("\(pending.changes.count)")
                        .font(.footnote.weight(.bold).monospacedDigit())
                        .foregroundStyle(onAccent)
                        .frame(width: 28, height: 28)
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
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8.5)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(CollectionPressStyle())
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
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                            in: Capsule()
                        )
                }
                .buttonStyle(CollectionPressStyle())
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
    }

    private var pendingPreviewSummary: String {
        let labels = pending.changes.prefix(2).map(\.kind.label)
        let suffix = pending.changes.count > 2 ? " 等" : ""
        return labels.joined(separator: " · ") + suffix
    }

    // MARK: - 2. Content-First Editorial Spotlight ("最近创作")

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

    private var recentPhotos: [WebsitePhoto] {
        Array(allVisiblePhotos.prefix(4))
    }

    private var hasEditorialSpotlight: Bool {
        latestBlog != nil || latestTalk != nil || !recentPhotos.isEmpty
    }

    private var editorialSpotlightSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionEyebrow("最近创作")

            if let latest = latestBlog {
                featuredEssayCard(latest)
                    .motionStaggeredEntrance(index: 1)
            }

            if let talk = latestTalk {
                latestTalkCard(talk)
                    .motionStaggeredEntrance(index: 2)
            }

            if !recentPhotos.isEmpty {
                photoFilmstripCard
                    .motionStaggeredEntrance(index: 3)
            }
        }
    }

    private func featuredEssayCard(_ post: BlogPost) -> some View {
        let excerpt = essayExcerpt(for: post)
        return NavigationLink {
            BlogDetailScreen(
                post: post,
                library: library,
                canPublish: isSignedIn,
                existingCategories: Array(Set(library.visibleBlogs().compactMap(\.category))).sorted(),
                existingTags: BlogPost.normalizeTags(library.visibleBlogs().flatMap(\.tags)).sorted(),
                defaultAuthor: authorName
            )
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                essayEyebrow(post)

                VStack(alignment: .leading, spacing: 7) {
                    Text(post.title)
                        .font(.title3.weight(.bold))
                        .tracking(-0.35)
                        .lineSpacing(3)
                        .foregroundStyle(.primary)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)

                    if !excerpt.isEmpty {
                        Text(excerpt)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3.5)
                            .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                            .multilineTextAlignment(.leading)
                    }
                }

                if post.hasCustomCover, let coverURL = post.imageURL {
                    essayCoverBanner(url: coverURL)
                }

                VStack(spacing: 10) {
                    Rectangle()
                        .fill(DashboardStyle.outline(colorScheme))
                        .frame(height: 0.5)

                    HStack(spacing: 6) {
                        Text("阅读文章")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.primary.opacity(0.76))
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.top, 2)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .collectionSurface(radius: 22)
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityIdentifier("home-latest-blog")
    }

    private func essayEyebrow(_ post: BlogPost) -> some View {
        HStack(spacing: 7) {
            if let category = post.category, !category.isEmpty {
                Text(category)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055),
                        in: Capsule()
                    )
            }

            HStack(spacing: 5) {
                if post.date != .distantPast {
                    Text(post.date, format: .dateTime.year().month().day())
                    Text("·")
                        .foregroundStyle(.tertiary)
                }
                Text("约 \(post.estimatedReadingMinutes) 分钟")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func essayCoverBanner(url: URL) -> some View {
        let resolved = url.isFileURL ? url : (localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) ?? url)
        return Color.clear
            .frame(height: 146)
            .overlay {
                GeometryReader { geo in
                    Group {
                        if resolved.pathExtension.lowercased() == "svg" {
                            DirectorySVG(url: resolved) { Color.secondary.opacity(0.08) }
                        } else if resolved.isFileURL {
                            LocalPhotoImage(url: resolved, maximumPixelSize: 900)
                        } else {
                            RemotePhotoImage(url: resolved, contentMode: .fill, allowsRetry: false, maximumPixelSize: 900)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(DashboardStyle.outline(colorScheme), lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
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

    private func latestTalkCard(_ talk: TalkPost) -> some View {
        let bodyText = talk.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayQuote = bodyText.isEmpty ? "分享了 \(talk.images.count) 张图片" : bodyText

        return Button {
            Haptics.light()
            open(.talks)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text("最近说说")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(talk.date, format: .dateTime.month().day())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if let firstTag = talk.tags.first {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text("#\(firstTag)")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }

                    Text(displayQuote)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineSpacing(3)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let thumbURL = talk.images.first?.url {
                    talkMomentThumbnail(url: thumbURL, totalCount: talk.images.count)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .collectionSurface(radius: 20)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityLabel("最近说说：\(displayQuote)")
        .accessibilityIdentifier("home-latest-talk")
    }

    private func talkMomentThumbnail(url: URL, totalCount: Int) -> some View {
        let side: CGFloat = 58
        return Group {
            if url.isFileURL {
                LocalPhotoImage(url: url, maximumPixelSize: 300)
            } else if let local = localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) {
                LocalPhotoImage(url: local, maximumPixelSize: 300)
            } else {
                RemotePhotoImage(url: url, contentMode: .fill, allowsRetry: false, maximumPixelSize: 300)
            }
        }
        .frame(width: side, height: side)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if totalCount > 1 {
                Text("+\(totalCount - 1)")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.62), in: Capsule())
                    .padding(4)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(DashboardStyle.outline(colorScheme), lineWidth: 0.6)
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }

    private var photoFilmstripCard: some View {
        Button {
            Haptics.light()
            open(.photos)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Text("相册近影")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    HStack(spacing: 3) {
                        Text("\(allVisiblePhotos.count) 张")
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                }

                HStack(spacing: 2) {
                    ForEach(recentPhotos) { photo in
                        homePhotoTile(photo)
                    }
                }
                .frame(height: recentPhotos.count >= 4 ? nil : 86)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(DashboardStyle.outline(colorScheme), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .collectionSurface(radius: 20)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityLabel("相册近影，共 \(allVisiblePhotos.count) 张照片，轻点打开图片墙")
        .accessibilityIdentifier("home-photo-strip")
    }

    private func homePhotoTile(_ photo: WebsitePhoto) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    homePhotoImage(photo)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                .allowsHitTesting(false)
            }
            .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func homePhotoImage(_ photo: WebsitePhoto) -> some View {
        if let local = library.localPreviewURL(for: photo.id) {
            LocalPhotoImage(url: local)
        } else if photo.preview.isFileURL {
            LocalPhotoImage(url: photo.preview)
        } else {
            RemotePhotoImage(
                url: photo.preview,
                allowsRetry: false,
                bundledPreviewID: photos.bundledPreviewID(for: photo),
                prefersBundledPreview: true
            )
        }
    }

    // MARK: - 3. Tactile Quick Create Strip

    private var quickCreateBar: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))

        return layout {
            Button {
                Haptics.light()
                showingBlogComposer = true
            } label: {
                quickCreatePill(title: "写文章", symbol: "square.and.pencil")
            }
            .accessibilityIdentifier("home-quick-blog")

            Button {
                Haptics.light()
                showingComposer = true
            } label: {
                quickCreatePill(title: "写说说", symbol: "text.bubble")
            }
            .accessibilityIdentifier("home-quick-talk")

            Button {
                Haptics.light()
                showingPhotoPicker = true
            } label: {
                quickCreatePill(title: "传照片", symbol: "photo.badge.plus")
            }
            .accessibilityIdentifier("home-quick-photo")
        }
        .buttonStyle(CollectionPressStyle())
    }

    private func quickCreatePill(title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.88)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 48)
        .collectionSurface(radius: 16)
        .contentShape(.rect(cornerRadius: 16))
    }

    // MARK: - 4. Calm Native Inset-Grouped "站点目录" Section

    private var siteDirectorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionEyebrow("站点目录")

            VStack(alignment: .leading, spacing: 0) {
                NavigationLink {
                    SiteDirectoryScreen(store: directory, kind: .projects, canEdit: isSignedIn)
                } label: {
                    directoryRow(
                        title: DirectoryKind.projects.title,
                        subtitle: directorySubtitle(for: directory.projects, fallback: "展示与维护开源项目"),
                        symbol: DirectoryKind.projects.symbol,
                        count: directory.projects.count
                    )
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityIdentifier("collection-projects")

                Divider()
                    .padding(.leading, 62)

                NavigationLink {
                    SiteDirectoryScreen(store: directory, kind: .friends, canEdit: isSignedIn)
                } label: {
                    directoryRow(
                        title: DirectoryKind.friends.title,
                        subtitle: directorySubtitle(for: directory.friends, fallback: "收藏友情链接与常访站点"),
                        symbol: DirectoryKind.friends.symbol,
                        count: directory.friends.count
                    )
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityIdentifier("collection-friends")
            }
            .collectionSurface(radius: 20)
        }
    }

    private func directoryRow(title: String, subtitle: String, symbol: String, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 34, height: 34)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.048),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Text("\(count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private func directorySubtitle(for entries: [SiteDirectoryEntry], fallback: String) -> String {
        let names = entries.prefix(2).map(\.title).filter { !$0.isEmpty }
        guard !names.isEmpty else { return fallback }
        let joined = names.joined(separator: " · ")
        return entries.count > 2 ? "\(joined) 等" : joined
    }

    private func sectionEyebrow(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Actions

    private func refreshDashboardIfNeeded() async {
        if dashboard.lastRefreshedAt == nil && !dashboard.isRefreshing {
            await dashboard.refresh()
        }
    }

    private func pushPendingChanges() async {
        do {
            let sha = try await pending.commitAll(repository: repository)
            Haptics.success()
            presentFeedback("已保存本地并推送到 GitHub（提交 \(String(sha.prefix(7)))），网站部署完成后即可见。")
            await dashboard.refresh()
        } catch {
            Haptics.error()
            presentFeedback(error.localizedDescription)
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
        let summary = ([result.message] + failures).joined(separator: "\n")
        presentFeedback(summary)
        if result.importedCount > 0 {
            open(.photos)
        }
    }

    private func presentFeedback(_ text: String) {
        feedbackMessage = text
        showsFeedback = true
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
