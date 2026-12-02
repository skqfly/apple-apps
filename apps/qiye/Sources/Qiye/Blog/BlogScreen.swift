import SwiftUI

@MainActor
struct BlogScreen: View {
    let store: BlogStore
    let pending: PendingChangesStore
    let library: ContentLibraryStore
    let canPublish: Bool
    var defaultAuthor: String = "skqfly"

    @State private var statusFilter: ContentStatusFilter?
    @State private var category: String?
    @State private var selectedTag: String?
    @State private var newestFirst = true
    @State private var selectedPost: BlogPost?
    @State private var showingComposer = false
    @State private var editingPost: BlogPost?
    @State private var deletingPost: BlogPost?
    @State private var notice: String?
    @Namespace private var articleTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    #if DEBUG
    @State private var screenshotPost: BlogPost?
    @State private var showsScreenshotArticle = false
    @State private var openedScreenshotArticle = false
    #endif

    private var allVisiblePosts: [BlogPost] {
        let managed = library.visibleBlogs()
        if managed.isEmpty && library.blogs(in: .deleted).isEmpty && !store.posts.isEmpty {
            return store.posts
        }
        return managed
    }

    private var categories: [String] {
        Array(Set(allVisiblePosts.compactMap(\.category).filter { !$0.isEmpty })).sorted()
    }

    private var allTags: [String] {
        BlogPost.normalizeTags(allVisiblePosts.flatMap(\.tags)).sorted()
    }

    private var searchTerm: String {
        store.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var posts: [BlogPost] {
        let base: [BlogPost]
        if let statusFilter {
            base = library.blogs(in: statusFilter)
        } else {
            base = allVisiblePosts
        }
        let search = searchTerm
        let filtered = base.filter { post in
            let matchesCategory = category == nil || post.category == category
            guard matchesCategory else { return false }
            if let selectedTag {
                guard post.tags.contains(where: { $0.caseInsensitiveCompare(selectedTag) == .orderedSame }) else {
                    return false
                }
            }
            guard !search.isEmpty else { return true }
            return post.title.localizedStandardContains(search)
                || post.description.localizedStandardContains(search)
                || (post.category?.localizedStandardContains(search) ?? false)
                || post.tags.contains(where: { $0.localizedStandardContains(search) })
                || post.body.localizedStandardContains(search)
        }
        return newestFirst ? filtered : Array(filtered.reversed())
    }

    var body: some View {
        List {
            filters
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if let progress = pending.publishProgress {
                PublishProgressBanner(progress: progress)
                    .listRowInsets(EdgeInsets(top: 4, leading: AppPageLayout.horizontalInset, bottom: 6, trailing: AppPageLayout.horizontalInset))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if let notice {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .liquidGlassCapsule(interactive: false)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 2, leading: AppPageLayout.horizontalInset, bottom: 6, trailing: AppPageLayout.horizontalInset))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if let error = store.error {
                ContentStatus(message: error) {
                    await store.refresh()
                    library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: AppPageLayout.horizontalInset, bottom: 6, trailing: AppPageLayout.horizontalInset))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if store.isLoading && allVisiblePosts.isEmpty {
                ProgressView("正在读取博客…")
                    .frame(maxWidth: .infinity)
                    .padding(40)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else if posts.isEmpty {
                emptyView
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(posts) { post in
                    articleRow(for: post)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
        .appPageBackground()
        .appLargeNavigationTitle("博客")
        .searchable(
            text: Binding(get: { store.query }, set: { store.query = $0 }),
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索文章标题、标签或正文"
        )
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("排序", selection: $newestFirst) {
                        Text("最新优先").tag(true)
                        Text("最早优先").tag(false)
                    }
                    if !allTags.isEmpty {
                        Section("按标签筛选") {
                            Button {
                                selectedTag = nil
                            } label: {
                                Label("全部标签", systemImage: selectedTag == nil ? "checkmark" : "number")
                            }
                            ForEach(allTags, id: \.self) { tag in
                                Button {
                                    selectedTag = (selectedTag == tag ? nil : tag)
                                } label: {
                                    Label("#\(tag)", systemImage: selectedTag == tag ? "checkmark" : "number")
                                }
                            }
                        }
                    }
                } label: {
                    ToolbarActionIcon("排序与标签筛选", systemImage: "arrow.up.arrow.down")
                }

                Button {
                    Haptics.light()
                    showingComposer = true
                } label: {
                    ToolbarActionIcon("新建文章", systemImage: "plus")
                }
                .accessibilityIdentifier("compose-blog")
                .disabled(pending.isCommitting)
            }
        }
        .navigationDestination(item: $selectedPost) { post in
            let detail = BlogDetailScreen(
                post: post,
                library: library,
                canPublish: canPublish,
                existingCategories: categories,
                existingTags: allTags,
                defaultAuthor: defaultAuthor
            )
            if reduceMotion {
                detail
            } else {
                detail.collectionZoomDestination(id: post.id, namespace: articleTransition)
            }
        }
        .sheet(isPresented: $showingComposer) {
            BlogEditorSheet(
                post: nil,
                library: library,
                existingCategories: categories,
                existingTags: allTags,
                defaultAuthor: defaultAuthor
            ) { _, state in
                showNotice(state == .published ? "已保存文章并加入发布队列，可在首页一键推送" : "已保存为未发表草稿")
            }
        }
        .sheet(item: $editingPost) { target in
            BlogEditorSheet(
                post: target,
                library: library,
                existingCategories: categories,
                existingTags: allTags,
                defaultAuthor: defaultAuthor
            ) { _, state in
                showNotice(state == .published ? "已更新文章并加入发布队列，可在首页一键推送" : "已保存修改到未发表草稿")
            }
        }
        .confirmationDialog(
            "移到回收站？",
            isPresented: Binding(get: { deletingPost != nil }, set: { if !$0 { deletingPost = nil } }),
            titleVisibility: .visible
        ) {
            Button("移到回收站", role: .destructive) {
                if let target = deletingPost {
                    changeState(target, to: .deleted)
                }
                deletingPost = nil
            }
            Button("取消", role: .cancel) { deletingPost = nil }
        } message: {
            Text("文章将移入个人中心的回收站；若已发表，推送后将从线上网站移除。")
        }
        .refreshable {
            await store.refresh()
            library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
        }
        .task {
            library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
            await store.loadIfNeeded()
            library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
        }
        .onChange(of: store.posts) { _, updated in
            library.syncBlogs(updated, authoritative: store.hasRemoteSnapshot)
        }
        .onChange(of: pending.committedRevision) {
            Task {
                await store.refresh()
                library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
            }
        }
        #if DEBUG
        .navigationDestination(isPresented: $showsScreenshotArticle) {
            if let screenshotPost {
                BlogDetailScreen(
                    post: screenshotPost,
                    library: library,
                    canPublish: canPublish,
                    existingCategories: categories,
                    existingTags: allTags,
                    defaultAuthor: defaultAuthor
                )
            }
        }
        .task(id: store.posts.first?.id) {
            guard ProcessInfo.processInfo.arguments.contains("--article"), !openedScreenshotArticle,
                  let post = allVisiblePosts.first(where: { !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return }
            openedScreenshotArticle = true
            screenshotPost = post
            showsScreenshotArticle = true
        }
        #endif
    }

    private func articleRow(for post: BlogPost) -> some View {
        let state = library.stateOfBlog(post.path)
        let pendingBadge = library.pendingBadge(forBlogPath: post.path)
        let isPublishing = pending.isInFlight(contentKey: "blog:" + post.path)
        let progressFraction = pending.publishProgress?.fraction ?? 0

        return Button {
            selectedPost = post
        } label: {
            ArticleCollectionCard(
                post: post,
                state: state,
                pendingBadge: pendingBadge,
                isPublishing: isPublishing,
                publishFraction: progressFraction,
                reservesMenuSlot: true
            )
            .collectionZoomSource(id: post.id, namespace: articleTransition)
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityIdentifier("article-\(post.id)")
        .overlay(alignment: .topTrailing) {
            if !isPublishing {
                articleActionMenu(for: post, state: state)
                    .padding(.top, 10)
                    .padding(.trailing, 10)
            }
        }
        .contextMenu {
            articleMenuItems(for: post, state: state)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                Haptics.light()
                editingPost = post
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(Color.appAccent)

            Button {
                changeState(post, to: state == .published ? .unpublished : .published)
            } label: {
                Label(
                    state == .published ? "下架" : "上架",
                    systemImage: state == .published ? "arrow.down.doc" : "paperplane"
                )
            }
            .tint(state == .published ? .orange : .green)

            Button(role: .destructive) {
                deletingPost = post
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deletingPost = post
            } label: {
                Label("删除", systemImage: "trash")
            }

            Button {
                changeState(post, to: state == .published ? .unpublished : .published)
            } label: {
                Label(
                    state == .published ? "下架" : "上架",
                    systemImage: state == .published ? "arrow.down.doc" : "paperplane"
                )
            }
            .tint(state == .published ? .orange : .green)

            Button {
                Haptics.light()
                editingPost = post
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(Color.appAccent)
        }
        .listRowInsets(EdgeInsets(top: 6, leading: AppPageLayout.horizontalInset, bottom: 6, trailing: AppPageLayout.horizontalInset))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private var emptyView: some View {
        if !searchTerm.isEmpty {
            ContentUnavailableView.search(text: searchTerm)
        } else if let selectedTag {
            ContentUnavailableView(
                "没有包含 #\(selectedTag) 的文章",
                systemImage: "number",
                description: Text("点按「全部」或切换其他标签即可恢复列表。")
            )
        } else if let statusFilter {
            ContentUnavailableView(
                "暂无\(statusFilter.title)文章",
                systemImage: "doc.text",
                description: Text(statusFilter == .unpublished ? "点击右上角 + 可使用 Markdown 模板新建草稿，或右滑已发表文章下架至此。" : "将草稿设为上架后即可出现在这里。")
            )
        } else {
            ContentUnavailableView(
                category == nil ? "暂无博客" : "这个分类暂无博客",
                systemImage: "doc.text",
                description: Text(category == nil ? "点击右上角 + 开始撰写第一篇 Markdown 文章。" : "切换分类，查看其他文章。")
            )
        }
    }

    private var filters: some View {
        CollectionFilterBar {
            CollectionFilterChip(title: "全部", isSelected: statusFilter == nil && category == nil && selectedTag == nil) {
                statusFilter = nil
                category = nil
                selectedTag = nil
            }
            .accessibilityIdentifier("blog-filter-all")

            CollectionFilterChip(title: ContentStatusFilter.published.title, isSelected: statusFilter == .published) {
                statusFilter = (statusFilter == .published ? nil : .published)
            }
            .accessibilityIdentifier("blog-filter-published")

            CollectionFilterChip(title: ContentStatusFilter.unpublished.title, isSelected: statusFilter == .unpublished) {
                statusFilter = (statusFilter == .unpublished ? nil : .unpublished)
            }
            .accessibilityIdentifier("blog-filter-unpublished")

            if !categories.isEmpty {
                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 2)

                ForEach(categories, id: \.self) { value in
                    CollectionFilterChip(title: value, isSelected: category == value) {
                        category = (category == value ? nil : value)
                    }
                }
            }

            if !allTags.isEmpty {
                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 2)

                ForEach(allTags, id: \.self) { tag in
                    CollectionFilterChip(title: "#\(tag)", isSelected: selectedTag == tag) {
                        selectedTag = (selectedTag == tag ? nil : tag)
                    }
                }
            }
        }
    }

    private func articleActionMenu(for post: BlogPost, state: ContentStatusFilter) -> some View {
        Menu {
            articleMenuItems(for: post, state: state)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 28)
                .background(Color.primary.opacity(0.05), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("文章操作：\(post.title)")
        .accessibilityIdentifier("blog-actions-\(post.id)")
    }

    @ViewBuilder
    private func articleMenuItems(for post: BlogPost, state: ContentStatusFilter) -> some View {
        Button {
            editingPost = post
        } label: {
            Label("编辑文章", systemImage: "pencil")
        }

        if state == .published {
            Button {
                changeState(post, to: .unpublished)
            } label: {
                Label("下架到未发表", systemImage: "arrow.down.doc")
            }
        } else {
            Button {
                changeState(post, to: .published)
            } label: {
                Label("上架发表", systemImage: "arrow.up.doc")
            }
        }

        Divider()

        Button(role: .destructive) {
            deletingPost = post
        } label: {
            Label("移到回收站", systemImage: "trash")
        }
    }

    private func changeState(_ post: BlogPost, to target: ContentStatusFilter) {
        do {
            try library.setBlogState(post, to: target)
            Haptics.selection()
            switch target {
            case .published:
                showNotice("已加入上架队列，可在首页一键推送至网站")
            case .unpublished:
                showNotice("已下架到「未发表」，推送后将从线上移除")
            case .deleted:
                showNotice("已移入回收站")
            }
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func showNotice(_ text: String) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            notice = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                if notice == text { notice = nil }
            }
        }
    }
}

struct ArticleCollectionCard: View {
    let post: BlogPost
    var state: ContentStatusFilter = .published
    var pendingBadge: String? = nil
    var isPublishing: Bool = false
    var publishFraction: Double = 0
    var reservesMenuSlot: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 7) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { metadata }
                    VStack(alignment: .leading, spacing: 4) { metadata }
                }
                Spacer(minLength: 4)
                if isPublishing {
                    RingProgressView(progress: publishFraction, state: .active, size: 22)
                } else if reservesMenuSlot {
                    Color.clear.frame(width: 30, height: 22)
                }
            }

            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(post.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineSpacing(2)

                    if !post.description.isEmpty {
                        Text(post.description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(2)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if post.hasCustomCover, let coverURL = post.imageURL {
                    coverThumbnail(url: coverURL)
                }
            }

            if !post.tags.isEmpty {
                HStack(spacing: 5) {
                    ForEach(post.tags.prefix(3), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.teal)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                    }
                    if post.tags.count > 3 {
                        Text("+\(post.tags.count - 3)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
        .contentShape(.rect(cornerRadius: 20))
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("打开全文，向右滑可快捷操作")
    }

    @ViewBuilder
    private var metadata: some View {
        if isPublishing {
            Text("推送中 \(Int((publishFraction * 100).rounded()))%")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(Color.appAccent.opacity(colorScheme == .dark ? 0.22 : 0.12), in: Capsule())
        } else if let pendingBadge {
            Text(pendingBadge)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(Color.orange.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
        } else if state == .unpublished {
            Text("未发表")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(Color.orange.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
        }

        if let category = post.category, !category.isEmpty {
            Text(category)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(
                    Color.appAccent.opacity(colorScheme == .dark ? 0.20 : 0.10),
                    in: Capsule()
                )
        }
        HStack(spacing: 5) {
            if post.date != .distantPast {
                Text(post.date, format: .dateTime.year().month().day())
            }
            Text("· \(post.estimatedReadingMinutes) 分钟阅读")
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func coverThumbnail(url: URL) -> some View {
        let resolved = url.isFileURL ? url : (offlineWebsite?.imageURL(for: url) ?? url)
        return Group {
            if resolved.pathExtension.lowercased() == "svg" {
                DirectorySVG(url: resolved) { Color.secondary.opacity(0.08) }
            } else if resolved.isFileURL {
                LocalPhotoImage(url: resolved)
            } else {
                AsyncImage(url: resolved) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.08)
                    }
                }
            }
        }
        .frame(width: 72, height: 72)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                    lineWidth: 1
                )
        }
        .accessibilityHidden(true)
    }
}
