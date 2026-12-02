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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var composer = false
    @State private var editing: TalkPost?
    @State private var viewing: TalkGallerySelection?
    @State private var deleting: TalkPost?
    @State private var notice: String?
    @State private var statusFilter: ContentStatusFilter?
    @State private var selectedTag: String?
    @Namespace private var imageZoom

    init(store: TalksStore, pending: PendingChangesStore, photos: PhotoLibraryStore,
         library: ContentLibraryStore, canPublish: Bool, authorName: String, avatarURL: URL?) {
        self.store = store
        self.pending = pending
        self.photos = photos
        self.library = library
        self.canPublish = canPublish
        self.authorName = authorName
        self.avatarURL = avatarURL
    }

    private var searchTerm: String { store.query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var allTags: [String] {
        BlogPost.normalizeTags(library.visibleTalks().flatMap(\.tags)).sorted()
    }

    private var posts: [TalkPost] {
        let query = searchTerm
        let visible = statusFilter.map { library.talks(in: $0) } ?? library.visibleTalks()
        return visible.filter { post in
            if let selectedTag {
                guard post.tags.contains(where: { $0.caseInsensitiveCompare(selectedTag) == .orderedSame }) else {
                    return false
                }
            }
            guard !query.isEmpty else { return true }
            return post.description.localizedStandardContains(query)
                || post.tags.contains(where: { $0.localizedStandardContains(query) })
        }
    }

    var body: some View {
        List {
            filters
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if let progress = pending.publishProgress {
                PublishProgressBanner(progress: progress)
                    .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 6, trailing: 18))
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
                    .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 4, trailing: 18))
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
        .appLargeNavigationTitle("说说")
        .searchable(text: $store.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索说说或 #标签")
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
        .fullScreenCover(item: $viewing) { selection in
            MediaViewer(items: selection.items, initialIndex: selection.initialIndex)
                .collectionZoomDestination(id: selection.sourceID, namespace: imageZoom, enabled: !reduceMotion)
        }
        .confirmationDialog("移到回收站？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("移到回收站", role: .destructive) {
                if let post = deleting { change(post, to: .deleted) }
                deleting = nil
            }
        } message: { Text("可以在个人中心的回收站恢复说说。") }
        .task {
            library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
            await store.loadIfNeeded()
            library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
        }
        .refreshable {
            await store.refresh()
            library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
        }
        .onChange(of: pending.committedRevision) {
            Task {
                await store.refresh()
                library.syncTalks(store.posts, authoritative: store.hasRemoteSnapshot)
            }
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
            selectedTag: selectedTag,
            canManage: canPublish,
            onTapTag: { tag in
                Haptics.selection()
                selectedTag = (selectedTag == tag ? nil : tag)
            },
            edit: { editing = post },
            changeState: { newState in change(post, to: newState) },
            delete: { deleting = post },
            imageZoom: imageZoom,
            openImage: { index in viewing = TalkGallerySelection(post: post, index: index) }
        )
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                Haptics.light()
                editing = post
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(Color.appAccent)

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
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deleting = post
            } label: {
                Label("删除", systemImage: "trash")
            }

            Button {
                change(post, to: state == .published ? .unpublished : .published)
            } label: {
                Label(
                    state == .published ? "下架" : "发表",
                    systemImage: state == .published ? "arrow.down.circle" : "paperplane"
                )
            }
            .tint(state == .published ? .orange : .green)

            Button {
                Haptics.light()
                editing = post
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            .tint(Color.appAccent)
        }
        .listRowInsets(EdgeInsets(top: 7, leading: 18, bottom: 7, trailing: 18))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private var emptyView: some View {
        if !searchTerm.isEmpty {
            ContentUnavailableView.search(text: searchTerm)
        } else if let selectedTag {
            ContentUnavailableView(
                "没有包含 #\(selectedTag) 的说说",
                systemImage: "number",
                description: Text("点按「全部」或切换其他标签查看全部说说。")
            )
        } else if let statusFilter {
            ContentUnavailableView("暂无\(statusFilter.title)的说说", systemImage: "text.bubble")
        } else {
            ContentUnavailableView(
                "这里还没有说说",
                systemImage: "text.bubble",
                description: Text("点击右上角写说说，支持使用 #标签 归类灵感与日常。")
            )
        }
    }

    private var filters: some View {
        CollectionFilterBar {
            CollectionFilterChip(title: "全部", isSelected: statusFilter == nil && selectedTag == nil) {
                statusFilter = nil
                selectedTag = nil
            }
            .accessibilityIdentifier("talk-filter-all")

            filterChip(.published)
            filterChip(.unpublished)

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

    private func filterChip(_ status: ContentStatusFilter) -> some View {
        CollectionFilterChip(title: status.title, isSelected: statusFilter == status) {
            statusFilter = (statusFilter == status ? nil : status)
        }
        .accessibilityIdentifier("talk-filter-\(status.rawValue)")
    }

    @ToolbarContentBuilder
    private var composeToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { composeButton }
    }

    private var composeButton: some View {
        Button {
            Haptics.light()
            composer = true
        } label: {
            ToolbarActionIcon("写说说", systemImage: "plus.bubble")
        }
        .accessibilityLabel("写说说")
        .accessibilityIdentifier("compose-talk")
        .disabled(pending.isCommitting)
    }

    private func showNotice(_ text: String) {
        withAnimation(.snappy(duration: 0.25)) { notice = text }
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.25)) {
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
    let selectedTag: String?
    let canManage: Bool
    let onTapTag: (String) -> Void
    let edit: () -> Void
    let changeState: (ContentStatusFilter) -> Void
    let delete: () -> Void
    let imageZoom: Namespace.ID
    let openImage: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                AsyncImage(url: avatarURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Image(systemName: "person.fill").resizable().scaledToFit().padding(8).foregroundStyle(.secondary) }
                }
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(0.06), in: Circle()).clipShape(Circle())
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(authorName.isEmpty ? "skqfly" : authorName).font(.subheadline.weight(.semibold))
                    Text(post.date, format: .dateTime.year().month().day())
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Spacer()

                if isPublishing {
                    HStack(spacing: 6) {
                        Text("推送中 \(Int((publishFraction * 100).rounded()))%")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        RingProgressView(progress: publishFraction, state: .active, size: 22)
                    }
                } else {
                    actionMenu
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

                if let pendingBadge, !isPublishing {
                    Text(pendingBadge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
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
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(active ? .white : Color.teal)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(
                                            active ? Color.teal : Color.teal.opacity(colorScheme == .dark ? 0.18 : 0.11),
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
                    Label("\(post.images.count)", systemImage: "square.on.square")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(18)
        .collectionSurface(radius: 22)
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
        .accessibilityIdentifier("talk-status-badge-\(post.id)")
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

    // MARK: - Action Menu

    private var actionMenu: some View {
        Menu {
            Button("编辑", systemImage: "pencil", action: edit)
            if state == .published {
                Button("下架到未发表", systemImage: "arrow.down.circle") { changeState(.unpublished) }
            } else {
                Button("发表", systemImage: "arrow.up.circle") { changeState(.published) }
            }
            Button("移到回收站", systemImage: "trash", role: .destructive, action: delete)
            if !canManage {
                Section {
                    Text("登录 GitHub 后可推送到线上网站")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 24)
                .background(Color.primary.opacity(0.055), in: Capsule())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("说说操作")
        .accessibilityIdentifier("talk-actions-\(post.id)")
    }
}

private struct TalkImageGrid: View {
    let images: [TalkImage]
    let postID: String
    let imageZoom: Namespace.ID
    let open: (Int) -> Void
    @Environment(\.offlineWebsite) private var offlineWebsite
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
            Color.appSurface.aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    if let url = image.url {
                        Group {
                            if url.isFileURL { LocalPhotoImage(url: url) }
                            else if let local = offlineWebsite?.imageURL(for: url) { LocalPhotoImage(url: local) }
                            else {
                                AsyncImage(url: url) { phase in
                                    if let loaded = phase.image { loaded.resizable().scaledToFill() }
                                    else { Color.secondary.opacity(0.12).overlay { Image(systemName: "photo").foregroundStyle(.secondary) } }
                                }
                            }
                        }.allowsHitTesting(false)
                    }
                }
                .clipped().clipShape(.rect(cornerRadius: 9)).contentShape(.rect)
                .collectionZoomSource(id: TalkGallerySelection.sourceID(postID: postID, index: index), namespace: imageZoom)
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityLabel("查看第\(index + 1)张图片")
        .accessibilityIdentifier("talk-image-\(index)")
    }
}
