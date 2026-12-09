import SwiftUI

struct HomeScreen: View {
    let store: DashboardStore
    let pending: PendingChangesStore
    let repository: GitHubRepository
    let canPush: Bool
    var onClose: (() -> Void)? = nil
    @State private var pushMessage: String?
    @State private var showsPushResult = false
    @State private var showsPendingPushResult = false
    @State private var showsPendingDetails = false
    @State private var showsWebsiteDetails = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }

    private var canClickPush: Bool {
        !pending.isCommitting && !pending.changes.isEmpty && canPush
    }

    var body: some View {
        Form {
            siteOverviewSection
                .motionSheetContent(index: 0)

            if let progress = pending.publishProgress, pending.isCommitting {
                publishProgressSection(progress)
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            } else if !pending.changes.isEmpty {
                pendingQueueSection
                    .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }

            contributionsSection
                .motionSheetContent(index: 1)

            workflowsSection
                .motionSheetContent(index: 2)

            refreshSection
                .motionSheetContent(index: 3)
        }
        .animation(
            MotionTokens.shared.toastSpring(reduceMotion: reduceMotion),
            value: pending.isCommitting ? "committing" : "pending-\(pending.changes.count)"
        )
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("发布工作台", onLeadingClose: onClose)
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

    @ToolbarContentBuilder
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
                    systemImage: pending.changes.isEmpty ? "arrow.up.circle" : "arrow.up.circle.fill"
                )
            }
        }
    }

    // MARK: - Site & Sync Overview Section

    private var siteOverviewSection: some View {
        Section {
            Button {
                Haptics.light()
                showsWebsiteDetails = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "globe")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 36, height: 36)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("栖野")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(DashboardService.websiteURL.host ?? "mmddskq.top")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    if let health = store.website.value {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(websiteStatusColor)
                                .frame(width: 6.5, height: 6.5)
                                .accessibilityHidden(true)
                            Text(health.isReachable ? "在线" : "异常")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看栖野站点详情，mmddskq.top")

            LabeledContent("响应状态") {
                if let health = store.website.value {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(websiteStatusColor)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(health.isReachable ? "正常可访问" : "响应异常")
                            .foregroundStyle(.primary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("\(Int(health.duration * 1_000)) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                } else {
                    Text(store.website.isLoading ? "正在检测…" : "暂无站点状态")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if let pages = store.pages.value {
                LabeledContent("GitHub Pages") {
                    Text(pages.statusLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                            in: Capsule()
                        )
                }
            }

            Button {
                Haptics.light()
                showsPendingDetails = true
            } label: {
                HStack(spacing: 8) {
                    Text("发布队列")
                        .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    if pending.changes.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("已同步")
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                    } else {
                        Text("待推送 \(pending.changes.count) 项")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(onAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(accent, in: Capsule())
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Link(destination: DashboardService.websiteURL) {
                HStack {
                    Label("在浏览器访问站点", systemImage: "safari")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel("在浏览器访问 mmddskq.top")
        } header: {
            Text("站点与同步")
        }
    }

    private var websiteStatusColor: Color {
        if let health = store.website.value {
            return health.isReachable ? DashboardStyle.liveOnlineDot(colorScheme) : Color.orange
        }
        return Color.secondary
    }

    // MARK: - Publish Progress & Pending Queue Sections

    private func publishProgressSection(_ progress: GitHubRepository.PublishProgress) -> some View {
        Section("实时推送进度") {
            PublishProgressBanner(progress: progress)
                .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                .listRowBackground(Color.clear)
        }
    }

    private var pendingQueueSection: some View {
        Section {
            Button {
                Haptics.light()
                showsPendingDetails = true
            } label: {
                HStack(spacing: 12) {
                    Text("\(pending.changes.count)")
                        .font(.footnote.weight(.bold).monospacedDigit())
                        .foregroundStyle(onAccent)
                        .frame(width: 28, height: 28)
                        .background(accent, in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(pending.changes.count) 项本地更改待推送")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("轻点查看变更列表或撤销单条修改")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if canPush {
                Button {
                    Haptics.medium()
                    Task { await push() }
                } label: {
                    HStack(spacing: 6) {
                        Spacer()
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.subheadline.weight(.semibold))
                        Text("一键推送全部更改")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                    }
                    .foregroundStyle(canClickPush ? onAccent : Color.secondary)
                    .padding(.vertical, 11)
                    .background(
                        canClickPush ? accent : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                        in: Capsule()
                    )
                }
                .buttonStyle(.borderless)
                .disabled(!canClickPush)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                .accessibilityLabel("一键推送全部 \(pending.changes.count) 项改动")
            } else {
                Text("在个人中心登录 GitHub 后即可一键推送。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("待推送队列")
        } footer: {
            Text("改动暂存在本机，推送后将原子提交至 GitHub 并自动触发网站部署。")
        }
    }

    // MARK: - Contributions Section (GitHub Activity lives exclusively here)

    private var contributionsSection: some View {
        Section {
            if let calendar = store.contributions.value {
                ContributionCalendarView(
                    calendar: calendar,
                    isLoading: store.contributions.isLoading,
                    embeddedInForm: true
                )
                .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))

                ContributionRecentDaysRow(calendar: calendar)
                    .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))

                if let notice = calendar.notice {
                    Label(notice, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                if store.contributions.isLoading {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在读取 GitHub 贡献活动…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else if let error = store.contributions.error {
                    DashboardErrorNote(message: error)
                        .padding(.vertical, 4)

                    Button {
                        Haptics.light()
                        Task { await store.refresh() }
                    } label: {
                        Label("重新读取贡献记录", systemImage: "arrow.clockwise")
                            .foregroundStyle(accent)
                    }
                } else {
                    Text("下拉刷新以读取近一年 GitHub 贡献活动。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Link(destination: DashboardService.profileURL) {
                HStack {
                    Label("在 GitHub 查看 skqfly", systemImage: "person.crop.circle")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        } header: {
            HStack(spacing: 6) {
                Text("GitHub 活跃")
                if store.contributions.isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("正在更新贡献活动")
                }
            }
        } footer: {
            Text("展示 skqfly 近一年提交活跃度，支持左右滑动浏览并轻点任意日期查看详情。")
        }
    }

    // MARK: - Actions / Deployment Section

    private var workflowsSection: some View {
        Section {
            if !store.isConnected {
                Label("登录 GitHub，查看工作流实时状态。", systemImage: "person.crop.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let runs = store.workflows.value {
                if runs.isEmpty {
                    Label("暂无工作流运行记录", systemImage: "clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(runs) { run in
                        DashboardWorkflowRow(run: run, embeddedInForm: true)
                    }
                }
            } else if store.workflows.isLoading {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在读取最近的运行记录…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = store.workflows.error {
                DashboardErrorNote(message: error, showsPrevious: store.workflows.value != nil)
            }

            Link(destination: DashboardService.actionsURL) {
                HStack {
                    Label("查看全部 Actions 运行", systemImage: "bolt.horizontal.circle")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        } header: {
            HStack(spacing: 6) {
                Text("网站部署")
                if store.workflows.isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("正在更新网站部署")
                }
            }
        }
    }

    // MARK: - Refresh Section

    private var refreshSection: some View {
        Section {
            Button {
                Haptics.light()
                Task { await store.refresh() }
            } label: {
                HStack {
                    Label(store.isRefreshing ? "正在更新状态…" : "立即刷新状态", systemImage: "arrow.clockwise")
                        .foregroundStyle(store.isRefreshing ? Color.secondary : Color.primary)
                    Spacer()
                    if store.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else if let date = store.lastRefreshedAt {
                        Text(date, style: .relative)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(store.isRefreshing)
        } footer: {
            if let date = store.lastRefreshedAt, !store.isRefreshing {
                Text("上次检查于 \(date.formatted(date: .omitted, time: .shortened))，下拉页面也可随时刷新。")
            } else {
                Text("下拉页面即可刷新网站健康状态、部署流水线与 GitHub 活跃记录。")
            }
        }
    }

    // MARK: - Pending Details Sheet

    private var pendingDetails: some View {
        NavigationStack {
            Form {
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
                        ForEach(Array(pending.changes.enumerated()), id: \.element.id) { index, change in
                            pendingRow(change)
                                .motionStaggeredEntrance(index: index)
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
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .appPageBackground()
            .appNavigationTitle("待推送变更")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Haptics.light()
                        showsPendingDetails = false
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(accent)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .alert("推送结果", isPresented: $showsPendingPushResult) {
            Button("好", role: .cancel) { }
        } message: { Text(pushMessage ?? "") }
    }

    private func pendingRow(_ change: PendingChange) -> some View {
        let inFlight = pending.isInFlight(contentKey: change.kind.contentKey)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            if inFlight {
                RingProgressView(progress: pending.publishProgress?.fraction ?? 0.1, state: .active, size: 22)
                    .frame(width: 24)
            } else {
                Image(systemName: changeSymbol(change))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(changeTint(change))
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(change.kind.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(changeSummary(change))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button("撤销") {
                Haptics.selection()
                pending.remove(change)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                in: Capsule()
            )
            .buttonStyle(.borderless)
            .disabled(pending.isCommitting)
            .accessibilityLabel("撤销\(change.kind.label)，\(changeSummary(change))")
        }
    }

    private var pushButton: some View {
        Button {
            Haptics.medium()
            Task { await push() }
        } label: {
            HStack(spacing: 6) {
                Spacer()
                if pending.isCommitting {
                    ProgressView().controlSize(.small).tint(Color.secondary)
                    Text("正在推送…")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.subheadline.weight(.semibold))
                    Text("推送全部更改")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
            }
            .foregroundStyle(canClickPush ? onAccent : Color.secondary)
            .padding(.vertical, 11)
            .background(
                canClickPush ? accent : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                in: Capsule()
            )
        }
        .buttonStyle(.borderless)
        .disabled(!canClickPush)
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        .accessibilityLabel(pending.isCommitting ? "正在推送" : "推送全部 \(pending.changes.count) 项改动")
    }

    // MARK: - Website Details Sheet

    private var websiteDetailsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Link(destination: DashboardService.websiteURL) {
                        HStack {
                            Label("mmddskq.top", systemImage: "globe")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    if let health = store.website.value {
                        LabeledContent("状态") {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(websiteStatusColor)
                                    .frame(width: 6.5, height: 6.5)
                                    .accessibilityHidden(true)
                                Text(health.isReachable ? "正常可访问" : "响应异常")
                                    .foregroundStyle(.primary)
                            }
                        }
                        LabeledContent("HTTP 响应码") {
                            Text("\(health.statusCode)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent("响应耗时") {
                            Text("\(Int(health.duration * 1_000)) ms")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent("上次检测") {
                            Text(health.checkedAt.formatted(date: .abbreviated, time: .shortened))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("网站与访问")
                }

                if store.isConnected {
                    Section {
                        if let repo = store.repository.value {
                            Link(destination: repo.htmlURL) {
                                HStack {
                                    Text("仓库分支")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(repo.defaultBranch)
                                        .font(.subheadline.monospaced())
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                            }
                            LabeledContent("最近推送") {
                                Text(repo.pushedAt?.formatted(date: .abbreviated, time: .shortened) ?? "未知")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let pages = store.pages.value {
                            LabeledContent("Pages 状态") {
                                Text(pages.statusLabel)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                        in: Capsule()
                                    )
                            }
                            if let branch = pages.source?.branch {
                                LabeledContent("来源分支") {
                                    Text(branch)
                                        .font(.subheadline.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("仓库与部署")
                    } footer: {
                        Text("每次推送将在 GitHub 仓库生成一次原子提交，并由 GitHub Pages 自动构建发布。")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .appPageBackground()
            .appNavigationTitle("站点详情")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Haptics.light()
                        showsWebsiteDetails = false
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(accent)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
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
}
