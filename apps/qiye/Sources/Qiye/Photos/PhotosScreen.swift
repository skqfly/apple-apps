import SwiftUI
import PhotosUI
#if canImport(UIKit)
import UIKit
#endif

@MainActor
struct PhotosScreen: View {
    let store: PhotoLibraryStore
    let repository: GitHubRepository
    let pending: PendingChangesStore
    let library: ContentLibraryStore
    let canPublish: Bool
    var syncProgress: OfflineSyncProgress? = nil
    var syncError: String? = nil
    var retrySync: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.photoLightbox) private var photoLightbox
    @AppStorage("photos.wallLayout") private var wallLayoutRaw: String = PhotoWallLayout.standard.rawValue
    @AppStorage("photos.manualOrder") private var showsManualOrder = false
    @State private var statusFilter: PhotoStatusFilter = ProcessInfo.processInfo.arguments.contains("--uitest-long-photo") ? .unpublished : .all
    @State private var showsPhotoPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var gallery: PhotoGallery?
    @State private var scrollPhotoID: String?
    @State private var importMessage: String?
    @State private var showsImportResult = false
    @State private var isMovingDrafts = false
    @State private var reorderController = PhotoReorderController()
    @State private var isSelecting = false
    @State private var selectedPhotoIDs: Set<String> = []
    @Namespace private var photoZoom

    private var layout: PhotoWallLayout {
        PhotoWallLayout(rawValue: wallLayoutRaw) ?? .standard
    }

    private var usesFixture: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-long-photo")
    }

    private var isBusy: Bool {
        store.isImporting || store.isDeleting || isMovingDrafts
    }

    private var publishedPhotos: [WebsitePhoto] {
        reorderController.orderedPhotos(library.photos(in: .published), for: .published)
    }

    private var unpublishedPhotos: [WebsitePhoto] {
        reorderController.orderedPhotos(library.photos(in: .unpublished), for: .unpublished)
    }

    private var publishedCount: Int { publishedPhotos.count }
    private var unpublishedCount: Int { unpublishedPhotos.count + store.drafts.count }
    private var allCount: Int { publishedCount + unpublishedCount }

    private var currentFilterCount: Int {
        switch statusFilter {
        case .all: return allCount
        case .published: return publishedCount
        case .unpublished: return unpublishedCount
        }
    }

    private var displayedWebsitePhotos: [WebsitePhoto] {
        switch statusFilter {
        case .all: return unpublishedPhotos + publishedPhotos
        case .published: return publishedPhotos
        case .unpublished: return unpublishedPhotos
        }
    }

    private var displayedDrafts: [PhotoDraft] {
        switch statusFilter {
        case .all, .unpublished: return store.drafts
        case .published: return []
        }
    }

    private var wallSections: [PhotoWallSection] {
        let photos = displayedWebsitePhotos
        let drafts = displayedDrafts
        if showsManualOrder {
            let items = drafts.map(PhotoWallItem.draft) + photos.map(PhotoWallItem.website)
            return items.isEmpty ? [] : [PhotoWallSection(id: "manual", title: "手动排序", items: items)]
        }
        return buildSections(photos: photos, drafts: drafts)
    }

    private var orderedWebsitePhotos: [WebsitePhoto] {
        wallSections.flatMap(\.items).compactMap { item in
            if case .website(let photo) = item { return photo }
            return nil
        }
    }

    private var orderedDrafts: [PhotoDraft] {
        wallSections.flatMap(\.items).compactMap { item in
            if case .draft(let draft) = item { return draft }
            return nil
        }
    }

    private var selectedPhotos: [WebsitePhoto] {
        orderedWebsitePhotos.filter { selectedPhotoIDs.contains($0.id) }
    }

    private var selectedPublishedPhotos: [WebsitePhoto] {
        selectedPhotos.filter { library.stateOfPhoto($0.id) == .published }
    }

    private var selectedUnpublishedPhotos: [WebsitePhoto] {
        selectedPhotos.filter { library.stateOfPhoto($0.id) == .unpublished }
    }

    private var gridSpacing: CGFloat {
        layout == .standard ? 2 : 10
    }

    private var gridHorizontalInset: CGFloat {
        layout == .standard ? 2 : AppPageLayout.horizontalInset
    }

    private var tileCornerRadius: CGFloat {
        layout == .standard ? 2 : 10
    }

    private var tileAspectRatio: CGFloat {
        layout == .standard ? 1.0 : 0.82
    }

    private var gridColumns: [GridItem] {
        let count: Int
        switch layout {
        case .standard:
            count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        case .gallery:
            count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        }
        return Array(
            repeating: GridItem(.flexible(), spacing: gridSpacing),
            count: count
        )
    }

    var body: some View {
        photosScrollView
            .overlay { floatingReorderOverlay }
            .appPageBackground()
            .liveWorkActivityUnderTitle(
                publishProgress: pending.publishProgress,
                syncProgress: syncProgress,
                syncError: syncError,
                preferredModule: .photos,
                onRetrySync: retrySync,
                isHidden: isSelecting
            )
            .appNavigationTitle(
                isSelecting ? "已选 \(selectedPhotoIDs.count) 张" : "图片",
                leadingCloseLabel: "取消选择",
                onLeadingClose: isSelecting ? {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { exitSelection() }
                } : nil
            )
            .toolbar { topBarToolbar }
            .refreshable { await refresh() }
            .task { await handleInitialLoad() }
            .onChange(of: store.photos) { _, photos in
                library.syncPhotos(photos, authoritative: store.hasRemoteSnapshot)
            }
            .photosPicker(
                isPresented: $showsPhotoPicker,
                selection: $pickerItems,
                maxSelectionCount: 10,
                matching: .images
            )
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task { await importPhotos(items) }
            }
            .alert("照片", isPresented: $showsImportResult) {
                Button("好", role: .cancel) { }
            } message: { Text(importMessage ?? "") }
            .fullScreenCover(item: $gallery) { gallery in
                PhotoDetailScreen(
                    selection: gallery.selection,
                    store: store,
                    repository: repository,
                    pending: pending,
                    library: library,
                    canPublish: canPublish,
                    photos: gallery.photos,
                    drafts: gallery.drafts,
                    zoomNamespace: photoZoom,
                    onPhotoChange: { id in
                        scrollPhotoID = id
                    }
                )
            }
            .safeAreaInset(edge: .bottom) { batchSelectionBar }
            .toolbar(isSelecting ? .hidden : .visible, for: .tabBar)
            .animation(selectionToolbarAnimation, value: isSelecting)
            .onChange(of: statusFilter) { _, _ in
                if isSelecting { exitSelection() }
            }
            .onDisappear {
                reorderController.flushPendingLandingIfNeeded()
            }
    }

    private var selectionToolbarAnimation: Animation? {
        if isSelecting {
            return MotionTokens.shared.easeOutCurve(
                duration: MotionTokens.shared.duration(MotionTokens.shared.toolbarButtonDuration, for: .toolbar)
            )
        }
        return MotionTokens.shared.exitAnimation(for: .toolbar, reduceMotion: reduceMotion)
    }

    private var isReorderEnabled: Bool {
        !isSelecting && !isBusy && photoLightbox?.presentation == nil && gallery == nil
    }

    private func handleInitialLoad() async {
        library.syncPhotos(store.photos, authoritative: store.hasRemoteSnapshot)
        if syncProgress == nil {
            await store.refreshIfNeeded()
            library.syncPhotos(store.photos, authoritative: store.hasRemoteSnapshot)
        }
        let failures = await moveDraftsToLibrary()
        if !failures.isEmpty { report(failures.joined(separator: "\n")) }
    }

    @ViewBuilder
    private var reorderBridgeView: some View {
        #if canImport(UIKit)
        PhotoReorderScrollViewBridge(
            controller: reorderController,
            isEnabled: isReorderEnabled,
            reduceMotion: reduceMotion,
            initialOrderForState: { state in
                library.photos(in: state).map(\.id)
            },
            onCommit: { state, orderedIDs in
                do {
                    try library.reorderPhotos(orderedIDs, in: state)
                } catch {
                    report(error.localizedDescription)
                }
            }
        )
        #endif
    }

    private var photosScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !isSelecting && statusFilter != .all {
                        activeFilterBar
                            .transition(.motionChip(reduceMotion: reduceMotion))
                    }

                    if let error = store.error {
                        errorNotice(error)
                            .padding(.horizontal, AppPageLayout.horizontalInset)
                            .padding(.vertical, 6)
                            .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
                    }

                    if isBusy {
                        importingNotice
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
                    }

                    photoWallContent
                }
                .padding(.top, 2)
                .padding(.bottom, isSelecting ? 28 : 24)
                .background { reorderBridgeView }
                .animation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion), value: layout)
                .animation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion), value: isBusy)
                .animation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion), value: pending.publishProgress != nil)
                .animation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion), value: statusFilter)
            }
            .onChange(of: scrollPhotoID) { _, id in
                guard let id else { return }
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private var batchSelectionBar: some View {
        if isSelecting {
            HStack {
                Spacer(minLength: 0)
                batchBar
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .transition(.motionToast(edge: .bottom, reduceMotion: reduceMotion))
        }
    }

    // MARK: - Top Toolbar (iOS 26 Split Liquid Glass Controls)

    @ToolbarContentBuilder
    private var topBarToolbar: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarTrailing) {
                let selectable = displayedWebsitePhotos
                let allSelected = !selectable.isEmpty && selectedPhotoIDs.count == selectable.count
                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        if allSelected {
                            selectedPhotoIDs.removeAll()
                        } else {
                            selectedPhotoIDs = Set(selectable.map(\.id))
                        }
                    }
                } label: {
                    Text(allSelected ? "全部不选" : "全选")
                        .font(.body.weight(.medium))
                }
                .accessibilityLabel(allSelected ? "全部不选" : "全选")
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                filterLayoutMenu
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }

            ToolbarItem(placement: .topBarTrailing) {
                selectAndAddButton
            }
        }
    }

    private var filterLayoutMenu: some View {
        Menu {
            ControlGroup {
                Button {
                    Haptics.light()
                    showsPhotoPicker = true
                } label: {
                    Label("添加照片", systemImage: "photo.badge.plus")
                }
                .disabled(isBusy)
                .accessibilityIdentifier("photo-add-button")

                Button {
                    Haptics.light()
                    Task { await refresh() }
                } label: {
                    Label("刷新相册", systemImage: "arrow.clockwise")
                }
                .disabled(isBusy)
            }

            Section("筛选") {
                statusMenuButton(.all, count: allCount)
                statusMenuButton(.published, count: publishedCount)
                statusMenuButton(.unpublished, count: unpublishedCount)
            }

            Section {
                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                        showsManualOrder.toggle()
                    }
                } label: {
                    Label(showsManualOrder ? "按月份分组" : "手动排序",
                          systemImage: showsManualOrder ? "calendar" : "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("photo-manual-order")

                Menu {
                    layoutMenuButton(.standard)
                    layoutMenuButton(.gallery)
                } label: {
                    Label("显示选项", systemImage: "square.grid.2x2")
                }
            }

            if statusFilter != .all {
                Section {
                    Button(role: .destructive) {
                        Haptics.selection()
                        withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                            statusFilter = .all
                        }
                    } label: {
                        Label("清除全部筛选", systemImage: "xmark.circle")
                    }
                }
            }
        } label: {
            ToolbarActionIcon(
                "筛选与添加",
                systemImage: statusFilter == .all
                    ? "line.3.horizontal.decrease"
                    : "line.3.horizontal.decrease.circle.fill"
            )
        }
        .accessibilityLabel(statusFilter == .all ? "筛选与添加" : "已筛选：\(statusFilter.title)")
        .accessibilityIdentifier("photo-filter-menu")
    }

    private func statusMenuButton(_ option: PhotoStatusFilter, count: Int) -> some View {
        let isSelected = statusFilter == option
        return Button {
            Haptics.selection()
            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                statusFilter = option
            }
        } label: {
            Label(
                "\(option.title)（\(count)）",
                systemImage: isSelected ? "checkmark" : option.systemImage
            )
        }
        .accessibilityIdentifier("content-status-\(option.rawValue)")
    }

    private func layoutMenuButton(_ option: PhotoWallLayout) -> some View {
        let isSelected = layout == option
        return Button {
            Haptics.selection()
            withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                wallLayoutRaw = option.rawValue
            }
        } label: {
            Label(
                option.title,
                systemImage: isSelected ? "checkmark" : option.systemImage
            )
        }
        .accessibilityIdentifier("photo-layout-\(option.rawValue)")
    }

    private var selectAndAddButton: some View {
        Menu {
            Button {
                Haptics.light()
                showsPhotoPicker = true
            } label: {
                Label("添加照片", systemImage: "photo.badge.plus")
            }
            .disabled(isBusy)

            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { isSelecting = true }
                Haptics.medium()
            } label: {
                Label("多选照片", systemImage: "checkmark.circle")
            }
            .disabled(displayedWebsitePhotos.isEmpty || isBusy)
        } label: {
            Text("选择")
                .font(.body.weight(.medium))
        } primaryAction: {
            if displayedWebsitePhotos.isEmpty {
                Haptics.light()
                showsPhotoPicker = true
            } else {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { isSelecting = true }
                Haptics.medium()
            }
        }
        .disabled(isBusy)
        .accessibilityLabel("选择")
        .accessibilityIdentifier("photo-select-button")
        .accessibilityHint("轻点进入多选，长按可快速添加照片")
    }

    // MARK: - Minimal Active Filter Bar & Inline Notices

    private var activeFilterBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: statusFilter.systemImage)
                    .font(.caption2.weight(.semibold))
                Text(statusFilter.title)
                    .font(.footnote.weight(.semibold))
                Text("\(currentFilterCount)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .opacity(0.74)
                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                        statusFilter = .all
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .opacity(0.78)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除筛选")
                .accessibilityIdentifier("photo-clear-filter")
            }
            .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
            .padding(.leading, 12)
            .padding(.trailing, 9)
            .padding(.vertical, 6)
            .background(Color.adaptiveAccent(colorScheme), in: Capsule())

            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppPageLayout.horizontalInset)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photo-active-filter-bar")
    }

    private func errorNotice(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .collectionSurface(radius: 12)
    }

    private var importingNotice: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在保存照片…")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .liquidGlassCapsule(interactive: false)
    }

    // MARK: - Museum-Grade Photo Wall Grid

    @ViewBuilder
    private var photoWallContent: some View {
        let sections = wallSections
        if store.isLoading && sections.isEmpty && statusFilter != .unpublished {
            ProgressView("正在读取网站照片…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 64)
        } else if sections.isEmpty {
            emptyStateView
                .padding(.top, 36)
                .padding(.horizontal, AppPageLayout.horizontalInset)
        } else {
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                sectionHeader(title: section.title, count: section.items.count)
                    .padding(.top, index == 0 ? 2 : 18)

                LazyVGrid(columns: gridColumns, spacing: gridSpacing) {
                    ForEach(section.items) { item in
                        wallItemCell(item, sectionID: section.id)
                            .id(item.id)
                    }
                }
                .padding(.horizontal, gridHorizontalInset)
            }

            libraryFooter
        }
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text("\(count) 张")
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, AppPageLayout.horizontalInset)
        .padding(.bottom, layout == .standard ? 8 : 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var emptyStateView: some View {
        let title: String
        let symbol: String
        let description: String

        switch statusFilter {
        case .all:
            title = "暂无照片"
            symbol = "photo.on.rectangle.angled"
            description = "点右上角筛选菜单或长按「选择」导入照片，或下拉刷新。"
        case .published:
            title = "暂无已发表照片"
            symbol = "photo.on.rectangle"
            description = "可在“全部”或“未发表”中选择照片发表到网站。"
        case .unpublished:
            title = "暂无未发表照片"
            symbol = "eye.slash"
            description = "点右上角筛选菜单或长按「选择」从系统相册导入新照片。"
        }

        return ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(description)
        } actions: {
            if statusFilter != .all && allCount > 0 {
                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : CollectionStyle.spring) {
                        statusFilter = .all
                    }
                } label: {
                    Text("查看全部照片")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.adaptiveAccent(colorScheme), in: Capsule())
                }
                .buttonStyle(CollectionPressStyle())
            } else {
                Button {
                    Haptics.light()
                    showsPhotoPicker = true
                } label: {
                    Label("添加照片", systemImage: "photo.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.adaptiveAccent(colorScheme), in: Capsule())
                }
                .buttonStyle(CollectionPressStyle())
                .disabled(isBusy)
            }
        }
    }

    private var libraryFooter: some View {
        VStack(spacing: 4) {
            Text(footerSummaryText)
                .font(.footnote.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
            if pending.pendingChange(forContentKey: "photo-order") != nil {
                Text("照片顺序已调整 · 前往首页同步")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    private var footerSummaryText: String {
        switch statusFilter {
        case .all:
            if unpublishedCount > 0 && publishedCount > 0 {
                return "共 \(allCount) 张照片 · \(publishedCount) 张已发表 · \(unpublishedCount) 张未发表"
            }
            return "共 \(allCount) 张照片"
        case .published:
            return "共 \(publishedCount) 张已发表照片"
        case .unpublished:
            return "共 \(unpublishedCount) 张未发表照片"
        }
    }

    // MARK: - Cells & Thumbnails

    @ViewBuilder
    private func wallItemCell(_ item: PhotoWallItem, sectionID: String) -> some View {
        switch item {
        case .website(let photo):
            if isSelecting {
                selectableCell(photo)
            } else {
                draggableCell(photo, sectionID: sectionID)
            }
        case .draft(let draft):
            draftCell(draft)
        }
    }

    private func draftCell(_ draft: PhotoDraft) -> some View {
        Button {
            if !isSelecting { open(.local(draft)) }
        } label: {
            photoTile {
                LocalPhotoImage(
                    url: store.fileURL(for: draft, thumbnail: true),
                    fallbackURL: store.fileURL(for: draft, thumbnail: false)
                )
            }
            .overlay(alignment: .topTrailing) {
                if !isSelecting {
                    translucentCornerBadge {
                        if layout == .standard {
                            Image(systemName: "eye.slash.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                        } else {
                            HStack(spacing: 3.5) {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text("未发表")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                        }
                    }
                }
            }
            .photoHeroSource(
                id: PhotoSelection.local(draft).id,
                cornerRadius: tileCornerRadius,
                contentMode: .fill
            )
            .opacity(isSelecting ? 0.55 : 1.0)
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityIdentifier("photo-draft-\(draft.id.uuidString)")
        .accessibilityLabel(draft.title.isEmpty ? "照片" : draft.title)
        .accessibilityValue(ContentStatusFilter.unpublished.title)
        .accessibilityHint("在 App 内查看大图")
    }

    private func photoTile<Content: View>(@ViewBuilder image: @escaping () -> Content) -> some View {
        let radius = tileCornerRadius
        return Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
            .aspectRatio(tileAspectRatio, contentMode: .fit)
            .overlay {
                image()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .allowsHitTesting(false)
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if layout == .gallery {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
    }

    @ViewBuilder
    private func photoImage(_ photo: WebsitePhoto) -> some View {
        let tilePixels = layout == .standard ? 600 : 900
        if let local = library.localPreviewURL(for: photo.id) {
            LocalPhotoImage(url: local, maximumPixelSize: tilePixels)
        } else if photo.preview.isFileURL {
            LocalPhotoImage(url: photo.preview, maximumPixelSize: tilePixels)
        } else {
            RemotePhotoImage(
                url: photo.preview,
                allowsRetry: false,
                bundledPreviewID: store.bundledPreviewID(for: photo),
                maximumPixelSize: tilePixels
            )
        }
    }

    @ViewBuilder
    private func photoStatusBadge(for photo: WebsitePhoto) -> some View {
        let state = library.stateOfPhoto(photo.id)
        let key = "photo:" + photo.id
        let inFlight = pending.isInFlight(contentKey: key)
        let pendingLabel = pendingBadge(for: photo.id)

        if inFlight {
            translucentCornerBadge {
                HStack(spacing: 4) {
                    RingProgressView(
                        progress: pending.publishProgress?.fraction ?? 0.2,
                        state: .active,
                        size: 12
                    )
                    if layout == .gallery {
                        Text("同步中")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
            }
        } else if let pendingLabel {
            translucentCornerBadge {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: 4.5, height: 4.5)
                    Text(pendingLabel)
                        .font(.system(size: layout == .standard ? 9.5 : 10.5, weight: .semibold))
                }
            }
        } else if state == .unpublished {
            translucentCornerBadge {
                if layout == .standard {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                } else {
                    HStack(spacing: 3.5) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("未发表")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                }
            }
        }
    }

    private func translucentCornerBadge<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .foregroundStyle(.white)
            .padding(.horizontal, layout == .standard ? 5.5 : 7.5)
            .padding(.vertical, layout == .standard ? 3 : 4)
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(Color.black.opacity(0.42)))
            }
            .overlay {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            }
            .padding(layout == .standard ? 5 : 8)
            .allowsHitTesting(false)
    }

    private func selectableCell(_ photo: WebsitePhoto) -> some View {
        let isSelected = selectedPhotoIDs.contains(photo.id)
        let badgeSize: CGFloat = layout == .standard ? 22 : 24
        return Button {
            toggleSelection(photo.id)
        } label: {
            photoTile { photoImage(photo) }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: tileCornerRadius, style: .continuous)
                            .fill(Color.black.opacity(0.14))
                            .allowsHitTesting(false)
                    }
                }
                .scaleEffect(isSelected ? 0.95 : 1.0)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(Color.adaptiveAccent(colorScheme))
                        .frame(width: badgeSize, height: badgeSize)
                        .overlay {
                            Circle()
                                .strokeBorder(Color.adaptiveOnAccent(colorScheme), lineWidth: 1.5)
                        }
                    Image(systemName: "checkmark")
                        .font(.system(size: layout == .standard ? 11 : 12, weight: .bold))
                        .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                } else {
                    Circle()
                        .fill(Color.black.opacity(0.24))
                        .overlay {
                            Circle().strokeBorder(Color.white.opacity(0.88), lineWidth: 1.4)
                        }
                        .frame(width: badgeSize, height: badgeSize)
                }
            }
            .padding(layout == .standard ? 6 : 8)
            .shadow(color: .black.opacity(0.24), radius: 3, y: 1)
            .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isSelected)
        .accessibilityLabel(photo.title)
        .accessibilityValue(isSelected ? "已选择" : "未选择")
        .accessibilityIdentifier("photo-tile-\(photo.id)")
    }

    private func draggableCell(_ photo: WebsitePhoto, sectionID: String) -> some View {
        let isHiddenPlaceholder = reorderController.hiddenTileID == photo.id
        let photoState = library.stateOfPhoto(photo.id)

        return Button {
            guard reorderController.shouldAllowTap else { return }
            open(.website(photo))
        } label: {
            ZStack {
                if isHiddenPlaceholder {
                    RoundedRectangle(cornerRadius: tileCornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                        .overlay {
                            RoundedRectangle(cornerRadius: tileCornerRadius, style: .continuous)
                                .strokeBorder(
                                    Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10),
                                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                                )
                        }
                        .aspectRatio(tileAspectRatio, contentMode: .fit)
                }

                photoTile { photoImage(photo) }
                    .overlay(alignment: .topTrailing) {
                        photoStatusBadge(for: photo)
                    }
                    .photoHeroSource(
                        id: PhotoSelection.website(photo).id,
                        cornerRadius: tileCornerRadius,
                        contentMode: .fill
                    )
                    .opacity(isHiddenPlaceholder ? 0 : 1)
            }
        }
        .buttonStyle(CollectionPressStyle())
        .photoReorderTile(
            controller: reorderController,
            photo: photo,
            sectionID: sectionID,
            state: photoState
        )
        .accessibilityLabel(photo.title)
        .accessibilityValue(photoState.title)
        .accessibilityHint("在 App 内查看大图，长按后拖动可调整顺序")
        .accessibilityIdentifier("photo-tile-\(photo.id)")
        .accessibilityAction(named: "向前移动") {
            stepPhotoOrder(photo, state: photoState, offset: -1)
        }
        .accessibilityAction(named: "向后移动") {
            stepPhotoOrder(photo, state: photoState, offset: 1)
        }
    }

    @ViewBuilder
    private var floatingReorderOverlay: some View {
        if let activePhoto = reorderController.activePhoto,
           reorderController.floatingSize.width > 1,
           reorderController.floatingSize.height > 1 {
            GeometryReader { geo in
                let origin = geo.frame(in: .global).origin
                let localX = reorderController.floatingCenterGlobal.x - origin.x
                let localY = reorderController.floatingCenterGlobal.y - origin.y
                let lifted = reorderController.isLifted
                let cornerRadius: CGFloat = lifted ? max(tileCornerRadius, 12) : tileCornerRadius
                let scale: CGFloat = lifted ? (reduceMotion ? 1.02 : 1.07) : 1.0

                photoImage(activePhoto)
                    .frame(
                        width: reorderController.floatingSize.width,
                        height: reorderController.floatingSize.height
                    )
                    .clipped()
                    .overlay(alignment: .topTrailing) {
                        photoStatusBadge(for: activePhoto)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(lifted ? (colorScheme == .dark ? 0.28 : 0.42) : 0),
                                lineWidth: lifted ? 1.0 : 0
                            )
                    }
                    .scaleEffect(scale)
                    .shadow(
                        color: Color.black.opacity(lifted ? (colorScheme == .dark ? 0.52 : 0.28) : 0),
                        radius: lifted ? 22 : 0,
                        x: 0,
                        y: lifted ? 12 : 0
                    )
                    .position(x: localX, y: localY)
                    .allowsHitTesting(false)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .zIndex(50)
        }
    }

    private func stepPhotoOrder(_ photo: WebsitePhoto, state: ContentStatusFilter, offset: Int) {
        guard let section = wallSections.first(where: { section in
            section.items.contains { $0.id == PhotoSelection.website(photo).id }
        }) else { return }
        let visibleIDs = section.items.compactMap { item -> String? in
            guard case .website(let itemPhoto) = item,
                  library.stateOfPhoto(itemPhoto.id) == state else { return nil }
            return itemPhoto.id
        }
        guard let visibleIndex = visibleIDs.firstIndex(of: photo.id),
              visibleIDs.indices.contains(visibleIndex + offset) else { return }
        var ids = library.photos(in: state).map(\.id)
        guard let index = ids.firstIndex(of: photo.id),
              let target = ids.firstIndex(of: visibleIDs[visibleIndex + offset]) else { return }
        ids.remove(at: index)
        ids.insert(photo.id, at: target)
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
            do {
                try library.reorderPhotos(ids, in: state)
                Haptics.dragStep()
            } catch {
                report(error.localizedDescription)
            }
        }
    }

    // MARK: - Floating Liquid Glass Selection Action Capsule

    private var batchBar: some View {
        let hasSelection = !selectedPhotoIDs.isEmpty
        let showsPublish = statusFilter == .unpublished || statusFilter == .all
        let showsUnpublish = statusFilter == .published || statusFilter == .all
        let canBatchPublish = canPublish && !selectedUnpublishedPhotos.isEmpty
        let canBatchUnpublish = canPublish && !selectedPublishedPhotos.isEmpty

        return batchBarContainer {
            HStack(spacing: 4) {
                if showsPublish {
                    batchCapsuleButton(
                        title: "发表",
                        systemImage: "tray.and.arrow.up",
                        isDestructive: false,
                        isEnabled: canBatchPublish,
                        action: publishSelected
                    )
                    .motionToolbarButton(index: 0)
                }

                if showsUnpublish {
                    batchCapsuleButton(
                        title: "下架",
                        systemImage: "tray.and.arrow.down",
                        isDestructive: false,
                        isEnabled: canBatchUnpublish,
                        action: unpublishSelected
                    )
                    .motionToolbarButton(index: 1)
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(width: 0.5, height: 22)
                    .padding(.horizontal, 4)

                batchCapsuleButton(
                    title: "移到回收站",
                    shortLabel: "删除",
                    systemImage: "trash",
                    isDestructive: true,
                    isEnabled: hasSelection,
                    action: trashSelected
                )
                .motionToolbarButton(index: 2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .motionFloatingToolbar(fromBottom: true)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func batchBarContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 8) {
                content()
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            content()
                .liquidGlassCapsule(interactive: false)
        }
    }

    private func batchCapsuleButton(
        title: String,
        shortLabel: String? = nil,
        systemImage: String,
        isDestructive: Bool,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 14.5, weight: .medium))
                Text(shortLabel ?? title)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(
                !isEnabled
                    ? Color.secondary.opacity(0.45)
                    : (isDestructive ? Color.red : Color.primary)
            )
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .contentShape(Capsule())
        }
        .buttonStyle(CollectionPressStyle())
        .disabled(!isEnabled)
        .accessibilityLabel(title)
    }

    // MARK: - Section Grouping & Pending Badges

    private func buildSections(photos: [WebsitePhoto], drafts: [PhotoDraft]) -> [PhotoWallSection] {
        let calendar = Calendar.current
        var datedBuckets: [YearMonthKey: [PhotoWallItem]] = [:]
        var undatedItems: [PhotoWallItem] = []

        for draft in drafts {
            let comps = calendar.dateComponents([.year, .month], from: draft.importedAt)
            if let year = comps.year, let month = comps.month {
                let key = YearMonthKey(year: year, month: month)
                datedBuckets[key, default: []].append(.draft(draft))
            } else {
                undatedItems.append(.draft(draft))
            }
        }

        for photo in photos {
            let localURL = library.localPreviewURL(for: photo.id) ?? (photo.src.isFileURL ? photo.src : nil)
            if let date = photo.inferredDate(localURL: localURL) {
                let comps = calendar.dateComponents([.year, .month], from: date)
                if let year = comps.year, let month = comps.month {
                    let key = YearMonthKey(year: year, month: month)
                    datedBuckets[key, default: []].append(.website(photo))
                    continue
                }
            }
            undatedItems.append(.website(photo))
        }

        var result: [PhotoWallSection] = datedBuckets.keys
            .sorted(by: >)
            .compactMap { key in
                guard let items = datedBuckets[key], !items.isEmpty else { return nil }
                return PhotoWallSection(
                    id: "month-\(key.year)-\(key.month)",
                    title: "\(key.year)年\(key.month)月",
                    items: items
                )
            }

        if !undatedItems.isEmpty {
            let fallbackTitle: String
            if !result.isEmpty {
                fallbackTitle = "精选图集"
            } else {
                switch statusFilter {
                case .all: fallbackTitle = "全部照片"
                case .published: fallbackTitle = "已发表"
                case .unpublished: fallbackTitle = "未发表"
                }
            }
            result.append(PhotoWallSection(id: "curated", title: fallbackTitle, items: undatedItems))
        }

        return result
    }

    private func pendingBadge(for photoID: String) -> String? {
        guard let change = pending.pendingChange(forContentKey: "photo:" + photoID) else { return nil }
        switch change.kind {
        case .addPhoto: return "待发布"
        case .unpublishPhoto: return "待下架"
        case .deletePhoto: return "待删除"
        default: return nil
        }
    }

    // MARK: - Selection & Batch Actions

    private func toggleSelection(_ id: String) {
        if selectedPhotoIDs.contains(id) { selectedPhotoIDs.remove(id) }
        else { selectedPhotoIDs.insert(id) }
        Haptics.selection()
    }

    private func exitSelection() {
        isSelecting = false
        selectedPhotoIDs.removeAll()
        Haptics.light()
    }

    private func publishSelected() {
        applyBatch(to: .published, targets: selectedUnpublishedPhotos) {
            try library.setPhotoState($0, to: .published)
        }
    }

    private func unpublishSelected() {
        applyBatch(to: .unpublished, targets: selectedPublishedPhotos) {
            try library.setPhotoState($0, to: .unpublished)
        }
    }

    private func trashSelected() {
        let targets = selectedPhotos
        let count = targets.count
        guard count > 0 else { return }
        applyBatch(to: .deleted, targets: targets) {
            try library.setPhotoState($0, to: .deleted)
        }
        report("已将 \(count) 张照片移到个人中心回收站，可在首页一键推送后同步到网站。")
    }

    private func applyBatch(
        to target: ContentStatusFilter,
        targets: [WebsitePhoto],
        _ operation: (WebsitePhoto) throws -> Void
    ) {
        guard !targets.isEmpty else { return }
        let count = targets.count
        for photo in targets {
            do { try operation(photo) }
            catch { report(error.localizedDescription); return }
        }
        exitSelection()
        if target != .deleted {
            let label = target == .unpublished ? "未发表" : target.title
            report("已处理 \(count) 张照片（\(label)），可在首页一键推送后同步到网站。")
        }
    }

    private func open(_ photo: PhotoSelection) {
        let nextGallery = PhotoGallery(
            selection: photo,
            photos: orderedWebsitePhotos,
            drafts: orderedDrafts
        )
        if let photoLightbox {
            photoLightbox.presentCustom(initialSourceID: photo.id) {
                PhotoDetailScreen(
                    selection: nextGallery.selection,
                    store: store,
                    repository: repository,
                    pending: pending,
                    library: library,
                    canPublish: canPublish,
                    photos: nextGallery.photos,
                    drafts: nextGallery.drafts,
                    zoomNamespace: photoZoom,
                    onPhotoChange: { id in
                        scrollPhotoID = id
                    }
                )
            }
        } else {
            gallery = nextGallery
        }
    }

    private func refresh() async {
        await store.refresh()
        library.syncPhotos(store.photos, authoritative: store.hasRemoteSnapshot)
    }

    private func report(_ message: String) {
        importMessage = message
        showsImportResult = true
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        let result = await store.importPhotos(items)
        pickerItems = []
        let failures = await moveDraftsToLibrary()
        if result.importedCount > 0 && statusFilter == .published {
            statusFilter = .unpublished
        }
        report(([result.message] + failures).joined(separator: "\n"))
    }

    private func moveDraftsToLibrary() async -> [String] {
        guard !usesFixture, !isMovingDrafts else { return [] }
        isMovingDrafts = true
        defer { isMovingDrafts = false }
        var failures: [String] = []
        for draft in store.drafts {
            do {
                try await library.importPhoto(draft: draft, url: store.fileURL(for: draft))
                if !(await store.removeDraft(id: draft.id)) {
                    failures.append(store.error ?? "照片已存入内容库，本地导入记录尚未清理。")
                }
            } catch {
                failures.append("\(draft.title)：\(error.localizedDescription)")
            }
        }
        return failures
    }
}

// MARK: - Photo Wall Models

private enum PhotoStatusFilter: String, CaseIterable, Identifiable {
    case all
    case published
    case unpublished

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .published: return "已发表"
        case .unpublished: return "未发表"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "photo.on.rectangle.angled"
        case .published: return "globe"
        case .unpublished: return "eye.slash"
        }
    }
}

private enum PhotoWallLayout: String, CaseIterable, Identifiable {
    case standard
    case gallery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "3列标准"
        case .gallery: return "2列画廊"
        }
    }

    var systemImage: String {
        switch self {
        case .standard: return "square.grid.3x3"
        case .gallery: return "square.grid.2x2"
        }
    }
}

private enum PhotoWallItem: Identifiable {
    case website(WebsitePhoto)
    case draft(PhotoDraft)

    var id: String {
        switch self {
        case .website(let photo): return PhotoSelection.website(photo).id
        case .draft(let draft): return PhotoSelection.local(draft).id
        }
    }
}

private struct PhotoWallSection: Identifiable {
    let id: String
    let title: String
    let items: [PhotoWallItem]
}

private struct YearMonthKey: Hashable, Comparable {
    let year: Int
    let month: Int

    static func < (lhs: YearMonthKey, rhs: YearMonthKey) -> Bool {
        lhs.year == rhs.year ? lhs.month < rhs.month : lhs.year < rhs.year
    }
}

// MARK: - WebsitePhoto Chronological Metadata Helper

@MainActor
private enum PhotoDateCache {
    struct Entry {
        let date: Date?
    }
    static var entries: [String: Entry] = [:]
}

extension WebsitePhoto {
    /// Extracts a photo's chronological date when present in its ID timestamp,
    /// path date segment, or local staged file attributes. Cached in memory so
    /// 120Hz scrolling and drag-reordering never perform repeated filesystem `stat()` calls.
    @MainActor
    func inferredDate(localURL: URL?) -> Date? {
        let cacheKey = "\(id)#\(sourcePath)#\(localURL?.path ?? "")"
        if let cached = PhotoDateCache.entries[cacheKey] {
            return cached.date
        }
        let computed = computeInferredDate(localURL: localURL)
        PhotoDateCache.entries[cacheKey] = PhotoDateCache.Entry(date: computed)
        return computed
    }

    private func computeInferredDate(localURL: URL?) -> Date? {
        for segment in id.split(separator: "-") {
            guard segment.allSatisfy(\.isNumber) else { continue }
            if segment.count == 13, let ms = Double(segment),
               ms >= 946_684_800_000, ms <= 4_102_444_800_000 {
                return Date(timeIntervalSince1970: ms / 1000.0)
            }
            if segment.count == 10, let sec = Double(segment),
               sec >= 946_684_800, sec <= 4_102_444_800 {
                return Date(timeIntervalSince1970: sec)
            }
        }

        if let date = Self.extractCalendarDate(from: id) ?? Self.extractCalendarDate(from: sourcePath) {
            return date
        }

        if let localURL, (id.hasPrefix("qiye-") || src.isFileURL),
           let values = try? localURL.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey]),
           let date = values.creationDate ?? values.contentModificationDate {
            return date
        }

        return nil
    }

    private static func extractCalendarDate(from text: String) -> Date? {
        let chars = Array(text)
        guard chars.count >= 10 else { return nil }
        for idx in 0...(chars.count - 10) {
            guard chars[idx + 4] == "-", chars[idx + 7] == "-" else { continue }
            let yearStr = String(chars[idx..<(idx + 4)])
            let monthStr = String(chars[(idx + 5)..<(idx + 7)])
            let dayStr = String(chars[(idx + 8)..<(idx + 10)])
            guard let year = Int(yearStr), (2000...2099).contains(year),
                  let month = Int(monthStr), (1...12).contains(month),
                  let day = Int(dayStr), (1...31).contains(day) else { continue }
            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            if let date = Calendar(identifier: .gregorian).date(from: comps) {
                return date
            }
        }
        return nil
    }
}

/// Captures the selected item and its browsing context in one presentation value.
private struct PhotoGallery: Identifiable {
    let selection: PhotoSelection
    let photos: [WebsitePhoto]
    let drafts: [PhotoDraft]
    var id: String { selection.id }
}
