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
    @State private var showingNewCategoryAlert = false
    @State private var newCategoryInput = ""
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?
    @State private var showsFilterMenu = false
    @State private var showsCategorySubmenu = false
    @State private var showsTagSubmenu = false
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

    private var publishedPosts: [BlogPost] {
        let managed = library.blogs(in: .published)
        if managed.isEmpty && library.visibleBlogs().isEmpty && library.blogs(in: .deleted).isEmpty && !store.posts.isEmpty {
            return store.posts
        }
        return managed
    }

    private var unpublishedPosts: [BlogPost] {
        library.blogs(in: .unpublished)
    }

    private var allCount: Int { allVisiblePosts.count }
    private var publishedCount: Int { publishedPosts.count }
    private var unpublishedCount: Int { unpublishedPosts.count }

    private var categories: [String] {
        let custom = store.customCategories
        let postCategories = allVisiblePosts.compactMap(\.category)
        return BlogCategoryRegistry.mergedCategories(with: custom + postCategories)
    }

    private var allTags: [String] {
        BlogPost.normalizeTags(allVisiblePosts.flatMap(\.tags)).sorted()
    }

    private var searchTerm: String {
        store.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasActiveFilter: Bool {
        statusFilter != nil || category != nil || selectedTag != nil
    }

    private var editSwipeTint: Color {
        colorScheme == .dark ? Color(white: 0.30) : Color(red: 0.12, green: 0.12, blue: 0.14)
    }

    private func matchesCategory(_ postCategory: String?, target: String) -> Bool {
        guard let raw = postCategory?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        return raw.caseInsensitiveCompare(target) == .orderedSame
    }

    private func postCount(inCategory target: String) -> Int {
        allVisiblePosts.filter { matchesCategory($0.category, target: target) }.count
    }

    private func postCount(withTag tag: String) -> Int {
        allVisiblePosts.filter { post in
            post.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }.count
    }

    private var posts: [BlogPost] {
        let base: [BlogPost]
        switch statusFilter {
        case .published:
            base = publishedPosts
        case .unpublished:
            base = unpublishedPosts
        case .deleted:
            base = library.blogs(in: .deleted)
        case nil:
            base = allVisiblePosts
        }
        let search = searchTerm
        let filtered = base.filter { post in
            if let category, !matchesCategory(post.category, target: category) {
                return false
            }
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
            if hasActiveFilter {
                activeFilterBar
                    .transition(.motionChip(reduceMotion: reduceMotion))
                    .listRowInsets(EdgeInsets(top: 2, leading: AppPageLayout.horizontalInset, bottom: 4, trailing: AppPageLayout.horizontalInset))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if let progress = pending.publishProgress {
                PublishProgressBanner(progress: progress)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
                    .listRowInsets(EdgeInsets(top: 4, leading: AppPageLayout.horizontalInset, bottom: 6, trailing: AppPageLayout.horizontalInset))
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
                ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                    articleRow(for: post)
                        .motionStaggeredEntrance(index: index)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
        .appPageBackground()
        .motionBackdropRecede(showingNewCategoryAlert)
        .appLargeNavigationTitle("博客")
        .safeAreaInset(edge: .top, spacing: 0) {
            if let notice {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .liquidGlassCapsule(interactive: false)
                    .padding(.horizontal, AppPageLayout.horizontalInset)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .overlay {
            blogFilterMenuOverlay
        }
        .overlay {
            MotionCenteredPanelOverlay(
                isPresented: $showingNewCategoryAlert,
                title: "新建分类",
                message: "新分类会保存到本地，可在文章编辑与筛选菜单中直接使用。"
            ) {
                VStack(spacing: 12) {
                    TextField("输入分类名称", text: $newCategoryInput)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .submitLabel(.done)
                        .onSubmit {
                            createCategoryFromInput()
                            showingNewCategoryAlert = false
                        }

                    HStack(spacing: 10) {
                        Button("取消") {
                            newCategoryInput = ""
                            showingNewCategoryAlert = false
                        }
                        .contentActionStyle(.standard, size: .medium)
                        .frame(maxWidth: .infinity)

                        Button("创建") {
                            createCategoryFromInput()
                            showingNewCategoryAlert = false
                        }
                        .contentActionStyle(.prominent, size: .medium)
                        .disabled(newCategoryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .onChange(of: showsFilterMenu) { _, open in
            if !open {
                showsCategorySubmenu = false
                showsTagSubmenu = false
            }
        }
        .onDisappear {
            noticeTask?.cancel()
        }
        .searchable(
            text: Binding(get: { store.query }, set: { store.query = $0 }),
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索文章标题、标签或正文"
        )
        .toolbar { topBarToolbar }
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
        .sheet(isPresented: $showingComposer, onDismiss: {
            store.reloadCustomCategories()
        }) {
            BlogEditorSheet(
                post: nil,
                library: library,
                existingCategories: categories,
                existingTags: allTags,
                defaultAuthor: defaultAuthor
            ) { _, state in
                store.reloadCustomCategories()
                showNotice(state == .published ? "已保存文章并加入发布队列，可在首页一键推送" : "已保存为未发表草稿")
            }
        }
        .sheet(item: $editingPost, onDismiss: {
            store.reloadCustomCategories()
        }) { target in
            BlogEditorSheet(
                post: target,
                library: library,
                existingCategories: categories,
                existingTags: allTags,
                defaultAuthor: defaultAuthor
            ) { _, state in
                store.reloadCustomCategories()
                showNotice(state == .published ? "已更新文章并加入发布队列，可在首页一键推送" : "已保存修改到未发表草稿")
            }
        }
        .alert(
            "移到回收站？",
            isPresented: Binding(get: { deletingPost != nil }, set: { if !$0 { deletingPost = nil } }),
            presenting: deletingPost
        ) { target in
            Button("移到回收站", role: .destructive) {
                changeState(target, to: .deleted)
                deletingPost = nil
            }
            Button("取消", role: .cancel) {
                deletingPost = nil
            }
        } message: { _ in
            Text("文章将移入个人中心的回收站；若已发表，推送后将从线上网站移除。")
        }
        .refreshable {
            await store.refresh()
            library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
        }
        .task {
            store.reloadCustomCategories()
            library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
            await store.loadIfNeeded()
            library.syncBlogs(store.posts, authoritative: store.hasRemoteSnapshot)
        }
        .onAppear {
            store.reloadCustomCategories()
        }
        .onChange(of: selectedPost?.id) { _, next in
            if next == nil {
                store.reloadCustomCategories()
            }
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
                publishFraction: progressFraction
            )
            .collectionZoomSource(id: post.id, namespace: articleTransition)
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityIdentifier("article-\(post.id)")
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
            .tint(editSwipeTint)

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
            .tint(editSwipeTint)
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
                description: Text("点按上方「清除」或右上角筛选菜单切换条件即可恢复列表。")
            )
        } else if let statusFilter {
            ContentUnavailableView(
                "暂无\(statusFilter.title)文章",
                systemImage: "doc.text",
                description: Text(statusFilter == .unpublished ? "点击右上角 + 可使用 Markdown 模板新建草稿，或滑动已发表文章下架至此。" : "将草稿设为上架后即可出现在这里。")
            )
        } else {
            ContentUnavailableView(
                category == nil ? "暂无博客" : "这个分类暂无博客",
                systemImage: "doc.text",
                description: Text(category == nil ? "点击右上角 + 开始撰写第一篇 Markdown 文章。" : "点按上方「清除」或右上角筛选菜单切换分类。")
            )
        }
    }

    @ToolbarContentBuilder
    private var topBarToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            filterMenu
            composeButton
        }
    }

    private var composeButton: some View {
        Button {
            Haptics.light()
            showingComposer = true
        } label: {
            ToolbarActionIcon("新建文章", systemImage: "plus")
        }
        .accessibilityLabel("新建文章")
        .accessibilityIdentifier("compose-blog")
        .disabled(pending.isCommitting)
    }

    private var filterMenuAccessibilityLabel: String {
        var active: [String] = []
        if let statusFilter { active.append(statusFilter.title) }
        if let category { active.append(category) }
        if let selectedTag { active.append("#\(selectedTag)") }
        return active.isEmpty ? "筛选与排序" : "已筛选：\(active.joined(separator: "、"))"
    }

    private var filterMenu: some View {
        Button {
            Haptics.light()
            showsFilterMenu.toggle()
        } label: {
            ToolbarActionIcon(
                "筛选与排序",
                systemImage: hasActiveFilter
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease"
            )
        }
        .accessibilityLabel(filterMenuAccessibilityLabel)
        .accessibilityIdentifier("blog-filter-menu")
    }

    private var blogFilterMenuOverlay: some View {
        MotionAnchoredMenuOverlay(
            isPresented: $showsFilterMenu,
            origin: .topTrailing,
            topInset: 6,
            horizontalInset: 16,
            width: 244
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    MotionMenuSectionHeader(title: "筛选状态")
                    statusMenuButton(
                        nil,
                        title: "全部",
                        count: allCount,
                        systemImage: "square.grid.2x2",
                        identifier: "blog-filter-all"
                    )
                    statusMenuButton(
                        .published,
                        title: ContentStatusFilter.published.title,
                        count: publishedCount,
                        systemImage: "checkmark.circle",
                        identifier: "blog-filter-published"
                    )
                    statusMenuButton(
                        .unpublished,
                        title: ContentStatusFilter.unpublished.title,
                        count: unpublishedCount,
                        systemImage: "doc.badge.clock",
                        identifier: "blog-filter-unpublished"
                    )

                    Divider().padding(.vertical, 3)

                    MotionMenuSectionHeader(title: "文章分类")
                    MotionMenuRowButton(
                        title: category.map { "\($0)（\(postCount(inCategory: $0))）" } ?? "全部分类（\(allCount)）",
                        systemImage: "folder",
                        trailingChevron: true,
                        chevronExpanded: showsCategorySubmenu
                    ) {
                        Haptics.selection()
                        showsCategorySubmenu.toggle()
                    }
                    MotionSubmenuReveal(isExpanded: showsCategorySubmenu, opensToLeft: true) {
                        VStack(alignment: .leading, spacing: 2) {
                            categoryMenuButton(nil, title: "全部分类（\(allCount)）", systemImage: "square.grid.2x2")
                            ForEach(categories, id: \.self) { value in
                                categoryMenuButton(value, title: "\(value)（\(postCount(inCategory: value))）", systemImage: "folder")
                            }
                        }
                        .padding(.leading, 12)
                    }

                    MotionMenuRowButton(title: "新建分类…", systemImage: "folder.badge.plus") {
                        Haptics.light()
                        showsFilterMenu = false
                        newCategoryInput = ""
                        showingNewCategoryAlert = true
                    }
                    .accessibilityIdentifier("blog-add-category")

                    if !allTags.isEmpty {
                        Divider().padding(.vertical, 3)
                        MotionMenuSectionHeader(title: "标签")
                        MotionMenuRowButton(
                            title: selectedTag.map { "#\($0)（\(postCount(withTag: $0))）" } ?? "全部标签",
                            systemImage: "number",
                            trailingChevron: true,
                            chevronExpanded: showsTagSubmenu
                        ) {
                            Haptics.selection()
                            showsTagSubmenu.toggle()
                        }
                        MotionSubmenuReveal(isExpanded: showsTagSubmenu, opensToLeft: true) {
                            VStack(alignment: .leading, spacing: 2) {
                                tagMenuButton(nil, title: "全部标签", systemImage: "tag")
                                ForEach(allTags, id: \.self) { tag in
                                    tagMenuButton(tag, title: "#\(tag)（\(postCount(withTag: tag))）", systemImage: "number")
                                }
                            }
                            .padding(.leading, 12)
                        }
                    }

                    Divider().padding(.vertical, 3)

                    MotionMenuSectionHeader(title: "排序")
                    sortMenuButton(newest: true, title: "最新优先", systemImage: "arrow.down")
                    sortMenuButton(newest: false, title: "最早优先", systemImage: "arrow.up")

                    if hasActiveFilter {
                        Divider().padding(.vertical, 3)
                        MotionMenuRowButton(title: "清除全部筛选", systemImage: "xmark.circle", isDestructive: true) {
                            showsFilterMenu = false
                            clearFilters()
                        }
                    }
                }
            }
            .frame(maxHeight: 420)
        }
    }

    private func statusMenuButton(
        _ target: ContentStatusFilter?,
        title: String,
        count: Int,
        systemImage: String,
        identifier: String
    ) -> some View {
        let isSelected = statusFilter == target
        return MotionMenuRowButton(
            title: "\(title)（\(count)）",
            systemImage: systemImage,
            isSelected: isSelected
        ) {
            Haptics.selection()
            showsFilterMenu = false
            withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                if let target {
                    statusFilter = (statusFilter == target ? nil : target)
                } else {
                    statusFilter = nil
                }
            }
        }
        .accessibilityIdentifier(identifier)
    }

    private func categoryMenuButton(
        _ target: String?,
        title: String,
        systemImage: String
    ) -> some View {
        let isSelected: Bool
        if let target {
            isSelected = category?.caseInsensitiveCompare(target) == .orderedSame
        } else {
            isSelected = category == nil
        }
        return MotionMenuRowButton(
            title: title,
            systemImage: systemImage,
            isSelected: isSelected
        ) {
            Haptics.selection()
            showsFilterMenu = false
            withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                if let target {
                    category = isSelected ? nil : target
                } else {
                    category = nil
                }
            }
        }
    }

    private func tagMenuButton(
        _ target: String?,
        title: String,
        systemImage: String
    ) -> some View {
        let isSelected: Bool
        if let target {
            isSelected = selectedTag?.caseInsensitiveCompare(target) == .orderedSame
        } else {
            isSelected = selectedTag == nil
        }
        return MotionMenuRowButton(
            title: title,
            systemImage: systemImage,
            isSelected: isSelected
        ) {
            Haptics.selection()
            showsFilterMenu = false
            withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                if let target {
                    selectedTag = isSelected ? nil : target
                } else {
                    selectedTag = nil
                }
            }
        }
    }

    private func sortMenuButton(
        newest: Bool,
        title: String,
        systemImage: String
    ) -> some View {
        let isSelected = newestFirst == newest
        return MotionMenuRowButton(
            title: title,
            systemImage: systemImage,
            isSelected: isSelected
        ) {
            Haptics.selection()
            showsFilterMenu = false
            withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                newestFirst = newest
            }
        }
    }

    private func createCategoryFromInput() {
        let trimmed = newCategoryInput.trimmingCharacters(in: .whitespacesAndNewlines)
        newCategoryInput = ""
        guard !trimmed.isEmpty else { return }

        if let existing = categories.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            store.addCustomCategory(existing)
            Haptics.selection()
            showNotice("分类「\(existing)」已存在")
            return
        }

        if let created = store.addCustomCategory(trimmed) {
            Haptics.selection()
            showNotice("已添加分类「\(created)」")
        }
    }

    private var activeFilterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let statusFilter {
                        activeFilterPill(title: statusFilter.title) {
                            Haptics.selection()
                            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                                self.statusFilter = nil
                            }
                        }
                    }
                    if let category {
                        activeFilterPill(title: category) {
                            Haptics.selection()
                            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                                self.category = nil
                            }
                        }
                    }
                    if let selectedTag {
                        activeFilterPill(title: "#\(selectedTag)") {
                            Haptics.selection()
                            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                                self.selectedTag = nil
                            }
                        }
                    }
                }
            }

            Button("清除") {
                clearFilters()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("blog-filter-clear")
        }
        .padding(.vertical, 2)
    }

    private func activeFilterPill(title: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Text(title)
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.adaptiveAccent(colorScheme), in: Capsule())
        }
        .buttonStyle(CollectionPressStyle())
        .transition(.motionChip(reduceMotion: reduceMotion))
        .accessibilityLabel("移除筛选：\(title)")
    }

    private func clearFilters() {
        Haptics.selection()
        withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
            statusFilter = nil
            category = nil
            selectedTag = nil
        }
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
        noticeTask?.cancel()
        withAnimation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion)) {
            notice = text
        }
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.shared.exitAnimation(for: .toast, reduceMotion: reduceMotion)) {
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 7) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { metadata }
                    VStack(alignment: .leading, spacing: 4) { metadata }
                }
                Spacer(minLength: 4)
                if isPublishing {
                    HStack(spacing: 6) {
                        Text("推送中 \(Int((publishFraction * 100).rounded()))%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        RingProgressView(progress: publishFraction, state: .active, size: 22)
                    }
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

            HStack(spacing: 6) {
                statusBadge(for: state)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)

                if let pendingBadge, !isPublishing {
                    Text(pendingBadge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                }

                if !post.tags.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(post.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055), in: Capsule())
                        }
                        if post.tags.count > 3 {
                            Text("+\(post.tags.count - 3)")
                                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045), in: Capsule())
                        }
                    }
                }

                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
        .contentShape(.rect(cornerRadius: 20))
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("打开全文，左右滑可快捷操作")
    }

    @ViewBuilder
    private var metadata: some View {
        if let category = post.category, !category.isEmpty {
            Text(category)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(
                    Color.appAccent.opacity(colorScheme == .dark ? 0.16 : 0.08),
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

    @ViewBuilder
    private func statusBadge(for state: ContentStatusFilter) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(badgeColor(for: state))
                .frame(width: 5.5, height: 5.5)

            Text(state.title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(badgeColor(for: state))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            badgeColor(for: state).opacity(colorScheme == .dark ? 0.18 : 0.10),
            in: Capsule()
        )
        .overlay {
            Capsule()
                .strokeBorder(badgeColor(for: state).opacity(colorScheme == .dark ? 0.35 : 0.22), lineWidth: 0.6)
        }
        .accessibilityLabel("状态：\(state.title)")
        .accessibilityIdentifier("blog-status-badge-\(post.id)")
    }

    private func badgeColor(for state: ContentStatusFilter) -> Color {
        switch state {
        case .published:
            return colorScheme == .dark
                ? Color(red: 0.38, green: 0.86, blue: 0.66)
                : Color(red: 0.12, green: 0.56, blue: 0.40)
        case .unpublished:
            return colorScheme == .dark
                ? Color(red: 0.98, green: 0.68, blue: 0.28)
                : Color(red: 0.90, green: 0.50, blue: 0.10)
        case .deleted:
            return colorScheme == .dark
                ? Color(red: 0.95, green: 0.45, blue: 0.45)
                : Color(red: 0.82, green: 0.28, blue: 0.28)
        }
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
