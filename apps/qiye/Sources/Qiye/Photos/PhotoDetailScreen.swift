import SwiftUI

@MainActor
struct PhotoDetailScreen: View {
    let selection: PhotoSelection
    let store: PhotoLibraryStore
    let repository: GitHubRepository
    let pending: PendingChangesStore
    let library: ContentLibraryStore
    let canPublish: Bool
    var photos: [WebsitePhoto] = []
    var drafts: [PhotoDraft] = []
    let zoomNamespace: Namespace.ID
    let onPhotoChange: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex: Int?
    @State private var deleteTarget: WebsitePhoto?
    @State private var purgeTarget: WebsitePhoto?
    @State private var showsInfo = false
    @State private var showsManagementMenu = false
    @State private var deferredInfoAction: DeferredInfoAction?
    @State private var isWorking = false
    @State private var message: String?
    @State private var showsMessage = false
    @State private var dismissesAfterMessage = false

    private enum DeferredInfoAction {
        case setState(WebsitePhoto, ContentStatusFilter)
        case restore(WebsitePhoto)
        case confirmDelete(WebsitePhoto)
        case confirmPurge(WebsitePhoto)
        case importDraft(PhotoDraft)
    }

    private var selections: [PhotoSelection] {
        let values = photos.map(PhotoSelection.website) + drafts.map(PhotoSelection.local)
        return values.isEmpty ? [selection] : values
    }

    private var initialIndex: Int { selections.firstIndex { $0.id == selection.id } ?? 0 }

    private var current: PhotoSelection {
        let index = currentIndex ?? initialIndex
        return selections.indices.contains(index) ? selections[index] : selection
    }

    private var items: [MediaViewerItem] {
        selections.map { selected in
            switch selected {
            case .website(let photo):
                let localPreview = library.localPreviewURL(for: photo.id)
                let bundledPreview = store.bundledPreviewID(for: photo).flatMap { previewID in
                    Bundle.main.url(forResource: previewID, withExtension: "jpg", subdirectory: "PhotoPreviews")
                        ?? Bundle.main.url(forResource: previewID, withExtension: "jpg")
                }
                let fallbackPreview = bundledPreview ?? (photo.preview != photo.previewLarge ? photo.preview : nil)
                return MediaViewerItem(
                    id: selected.id,
                    url: photo.src,
                    previewURL: localPreview ?? photo.previewLarge,
                    fallbackPreviewURL: fallbackPreview
                )
            case .local(let draft):
                return MediaViewerItem(
                    id: selected.id,
                    url: store.fileURL(for: draft),
                    previewURL: store.fileURL(for: draft, thumbnail: true)
                )
            }
        }
    }

    var body: some View {
        MediaViewer(
            items: items,
            initialIndex: initialIndex,
            actions: AnyView(viewerActions),
            allowsDismissal: !isWorking,
            isBackdropReceded: showsInfo,
            onIndexChange: { index in
                currentIndex = index
                let resolved = selections.indices.contains(index) ? selections[index] : selection
                onPhotoChange(resolved.id)
            },
            onSwipeUp: {
                guard !isWorking else { return }
                showsInfo = true
            }
        )
        .overlay {
            MotionAnchoredMenuOverlay(
                isPresented: $showsManagementMenu,
                origin: .bottomTrailing,
                topInset: 82,
                horizontalInset: 20,
                width: 224
            ) {
                managementMenuContent
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photo-detail-screen")
        .sheet(isPresented: $showsInfo, onDismiss: performDeferredInfoAction) {
            PhotoInfoSheet(
                selection: current,
                library: library,
                pending: pending,
                canPublish: canPublish,
                usesFixture: ProcessInfo.processInfo.arguments.contains("--uitest-long-photo"),
                onSetState: { photo, state in
                    deferredInfoAction = .setState(photo, state)
                    showsInfo = false
                },
                onRestore: { photo in
                    deferredInfoAction = .restore(photo)
                    showsInfo = false
                },
                onRequestDelete: { photo in
                    deferredInfoAction = .confirmDelete(photo)
                    showsInfo = false
                },
                onRequestPurge: { photo in
                    deferredInfoAction = .confirmPurge(photo)
                    showsInfo = false
                },
                onImportDraft: { draft in
                    deferredInfoAction = .importDraft(draft)
                    showsInfo = false
                }
            )
            .presentationDetents([.fraction(0.46), .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
            .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.46)))
            .photoDrawerBackground()
        }
        .alert(
            "移到回收站？",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            presenting: deleteTarget
        ) { photo in
            Button("移到回收站", role: .destructive) {
                moveToTrash(photo)
            }
            Button("取消", role: .cancel) {
                deleteTarget = nil
            }
        } message: { _ in
            Text("照片将存放在个人中心的回收站，可随时找回或彻底清除。网站变更会在“发布与同步”中推送后生效。")
        }
        .alert(
            "彻底删除这张照片？",
            isPresented: Binding(get: { purgeTarget != nil }, set: { if !$0 { purgeTarget = nil } }),
            presenting: purgeTarget
        ) { photo in
            Button("彻底删除", role: .destructive) {
                purge(photo)
            }
            Button("取消", role: .cancel) {
                purgeTarget = nil
            }
        } message: { _ in
            Text("此操作无法撤销，照片将从内容库永久移除。")
        }
        .alert("操作状态", isPresented: $showsMessage) {
            Button("好", role: .cancel) {
                if dismissesAfterMessage { dismiss() }
            }
        } message: { Text(message ?? "") }
        .collectionZoomDestination(id: current.id, namespace: zoomNamespace, enabled: !reduceMotion)
    }

    // MARK: - Monochrome Full-Bleed Viewer Controls

    private var viewerActions: some View {
        HStack(spacing: ButtonMetrics.floatingSpacing) {
            Button {
                Haptics.light()
                showsInfo = true
            } label: {
                ActionIcon("照片信息", systemImage: "info.circle")
            }
            .disabled(isWorking)
            .accessibilityLabel("照片信息")
            .accessibilityIdentifier("photo-detail-info")

            managementMenu
        }
    }

    private var managementMenu: some View {
        Button {
            Haptics.light()
            showsManagementMenu.toggle()
        } label: {
            if isWorking {
                ProgressView().tint(.white).modifier(ActionHitArea())
            } else {
                ActionIcon("管理照片", systemImage: "ellipsis")
            }
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .accessibilityLabel("管理照片")
        .accessibilityIdentifier("photo-detail-menu")
    }

    @ViewBuilder
    private var managementMenuContent: some View {
        switch current {
        case .website(let photo):
            let state = library.stateOfPhoto(photo.id)
            let pendingText = pendingStatusLabel(for: photo.id)
            let header = pendingText.map { "\(state.title) · \($0)" } ?? state.title

            MotionMenuSectionHeader(title: header)
            MotionMenuRowButton(title: "照片信息", systemImage: "info.circle") {
                showsManagementMenu = false
                showsInfo = true
            }

            if state == .deleted {
                MotionMenuRowButton(title: "恢复到未发表", systemImage: "arrow.uturn.backward") {
                    showsManagementMenu = false
                    restore(photo)
                }
            } else if state == .published {
                MotionMenuRowButton(title: "下架到未发表", systemImage: "arrow.down.circle") {
                    showsManagementMenu = false
                    setState(photo, to: .unpublished)
                }
                .disabled(!canPublish)
                .opacity(canPublish ? 1 : 0.45)
            } else {
                MotionMenuRowButton(title: "发表", systemImage: "arrow.up.circle") {
                    showsManagementMenu = false
                    setState(photo, to: .published)
                }
                .disabled(!canPublish)
                .opacity(canPublish ? 1 : 0.45)
            }

            Divider().padding(.vertical, 3)

            if state == .deleted {
                MotionMenuRowButton(title: "彻底删除", systemImage: "trash.slash", isDestructive: true) {
                    showsManagementMenu = false
                    purgeTarget = photo
                }
            } else {
                MotionMenuRowButton(title: "移到回收站", systemImage: "trash", isDestructive: true) {
                    showsManagementMenu = false
                    deleteTarget = photo
                }
                .disabled(state == .published && !canPublish)
                .opacity(state == .published && !canPublish ? 0.45 : 1)
            }

            if !canPublish && state != .deleted {
                Text("登录 GitHub 后可发表与下架")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
        case .local(let draft):
            MotionMenuSectionHeader(title: "本地草稿")
            MotionMenuRowButton(title: "照片信息", systemImage: "info.circle") {
                showsManagementMenu = false
                showsInfo = true
            }
            MotionMenuRowButton(title: "保存到未发表", systemImage: "tray.and.arrow.down") {
                showsManagementMenu = false
                Task { await importDraft(draft) }
            }
            .disabled(ProcessInfo.processInfo.arguments.contains("--uitest-long-photo"))
        }
    }

    private func pendingStatusLabel(for photoID: String) -> String? {
        guard let change = pending.pendingChange(forContentKey: "photo:" + photoID) else { return nil }
        switch change.kind {
        case .addPhoto: return "待发布"
        case .unpublishPhoto: return "待下架"
        case .deletePhoto: return "待删除"
        default: return nil
        }
    }

    private func performDeferredInfoAction() {
        guard let action = deferredInfoAction else { return }
        deferredInfoAction = nil
        switch action {
        case .setState(let photo, let state):
            setState(photo, to: state)
        case .restore(let photo):
            restore(photo)
        case .confirmDelete(let photo):
            deleteTarget = photo
        case .confirmPurge(let photo):
            purgeTarget = photo
        case .importDraft(let draft):
            Task { await importDraft(draft) }
        }
    }

    private func report(_ text: String) {
        message = text
        showsMessage = true
    }

    private func setState(_ photo: WebsitePhoto, to state: ContentStatusFilter) {
        do {
            try library.setPhotoState(photo, to: state)
            report("照片已设为\(state.title)。网站变更会在“发布与同步”中推送后生效。")
        } catch { report(error.localizedDescription) }
    }

    private func moveToTrash(_ photo: WebsitePhoto) {
        deleteTarget = nil
        do {
            try library.setPhotoState(photo, to: .deleted)
            dismissesAfterMessage = true
            report("已移到回收站，可在个人中心查看与恢复。网站变更会在“发布与同步”中推送后生效。")
        } catch { report(error.localizedDescription) }
    }

    private func restore(_ photo: WebsitePhoto) {
        do {
            try library.restorePhoto(photo)
            report("已恢复到未发表。")
        } catch { report(error.localizedDescription) }
    }

    private func purge(_ photo: WebsitePhoto) {
        purgeTarget = nil
        do {
            try library.purgePhoto(photo)
            dismissesAfterMessage = true
            report("照片已彻底删除。网站变更会在“发布与同步”中推送后生效。")
        } catch { report(error.localizedDescription) }
    }

    private func importDraft(_ draft: PhotoDraft) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await library.importPhoto(draft: draft, url: store.fileURL(for: draft))
            if await store.removeDraft(id: draft.id) { dismiss() }
            else { report(store.error ?? "已存入未发表，本地导入记录尚未清理。") }
        } catch { report(error.localizedDescription) }
    }
}

// MARK: - iOS 26 Liquid Glass Pull-Up Photo Drawer

private extension View {
    @ViewBuilder
    func photoDrawerBackground() -> some View {
        if #available(iOS 26, *) {
            // Preserve iOS 26 native Liquid Glass partial-height drawer material
            // rather than overriding with an opaque wall.
            self
        } else {
            presentationBackground(.ultraThinMaterial)
        }
    }
}

@MainActor
private struct PhotoInfoSheet: View {
    let selection: PhotoSelection
    let library: ContentLibraryStore
    let pending: PendingChangesStore
    let canPublish: Bool
    let usesFixture: Bool
    let onSetState: (WebsitePhoto, ContentStatusFilter) -> Void
    let onRestore: (WebsitePhoto) -> Void
    let onRequestDelete: (WebsitePhoto) -> Void
    let onRequestPurge: (WebsitePhoto) -> Void
    let onImportDraft: (PhotoDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var width: Int {
        switch selection {
        case .website(let photo): return photo.width
        case .local(let draft): return draft.width
        }
    }

    private var height: Int {
        switch selection {
        case .website(let photo): return photo.height
        case .local(let draft): return draft.height
        }
    }

    private var photoDate: Date? {
        switch selection {
        case .website(let photo):
            let localURL = library.localPreviewURL(for: photo.id) ?? (photo.src.isFileURL ? photo.src : nil)
            return photo.inferredDate(localURL: localURL)
        case .local(let draft):
            return draft.importedAt
        }
    }

    private var websiteState: ContentStatusFilter? {
        guard case .website(let photo) = selection else { return nil }
        return library.stateOfPhoto(photo.id)
    }

    private var statusTitle: String {
        switch selection {
        case .website(let photo): return library.stateOfPhoto(photo.id).title
        case .local: return "本地草稿"
        }
    }

    private var isInFlight: Bool {
        guard case .website(let photo) = selection else { return false }
        return pending.isInFlight(contentKey: "photo:" + photo.id)
    }

    private var publishFraction: Double {
        pending.publishProgress?.fraction ?? 0.2
    }

    private var pendingLabel: String? {
        guard case .website(let photo) = selection,
              let change = pending.pendingChange(forContentKey: "photo:" + photo.id) else { return nil }
        switch change.kind {
        case .addPhoto: return "待发布"
        case .unpublishPhoto: return "待下架"
        case .deletePhoto: return "待删除"
        default: return nil
        }
    }

    private var syncStatusText: String {
        if isInFlight {
            return "推送中 \(Int((publishFraction * 100).rounded()))%"
        }
        if let pendingLabel {
            return pendingLabel
        }
        switch selection {
        case .website(let photo):
            return library.stateOfPhoto(photo.id) == .published ? "已同步" : "仅本地保存"
        case .local:
            return "未导入内容库"
        }
    }

    private var megapixelsText: String {
        let mp = (Double(width) * Double(height)) / 1_000_000.0
        if mp >= 10 { return String(format: "%.0f MP", mp) }
        return String(format: "%.1f MP", max(mp, 0.1))
    }

    private var aspectRatioText: String {
        guard width > 0, height > 0 else { return "—" }
        let divisor = gcd(width, height)
        let rw = width / divisor
        let rh = height / divisor
        if rw <= 24 && rh <= 24 { return "\(rw):\(rh)" }
        let ratio = Double(width) / Double(height)
        if abs(ratio - 1.0) < 0.03 { return "1:1" }
        if abs(ratio - 4.0 / 3.0) < 0.04 { return "4:3" }
        if abs(ratio - 3.0 / 4.0) < 0.04 { return "3:4" }
        if abs(ratio - 16.0 / 9.0) < 0.05 { return "16:9" }
        if abs(ratio - 9.0 / 16.0) < 0.05 { return "9:16" }
        if abs(ratio - 3.0 / 2.0) < 0.04 { return "3:2" }
        if abs(ratio - 2.0 / 3.0) < 0.04 { return "2:3" }
        return String(format: "%.2f:1", ratio)
    }

    private var formattedDate: String? {
        guard let date = photoDate else { return nil }
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return nil }
        return "\(year)年\(month)月\(day)日"
    }

    private var sourceDescription: String {
        switch selection {
        case .website(let photo):
            return photo.sourcePath.isEmpty ? photo.id : photo.sourcePath
        case .local(let draft):
            return draft.filename
        }
    }

    private var groupedSurfaceFill: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05)
    }

    private var groupedSurfaceStroke: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
    }

    private var destructiveInk: Color {
        colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                drawerHeader
                    .motionSheetContent(index: 0)
                quickActionPills
                    .motionSheetContent(index: 1)
                parametersSection
                    .motionSheetContent(index: 2)
                sourceSection
                    .motionSheetContent(index: 3)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 28)
            .animation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion), value: selection.id)
        }
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photo-info-drawer")
    }

    // MARK: - Drawer Header

    private var drawerHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(selection.title.isEmpty ? "未命名照片" : selection.title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    if let formattedDate {
                        Text(formattedDate)
                        Text("·")
                            .foregroundStyle(.tertiary)
                    }
                    Text("\(width) × \(height)")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            closeDrawerButton
        }
    }

    @ViewBuilder
    private var closeDrawerButton: some View {
        if #available(iOS 26, *) {
            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("完成")
            .accessibilityIdentifier("photo-info-done")
        } else {
            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 32, height: 32)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), in: Circle())
            }
            .buttonStyle(CollectionPressStyle())
            .accessibilityLabel("完成")
            .accessibilityIdentifier("photo-info-done")
        }
    }

    // MARK: - Compact Monochrome Quick Action Pills

    @ViewBuilder
    private var quickActionPills: some View {
        VStack(alignment: .leading, spacing: 8) {
            pillGroupContainer {
                switch selection {
                case .website(let photo):
                    let state = library.stateOfPhoto(photo.id)
                    if state == .deleted {
                        drawerActionPill(
                            title: "恢复",
                            systemImage: "arrow.uturn.backward",
                            style: .prominent,
                            disabled: false
                        ) {
                            onRestore(photo)
                        }
                        drawerActionPill(
                            title: "彻底删除",
                            systemImage: "trash.slash",
                            style: .destructive,
                            disabled: false
                        ) {
                            onRequestPurge(photo)
                        }
                    } else if state == .published {
                        drawerActionPill(
                            title: "下架",
                            systemImage: "arrow.down.circle",
                            style: .secondary,
                            disabled: !canPublish
                        ) {
                            onSetState(photo, .unpublished)
                        }
                        drawerActionPill(
                            title: "移到回收站",
                            systemImage: "trash",
                            style: .destructive,
                            disabled: !canPublish
                        ) {
                            onRequestDelete(photo)
                        }
                    } else {
                        drawerActionPill(
                            title: "发表",
                            systemImage: "arrow.up.circle",
                            style: .prominent,
                            disabled: !canPublish
                        ) {
                            onSetState(photo, .published)
                        }
                        drawerActionPill(
                            title: "移到回收站",
                            systemImage: "trash",
                            style: .destructive,
                            disabled: false
                        ) {
                            onRequestDelete(photo)
                        }
                    }
                case .local(let draft):
                    drawerActionPill(
                        title: "保存到未发表",
                        systemImage: "tray.and.arrow.down",
                        style: .prominent,
                        disabled: usesFixture
                    ) {
                        onImportDraft(draft)
                    }
                }
            }

            if case .website(let photo) = selection,
               !canPublish,
               library.stateOfPhoto(photo.id) != .deleted {
                Text("登录 GitHub 后可发表与下架")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
        }
    }

    @ViewBuilder
    private func pillGroupContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) { content() }
            }
        } else {
            HStack(spacing: 10) { content() }
        }
    }

    private enum DrawerPillStyle {
        case prominent
        case secondary
        case destructive
    }

    @ViewBuilder
    private func drawerActionPill(
        title: String,
        systemImage: String,
        style: DrawerPillStyle,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let role: ButtonRole? = style == .destructive ? .destructive : nil
        let label = Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 30)

        if #available(iOS 26, *) {
            switch style {
            case .prominent:
                Button(role: role, action: action) { label }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Color.adaptiveAccent(colorScheme))
                    .foregroundStyle(disabled ? Color.secondary : Color.adaptiveOnAccent(colorScheme))
                    .disabled(disabled)
            case .secondary:
                Button(role: role, action: action) { label }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .foregroundStyle(disabled ? Color.secondary : Color.primary)
                    .disabled(disabled)
            case .destructive:
                Button(role: role, action: action) { label }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .foregroundStyle(disabled ? Color.secondary : destructiveInk)
                    .disabled(disabled)
            }
        } else {
            Button(role: role, action: action) {
                label
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .foregroundStyle(
                        disabled
                            ? Color.secondary
                            : style == .prominent
                                ? Color.adaptiveOnAccent(colorScheme)
                                : (style == .destructive ? destructiveInk : Color.primary)
                    )
                    .background(
                        style == .prominent && !disabled
                            ? Color.adaptiveAccent(colorScheme)
                            : groupedSurfaceFill,
                        in: Capsule()
                    )
                    .overlay {
                        if style != .prominent || disabled {
                            Capsule().strokeBorder(groupedSurfaceStroke, lineWidth: 0.6)
                        }
                    }
            }
            .buttonStyle(CollectionPressStyle())
            .disabled(disabled)
        }
    }

    // MARK: - Grouped Photo Parameters Section

    private var parametersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("照片参数")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                parameterRow(label: "分辨率", value: "\(width) × \(height)")
                rowDivider
                parameterRow(label: "像素", value: megapixelsText)
                rowDivider
                parameterRow(label: "宽高比", value: aspectRatioText)
                rowDivider
                parameterRow(label: "日期", value: formattedDate ?? "未记录")
                rowDivider
                statusRow
                rowDivider
                syncRow
            }
            .background(
                groupedSurfaceFill,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(groupedSurfaceStroke, lineWidth: 0.5)
            }
        }
    }

    private func parameterRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var statusRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("状态")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                statusIndicatorDot
                Text(statusTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var statusIndicatorDot: some View {
        if websiteState == .published {
            Circle()
                .fill(Color.adaptiveAccent(colorScheme))
                .frame(width: 6.5, height: 6.5)
        } else if websiteState == .deleted {
            Circle()
                .fill(destructiveInk)
                .frame(width: 6.5, height: 6.5)
        } else {
            Circle()
                .strokeBorder(Color.secondary, lineWidth: 1.3)
                .frame(width: 6.5, height: 6.5)
        }
    }

    private var syncRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("同步进度")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if isInFlight {
                    RingProgressView(progress: publishFraction, state: .active, size: 15)
                }
                Text(syncStatusText)
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(isInFlight || pendingLabel != nil ? Color.primary : Color.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("文件来源")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("标识")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(sourceDescription)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                groupedSurfaceFill,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(groupedSurfaceStroke, lineWidth: 0.5)
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.07))
            .frame(height: 0.5)
            .padding(.leading, 16)
    }

    private func gcd(_ a: Int, _ b: Int) -> Int {
        var x = abs(a)
        var y = abs(b)
        while y != 0 {
            let t = x % y
            x = y
            y = t
        }
        return max(x, 1)
    }
}
