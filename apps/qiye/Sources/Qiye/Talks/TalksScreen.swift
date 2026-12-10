import SwiftUI

@MainActor
struct TalksScreen: View {
    @Bindable var store: TalksStore
    let pending: PendingChangesStore
    let photos: PhotoLibraryStore
    let library: ContentLibraryStore
    let canPublish: Bool
    let authorName: String
    let avatarURL: URL?
    var syncProgress: OfflineSyncProgress? = nil
    var syncError: String? = nil
    var retrySync: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.photoLightbox) private var photoLightbox
    @State private var composer = false
    @State private var editing: TalkPost?
    @State private var viewing: TalkGallerySelection?
    @State private var viewingSourceID: String?
    @State private var deleting: TalkPost?
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?
    @AppStorage("talks.localPins") private var pins = LocalContentPins()
    @State private var statusFilter: ContentStatusFilter?
    @State private var selectedTag: String?
    @Namespace private var imageZoom

    init(store: TalksStore, pending: PendingChangesStore, photos: PhotoLibraryStore,
         library: ContentLibraryStore, canPublish: Bool, authorName: String, avatarURL: URL?,
         syncProgress: OfflineSyncProgress? = nil, syncError: String? = nil, retrySync: (() -> Void)? = nil) {
        self.store = store
        self.pending = pending
        self.photos = photos
        self.library = library
        self.canPublish = canPublish
        self.authorName = authorName
        self.avatarURL = avatarURL
        self.syncProgress = syncProgress
        self.syncError = syncError
        self.retrySync = retrySync
    }

    private var searchTerm: String { store.query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var hasActiveFilter: Bool {
        statusFilter != nil || selectedTag != nil
    }

    private var editSwipeTint: Color {
        colorScheme == .dark ? Color(white: 0.30) : Color(red: 0.12, green: 0.12, blue: 0.14)
    }

    private var allVisibleTalks: [TalkPost] {
        library.visibleTalks()
    }

    private var publishedCount: Int {
        library.talks(in: .published).count
    }

    private var unpublishedCount: Int {
        library.talks(in: .unpublished).count
    }

    private var allCount: Int {
        allVisibleTalks.count
    }

    private var allTags: [String] {
        BlogPost.normalizeTags(allVisibleTalks.flatMap(\.tags)).sorted()
    }

    private func talkCount(withTag tag: String) -> Int {
        allVisibleTalks.filter { post in
            post.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        }.count
    }

    private var posts: [TalkPost] {
        let query = searchTerm
        let visible = statusFilter.map { library.talks(in: $0) } ?? allVisibleTalks
        let filtered = visible.filter { post in
            if let selectedTag {
                guard post.tags.contains(where: { $0.caseInsensitiveCompare(selectedTag) == .orderedSame }) else {
                    return false
                }
            }
            guard !query.isEmpty else { return true }
            return post.description.localizedStandardContains(query)
                || post.tags.contains(where: { $0.localizedStandardContains(query) })
        }
        return pins.arranging(filtered, by: \.id)
    }

    var body: some View {
        List {
            if hasActiveFilter {
                activeFilterBar
                    .transition(.motionChip(reduceMotion: reduceMotion))
                    .listRowInsets(EdgeInsets(top: 2, leading: 18, bottom: 4, trailing: 18))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if let error = store.error {
                ContentStatus(message: error) {
                    await store.refresh()
                    library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 18, bottom: 6, trailing: 18))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if posts.isEmpty {
                emptyView
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(posts) { post in
                    talkRow(for: post)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
        .appPageBackground()
        .appNavigationTitle("说说")
        .liveWorkActivityUnderTitle(
            publishProgress: pending.publishProgress,
            syncProgress: syncProgress,
            syncError: syncError,
            preferredModule: .talks,
            onRetrySync: retrySync
        )
        .safeAreaInset(edge: .top, spacing: 0) {
            if let notice {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .liquidGlassCapsule(interactive: false)
                    .padding(.horizontal, 18)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .onDisappear { noticeTask?.cancel() }
        .searchable(text: $store.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索说说")
        .toolbar { composeToolbar }
        .sheet(isPresented: $composer) {
            TalkEditorSheet(post: nil, library: library, existingTags: allTags) {
                showNotice("已保存说说，可在首页一键推送至网站")
            }
        }
        .sheet(item: $editing) { post in
            TalkEditorSheet(post: post, library: library, existingTags: allTags) {
                showNotice("已保存修改，可在首页一键推送后更新线上网站")
            }
        }
        .fullScreenCover(item: $viewing, onDismiss: { viewingSourceID = nil }) { selection in
            let items = selection.items
            MediaViewer(
                items: items,
                initialIndex: selection.initialIndex,
                onIndexChange: { newIndex in
                    if items.indices.contains(newIndex) {
                        viewingSourceID = items[newIndex].id
                    }
                }
            )
            .collectionZoomDestination(
                id: viewingSourceID ?? selection.sourceID,
                namespace: imageZoom,
                enabled: !reduceMotion
            )
        }
        .alert(
            "移到回收站？",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { post in
            Button("移到回收站", role: .destructive) {
                change(post, to: .deleted)
                deleting = nil
            }
            Button("取消", role: .cancel) {
                deleting = nil
            }
        } message: { _ in
            Text("可以在个人中心的回收站恢复说说。")
        }
        .task {
            library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
            if syncProgress == nil {
                await store.loadIfNeeded()
                library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
            }
        }
        .refreshable {
            await store.refresh()
            library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
        }
    }

    private func talkRow(for post: TalkPost) -> some View {
        let state = library.stateOfTalk(post.id)
        let pendingBadge = library.pendingBadge(forTalkID: post.id)
        let isPublishing = pending.isInFlight(contentKey: "talk:" + post.id)
        let progressFraction = pending.publishProgress?.fraction ?? 0

        return TalkTimelineRow(
            post: post,
            authorName: authorName,
            avatarURL: avatarURL,
            state: state,
            pendingBadge: pendingBadge,
            isPublishing: isPublishing,
            publishFraction: progressFraction,
            isPinned: pins.contains(post.id),
            selectedTag: selectedTag,
            onTapTag: { tag in
                Haptics.selection()
                withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                    selectedTag = (selectedTag == tag ? nil : tag)
                }
            },
            imageZoom: imageZoom,
            openImage: { index in
                let selection = TalkGallerySelection(post: post, index: index)
                if let photoLightbox {
                    photoLightbox.present(
                        items: selection.items,
                        initialIndex: selection.initialIndex
                    )
                } else {
                    viewingSourceID = selection.sourceID
                    viewing = selection
                }
            }
        )
        .contextMenu {
            if state != .deleted {
                Button {
                    togglePin(post.id)
                } label: {
                    Label(pins.contains(post.id) ? "取消置顶" : "置顶",
                          systemImage: pins.contains(post.id) ? "pin.slash" : "pin")
                }
            }
            talkMenuItems(for: post, state: state)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                Haptics.light()
                editing = post
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(editSwipeTint)

            Button {
                change(post, to: state == .published ? .unpublished : .published)
            } label: {
                Label(
                    state == .published ? "下架" : "发表",
                    systemImage: state == .published ? "arrow.down.circle" : "paperplane"
                )
            }
            .tint(state == .published ? .orange : .green)

            Button(role: .destructive) {
                deleting = post
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if state != .deleted {
                Button {
                    togglePin(post.id)
                } label: {
                    Label(pins.contains(post.id) ? "取消置顶" : "置顶",
                          systemImage: pins.contains(post.id) ? "pin.slash" : "pin")
                }
                .tint(editSwipeTint)
            }
        }
        .accessibilityAction(named: Text(pins.contains(post.id) ? "取消置顶" : "置顶")) {
            if state != .deleted { togglePin(post.id) }
        }
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func togglePin(_ id: String) {
        Haptics.selection()
        withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
            pins.toggle(id)
        }
    }

    @ViewBuilder
    private func talkMenuItems(for post: TalkPost, state: ContentStatusFilter) -> some View {
        Button {
            Haptics.light()
            editing = post
        } label: {
            Label("编辑", systemImage: "pencil")
        }

        if state == .published {
            Button {
                change(post, to: .unpublished)
            } label: {
                Label("下架到未发表", systemImage: "arrow.down.circle")
            }
        } else {
            Button {
                change(post, to: .published)
            } label: {
                Label("发表到网站", systemImage: "arrow.up.circle")
            }
        }

        Divider()

        Button(role: .destructive) {
            deleting = post
        } label: {
            Label("移到回收站", systemImage: "trash")
        }

        if !canPublish {
            Section {
                Text("登录 GitHub 后可推送到线上网站")
            }
        }
    }

    @ViewBuilder
    private var emptyView: some View {
        if !searchTerm.isEmpty {
            ContentUnavailableView.search(text: searchTerm)
        } else if let selectedTag {
            ContentUnavailableView(
                "没有包含 #\(selectedTag) 的说说",
                systemImage: "number",
                description: Text("点按上方「清除」或右上角筛选菜单即可查看全部说说。")
            )
        } else if let statusFilter {
            ContentUnavailableView(
                "暂无\(statusFilter.title)的说说",
                systemImage: "text.bubble",
                description: Text("点按上方「清除」或右上角筛选菜单可切换状态。")
            )
        } else {
            ContentUnavailableView(
                "这里还没有说说",
                systemImage: "text.bubble",
                description: Text("点击右上角写说说，支持使用 #标签 归类灵感与日常。")
            )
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
            .accessibilityIdentifier("talk-filter-clear")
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
            selectedTag = nil
        }
    }

    @ToolbarContentBuilder
    private var composeToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            filterMenu
            composeButton
        }
    }

    private var filterMenuAccessibilityLabel: String {
        var active: [String] = []
        if let statusFilter { active.append(statusFilter.title) }
        if let selectedTag { active.append("#\(selectedTag)") }
        return active.isEmpty ? "筛选说说" : "已筛选：\(active.joined(separator: "、"))"
    }

    private var filterMenu: some View {
        Menu {
            Section("筛选状态") {
                statusMenuButton(
                    nil,
                    title: "全部",
                    count: allCount,
                    systemImage: "square.grid.2x2",
                    identifier: "talk-filter-all"
                )
                statusMenuButton(
                    .published,
                    title: ContentStatusFilter.published.title,
                    count: publishedCount,
                    systemImage: "checkmark.circle",
                    identifier: "talk-filter-published"
                )
                statusMenuButton(
                    .unpublished,
                    title: ContentStatusFilter.unpublished.title,
                    count: unpublishedCount,
                    systemImage: "doc.badge.clock",
                    identifier: "talk-filter-unpublished"
                )
            }

            if !allTags.isEmpty {
                Section("标签") {
                    Menu {
                        tagMenuButton(nil, title: "全部标签", systemImage: "tag")
                        ForEach(allTags, id: \.self) { tag in
                            tagMenuButton(tag, title: "#\(tag)（\(talkCount(withTag: tag))）", systemImage: "number")
                        }
                    } label: {
                        Label(
                            selectedTag.map { "#\($0)（\(talkCount(withTag: $0))）" } ?? "全部标签",
                            systemImage: "number"
                        )
                    }
                }
            }

            if hasActiveFilter {
                Section {
                    Button(role: .destructive) {
                        clearFilters()
                    } label: {
                        Label("清除全部筛选", systemImage: "xmark.circle")
                    }
                }
            }
        } label: {
            ToolbarActionIcon(
                "筛选说说",
                systemImage: hasActiveFilter
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease"
            )
        }
        .accessibilityLabel(filterMenuAccessibilityLabel)
        .accessibilityIdentifier("talk-filter-menu")
    }

    private func statusMenuButton(
        _ target: ContentStatusFilter?,
        title: String,
        count: Int,
        systemImage: String,
        identifier: String
    ) -> some View {
        let isSelected = statusFilter == target
        return Button {
            Haptics.selection()
            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                if let target {
                    statusFilter = (statusFilter == target ? nil : target)
                } else {
                    statusFilter = nil
                }
            }
        } label: {
            Label("\(title)（\(count)）", systemImage: isSelected ? "checkmark" : systemImage)
        }
        .accessibilityIdentifier(identifier)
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
        return Button {
            Haptics.selection()
            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                if let target {
                    selectedTag = isSelected ? nil : target
                } else {
                    selectedTag = nil
                }
            }
        } label: {
            Label(title, systemImage: isSelected ? "checkmark" : systemImage)
        }
    }

    private var composeButton: some View {
        Button {
            Haptics.light()
            composer = true
        } label: {
            ToolbarActionIcon("写说说", systemImage: "plus")
        }
        .accessibilityLabel("写说说")
        .accessibilityIdentifier("compose-talk")
        .disabled(pending.isCommitting)
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        withAnimation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion)) { notice = text }
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.shared.exitAnimation(for: .toast, reduceMotion: reduceMotion)) {
                if notice == text { notice = nil }
            }
        }
    }

    private func change(_ post: TalkPost, to state: ContentStatusFilter) {
        do {
            try library.setTalkState(post, to: state)
            switch state {
            case .published: showNotice("已加入发表队列，可在首页一键推送至线上网站")
            case .unpublished: showNotice("已设为未发表")
            case .deleted: showNotice("已移到回收站")
            }
        } catch {
            showNotice(error.localizedDescription)
        }
    }
}

private struct TalkGallerySelection: Identifiable {
    let id = UUID()
    let post: TalkPost
    let index: Int
    var sourceID: String { Self.sourceID(postID: post.id, index: index) }
    var initialIndex: Int { items.firstIndex { $0.id == sourceID } ?? 0 }

    static func sourceID(postID: String, index: Int) -> String { "\(postID)-\(index)" }

    var items: [MediaViewerItem] {
        post.images.enumerated().compactMap { offset, image in
            guard let url = image.originalURL ?? image.url else { return nil }
            return MediaViewerItem(id: Self.sourceID(postID: post.id, index: offset), url: url, previewURL: image.url)
        }
    }
}

private struct TalkTimelineRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let post: TalkPost
    let authorName: String
    let avatarURL: URL?
    let state: ContentStatusFilter
    let pendingBadge: String?
    let isPublishing: Bool
    let publishFraction: Double
    let isPinned: Bool
    let selectedTag: String?
    let onTapTag: (String) -> Void
    let imageZoom: Namespace.ID
    let openImage: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Group {
                    if let avatarURL {
                        RemotePhotoImage(url: avatarURL, contentMode: .fill, allowsRetry: false, maximumPixelSize: 128)
                    } else {
                        Image(systemName: "person.fill").resizable().scaledToFit().padding(8).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(0.06), in: Circle()).clipShape(Circle())
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(authorName.isEmpty ? "skqfly" : authorName).font(.subheadline.weight(.semibold))
                    Text(post.date, format: .dateTime.year().month().day())
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Spacer()

                if isPinned { ContentPinIndicator() }
                if isPublishing {
                    HStack(spacing: 6) {
                        Text("推送中 \(Int((publishFraction * 100).rounded()))%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        RingProgressView(progress: publishFraction, state: .active, size: 22)
                    }
                }
            }

            if !post.description.isEmpty {
                Text(post.description).font(.body).foregroundStyle(.primary)
                    .lineSpacing(5).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TalkImageGrid(images: post.images, postID: post.id, imageZoom: imageZoom, open: openImage)

            HStack(spacing: 6) {
                statusBadge(for: state)
                    .fixedSize(horizontal: true, vertical: false)

                if let pendingBadge, !isPublishing {
                    Text(pendingBadge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }

                if !post.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(post.tags, id: \.self) { tag in
                                let active = selectedTag?.caseInsensitiveCompare(tag) == .orderedSame
                                Button {
                                    onTapTag(tag)
                                } label: {
                                    Text("#\(tag)")
                                        .font(.system(size: 11, weight: active ? .semibold : .medium, design: .rounded))
                                        .foregroundStyle(active ? Color.adaptiveOnAccent(colorScheme) : .secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(
                                            active
                                                ? Color.adaptiveAccent(colorScheme)
                                                : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    Spacer(minLength: 4)
                }

                if !post.images.isEmpty {
                    Label("\(post.images.count)", systemImage: "photo.on.rectangle")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(post.images.count) 张图片")
                }
            }
        }
        .padding(15)
        .collectionSurface(radius: 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("talk-row-\(post.id)")
    }

    // MARK: - Status Badge

    @ViewBuilder
    private func statusBadge(for state: ContentStatusFilter) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(badgeColor(for: state))
                .frame(width: 5.5, height: 5.5)

            Text(state.title)
                .font(.caption2.weight(.semibold))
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
        .accessibilityIdentifier("talk-status-badge-\(post.id)")
    }

    private func badgeColor(for state: ContentStatusFilter) -> Color {
        switch state {
        case .published:
            return colorScheme == .dark
                ? Color(red: 0.38, green: 0.86, blue: 0.66)
                : Color(red: 0.06, green: 0.39, blue: 0.27)
        case .unpublished:
            return colorScheme == .dark
                ? Color(red: 0.98, green: 0.68, blue: 0.28)
                : Color(red: 0.50, green: 0.29, blue: 0.06)
        case .deleted:
            return colorScheme == .dark
                ? Color(red: 0.95, green: 0.45, blue: 0.45)
                : Color(red: 0.62, green: 0.15, blue: 0.18)
        }
    }
}

@MainActor
private struct TalkImageGrid: View {
    let images: [TalkImage]
    let postID: String
    let imageZoom: Namespace.ID
    let open: (Int) -> Void
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    private var columnCount: Int { images.count == 4 ? 2 : min(3, max(1, images.count)) }

    var body: some View {
        if images.count == 1, let image = images.first {
            tile(image, index: 0, ratio: min(1.5, max(0.75, image.aspectRatio)))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if !images.isEmpty {
            let capped = Array(images.prefix(9))
            let rowCount = Int(ceil(Double(capped.count) / Double(columnCount)))
            VStack(alignment: .leading, spacing: 5) {
                ForEach(0..<rowCount, id: \.self) { row in
                    HStack(spacing: 5) {
                        ForEach(0..<columnCount, id: \.self) { col in
                            let index = row * columnCount + col
                            if index < capped.count {
                                tile(capped[index], index: index, ratio: 1)
                            } else {
                                Color.clear.aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tile(_ image: TalkImage, index: Int, ratio: Double) -> some View {
        Button { open(index) } label: {
            Color.appSurface
                .aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    if let url = image.url {
                        Group {
                            if url.isFileURL { LocalPhotoImage(url: url, maximumPixelSize: 900) }
                            else if let local = localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) { LocalPhotoImage(url: local, maximumPixelSize: 900) }
                            else {
                                RemotePhotoImage(url: url, contentMode: .fill, allowsRetry: false, maximumPixelSize: 900)
                            }
                        }
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .clipped()
                        .allowsHitTesting(false)
                    }
                }
                .clipped()
                .clipShape(.rect(cornerRadius: 9))
                .contentShape(.rect)
                .photoHeroSource(
                    id: TalkGallerySelection.sourceID(postID: postID, index: index),
                    cornerRadius: 9,
                    contentMode: .fill
                )
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityLabel("查看第\(index + 1)张图片")
        .accessibilityIdentifier("talk-image-\(index)")
    }
}
