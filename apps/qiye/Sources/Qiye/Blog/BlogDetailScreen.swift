import SwiftUI

// MARK: - Editorial Wrapping Flow Layout

struct EditorialFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            usedWidth = max(usedWidth, x + size.width)
            lineHeight = max(lineHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: proposal.width ?? usedWidth, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var lines: [[(LayoutSubview, CGSize)]] = []
        var currentLine: [(LayoutSubview, CGSize)] = []
        var lineWidth: CGFloat = 0

        for subview in subviews {
            let rawSize = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let size = CGSize(width: min(rawSize.width, bounds.width), height: rawSize.height)
            let needed = currentLine.isEmpty ? size.width : lineWidth + spacing + size.width
            if !currentLine.isEmpty && needed > bounds.width {
                lines.append(currentLine)
                currentLine = [(subview, size)]
                lineWidth = size.width
            } else {
                currentLine.append((subview, size))
                lineWidth = needed
            }
        }
        if !currentLine.isEmpty { lines.append(currentLine) }

        var y = bounds.minY
        for line in lines {
            let lineHeight = line.map(\.1.height).max() ?? 0
            var x = bounds.minX
            for (subview, size) in line {
                let centeredY = y + (lineHeight - size.height) * 0.5
                subview.place(
                    at: CGPoint(x: x, y: centeredY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += size.width + spacing
            }
            y += lineHeight + lineSpacing
        }
    }
}

// MARK: - Shared longBlog-Inspired Editorial Article View

@MainActor
struct ArticleEditorialView: View {
    struct InlineImageHandler {
        let onSelect: (String) -> Void
    }

    let post: BlogPost
    let blocks: [MarkdownBlock]
    let isDraft: Bool
    var emptyBodyText: String? = nil
    var zoomNamespace: Namespace.ID? = nil
    var inlineImageHandler: InlineImageHandler? = nil
    var onTapCover: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver

    private var trimmedSummary: String {
        post.description.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            editorialHeader
                .id("article-top")

            if post.hasCustomCover, let url = post.imageURL {
                coverHero(url: url, alt: post.imageAlt)
                    .padding(.top, 14)
            }

            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.075))
                .frame(height: 0.75)
                .padding(.vertical, 16)

            if blocks.isEmpty, let emptyBodyText {
                Text(emptyBodyText)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
            } else {
                MarkdownBlocks(
                    blocks: blocks,
                    baseURL: post.websiteURL,
                    zoomNamespace: zoomNamespace,
                    onSelectImage: inlineImageHandler?.onSelect
                )
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 52)
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private var editorialHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(post.title)
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            // Whisper-quiet editorial metadata line (date · category · reading time)
            EditorialFlowLayout(spacing: 6, lineSpacing: 6) {
                if isDraft {
                    HStack(spacing: 4) {
                        Circle()
                            .strokeBorder(Color.secondary, lineWidth: 1.2)
                            .frame(width: 6, height: 6)
                        Text("未发表草稿")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary.opacity(0.78))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065),
                        in: Capsule()
                    )
                }

                if post.date != .distantPast {
                    Text(post.date, format: .dateTime.year().month().day())
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let category = post.category, !category.isEmpty {
                    if post.date != .distantPast {
                        Text("·")
                            .font(.footnote)
                            .foregroundStyle(.quaternary)
                    }
                    Text(category)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary.opacity(0.72))
                }

                Text("·")
                    .font(.footnote)
                    .foregroundStyle(.quaternary)

                Text("约 \(post.estimatedReadingMinutes) 分钟")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 12)

            if !post.tags.isEmpty {
                EditorialFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(post.tags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.05),
                                in: Capsule()
                            )
                    }
                }
                .padding(.top, 12)
            }

            if !trimmedSummary.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.24 : 0.18))
                        .frame(width: 2.5)

                    Text(trimmedSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
            }
        }
    }

    @ViewBuilder
    private func coverHero(url: URL, alt: String?) -> some View {
        let local = url.isFileURL ? url : (localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url))
        let trimmedAlt = alt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let showsCaption = !trimmedAlt.isEmpty
            && trimmedAlt != BlogPost.defaultImageAlt
            && trimmedAlt != post.title

        VStack(spacing: 8) {
            if let local, local.pathExtension.lowercased() == "svg" {
                DirectorySVG(url: local) { Color.clear }
                    .frame(height: 215)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                let imageCard = Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04)
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .overlay {
                        GeometryReader { geometry in
                            Group {
                                if let local {
                                    LocalPhotoImage(url: local, contentMode: .fill, maximumPixelSize: 1_600)
                                } else {
                                    RemotePhotoImage(url: url, contentMode: .fill, allowsRetry: false, maximumPixelSize: 1_600)
                                }
                            }
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                        }
                        .allowsHitTesting(false)
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                lineWidth: 0.75
                            )
                            .allowsHitTesting(false)
                    }
                    .shadow(
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.05),
                        radius: 14, y: 4
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .photoHeroSource(
                        id: "cover-\(post.id)",
                        cornerRadius: 16,
                        contentMode: .fill
                    )

                if let onTapCover {
                    Button {
                        onTapCover()
                    } label: {
                        imageCard
                    }
                    .buttonStyle(CollectionPressStyle())
                    .accessibilityLabel(trimmedAlt.isEmpty ? "文章封面图" : trimmedAlt)
                    .accessibilityHint("轻点全屏缩放查看")
                    .accessibilityIdentifier("blog-cover-image")
                } else {
                    imageCard
                        .accessibilityLabel(trimmedAlt.isEmpty ? "文章封面图" : trimmedAlt)
                }
            }

            if showsCaption {
                Text(trimmedAlt)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
        }
    }
}

// MARK: - Blog Detail Screen

@MainActor
struct BlogDetailScreen: View {
    let post: BlogPost
    var library: ContentLibraryStore? = nil
    var canPublish: Bool = false
    var existingCategories: [String] = []
    var existingTags: [String] = []
    var defaultAuthor: String = "skqfly"

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.photoLightbox) private var photoLightbox

    @State private var activeMedia: ArticleMediaGallery?
    @State private var activeMediaSourceID: String?
    @State private var showingEditor = false
    @State private var confirmsTrash = false
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?
    @Namespace private var articleImageZoom

    private struct ArticleMediaGallery: Identifiable {
        let id = UUID()
        let items: [MediaViewerItem]
        let initialIndex: Int
        let sourceID: String
    }

    private var currentPost: BlogPost {
        library?.visibleBlogs().first(where: { $0.path == post.path }) ?? post
    }

    private var currentState: ContentStatusFilter {
        library?.stateOfBlog(currentPost.path) ?? .published
    }

    var body: some View {
        let active = currentPost
        let blocks = MarkdownBlock.parse(active.body)
        ScrollView {
            VStack(spacing: 0) {
                ArticleEditorialView(
                    post: active,
                    blocks: blocks,
                    isDraft: currentState == .unpublished,
                    emptyBodyText: nil,
                    zoomNamespace: articleImageZoom,
                    inlineImageHandler: ArticleEditorialView.InlineImageHandler { itemID in
                        openArticleMedia(startingAtID: itemID, post: active, blocks: blocks)
                    },
                    onTapCover: {
                        Haptics.light()
                        openArticleMedia(startingAtID: "cover-\(active.id)", post: active, blocks: blocks)
                    }
                )
            }
        }
        .appPageBackground()
        .appNavigationTitle("博客")
        .safeAreaInset(edge: .top, spacing: 0) {
            if let notice {
                Text(notice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .liquidGlassCapsule(interactive: false)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                    .padding(.horizontal, AppPageLayout.horizontalInset)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .onDisappear { noticeTask?.cancel() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let library {
                    Button {
                        Haptics.light()
                        showingEditor = true
                    } label: {
                        ToolbarActionIcon("编辑文章", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("blog-detail-edit")

                    ShareLink(item: active.websiteURL) {
                        ToolbarActionIcon("分享", systemImage: "square.and.arrow.up")
                    }

                    Menu {
                        Section(currentState.title) {
                            if currentState == .published {
                                Button {
                                    updateState(.unpublished, in: library)
                                } label: {
                                    Label("下架到未发表", systemImage: "arrow.down.doc")
                                }
                            } else {
                                Button {
                                    updateState(.published, in: library)
                                } label: {
                                    Label("上架发表", systemImage: "arrow.up.doc")
                                }
                            }

                            Link(destination: active.websiteURL) {
                                Label("在浏览器打开", systemImage: "safari")
                            }
                        }

                        Section {
                            Button(role: .destructive) {
                                confirmsTrash = true
                            } label: {
                                Label("移到回收站", systemImage: "trash")
                            }
                        }
                    } label: {
                        ToolbarActionIcon("更多操作", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("blog-detail-more")
                } else {
                    ShareLink(item: active.websiteURL) {
                        ToolbarActionIcon("分享", systemImage: "square.and.arrow.up")
                    }

                    Link(destination: active.websiteURL) {
                        ToolbarActionIcon("在浏览器打开", systemImage: "safari")
                    }
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            if let library {
                let mergedCategories = BlogCategoryRegistry.mergedCategories(
                    with: existingCategories + library.visibleBlogs().compactMap(\.category)
                )
                BlogEditorSheet(
                    post: active,
                    library: library,
                    existingCategories: mergedCategories,
                    existingTags: existingTags,
                    defaultAuthor: defaultAuthor
                ) { _, state in
                    showNotice(state == .published ? "已保存修改并加入发布队列，可在首页一键推送" : "已保存为未发表草稿")
                }
                .environment(\.photoLightbox, nil)
            }
        }
        .alert("移到回收站？", isPresented: $confirmsTrash) {
            Button("移到回收站", role: .destructive) {
                if let library {
                    try? library.setBlogState(active, to: .deleted)
                    Haptics.medium()
                    dismiss()
                }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("文章将移入个人中心回收站；若已在线上发表，推送后将从网站移除。")
        }
        .fullScreenCover(item: $activeMedia, onDismiss: { activeMediaSourceID = nil }) { gallery in
            MediaViewer(
                items: gallery.items,
                initialIndex: gallery.initialIndex,
                onIndexChange: { newIndex in
                    if gallery.items.indices.contains(newIndex) {
                        activeMediaSourceID = gallery.items[newIndex].id
                    }
                }
            )
            .collectionZoomDestination(
                id: activeMediaSourceID ?? gallery.sourceID,
                namespace: articleImageZoom,
                enabled: !reduceMotion
            )
        }
    }

    private func openArticleMedia(startingAtID targetID: String, post: BlogPost, blocks: [MarkdownBlock]) {
        var galleryItems: [MediaViewerItem] = []
        if post.hasCustomCover,
           let coverURL = post.imageURL,
           coverURL.pathExtension.lowercased() != "svg" {
            galleryItems.append(MediaViewerItem(id: "cover-\(post.id)", url: coverURL))
        }
        galleryItems.append(contentsOf: MarkdownBlocks.mediaItems(in: blocks, baseURL: post.websiteURL))
        guard !galleryItems.isEmpty else { return }
        let startIndex = galleryItems.firstIndex { $0.id == targetID } ?? 0
        let resolvedSourceID = galleryItems[startIndex].id
        if let photoLightbox {
            photoLightbox.present(
                items: galleryItems,
                initialIndex: startIndex
            )
        } else {
            activeMediaSourceID = resolvedSourceID
            activeMedia = ArticleMediaGallery(items: galleryItems, initialIndex: startIndex, sourceID: resolvedSourceID)
        }
    }

    private func updateState(_ target: ContentStatusFilter, in library: ContentLibraryStore) {
        do {
            try library.setBlogState(currentPost, to: target)
            Haptics.selection()
            showNotice(target == .published ? "已设为上架发表，可在首页一键推送" : "已下架到未发表")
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

private extension View {
    @ViewBuilder
    func optionalCollectionZoomSource(id: String, namespace: Namespace.ID?) -> some View {
        if let namespace {
            collectionZoomSource(id: id, namespace: namespace)
        } else {
            self
        }
    }
}
