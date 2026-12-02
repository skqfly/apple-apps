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
    let open: (SiteSection) -> Void
    let showAccount: () -> Void
    let showStudio: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var newEntry: DirectoryKind?
    @State private var showingBlogComposer = false
    @State private var showingComposer = false
    @State private var showingPhotoPicker = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var feedbackMessage: String?
    @State private var showsFeedback = false
    #if DEBUG
    @State private var screenshotDestination: DirectoryKind?
    #endif

    private var accent: Color { Color.adaptiveAccent(colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                kickerRow

                studioCard

                heatmapSection

                quickActionsGrid

                if latestBlog != nil || latestTalk != nil {
                    latestDynamicCard
                }
            }
            .padding(.horizontal, AppPageLayout.horizontalInset)
            .padding(.top, 4)
            .padding(.bottom, 28)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appPageBackground()
        .appLargeNavigationTitle("栖页")
        .toolbar { headerToolbar }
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
            async let loadBlog: Void = blog.loadIfNeeded()
            async let loadTalks: Void = talks.loadIfNeeded()
            async let loadDashboard: Void = refreshDashboardIfNeeded()
            _ = await (loadBlog, loadTalks, loadDashboard)
            library.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
            library.syncTalks(talks.posts, authoritative: talks.hasRemoteSnapshot)
            if offlineWebsite == nil { await directory.refresh() }
        }
        .refreshable {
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

    // MARK: - Official iOS 26 / 27 Navigation Bar Chrome

    @ToolbarContentBuilder
    private var headerToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: showAccount) {
                ProfileAvatar(isSignedIn: isSignedIn, avatarURL: avatarURL)
            }
            .accessibilityLabel("个人中心")
            .accessibilityIdentifier("home-account-button")
        }

        // Grouped inside a single ToolbarItemGroup so iOS 26 / 27 natively renders
        // Apple's unified dual-icon Liquid Glass capsule with zero nested rings.
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(action: showStudio) {
                ToolbarActionIcon(
                    pending.changes.isEmpty ? "发布工作台" : "发布工作台，\(pending.changes.count) 项待推送",
                    systemImage: pending.changes.isEmpty ? "tray.and.arrow.up" : "tray.and.arrow.up.fill"
                )
            }
            .accessibilityIdentifier("home-studio-button")

            Menu {
                Button("写文章", systemImage: "doc.badge.plus") {
                    showingBlogComposer = true
                }
                Button("写说说", systemImage: "plus.bubble") {
                    showingComposer = true
                }
                Button("传照片", systemImage: "photo.badge.plus") {
                    showingPhotoPicker = true
                }
                Divider()
                if isSignedIn {
                    Button("添加项目", systemImage: DirectoryKind.projects.symbol) { newEntry = .projects }
                    Button("添加友链", systemImage: DirectoryKind.friends.symbol) { newEntry = .friends }
                } else {
                    Button("登录 GitHub 管理项目与友链", systemImage: "person.crop.circle", action: showAccount)
                }
            } label: {
                ToolbarActionIcon("新建", systemImage: "plus")
            }
            .accessibilityIdentifier("home-create-menu")
        }
    }

    // MARK: - Kicker Row

    private var kickerRow: some View {
        HStack(spacing: 6) {
            Text(Date.now, format: .dateTime.month().day().weekday(.wide))
            Text("·")
            Text("创作者工作台")
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 2)
    }

    // MARK: - Studio & One-Tap Push Card

    private var studioCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Button(action: showStudio) {
                    HStack(spacing: 11) {
                        Image(systemName: "globe")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(accent)
                            .frame(width: 36, height: 36)
                            .background(accent.opacity(colorScheme == .dark ? 0.12 : 0.06),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("栖野 · mmddskq.top")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)

                            siteStatusSubtitle
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开站点与发布工作台")

                Link(destination: DashboardService.websiteURL) {
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .background(Color.primary.opacity(0.05), in: Circle())
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityLabel("在浏览器访问 mmddskq.top")
            }

            Divider()

            if pending.changes.isEmpty {
                Button(action: showStudio) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(accent)
                            .accessibilityHidden(true)
                        Text("本地与线上内容已同步")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        HStack(spacing: 3) {
                            Text("部署详情")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                pendingSyncBanner
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
    }

    @ViewBuilder
    private var siteStatusSubtitle: some View {
        HStack(spacing: 6) {
            if let health = dashboard.website.value {
                Circle()
                    .fill(health.isReachable ? Color(red: 0.18, green: 0.72, blue: 0.48) : Color.orange)
                    .frame(width: 6.5, height: 6.5)
                    .accessibilityHidden(true)
                Text(health.isReachable ? "站点在线 \(Int(health.duration * 1_000)) ms" : "站点响应异常")
                    .monospacedDigit()
                if let pages = dashboard.pages.value {
                    Text("· Pages \(pages.statusLabel)")
                }
            } else if dashboard.website.isLoading {
                ProgressView().controlSize(.mini)
                Text("正在检测站点连通性…")
            } else {
                Circle()
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 6.5, height: 6.5)
                    .accessibilityHidden(true)
                Text("下拉检测站点与部署状态")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private var pendingSyncBanner: some View {
        if let progress = pending.publishProgress, pending.isCommitting {
            PublishProgressBanner(progress: progress)
        } else {
            HStack(spacing: 10) {
                Button(action: showStudio) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(pending.changes.count) 项本地改动待同步")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(pendingPreviewSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isSignedIn {
                    Button {
                        Haptics.medium()
                        Task { await pushPendingChanges() }
                    } label: {
                        Text("一键推送")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                    }
                    .nativeFilterCapsuleStyle(isSelected: true)
                    .disabled(pending.isCommitting)
                    .accessibilityIdentifier("home-one-tap-push")
                } else {
                    Button("去登录", action: showAccount)
                        .font(.caption.weight(.semibold))
                        .nativeFilterCapsuleStyle(isSelected: false)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                accent.opacity(colorScheme == .dark ? 0.10 : 0.05),
                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(accent.opacity(colorScheme == .dark ? 0.18 : 0.12), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var pendingPreviewSummary: String {
        let labels = pending.changes.prefix(2).map(\.kind.label)
        let suffix = pending.changes.count > 2 ? " 等" : ""
        return labels.joined(separator: " · ") + suffix
    }

    // MARK: - Contribution Heatmap Section

    @ViewBuilder
    private var heatmapSection: some View {
        if let calendar = dashboard.contributions.value {
            ContributionCalendarView(
                calendar: calendar,
                isLoading: dashboard.contributions.isLoading,
                compact: true
            )
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("GitHub 连续活跃")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if dashboard.contributions.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("重试") {
                            Task { await dashboard.refresh() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                    }
                }
                Text(dashboard.contributions.error ?? "正在读取 skqfly 的贡献热力图…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .collectionSurface(radius: 20)
        }
    }

    // MARK: - 4-Column Quick Actions Grid

    private var quickActionsGrid: some View {
        let columnCount = typeSize.isAccessibilitySize ? 2 : 4
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: columnCount),
            spacing: 9
        ) {
            Button {
                Haptics.light()
                showingComposer = true
            } label: {
                quickActionTile(title: "写说说", symbol: "text.bubble")
            }
            .accessibilityIdentifier("home-quick-talk")

            Button {
                Haptics.light()
                showingPhotoPicker = true
            } label: {
                quickActionTile(title: "传照片", symbol: "photo.on.rectangle")
            }
            .accessibilityIdentifier("home-quick-photo")

            NavigationLink {
                SiteDirectoryScreen(store: directory, kind: .projects, canEdit: isSignedIn)
            } label: {
                quickActionTile(title: "项目 · \(directory.projects.count)", symbol: DirectoryKind.projects.symbol)
            }
            .accessibilityIdentifier("collection-projects")

            NavigationLink {
                SiteDirectoryScreen(store: directory, kind: .friends, canEdit: isSignedIn)
            } label: {
                quickActionTile(title: "友链 · \(directory.friends.count)", symbol: DirectoryKind.friends.symbol)
            }
            .accessibilityIdentifier("collection-friends")
        }
        .buttonStyle(CollectionPressStyle())
    }

    private func quickActionTile(title: String, symbol: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 72)
        .collectionSurface(radius: 17)
        .contentShape(.rect(cornerRadius: 17))
    }

    // MARK: - Dual Latest Dynamic Card

    private var latestBlog: BlogPost? {
        let managed = library.blogs(in: .published)
        if !managed.isEmpty { return managed.first }
        if library.visibleBlogs().isEmpty && library.blogs(in: .deleted).isEmpty {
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

    private var latestDynamicCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let latest = latestBlog {
                NavigationLink {
                    BlogDetailScreen(
                        post: latest,
                        library: library,
                        canPublish: isSignedIn,
                        existingCategories: Array(Set(library.visibleBlogs().compactMap(\.category))).sorted(),
                        existingTags: BlogPost.normalizeTags(library.visibleBlogs().flatMap(\.tags)).sorted(),
                        defaultAuthor: authorName
                    )
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text("最新博客")
                                if let category = latest.category, !category.isEmpty {
                                    Text("· \(category)")
                                }
                                Text("· \(latest.estimatedReadingMinutes) 分钟")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)

                            Text(latest.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityIdentifier("home-latest-blog")
            }

            if latestBlog != nil && latestTalk != nil {
                Divider().padding(.horizontal, 15)
            }

            if let talk = latestTalk {
                Button { open(.talks) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text("最近说说")
                                Text("·")
                                Text(talk.date, format: .dateTime.month().day())
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                            Text(talk.description.isEmpty ? "分享了 \(talk.images.count) 张图片" : talk.description)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 6)
                        if let thumbURL = talk.images.first?.url {
                            talkMiniThumbnail(url: thumbURL)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityLabel("最近说说：\(talk.description)")
                .accessibilityIdentifier("home-latest-talk")
            }
        }
        .collectionSurface(radius: 20)
    }

    private func talkMiniThumbnail(url: URL) -> some View {
        Group {
            if url.isFileURL {
                LocalPhotoImage(url: url)
            } else if let local = offlineWebsite?.imageURL(for: url) {
                LocalPhotoImage(url: local)
            } else {
                AsyncImage(url: url) { phase in
                    if let loaded = phase.image {
                        loaded.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.12)
                    }
                }
            }
        }
        .frame(width: 34, height: 34)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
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
            presentFeedback("已推送到 GitHub（提交 \(String(sha.prefix(7)))），网站部署完成后即可见。")
            await blog.refresh()
            library.syncBlogs(blog.posts, authoritative: blog.hasRemoteSnapshot)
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
