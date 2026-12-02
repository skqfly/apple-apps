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
    @State private var confirmsDelete = false
    @State private var confirmsPurge = false
    @State private var showsInfo = false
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
                MediaViewerItem(id: selected.id, url: photo.src, previewURL: photo.previewLarge)
            case .local(let draft):
                MediaViewerItem(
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
            onIndexChange: { index in
                currentIndex = index
                let resolved = selections.indices.contains(index) ? selections[index] : selection
                onPhotoChange(resolved.id)
            }
        )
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog("移到回收站？", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("移到回收站", role: .destructive) { moveToTrash() }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("照片将存放在个人中心的回收站，可随时找回或彻底清除。网站变更会在“发布与同步”中推送后生效。")
        }
        .confirmationDialog("彻底删除这张照片？", isPresented: $confirmsPurge, titleVisibility: .visible) {
            Button("彻底删除", role: .destructive) { purge() }
            Button("取消", role: .cancel) { purgeTarget = nil }
        } message: {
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
        Menu {
            switch current {
            case .website(let photo):
                let state = library.stateOfPhoto(photo.id)
                let pendingText = pendingStatusLabel(for: photo.id)
                let header = pendingText.map { "\(state.title) · \($0)" } ?? state.title

                Section(header) {
                    Button("照片信息", systemImage: "info.circle") {
                        showsInfo = true
                    }

                    if state == .deleted {
                        Button("恢复到未发表", systemImage: "arrow.uturn.backward") { restore(photo) }
                    } else if state == .published {
                        Button("下架到未发表", systemImage: "arrow.down.circle") { setState(photo, to: .unpublished) }
                            .disabled(!canPublish)
                    } else {
                        Button("发表", systemImage: "arrow.up.circle") { setState(photo, to: .published) }
                            .disabled(!canPublish)
                    }
                }

                Section {
                    if state == .deleted {
                        Button("彻底删除", systemImage: "trash.slash", role: .destructive) {
                            purgeTarget = photo
                            confirmsPurge = true
                        }
                    } else {
                        Button("移到回收站", systemImage: "trash", role: .destructive) {
                            deleteTarget = photo
                            confirmsDelete = true
                        }
                        .disabled(state == .published && !canPublish)
                    }
                }

                if !canPublish && state != .deleted {
                    Text("登录 GitHub 后可发表与下架")
                }
            case .local(let draft):
                Section("本地草稿") {
                    Button("照片信息", systemImage: "info.circle") {
                        showsInfo = true
                    }
                    Button("保存到未发表", systemImage: "tray.and.arrow.down") {
                        Task { await importDraft(draft) }
                    }
                    .disabled(ProcessInfo.processInfo.arguments.contains("--uitest-long-photo"))
                }
            }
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
            confirmsDelete = true
        case .confirmPurge(let photo):
            purgeTarget = photo
            confirmsPurge = true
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

    private func moveToTrash() {
        guard let photo = deleteTarget else { return }
        defer { deleteTarget = nil }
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

    private func purge() {
        guard let photo = purgeTarget else { return }
        defer { purgeTarget = nil }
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

// MARK: - Apple Photos-Style Minimal Metadata Sheet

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

    private var statusTitle: String {
        switch selection {
        case .website(let photo): return library.stateOfPhoto(photo.id).title
        case .local: return "本地草稿"
        }
    }

    private var isPublished: Bool {
        if case .website(let photo) = selection {
            return library.stateOfPhoto(photo.id) == .published
        }
        return false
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerSummary
                    specsCard
                    metadataCard
                    actionsCard
                }
                .padding(.horizontal, AppPageLayout.horizontalInset)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .appPageBackground()
            .appNavigationTitle("照片信息")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarActionIcon("完成", systemImage: "xmark")
                    }
                    .accessibilityLabel("完成")
                }
            }
        }
    }

    private var headerSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(selection.title.isEmpty ? "未命名照片" : selection.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(statusTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isPublished ? Color.adaptiveOnAccent(colorScheme) : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        isPublished
                            ? Color.adaptiveAccent(colorScheme)
                            : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07),
                        in: Capsule()
                    )

                if let pendingLabel {
                    Text(pendingLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                            in: Capsule()
                        )
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var specsCard: some View {
        HStack(spacing: 0) {
            specCell(label: "分辨率", value: "\(width) × \(height)")
            specDivider
            specCell(label: "像素", value: megapixelsText)
            specDivider
            specCell(label: "比例", value: aspectRatioText)
        }
        .padding(.vertical, 14)
        .collectionSurface(radius: 16)
    }

    private func specCell(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var specDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
            .frame(width: 0.5, height: 28)
    }

    private var metadataCard: some View {
        VStack(spacing: 0) {
            if let formattedDate {
                infoRow(label: "日期", value: formattedDate)
                rowDivider
            }
            infoRow(label: "标识", value: sourceDescription, monospaced: true)
        }
        .collectionSurface(radius: 16)
    }

    private func infoRow(label: String, value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(monospaced ? .caption.monospaced() : .subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 16)
    }

    @ViewBuilder
    private var actionsCard: some View {
        switch selection {
        case .website(let photo):
            let state = library.stateOfPhoto(photo.id)
            VStack(spacing: 10) {
                if state == .deleted {
                    primaryActionButton("恢复到未发表", systemImage: "arrow.uturn.backward") {
                        onRestore(photo)
                    }
                    destructiveActionButton("彻底删除", systemImage: "trash.slash") {
                        onRequestPurge(photo)
                    }
                } else {
                    if state == .published {
                        secondaryActionButton("下架到未发表", systemImage: "arrow.down.circle", disabled: !canPublish) {
                            onSetState(photo, .unpublished)
                        }
                    } else {
                        primaryActionButton("发表到网站", systemImage: "arrow.up.circle", disabled: !canPublish) {
                            onSetState(photo, .published)
                        }
                    }

                    destructiveActionButton(
                        "移到回收站",
                        systemImage: "trash",
                        disabled: state == .published && !canPublish
                    ) {
                        onRequestDelete(photo)
                    }

                    if !canPublish {
                        Text("登录 GitHub 后可发表与下架")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 2)
                    }
                }
            }
        case .local(let draft):
            primaryActionButton("保存到未发表", systemImage: "tray.and.arrow.down", disabled: usesFixture) {
                onImportDraft(draft)
            }
        }
    }

    private func primaryActionButton(
        _ title: String,
        systemImage: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(disabled ? Color.secondary : Color.adaptiveOnAccent(colorScheme))
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    disabled
                        ? Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                        : Color.adaptiveAccent(colorScheme),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
        }
        .buttonStyle(CollectionPressStyle())
        .disabled(disabled)
    }

    private func secondaryActionButton(
        _ title: String,
        systemImage: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(disabled ? Color.secondary : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .collectionSurface(radius: 14)
        }
        .buttonStyle(CollectionPressStyle())
        .disabled(disabled)
    }

    private func destructiveActionButton(
        _ title: String,
        systemImage: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: .destructive, action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(disabled ? Color.secondary : Color.red)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .collectionSurface(radius: 14)
        }
        .buttonStyle(CollectionPressStyle())
        .disabled(disabled)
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
