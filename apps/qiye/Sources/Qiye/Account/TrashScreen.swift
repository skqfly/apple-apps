import SwiftUI

@MainActor
struct TrashScreen: View {
    let library: ContentLibraryStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: TrashFilter = .all
    @State private var confirmsPurgeAll = false
    @State private var blogToPurge: BlogPost?
    @State private var photoToPurge: WebsitePhoto?
    @State private var talkToPurge: TalkPost?
    @State private var notice: String?

    enum TrashFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case blogs = "文章"
        case photos = "照片"
        case talks = "说说"
        var id: String { rawValue }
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

    var body: some View {
        List {
            if totalCount == 0 {
                emptyStateSection
            } else {
                filterSection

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
                    .transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .toolbar {
            if totalCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        Haptics.medium()
                        confirmsPurgeAll = true
                    } label: {
                        ToolbarActionIcon("清空", systemImage: "trash")
                    }
                }
            }
        }
        .confirmationDialog("确定清空回收站？", isPresented: $confirmsPurgeAll, titleVisibility: .visible) {
            Button("清空全部内容", role: .destructive) {
                purgeAll()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("将彻底删除回收站里的 \(totalCount) 项内容，此操作无法撤销。")
        }
        .confirmationDialog("彻底删除这篇文章？", isPresented: Binding(get: { blogToPurge != nil }, set: { if !$0 { blogToPurge = nil } }), titleVisibility: .visible) {
            Button("彻底删除", role: .destructive) {
                if let blog = blogToPurge {
                    purge(blog: blog)
                }
                blogToPurge = nil
            }
        } message: {
            Text("文章草稿及其本地图片将永久抹除，无法再恢复。")
        }
        .confirmationDialog("彻底删除这张照片？", isPresented: Binding(get: { photoToPurge != nil }, set: { if !$0 { photoToPurge = nil } }), titleVisibility: .visible) {
            Button("彻底删除", role: .destructive) {
                if let photo = photoToPurge {
                    purge(photo: photo)
                }
                photoToPurge = nil
            }
        } message: {
            Text("照片将从本地永久抹除，无法再恢复。")
        }
        .confirmationDialog("彻底删除这条说说？", isPresented: Binding(get: { talkToPurge != nil }, set: { if !$0 { talkToPurge = nil } }), titleVisibility: .visible) {
            Button("彻底删除", role: .destructive) {
                if let talk = talkToPurge {
                    purge(talk: talk)
                }
                talkToPurge = nil
            }
        } message: {
            Text("说说及其本地图片将永久抹除，无法再恢复。")
        }
    }

    // MARK: - Filter Section

    private var filterSection: some View {
        Section {
            EditorialFlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(TrashFilter.allCases) { item in
                    let isSelected = filter == item
                    let count = count(for: item)
                    Button {
                        Haptics.selection()
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                            filter = item
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.rawValue)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                            Text(count.formatted())
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .opacity(isSelected ? 0.85 : 0.72)
                        }
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? onAccent : .primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? accent : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(item.rawValue)，\(count) 项")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("筛选")
        } footer: {
            Text("恢复后的内容将回到「未发表」或「已下架」状态，可继续编辑或重新上架；彻底删除后无法撤销。")
        }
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
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                        .frame(width: 68, height: 68)
                    Image(systemName: "trash.slash")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)

                Text("回收站是空的")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text("在博客、照片墙或说说流中移到回收站的内容，会安全保留在这里，随时可以找回或清空。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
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
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: - Content Sections

    private var blogsSection: some View {
        Section {
            ForEach(filteredBlogs) { blog in
                blogRow(blog)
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
                            blogToPurge = blog
                        } label: {
                            Label("彻底删除", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("已删除文章（\(filteredBlogs.count)）")
        }
    }

    private var photosSection: some View {
        Section {
            ForEach(filteredPhotos) { photo in
                photoRow(photo)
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
                            photoToPurge = photo
                        } label: {
                            Label("彻底删除", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("已删除照片（\(filteredPhotos.count)）")
        }
    }

    private var talksSection: some View {
        Section {
            ForEach(filteredTalks) { talk in
                talkRow(talk)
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
                            talkToPurge = talk
                        } label: {
                            Label("彻底删除", systemImage: "trash")
                        }
                    }
            }
        } header: {
            Text("已删除说说（\(filteredTalks.count)）")
        }
    }

    // MARK: - Rows

    private func blogRow(_ blog: BlogPost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if let category = blog.category, !category.isEmpty {
                    MonochromeStatusPill(text: category, tone: .subtle)
                }
                if blog.date != .distantPast {
                    Text(blog.date, format: .dateTime.year().month().day())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            Text(blog.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)

            if !blog.description.isEmpty {
                Text(blog.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            rowActionBar(
                onRestore: { restore(blog: blog) },
                onPurge: { blogToPurge = blog }
            )
        }
        .padding(.vertical, 4)
    }

    private func photoRow(_ photo: WebsitePhoto) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Color.clear
                .frame(width: 68, height: 68)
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
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                            lineWidth: 0.75
                        )
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(photo.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("\(photo.width) × \(photo.height)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                rowActionBar(
                    onRestore: { restore(photo: photo) },
                    onPurge: { photoToPurge = photo }
                )
            }
        }
        .padding(.vertical, 4)
    }

    private func talkRow(_ talk: TalkPost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !talk.description.isEmpty {
                Text(talk.description)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(3)
            }

            Text(talk.date, format: .dateTime.year().month().day())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if !talk.images.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(talk.images.prefix(4).enumerated()), id: \.offset) { _, img in
                        if let url = img.url {
                            Color.clear
                                .frame(width: 48, height: 48)
                                .overlay {
                                    if url.isFileURL {
                                        LocalPhotoImage(url: url)
                                            .scaledToFill()
                                    } else {
                                        AsyncImage(url: url) { image in
                                            image.resizable().scaledToFill()
                                        } placeholder: {
                                            Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
                                        }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                            lineWidth: 0.75
                                        )
                                }
                        }
                    }
                }
            }

            rowActionBar(
                onRestore: { restore(talk: talk) },
                onPurge: { talkToPurge = talk }
            )
        }
        .padding(.vertical, 4)
    }

    private func rowActionBar(
        onRestore: @escaping () -> Void,
        onPurge: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Button {
                Haptics.selection()
                onRestore()
            } label: {
                Label("恢复", systemImage: "arrow.uturn.backward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("恢复")

            Button(role: .destructive) {
                Haptics.light()
                onPurge()
            } label: {
                Label("彻底删除", systemImage: "trash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(destructiveColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Color.red.opacity(colorScheme == .dark ? 0.16 : 0.09),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("彻底删除")

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    // MARK: - Actions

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
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { notice = text }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                if notice == text { notice = nil }
            }
        }
    }
}
