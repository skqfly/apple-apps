import SwiftUI

@MainActor
struct TrashScreen: View {
    let library: ContentLibraryStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var filter: TrashFilter = .all
    @State private var purgeTarget: PurgeConfirmation?
    @State private var isPurgeAlertPresented = false
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?
    @State private var showsFilterMenu = false

    enum TrashFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case blogs = "文章"
        case photos = "照片"
        case talks = "说说"
        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .all: return "square.grid.2x2"
            case .blogs: return "doc.text"
            case .photos: return "photo"
            case .talks: return "text.bubble"
            }
        }
    }

    private enum PurgeConfirmation {
        case all(Int)
        case blog(BlogPost)
        case photo(WebsitePhoto)
        case talk(TalkPost)

        var title: String {
            switch self {
            case .all: return "确定清空回收站？"
            case .blog: return "彻底删除这篇文章？"
            case .photo: return "彻底删除这张照片？"
            case .talk: return "彻底删除这条说说？"
            }
        }

        var confirmTitle: String {
            switch self {
            case .all: return "清空全部内容"
            case .blog, .photo, .talk: return "彻底删除"
            }
        }

        var message: String {
            switch self {
            case .all(let count):
                return "将彻底删除回收站里的 \(count) 项内容，此操作无法撤销。"
            case .blog:
                return "文章草稿及其本地图片将永久抹除，无法再恢复。"
            case .photo:
                return "照片将从本地永久抹除，无法再恢复。"
            case .talk:
                return "说说及其本地图片将永久抹除，无法再恢复。"
            }
        }
    }

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }
    private var swipeRestoreTint: Color {
        colorScheme == .dark ? Color(white: 0.28) : AppTheme.lightAccentColor
    }
    private var destructiveColor: Color {
        colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive
    }

    private var deletedBlogs: [BlogPost] {
        library.blogs(in: .deleted)
    }

    private var deletedPhotos: [WebsitePhoto] {
        library.photos(in: .deleted)
    }

    private var deletedTalks: [TalkPost] {
        library.talks(in: .deleted)
    }

    private var totalCount: Int {
        deletedBlogs.count + deletedPhotos.count + deletedTalks.count
    }

    private var filteredBlogs: [BlogPost] {
        (filter == .all || filter == .blogs) ? deletedBlogs : []
    }

    private var filteredPhotos: [WebsitePhoto] {
        (filter == .all || filter == .photos) ? deletedPhotos : []
    }

    private var filteredTalks: [TalkPost] {
        (filter == .all || filter == .talks) ? deletedTalks : []
    }

    private var lastVisibleSection: TrashFilter? {
        if !filteredTalks.isEmpty { return .talks }
        if !filteredPhotos.isEmpty { return .photos }
        if !filteredBlogs.isEmpty { return .blogs }
        return nil
    }

    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
    }

    var body: some View {
        List {
            if totalCount == 0 {
                emptyStateSection
            } else {
                if filter != .all {
                    Section {
                        activeFilterBar
                            .transition(.motionChip(reduceMotion: reduceMotion))
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                if filteredBlogs.isEmpty && filteredPhotos.isEmpty && filteredTalks.isEmpty {
                    filteredEmptySection
                } else {
                    if !filteredBlogs.isEmpty {
                        blogsSection
                    }
                    if !filteredPhotos.isEmpty {
                        photosSection
                    }
                    if !filteredTalks.isEmpty {
                        talksSection
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("回收站")
        .safeAreaInset(edge: .top, spacing: 0) {
            if let notice {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .liquidGlassCapsule(interactive: false)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .overlay {
            MotionAnchoredMenuOverlay(
                isPresented: $showsFilterMenu,
                origin: .topTrailing,
                topInset: 6,
                horizontalInset: 16,
                width: 212
            ) {
                MotionMenuSectionHeader(title: "按类型筛选")
                ForEach(TrashFilter.allCases) { item in
                    let isSelected = filter == item
                    let itemCount = count(for: item)
                    MotionMenuRowButton(
                        title: "\(item.rawValue)（\(itemCount)）",
                        systemImage: item.systemImage,
                        isSelected: isSelected
                    ) {
                        Haptics.selection()
                        showsFilterMenu = false
                        withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                            filter = item
                        }
                    }
                    .accessibilityIdentifier("trash-filter-\(item.id)")
                }

                if filter != .all {
                    Divider().padding(.vertical, 3)
                    MotionMenuRowButton(title: "显示全部内容", systemImage: "xmark.circle") {
                        Haptics.selection()
                        showsFilterMenu = false
                        withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                            filter = .all
                        }
                    }
                }
            }
        }
        .toolbar {
            if totalCount > 0 {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    filterMenu

                    Button(role: .destructive) {
                        Haptics.medium()
                        confirmPurge(.all(totalCount))
                    } label: {
                        ToolbarActionIcon("清空", systemImage: "trash")
                    }
                    .accessibilityIdentifier("trash-purge-all")
                }
            }
        }
        .alert(
            purgeTarget?.title ?? "确定清空回收站？",
            isPresented: $isPurgeAlertPresented,
            presenting: purgeTarget
        ) { target in
            Button("取消", role: .cancel) { }
            Button(target.confirmTitle, role: .destructive) {
                performPurge(target)
            }
        } message: { target in
            Text(target.message)
        }
        .onChange(of: totalCount) { _, next in
            if next == 0 && filter != .all {
                filter = .all
            }
        }
        .onDisappear {
            noticeTask?.cancel()
        }
    }

    // MARK: - Top-Right Filter Menu & Active Filter Bar

    private var filterMenu: some View {
        Button {
            Haptics.light()
            showsFilterMenu.toggle()
        } label: {
            ToolbarActionIcon(
                "筛选",
                systemImage: filter == .all
                    ? "line.3.horizontal.decrease"
                    : "line.3.horizontal.decrease.circle.fill"
            )
        }
        .accessibilityLabel(filter == .all ? "筛选" : "已筛选：\(filter.rawValue)")
        .accessibilityIdentifier("trash-filter-menu")
    }

    private var activeFilterBar: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.selection()
                withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                    filter = .all
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: filter.systemImage)
                        .font(.caption2.weight(.semibold))
                    Text(filter.rawValue)
                        .font(.caption.weight(.semibold))
                    Text("\(count(for: filter))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .opacity(0.76)
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .opacity(0.82)
                }
                .foregroundStyle(onAccent)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(accent, in: Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("移除筛选：\(filter.rawValue)")
            .accessibilityIdentifier("trash-clear-filter")

            Spacer(minLength: 0)

            Button("显示全部") {
                Haptics.selection()
                withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                    filter = .all
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }

    private func count(for item: TrashFilter) -> Int {
        switch item {
        case .all: return totalCount
        case .blogs: return deletedBlogs.count
        case .photos: return deletedPhotos.count
        case .talks: return deletedTalks.count
        }
    }

    // MARK: - Empty States

    private var emptyStateSection: some View {
        Section {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                        .frame(width: 52, height: 52)
                    Image(systemName: "trash.slash")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)

                Text("回收站是空的")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text("删除的文章、照片和说说会暂时保留在这里，随时可以恢复或彻底清空。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .listRowBackground(Color.clear)
        }
    }

    private var filteredEmptySection: some View {
        Section {
            HStack(spacing: 12) {
                MonochromeFormIcon(systemImage: "tray")
                Text("当前分类下没有已删除内容")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button("显示全部") {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                        filter = .all
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(accent)
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Content Sections

    private var blogsSection: some View {
        Section {
            ForEach(Array(filteredBlogs.enumerated()), id: \.element.id) { index, blog in
                blogRow(blog)
                    .motionStaggeredEntrance(index: index)
                    .contextMenu {
                        rowContextMenu(
                            onRestore: { restore(blog: blog) },
                            onPurge: { confirmPurge(.blog(blog)) }
                        )
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            Haptics.selection()
                            restore(blog: blog)
                        } label: {
                            Label("恢复", systemImage: "arrow.uturn.backward")
                        }
                        .tint(swipeRestoreTint)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Haptics.light()
                            confirmPurge(.blog(blog))
                        } label: {
                            Label("彻底删除", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("文章（\(filteredBlogs.count)）")
        } footer: {
            if lastVisibleSection == .blogs {
                trashFooterNote
            }
        }
    }

    private var photosSection: some View {
        Section {
            ForEach(Array(filteredPhotos.enumerated()), id: \.element.id) { index, photo in
                photoRow(photo)
                    .motionStaggeredEntrance(index: index)
                    .contextMenu {
                        rowContextMenu(
                            onRestore: { restore(photo: photo) },
                            onPurge: { confirmPurge(.photo(photo)) }
                        )
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            Haptics.selection()
                            restore(photo: photo)
                        } label: {
                            Label("恢复", systemImage: "arrow.uturn.backward")
                        }
                        .tint(swipeRestoreTint)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Haptics.light()
                            confirmPurge(.photo(photo))
                        } label: {
                            Label("彻底删除", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("照片（\(filteredPhotos.count)）")
        } footer: {
            if lastVisibleSection == .photos {
                trashFooterNote
            }
        }
    }

    private var talksSection: some View {
        Section {
            ForEach(Array(filteredTalks.enumerated()), id: \.element.id) { index, talk in
                talkRow(talk)
                    .motionStaggeredEntrance(index: index)
                    .contextMenu {
                        rowContextMenu(
                            onRestore: { restore(talk: talk) },
                            onPurge: { confirmPurge(.talk(talk)) }
                        )
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            Haptics.selection()
                            restore(talk: talk)
                        } label: {
                            Label("恢复", systemImage: "arrow.uturn.backward")
                        }
                        .tint(swipeRestoreTint)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Haptics.light()
                            confirmPurge(.talk(talk))
                        } label: {
                            Label("彻底删除", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("说说（\(filteredTalks.count)）")
        } footer: {
            if lastVisibleSection == .talks {
                trashFooterNote
            }
        }
    }

    private var trashFooterNote: some View {
        Text("恢复后的内容将回到「未发表」或「已下架」状态；右滑快速恢复，左滑可彻底删除。")
    }

    // MARK: - Rows

    private func blogRow(_ blog: BlogPost) -> some View {
        rowLayout {
            VStack(alignment: .leading, spacing: 4) {
                Text(blog.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if !blog.description.isEmpty {
                    Text(blog.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if (blog.category?.isEmpty == false) || blog.date != .distantPast {
                    HStack(spacing: 6) {
                        if let category = blog.category, !category.isEmpty {
                            Text(category)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                    in: Capsule()
                                )
                        }
                        if blog.date != .distantPast {
                            Text(blog.date, format: .dateTime.year().month().day())
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingActions(
                onRestore: { restore(blog: blog) },
                onPurge: { confirmPurge(.blog(blog)) }
            )
        }
        .padding(.vertical, 3)
    }

    private func photoRow(_ photo: WebsitePhoto) -> some View {
        rowLayout {
            HStack(alignment: .center, spacing: 12) {
                Color.clear
                    .frame(width: 52, height: 52)
                    .overlay {
                        GeometryReader { geo in
                            if let local = library.localPreviewURL(for: photo.id) {
                                LocalPhotoImage(url: local)
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()
                            } else {
                                RemotePhotoImage(url: photo.preview, allowsRetry: false)
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()
                            }
                        }
                    }
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                lineWidth: 0.6
                            )
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(photo.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text("\(photo.width) × \(photo.height)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            trailingActions(
                onRestore: { restore(photo: photo) },
                onPurge: { confirmPurge(.photo(photo)) }
            )
        }
        .padding(.vertical, 3)
    }

    private func talkRow(_ talk: TalkPost) -> some View {
        let summaryText = talk.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return rowLayout {
            VStack(alignment: .leading, spacing: 5) {
                Text(summaryText.isEmpty ? "图片说说（\(talk.images.count) 张）" : summaryText)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Text(talk.date, format: .dateTime.year().month().day())
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                if !talk.images.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(Array(talk.images.prefix(3).enumerated()), id: \.offset) { _, img in
                            if let url = img.url {
                                Color.clear
                                    .frame(width: 36, height: 36)
                                    .overlay {
                                        if url.isFileURL {
                                            LocalPhotoImage(url: url)
                                                .scaledToFill()
                                                .frame(width: 36, height: 36)
                                                .clipped()
                                        } else {
                                            AsyncImage(url: url) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                            }
                                            .frame(width: 36, height: 36)
                                            .clipped()
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(
                                                colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                                lineWidth: 0.6
                                            )
                                    }
                            }
                        }
                        if talk.images.count > 3 {
                            Text("+\(talk.images.count - 3)")
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.leading, 2)
                        }
                    }
                    .padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingActions(
                onRestore: { restore(talk: talk) },
                onPurge: { confirmPurge(.talk(talk)) }
            )
        }
        .padding(.vertical, 3)
    }

    private func trailingActions(
        onRestore: @escaping () -> Void,
        onPurge: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Button {
                Haptics.selection()
                onRestore()
            } label: {
                Text("恢复")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10),
                                lineWidth: 0.6
                            )
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityLabel("恢复")

            Button(role: .destructive) {
                Haptics.light()
                onPurge()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(destructiveColor.opacity(colorScheme == .dark ? 0.85 : 0.78))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("彻底删除")
        }
    }

    @ViewBuilder
    private func rowContextMenu(
        onRestore: @escaping () -> Void,
        onPurge: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            onRestore()
        } label: {
            Label("恢复", systemImage: "arrow.uturn.backward")
        }

        Divider()

        Button(role: .destructive) {
            Haptics.light()
            onPurge()
        } label: {
            Label("彻底删除", systemImage: "trash")
        }
    }

    // MARK: - Actions

    private func confirmPurge(_ target: PurgeConfirmation) {
        purgeTarget = target
        isPurgeAlertPresented = true
    }

    private func performPurge(_ target: PurgeConfirmation) {
        switch target {
        case .all:
            purgeAll()
        case .blog(let blog):
            purge(blog: blog)
        case .photo(let photo):
            purge(photo: photo)
        case .talk(let talk):
            purge(talk: talk)
        }
    }

    private func restore(blog: BlogPost) {
        do {
            try library.restoreBlog(blog)
            showNotice("文章已恢复到「未发表」，可在博客页继续编辑或上架")
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func restore(photo: WebsitePhoto) {
        do {
            try library.restorePhoto(photo)
            showNotice("照片已恢复到「已下架」，可在照片页查看")
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func restore(talk: TalkPost) {
        do {
            try library.restoreTalk(talk)
            showNotice("说说已恢复到「未发表」")
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func purge(blog: BlogPost) {
        do {
            try library.purgeBlog(blog)
            showNotice("文章已彻底删除")
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func purge(photo: WebsitePhoto) {
        do {
            try library.purgePhoto(photo)
            showNotice("照片已彻底删除")
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func purge(talk: TalkPost) {
        do {
            try library.purgeTalk(talk)
            showNotice("说说已彻底删除")
        } catch {
            showNotice(error.localizedDescription)
        }
    }

    private func purgeAll() {
        let count = totalCount
        for b in deletedBlogs { try? library.purgeBlog(b) }
        for p in deletedPhotos { try? library.purgePhoto(p) }
        for t in deletedTalks { try? library.purgeTalk(t) }
        Haptics.success()
        showNotice("已清空回收站全部 \(count) 项内容")
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        withAnimation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion)) { notice = text }
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.shared.exitAnimation(for: .toast, reduceMotion: reduceMotion)) {
                if notice == text { notice = nil }
            }
        }
    }
}
