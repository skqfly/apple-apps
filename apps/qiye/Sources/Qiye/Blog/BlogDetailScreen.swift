import SwiftUI

struct BlogDetailScreen: View {
    let post: BlogPost
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewingCover = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let category = post.category, !category.isEmpty {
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
                        if post.date != .distantPast {
                            Text(post.date, format: .dateTime.year().month().day())
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text("· 约 \(post.estimatedReadingMinutes) 分钟")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text(post.title).appContentTitle()

                    if !post.description.isEmpty {
                        Text(post.description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                    }
                }

                if post.hasCustomCover, let url = post.imageURL {
                    coverHero(url: url)
                }

                Divider()

                MarkdownBlocks(post.body, baseURL: post.websiteURL)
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
            // Native iOS 26 / 27 unified dual-icon Liquid Glass capsule
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: post.websiteURL) {
                    ToolbarActionIcon("分享", systemImage: "square.and.arrow.up")
                }

                Link(destination: post.websiteURL) {
                    ToolbarActionIcon("在浏览器打开", systemImage: "safari")
                }
            }
        }
        .fullScreenCover(isPresented: $viewingCover) {
            if let url = post.imageURL {
                MediaViewer(items: [MediaViewerItem(id: "cover-\(post.id)", url: url)])
            }
        }
    }

    @ViewBuilder
    private func coverHero(url: URL) -> some View {
        let local = offlineWebsite?.imageURL(for: url)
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
            .accessibilityLabel(post.imageAlt ?? "文章封面图")
            .accessibilityHint("轻点全屏缩放查看")
        }
    }
}
