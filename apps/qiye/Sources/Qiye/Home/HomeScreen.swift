import SwiftUI

struct HomeScreen: View {
    let store: DashboardStore
    let pending: PendingChangesStore
    let repository: GitHubRepository
    let canPush: Bool
    @State private var pushMessage: String?
    @State private var showsPushResult = false
    @State private var showsPendingPushResult = false
    @State private var showsPendingDetails = false
    @State private var showsWebsiteDetails = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }

    private var canClickPush: Bool {
        !pending.isCommitting && !pending.changes.isEmpty && canPush
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                siteAndSyncCard

                if let progress = pending.publishProgress, pending.isCommitting {
                    PublishProgressBanner(progress: progress)
                } else if !pending.changes.isEmpty {
                    pendingActionCard
                }

                contributionsCard

                workflowsCard

                refreshStatus
            }
            .padding(.horizontal, AppPageLayout.horizontalInset)
            .padding(.top, AppPageLayout.topInset)
            .padding(.bottom, 44)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .appPageBackground()
        .appNavigationTitle("发布工作台")
        .toolbar { headerActions }
        .sheet(isPresented: $showsPendingDetails) {
            pendingDetails
        }
        .sheet(isPresented: $showsWebsiteDetails) {
            websiteDetailsSheet
        }
        .task {
            if store.lastRefreshedAt == nil { await store.refresh() }
        }
        .refreshable { await store.refresh() }
        .alert("推送结果", isPresented: $showsPushResult) {
            Button("好", role: .cancel) { }
        } message: { Text(pushMessage ?? "") }
    }

    // MARK: - Toolbar

    private var headerActions: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                Haptics.light()
                showsWebsiteDetails = true
            } label: {
                ToolbarActionIcon("网站状态与仓库", systemImage: "globe")
            }
            Button {
                Haptics.light()
                showsPendingDetails = true
            } label: {
                ToolbarActionIcon(
                    "待推送改动，\(pending.changes.count) 项",
                    systemImage: pending.changes.isEmpty ? "tray" : "tray.and.arrow.up.fill"
                )
            }
        }
    }

    // MARK: - Site & Sync Summary Card

    private var siteAndSyncCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    Haptics.light()
                    showsWebsiteDetails = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "globe")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 38, height: 38)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("栖野")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(DashboardService.websiteURL.host ?? "mmddskq.top")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看栖野站点详情，mmddskq.top")

                Link(destination: DashboardService.websiteURL) {
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                            in: Circle()
                        )
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityLabel("在浏览器访问 mmddskq.top")
            }

            Rectangle()
                .fill(DashboardStyle.outline(colorScheme))
                .frame(height: 0.5)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { statusDetails }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) { statusDetails }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
    }

    @ViewBuilder
    private var statusDetails: some View {
        if let health = store.website.value {
            HStack(spacing: 6) {
                Circle()
                    .fill(websiteStatusColor)
                    .frame(width: 6.5, height: 6.5)
                    .accessibilityHidden(true)
                Text(health.isReachable ? "站点在线" : "站点异常")
                    .foregroundStyle(.primary)
                Text("\(Int(health.duration * 1_000)) ms")
                    .monospacedDigit()
            }
        } else {
            Text(store.website.isLoading ? "正在检测站点…" : "暂无站点状态")
        }

        if let pages = store.pages.value {
            Text("Pages · \(pages.statusLabel)")
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                    in: Capsule()
                )
        }

        if pending.changes.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .bold))
                Text("已同步")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
        } else {
            Text("待推送 \(pending.changes.count) 项")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(onAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(accent, in: Capsule())
        }
    }

    private var websiteStatusColor: Color {
        if let health = store.website.value {
            return health.isReachable ? DashboardStyle.liveOnlineDot(colorScheme) : Color.orange
        }
        return Color.secondary
    }

    // MARK: - Inline Pending Push Card

    private var pendingActionCard: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.light()
                showsPendingDetails = true
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(pending.changes.count) 项本地更改待推送")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("轻点查看变更列表或撤销单条修改")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if canPush {
                Button {
                    Haptics.medium()
                    Task { await push() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                        Text("一键推送")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(CollectionPressStyle())
                .disabled(!canClickPush)
            } else {
                Button {
                    Haptics.light()
                    showsPendingDetails = true
                } label: {
                    Text("查看明细")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                            in: Capsule()
                        )
                }
                .buttonStyle(CollectionPressStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
    }

    // MARK: - Contributions Card

    @ViewBuilder
    private var contributionsCard: some View {
        if let calendar = store.contributions.value {
            ContributionCalendarView(calendar: calendar, isLoading: store.contributions.isLoading)
        } else {
            DashboardCard(title: "贡献活动", symbol: "github-mark", isLoading: store.contributions.isLoading) {
                if store.contributions.isLoading {
                    loading("正在读取 GitHub 贡献活动…")
                }
                if let error = store.contributions.error {
                    DashboardErrorNote(message: error)
                }
                Link("在 GitHub 查看 skqfly", destination: DashboardService.profileURL)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(accent)
                    .frame(minHeight: 40, alignment: .leading)
            }
        }
    }

    // MARK: - Actions Card

    private var workflowsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("网站部署")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                if store.workflows.isLoading {
                    ProgressView().controlSize(.mini)
                        .accessibilityLabel("正在更新网站部署")
                }
                Spacer(minLength: 0)
                Link(destination: DashboardService.actionsURL) {
                    HStack(spacing: 3) {
                        Text("全部运行")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 0) {
                if !store.isConnected {
                    Label("登录 GitHub，查看工作流实时状态。", systemImage: "person.crop.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(16)
                }
                if let runs = store.workflows.value {
                    if runs.isEmpty {
                        Label("暂无工作流运行记录", systemImage: "tray")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(16)
                    } else {
                        ForEach(runs) { run in
                            if run.id != runs.first?.id {
                                Divider().padding(.horizontal, 16)
                            }
                            DashboardWorkflowRow(run: run)
                        }
                    }
                } else if store.workflows.isLoading {
                    loading("正在读取最近的运行记录…")
                        .padding(16)
                }
                if let error = store.workflows.error {
                    DashboardErrorNote(message: error, showsPrevious: store.workflows.value != nil)
                        .padding(16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .collectionSurface(radius: 20)
        }
    }

    // MARK: - Refresh Status

    private var refreshStatus: some View {
        HStack(spacing: 8) {
            if store.isRefreshing {
                Text("正在更新状态…")
            } else if let date = store.lastRefreshedAt {
                Text("最近检查")
                Text(date, style: .relative)
            } else {
                Text("下拉刷新网站与 GitHub 状态")
            }
            Spacer(minLength: 4)
            Button {
                Haptics.light()
                Task { await store.refresh() }
            } label: {
                ActionIcon("刷新状态", systemImage: "arrow.clockwise")
                    .liquidGlassCircle()
            }
            .buttonStyle(CollectionPressStyle())
            .disabled(store.isRefreshing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    // MARK: - Pending Details Sheet

    private var pendingDetails: some View {
        NavigationStack {
            List {
                if let progress = pending.publishProgress, pending.isCommitting {
                    Section("实时发送进度") {
                        PublishProgressBanner(progress: progress)
                            .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                            .listRowBackground(Color.clear)
                    }
                }

                Section {
                    if pending.changes.isEmpty {
                        Label("暂无待推送的改动", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(pending.changes) { change in
                            pendingRow(change)
                        }
                    }
                } header: {
                    Text("\(pending.changes.count) 项暂存操作")
                } footer: {
                    Text("改动暂存在本机，点击下方推送即可提交到 GitHub。")
                }

                Section {
                    pushButton
                    if let error = pending.error { DashboardErrorNote(message: error) }
                    if !canPush {
                        Text("在个人中心登录 GitHub 后即可推送。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appPageBackground()
            .appNavigationTitle("待推送变更")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        showsPendingDetails = false
                    } label: {
                        ToolbarActionIcon("完成", systemImage: "checkmark")
                    }
                    .toolbarConfirmationStyle()
                }
            }
        }
        .presentationDragIndicator(.visible)
        .alert("推送结果", isPresented: $showsPendingPushResult) {
            Button("好", role: .cancel) { }
        } message: { Text(pushMessage ?? "") }
    }

    private func pendingRow(_ change: PendingChange) -> some View {
        let inFlight = pending.isInFlight(contentKey: change.kind.contentKey)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            if inFlight {
                RingProgressView(progress: pending.publishProgress?.fraction ?? 0.1, state: .active, size: 22)
                    .frame(minHeight: 44)
            } else {
                Image(systemName: changeSymbol(change))
                    .foregroundStyle(changeTint(change))
                    .frame(minHeight: 44)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(change.kind.label).font(.subheadline.weight(.semibold))
                Text(changeSummary(change))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button("撤销") { pending.remove(change) }
                .font(.subheadline)
                .contentActionStyle(.borderless)
                .disabled(pending.isCommitting)
                .accessibilityLabel("撤销\(change.kind.label)，\(changeSummary(change))")
        }
    }

    private var pushButton: some View {
        Button {
            Haptics.medium()
            Task { await push() }
        } label: {
            HStack {
                Spacer()
                if pending.isCommitting {
                    ProgressView().controlSize(.small).tint(.secondary)
                    Text("正在推送…")
                } else {
                    Label("推送全部更改", systemImage: "arrow.up.circle.fill")
                }
                Spacer()
            }
        }
        .contentActionStyle(.prominent, size: .large)
        .disabled(!canClickPush)
        .accessibilityLabel(pending.isCommitting ? "正在推送" : "推送全部 \(pending.changes.count) 项改动")
    }

    // MARK: - Website Details Sheet

    private var websiteDetailsSheet: some View {
        NavigationStack {
            List {
                Section("网站与访问") {
                    Link(destination: DashboardService.websiteURL) {
                        HStack {
                            Label("mmddskq.top", systemImage: "globe")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let health = store.website.value {
                        LabeledContent("状态", value: health.isReachable ? "正常可访问" : "响应异常")
                        LabeledContent("HTTP 响应码", value: "\(health.statusCode)")
                        LabeledContent("响应耗时", value: "\(Int(health.duration * 1_000)) ms")
                        LabeledContent("上次检测", value: health.checkedAt.formatted(date: .abbreviated, time: .shortened))
                    }
                }

                if store.isConnected {
                    Section("仓库与部署") {
                        if let repo = store.repository.value {
                            Link(destination: repo.htmlURL) {
                                LabeledContent("仓库分支", value: "\(repo.defaultBranch)")
                            }
                            LabeledContent("最近推送", value: repo.pushedAt?.formatted(date: .abbreviated, time: .shortened) ?? "未知")
                        }
                        if let pages = store.pages.value {
                            LabeledContent("Pages 状态", value: pages.statusLabel)
                            if let branch = pages.source?.branch {
                                LabeledContent("来源分支", value: branch)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .appPageBackground()
            .appNavigationTitle("站点详情")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        showsWebsiteDetails = false
                    } label: {
                        ToolbarActionIcon("完成", systemImage: "checkmark")
                    }
                    .toolbarConfirmationStyle()
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Helpers

    private func changeSummary(_ change: PendingChange) -> String {
        switch change.kind {
        case .addPhoto(_, _, _, _, _, let alt):
            return alt.isEmpty ? "新照片" : alt
        case .deletePhoto(let id, _), .unpublishPhoto(let id, _):
            return id
        case .reorderPhotos(let ids):
            return "\(ids.count) 张已发表照片"
        case .addTalk(_, let text, _, _, _), .editTalk(_, let text, _, _, _):
            return text.isEmpty ? "图片说说" : String(text.prefix(100))
        case .unpublishTalk(let id), .deleteTalk(let id, _):
            return id
        case .saveBlog(let path, let title, _, _),
             .unpublishBlog(let path, let title),
             .deleteBlog(let path, let title, _):
            return title.isEmpty ? path : title
        }
    }

    private func changeSymbol(_ change: PendingChange) -> String {
        switch change.kind {
        case .addPhoto, .addTalk: return "plus.circle.fill"
        case .editTalk, .saveBlog: return "pencil.circle.fill"
        case .unpublishPhoto, .unpublishTalk, .unpublishBlog: return "arrow.down.circle.fill"
        case .deletePhoto, .deleteTalk, .deleteBlog: return "trash.fill"
        case .reorderPhotos: return "arrow.up.arrow.down.circle.fill"
        }
    }

    private func changeTint(_ change: PendingChange) -> Color {
        switch change.kind {
        case .deletePhoto, .deleteTalk, .deleteBlog:
            return colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive
        default:
            return accent
        }
    }

    private func push() async {
        do {
            let sha = try await pending.commitAll(repository: repository)
            Haptics.success()
            pushMessage = "已推送到 GitHub（提交 \(String(sha.prefix(7)))）。网站部署完成后即可见。"
            await store.refresh()
        } catch {
            Haptics.error()
            pushMessage = error.localizedDescription
        }
        if showsPendingDetails {
            showsPendingPushResult = true
        } else {
            showsPushResult = true
        }
    }

    private func loading(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}
