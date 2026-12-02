import SwiftUI

@MainActor
struct BlogDetailScreen: View {
    let post: BlogPost
    var library: ContentLibraryStore? = nil
    var canPublish: Bool = false
    var existingCategories: [String] = []
    var existingTags: [String] = []
    var defaultAuthor: String = "skqfly"

    @Environment(\.dismiss) private var dismiss
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewingCover = false
    @State private var showingEditor = false
    @State private var confirmsTrash = false
    @State private var notice: String?

    private var currentPost: BlogPost {
        library?.visibleBlogs().first(where: { $0.path == post.path }) ?? post
    }

    private var currentState: ContentStatusFilter {
        library?.stateOfBlog(currentPost.path) ?? .published
    }

    var body: some View {
        let active = currentPost
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let notice {
                    Text(notice)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule(interactive: false)
                        .transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if currentState == .unpublished {
                            Text("未发表草稿")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.orange)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(colorScheme == .dark ? 0.22 : 0.12), in: Capsule())
                        }

                        if let category = active.category, !category.isEmpty {
                            Text(category)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(
                                    Color.appAccent.opacity(colorScheme == .dark ? 0.22 : 0.10),
                                    in: Capsule()
                                )
                        }
                        if active.date != .distantPast {
                            Text(active.date, format: .dateTime.year().month().day())
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text("· 约 \(active.estimatedReadingMinutes) 分钟")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text(active.title).appContentTitle()

                    if !active.tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(active.tags, id: \.self) { tag in
                                    Text("#\(tag)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.teal)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.teal.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                                }
                            }
                        }
                    }

                    if !active.description.isEmpty {
                        Text(active.description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                    }
                }

                if active.hasCustomCover, let url = active.imageURL {
                    coverHero(url: url, alt: active.imageAlt)
                }

                Divider()

                MarkdownBlocks(active.body, baseURL: active.websiteURL)
                    .lineSpacing(6)
            }
            .padding(.horizontal, AppPageLayout.horizontalInset)
            .padding(.top, AppPageLayout.topInset)
            .padding(.bottom, 32)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .appPageBackground()
        .appNavigationTitle("博客")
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

                        Divider()

                        Button(role: .destructive) {
                            confirmsTrash = true
                        } label: {
                            Label("移到回收站", systemImage: "trash")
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
                BlogEditorSheet(
                    post: active,
                    library: library,
                    existingCategories: existingCategories,
                    existingTags: existingTags,
                    defaultAuthor: defaultAuthor
                ) { _, state in
                    showNotice(state == .published ? "已保存修改并加入发布队列，可在首页一键推送" : "已保存为未发表草稿")
                }
            }
        }
        .confirmationDialog("移到回收站？", isPresented: $confirmsTrash, titleVisibility: .visible) {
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
        .fullScreenCover(isPresented: $viewingCover) {
            if let url = active.imageURL {
                MediaViewer(items: [MediaViewerItem(id: "cover-\(active.id)", url: url)])
            }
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

    @ViewBuilder
    private func coverHero(url: URL, alt: String?) -> some View {
        let local = url.isFileURL ? url : offlineWebsite?.imageURL(for: url)
        if let local, local.pathExtension.lowercased() == "svg" {
            DirectorySVG(url: local) { Color.clear }
                .frame(height: 210)
                .clipShape(.rect(cornerRadius: 18))
        } else {
            Button {
                Haptics.light()
                viewingCover = true
            } label: {
                Group {
                    if let local {
                        LocalPhotoImage(url: local, maximumPixelSize: 1_600)
                    } else {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                Color.secondary.opacity(0.08)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 210)
                .clipped()
                .clipShape(.rect(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                            lineWidth: 1
                        )
                }
            }
            .buttonStyle(CollectionPressStyle())
            .accessibilityLabel(alt ?? "文章封面图")
            .accessibilityHint("轻点全屏缩放查看")
        }
    }
}
