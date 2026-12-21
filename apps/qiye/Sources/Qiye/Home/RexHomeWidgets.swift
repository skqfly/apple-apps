import SwiftUI

// MARK: - 1. Rex Backdrop-Feature Cinematic Essay Hero

/// Full-bleed editorial Hero modeled on Rex 1.2's `app-backdrop-feature.html`:
/// - When a custom cover exists: edge-to-edge artwork + 25° diagonal dark vignette
///   (`linear-gradient(25deg, #000e 0%, transparent 79%)`) + frosted top badges +
///   high-contrast bottom-left editorial copy + 1px inner border.
/// - Without a cover: elevated atmospheric typographic hero card with architectural
///   quote watermark and crisp metadata footer.
@MainActor
struct RexBackdropFeatureHeroCard: View {
    let post: BlogPost
    let excerpt: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var preferences: DesignPreferences { .shared }
    private var isReduced: Bool {
        preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency)
    }

    var body: some View {
        if post.hasCustomCover, let coverURL = post.imageURL {
            coverHeroCard(url: coverURL)
        } else {
            typographicEditorialHeroCard
        }
    }

    // MARK: Full-Bleed Cover Variant (Rex `backdrop-feature`)

    private func coverHeroCard(url: URL) -> some View {
        let heroHeight: CGFloat = typeSize.isAccessibilitySize ? 276 : QiyeSize.heroCardHeight
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.hero, style: .continuous)

        return VStack(alignment: .leading, spacing: 0) {
            coverTopBadgeRow

            Spacer(minLength: 18)

            coverBottomCopyBlock
        }
        .padding(QiyeSpacing.featuredCardPadding)
        .frame(maxWidth: .infinity, minHeight: heroHeight, alignment: .bottomLeading)
        .background {
            ZStack {
                Color(red: 0.08, green: 0.09, blue: 0.12)

                // 1. Edge-to-edge cover artwork constrained strictly to resolved card bounds
                heroArtworkLayer(url: url)

                // 2. Subtle top scrim so frosted metadata badges stay legible over bright skies
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.32),
                        Color.black.opacity(0.08),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.42)
                )

                // 3. Rex signature ~25° diagonal vignette gradient (`#000e 0%, transparent 79%`)
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.90), location: 0.00),
                        .init(color: Color.black.opacity(0.68), location: 0.34),
                        .init(color: Color.black.opacity(0.28), location: 0.62),
                        .init(color: .clear, location: 0.86)
                    ],
                    startPoint: UnitPoint(x: 0.10, y: 1.0),
                    endPoint: UnitPoint(x: 0.88, y: 0.08)
                )
            }
            .allowsHitTesting(false)
        }
        .clipShape(shape)
        .rexArtworkBorder(radius: QiyeRadius.hero, darkOverride: true)
        .overlay {
            if !isReduced {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.26), .clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.35)
                        ),
                        lineWidth: QiyeStroke.hairline
                    )
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.38 : 0.14),
            radius: 22,
            y: 10
        )
        .contentShape(shape)
    }

    private func heroArtworkLayer(url: URL) -> some View {
        let resolved = url.isFileURL
            ? url
            : (localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) ?? url)

        return GeometryReader { geo in
            Group {
                if resolved.pathExtension.lowercased() == "svg" {
                    DirectorySVG(url: resolved) { Color(red: 0.12, green: 0.13, blue: 0.18) }
                } else if resolved.isFileURL {
                    LocalPhotoImage(url: resolved, contentMode: .fill, maximumPixelSize: 1_200)
                } else {
                    RemotePhotoImage(url: resolved, contentMode: .fill, allowsRetry: false, maximumPixelSize: 1_200)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var coverTopBadgeRow: some View {
        HStack(spacing: 8) {
            if let category = post.category, !category.isEmpty {
                frostedDarkBadge {
                    Text(category)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
            } else {
                frostedDarkBadge {
                    Text("最新文章")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
            }

            Spacer(minLength: 8)

            frostedDarkBadge {
                HStack(spacing: 4) {
                    Text("约 \(post.estimatedReadingMinutes) 分钟")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.88))
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
    }

    private var coverBottomCopyBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("最新文章")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))
                if post.date != .distantPast {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.45))
                    Text(post.date, format: .dateTime.year().month().day())
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.76))
                }
            }

            Text(post.title)
                .font(.title3.weight(.bold))
                .tracking(-0.35)
                .lineSpacing(2.5)
                .foregroundStyle(.white)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.32), radius: 6, y: 2)

            if !excerpt.isEmpty {
                Text(excerpt)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.74))
                    .lineSpacing(3)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func frostedDarkBadge<Label: View>(@ViewBuilder content: () -> Label) -> some View {
        content()
            .padding(.horizontal, 9.5)
            .padding(.vertical, 4.5)
            .background {
                if isReduced {
                    Capsule().fill(Color.black.opacity(0.66))
                } else {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay {
                            Capsule().fill(Color.black.opacity(0.24))
                        }
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: QiyeStroke.hairline)
                    .allowsHitTesting(false)
            }
    }

    // MARK: Atmospheric Typographic Fallback Variant (No Custom Cover)

    private var typographicEditorialHeroCard: some View {
        let accent = Color.adaptiveAccent(colorScheme)
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.hero, style: .continuous)

        return ZStack(alignment: .topTrailing) {
            // Subtle architectural editorial wash inside the hero card
            if !isReduced {
                LinearGradient(
                    colors: [
                        (colorScheme == .dark
                            ? Color(red: 0.36, green: 0.44, blue: 0.72)
                            : Color(red: 0.84, green: 0.89, blue: 1.0))
                            .opacity(colorScheme == .dark ? 0.18 : 0.30),
                        .clear
                    ],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
                .clipShape(shape)
                .allowsHitTesting(false)
            }

            Image(systemName: "text.quote")
                .font(.system(size: 72, weight: .ultraLight))
                .foregroundStyle(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.045))
                .padding(.top, 14)
                .padding(.trailing, 18)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    if let category = post.category, !category.isEmpty {
                        Text(category)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06),
                                in: Capsule()
                            )
                    } else {
                        Text("最新文章")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 5) {
                        if post.date != .distantPast {
                            Text(post.date, format: .dateTime.year().month().day())
                            Text("·").foregroundStyle(.tertiary)
                        }
                        Text("约 \(post.estimatedReadingMinutes) 分钟")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(post.title)
                        .font(.title3.weight(.bold))
                        .tracking(-0.35)
                        .lineSpacing(3)
                        .foregroundStyle(.primary)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .multilineTextAlignment(.leading)

                    if !excerpt.isEmpty {
                        Text(excerpt)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                            .lineLimit(typeSize.isAccessibilitySize ? 4 : 3)
                            .multilineTextAlignment(.leading)
                    }
                }

                VStack(spacing: QiyeSpacing.compact) {
                    Rectangle()
                        .fill(DashboardStyle.outline(colorScheme))
                        .frame(height: QiyeStroke.hairline)

                    HStack(spacing: 6) {
                        Text("阅读全文")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary.opacity(0.82))
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.top, 2)
            }
            .padding(QiyeSpacing.featuredCardPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .materialBackdrop(level: .elevated, radius: QiyeRadius.hero)
        .contentShape(shape)
    }
}

// MARK: - 2. Compact Liquid Glass Quick-Create Dock

@MainActor
struct RexQuickCreateDock: View {
    let onNewBlog: () -> Void
    let onNewTalk: () -> Void
    let onNewPhoto: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var preferences: DesignPreferences { .shared }
    private var isReduced: Bool {
        preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency)
    }

    var body: some View {
        Group {
            if #available(iOS 26, *), !isReduced {
                GlassEffectContainer(spacing: QiyeSpacing.quickActionGap) {
                    pillGrid
                }
            } else {
                pillGrid
            }
        }
    }

    private var pillGrid: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: QiyeSpacing.sm))
            : AnyLayout(HStackLayout(spacing: QiyeSpacing.quickActionGap))

        return layout {
            Button {
                Haptics.light()
                onNewBlog()
            } label: {
                quickPill(title: "写文章", symbol: "square.and.pencil")
            }
            .accessibilityIdentifier("home-quick-blog")

            Button {
                Haptics.light()
                onNewTalk()
            } label: {
                quickPill(title: "写说说", symbol: "text.bubble")
            }
            .accessibilityIdentifier("home-quick-talk")

            Button {
                Haptics.light()
                onNewPhoto()
            } label: {
                quickPill(title: "传照片", symbol: "photo.badge.plus")
            }
            .accessibilityIdentifier("home-quick-photo")
        }
        .buttonStyle(PressPlateStyle(pressedScale: 0.968, compressesShadow: false))
    }

    private func quickPill(title: String, symbol: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.control, style: .continuous)
        return HStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06))
                    .frame(width: 26, height: 26)
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
            }
            .accessibilityHidden(true)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.86)
        }
        .padding(.horizontal, QiyeSpacing.compact)
        .frame(maxWidth: .infinity, minHeight: QiyeSize.quickCreateHeight)
        .materialBackdrop(
            level: .glass,
            radius: QiyeRadius.control,
            showsBorder: true,
            showsSpecularRim: true,
            interactive: true
        )
        .contentShape(shape)
    }
}

// MARK: - 3. Rex Editorial Quote & Fanned-Stack Latest Talk Card

@MainActor
struct RexLatestTalkCard: View {
    let talk: TalkPost
    let onOpenTalks: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver

    private var quoteText: String {
        let trimmed = talk.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "分享了 \(talk.images.count) 张图片" : trimmed
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.card, style: .continuous)

        Button {
            Haptics.light()
            onOpenTalks()
        } label: {
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .top, spacing: 11) {
                    // Editorial left accent rail sized cleanly to the quote block height
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.adaptiveAccent(colorScheme).opacity(colorScheme == .dark ? 0.55 : 0.42),
                                    Color.adaptiveAccent(colorScheme).opacity(0.12)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.5)
                        .padding(.vertical, 2)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text("最近说说")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(talk.date, format: .dateTime.month().day())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)

                            if let firstTag = talk.tags.first {
                                Text("#\(firstTag)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(
                                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055),
                                        in: Capsule()
                                    )
                                    .lineLimit(1)
                            }
                        }

                        Text(quoteText)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineSpacing(3.5)
                            .lineLimit(typeSize.isAccessibilitySize ? 5 : 3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)

                trailingAttachment
            }
            .padding(.horizontal, QiyeSpacing.cardHorizontalPadding)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .materialBackdrop(level: .surface, radius: QiyeRadius.card)
            .contentShape(shape)
        }
        .buttonStyle(PressPlateStyle(pressedScale: 0.98))
        .accessibilityLabel("最近说说：\(quoteText)")
        .accessibilityIdentifier("home-latest-talk")
    }

    @ViewBuilder
    private var trailingAttachment: some View {
        if talk.images.count >= 2, let firstURL = talk.images[0].url, let secondURL = talk.images[1].url {
            fannedThumbnailStack(frontURL: firstURL, backURL: secondURL, totalCount: talk.images.count)
        } else if let singleURL = talk.images.first?.url {
            singleThumbnail(url: singleURL)
        } else {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
                    .frame(width: 26, height: 26)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .accessibilityHidden(true)
        }
    }

    private func fannedThumbnailStack(frontURL: URL, backURL: URL, totalCount: Int) -> some View {
        let side: CGFloat = 60
        return ZStack {
            resolvedTalkThumb(url: backURL, side: side - 4)
                .clipShape(RoundedRectangle(cornerRadius: QiyeRadius.railArt, style: .continuous))
                .rexArtworkBorder(radius: QiyeRadius.railArt)
                .rotationEffect(.degrees(-8))
                .offset(x: -7, y: -2)
                .opacity(0.86)

            resolvedTalkThumb(url: frontURL, side: side)
                .clipShape(RoundedRectangle(cornerRadius: QiyeRadius.railArt, style: .continuous))
                .rexArtworkBorder(radius: QiyeRadius.railArt)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12),
                    radius: 8,
                    y: 3
                )
                .overlay(alignment: .bottomTrailing) {
                    Text("+\(totalCount - 1)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.68), in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                        }
                        .padding(4)
                }
        }
        .frame(width: side + 8, height: side + 4)
        .accessibilityHidden(true)
    }

    private func singleThumbnail(url: URL) -> some View {
        let side: CGFloat = 62
        return resolvedTalkThumb(url: url, side: side)
            .clipShape(RoundedRectangle(cornerRadius: QiyeRadius.railArt, style: .continuous))
            .rexArtworkBorder(radius: QiyeRadius.railArt)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func resolvedTalkThumb(url: URL, side: CGFloat) -> some View {
        Group {
            if url.isFileURL {
                LocalPhotoImage(url: url, maximumPixelSize: 300)
            } else if let local = localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) {
                LocalPhotoImage(url: local, maximumPixelSize: 300)
            } else {
                RemotePhotoImage(url: url, contentMode: .fill, allowsRetry: false, maximumPixelSize: 300)
            }
        }
        .frame(width: side, height: side)
        .clipped()
        .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045))
    }
}

// MARK: - 4. Rex Poster-Full Horizontal Photo Filmstrip Rail

/// Frameless edge-to-edge horizontal photo gallery rail inspired by Rex 1.2's
/// `app-poster-full.html` (12pt artwork radius, 1px `--card-border`, edge-peeking scroll).
/// Tapping an individual tile launches the hero-transition lightbox directly;
/// tapping the header count badge navigates to the full Photos wall.
@MainActor
struct RexPhotoRailSection: View {
    let photos: [WebsitePhoto]
    let totalCount: Int
    let photoStore: PhotoLibraryStore
    let library: ContentLibraryStore
    let onOpenPhotosTab: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.photoLightbox) private var photoLightbox

    private var displayedPhotos: [WebsitePhoto] {
        Array(photos.prefix(10))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: QiyeSpacing.sectionHeaderGap) {
            headerRow
                .padding(.horizontal, AppPageLayout.horizontalInset)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 11) {
                    ForEach(Array(displayedPhotos.enumerated()), id: \.element.id) { index, photo in
                        photoTileButton(photo: photo, index: index)
                    }

                    if totalCount > 4 {
                        morePhotosEndCard
                    }
                }
                .padding(.vertical, 4)
            }
            .contentMargins(.horizontal, AppPageLayout.horizontalInset, for: .scrollContent)
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("相册近影")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, QiyeSpacing.xs)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            Button {
                Haptics.light()
                onOpenPhotosTab()
            } label: {
                HStack(spacing: 3.5) {
                    Text("共 \(totalCount) 张")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                            lineWidth: QiyeStroke.hairline
                        )
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressPlateStyle(pressedScale: 0.96, compressesShadow: false))
            .accessibilityLabel("相册近影，共 \(totalCount) 张照片，轻点打开图片墙")
            .accessibilityIdentifier("home-photo-strip")
        }
    }

    private func photoTileButton(photo: WebsitePhoto, index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.railArt, style: .continuous)
        let sourceID = Self.heroSourceID(for: photo)

        return Button {
            Haptics.light()
            openLightbox(startingAt: index)
        } label: {
            Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045)
                .frame(width: QiyeSize.photoRailTileWidth, height: QiyeSize.photoRailTileHeight)
                .overlay {
                    GeometryReader { geo in
                        railPhotoImage(photo)
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    }
                    .allowsHitTesting(false)
                }
                .clipShape(shape)
                .rexArtworkBorder(radius: QiyeRadius.railArt)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.075),
                    radius: 10,
                    y: 4
                )
                .photoHeroSource(
                    id: sourceID,
                    cornerRadius: QiyeRadius.railArt,
                    contentMode: .fill
                )
                .contentShape(shape)
        }
        .buttonStyle(PressPlateStyle(pressedScale: 0.972, compressesShadow: false))
        .accessibilityLabel(photo.alt.isEmpty ? "网站照片 \(index + 1)" : photo.alt)
        .accessibilityHint("轻点全屏预览")
    }

    private var morePhotosEndCard: some View {
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.railArt, style: .continuous)
        return Button {
            Haptics.light()
            onOpenPhotosTab()
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06))
                        .frame(width: 36, height: 36)
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.adaptiveAccent(colorScheme))
                }
                .accessibilityHidden(true)

                VStack(spacing: 2) {
                    Text("全部照片")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(totalCount) 张")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 104, height: QiyeSize.photoRailTileHeight)
            .materialBackdrop(level: .subtle, radius: QiyeRadius.railArt)
            .contentShape(shape)
        }
        .buttonStyle(PressPlateStyle(pressedScale: 0.97, compressesShadow: false))
        .accessibilityLabel("查看全部 \(totalCount) 张照片")
    }

    @ViewBuilder
    private func railPhotoImage(_ photo: WebsitePhoto) -> some View {
        if let local = library.localPreviewURL(for: photo.id) {
            LocalPhotoImage(url: local, maximumPixelSize: 640)
        } else if photo.preview.isFileURL {
            LocalPhotoImage(url: photo.preview, maximumPixelSize: 640)
        } else {
            RemotePhotoImage(
                url: photo.preview,
                allowsRetry: false,
                bundledPreviewID: photoStore.bundledPreviewID(for: photo),
                prefersBundledPreview: true,
                maximumPixelSize: 640
            )
        }
    }

    private func openLightbox(startingAt index: Int) {
        guard let photoLightbox else {
            onOpenPhotosTab()
            return
        }
        let items: [MediaViewerItem] = displayedPhotos.map { photo in
            let localPreview = library.localPreviewURL(for: photo.id)
            let bundledPreview = photoStore.bundledPreviewID(for: photo).flatMap { previewID in
                Bundle.main.url(forResource: previewID, withExtension: "jpg", subdirectory: "PhotoPreviews")
                    ?? Bundle.main.url(forResource: previewID, withExtension: "jpg")
            }
            let fallbackPreview = bundledPreview ?? (photo.preview != photo.previewLarge ? photo.preview : nil)
            return MediaViewerItem(
                id: Self.heroSourceID(for: photo),
                url: photo.src,
                previewURL: localPreview ?? photo.previewLarge,
                fallbackPreviewURL: fallbackPreview
            )
        }
        photoLightbox.present(items: items, initialIndex: index)
    }

    private static func heroSourceID(for photo: WebsitePhoto) -> String {
        "home-photo-\(photo.id)"
    }
}

// MARK: - 5. Rex Stack-Wide 2-Column Site Directory Grid

/// 2×1 visual card grid modeled on Rex 1.2's `app-stack-wide.html`:
/// soft atmospheric tint wash + trailing 16°-rotated miniature artwork/avatar stack
/// with smooth leading legibility fade + leading title, count pill, and item preview.
@MainActor
struct RexDirectoryStackGrid: View {
    let store: SiteDirectoryStore
    let canEdit: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: 11),
            count: typeSize.isAccessibilitySize ? 1 : 2
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: QiyeSpacing.sectionHeaderGap) {
            Text("站点目录")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, QiyeSpacing.xs)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: columns, spacing: 11) {
                NavigationLink {
                    SiteDirectoryScreen(store: store, kind: .projects, canEdit: canEdit)
                } label: {
                    RexDirectoryStackCard(
                        kind: .projects,
                        entries: store.projects,
                        fallbackSubtitle: "开源作品与实验"
                    )
                }
                .buttonStyle(PressPlateStyle(pressedScale: 0.975))
                .accessibilityIdentifier("collection-projects")

                NavigationLink {
                    SiteDirectoryScreen(store: store, kind: .friends, canEdit: canEdit)
                } label: {
                    RexDirectoryStackCard(
                        kind: .friends,
                        entries: store.friends,
                        fallbackSubtitle: "常访站点与朋友"
                    )
                }
                .buttonStyle(PressPlateStyle(pressedScale: 0.975))
                .accessibilityIdentifier("collection-friends")
            }
        }
    }
}

@MainActor
private struct RexDirectoryStackCard: View {
    let kind: DirectoryKind
    let entries: [SiteDirectoryEntry]
    let fallbackSubtitle: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var preferences: DesignPreferences { .shared }
    private var isReduced: Bool {
        preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency)
    }

    private var accentWashColor: Color {
        if kind == .projects {
            return colorScheme == .dark
                ? Color(red: 0.34, green: 0.48, blue: 0.78)
                : Color(red: 0.76, green: 0.85, blue: 1.00)
        } else {
            return colorScheme == .dark
                ? Color(red: 0.62, green: 0.42, blue: 0.68)
                : Color(red: 0.98, green: 0.86, blue: 0.80)
        }
    }

    private var subtitleText: String {
        let names = entries.prefix(2).map(\.title).filter { !$0.isEmpty }
        guard !names.isEmpty else { return fallbackSubtitle }
        let joined = names.joined(separator: " · ")
        return entries.count > 2 ? "\(joined) 等" : joined
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: QiyeRadius.card, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    .frame(width: 28, height: 28)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.06),
                        in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    )
                    .accessibilityHidden(true)

                Text("\(entries.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.05),
                        in: Capsule()
                    )
            }

            Spacer(minLength: 12)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(kind.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }

                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 118, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: QiyeSize.directoryStackCardHeight, alignment: .topLeading)
        .background {
            ZStack {
                // 1. Subtle Rex soft-texture backdrop wash
                if !isReduced {
                    RadialGradient(
                        colors: [
                            accentWashColor.opacity(colorScheme == .dark ? 0.22 : 0.34),
                            .clear
                        ],
                        center: .bottomTrailing,
                        startRadius: 4,
                        endRadius: 150
                    )
                }

                // 2. Trailing Rex-style tilted miniature artwork stack (~16°), softly masked on the leading half
                tiltedStackLayer
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .clear, location: 0.36),
                                .init(color: .black.opacity(0.65), location: 0.58),
                                .init(color: .black, location: 0.82)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .clipShape(shape)
        .materialBackdrop(level: .surface, radius: QiyeRadius.card)
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kind.title)，共 \(entries.count) 项，\(subtitleText)")
    }

    private var tiltedStackLayer: some View {
        let previewEntries = Array(entries.prefix(4))
        let tileWidth: CGFloat = 42
        let tileHeight: CGFloat = kind == .friends ? 42 : 54

        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                miniTile(entry: previewEntries.indices.contains(0) ? previewEntries[0] : nil, width: tileWidth, height: tileHeight, index: 0)
                miniTile(entry: previewEntries.indices.contains(1) ? previewEntries[1] : nil, width: tileWidth, height: tileHeight, index: 1)
            }
            HStack(spacing: 6) {
                miniTile(entry: previewEntries.indices.contains(2) ? previewEntries[2] : nil, width: tileWidth, height: tileHeight, index: 2)
                miniTile(entry: previewEntries.indices.contains(3) ? previewEntries[3] : nil, width: tileWidth, height: tileHeight, index: 3)
            }
        }
        .rotationEffect(.degrees(16))
        .offset(x: 14, y: 12)
        .opacity(colorScheme == .dark ? 0.90 : 0.92)
    }

    @ViewBuilder
    private func miniTile(entry: SiteDirectoryEntry?, width: CGFloat, height: CGFloat, index: Int) -> some View {
        let tileRadius: CGFloat = kind == .friends ? (width * 0.5) : QiyeRadius.miniTile
        let tileShape = RoundedRectangle(cornerRadius: tileRadius, style: .continuous)

        ZStack {
            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)

            if let entry, let url = entry.imageURL, url.pathExtension.lowercased() != "svg" {
                let resolved = localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) ?? url
                if resolved.isFileURL {
                    LocalPhotoImage(url: resolved, contentMode: .fill, maximumPixelSize: 220)
                } else {
                    RemotePhotoImage(url: url, contentMode: .fill, allowsRetry: false, maximumPixelSize: 220)
                }
            } else {
                miniTilePlaceholder(entry: entry, index: index)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(tileShape)
        .overlay {
            tileShape
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: QiyeStroke.mediaBorder
                )
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08),
            radius: 5,
            y: 2
        )
    }

    private func miniTilePlaceholder(entry: SiteDirectoryEntry?, index: Int) -> some View {
        Group {
            if let first = entry?.title.trimmingCharacters(in: .whitespacesAndNewlines).first {
                Text(String(first).uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: placeholderSymbol(for: index))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func placeholderSymbol(for index: Int) -> String {
        if kind == .projects {
            let symbols = ["terminal", "cpu", "cube", "sparkles"]
            return symbols[index % symbols.count]
        } else {
            let symbols = ["globe", "link", "person.fill", "star"]
            return symbols[index % symbols.count]
        }
    }
}
