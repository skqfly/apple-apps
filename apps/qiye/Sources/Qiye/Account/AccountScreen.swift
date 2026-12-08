import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

@MainActor
struct AccountScreen: View {
    let store: AccountStore
    let library: ContentLibraryStore
    let offlineError: String?
    let isSyncingOffline: Bool
    var syncProgress: OfflineSyncProgress? = nil
    let refreshOffline: () async -> Void
    var openStudio: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var accountAvatarSize: CGFloat = 54
    @AppStorage("appearance") private var appearance = "dark"
    #if DEBUG
    @State private var showsLogin = ProcessInfo.processInfo.arguments.contains("--login")
    #endif

    private static let siteURL = URL(string: "https://mmddskq.top")!

    private var deletedCount: Int {
        library.blogs(in: .deleted).count
            + library.photos(in: .deleted).count
            + library.talks(in: .deleted).count
    }

    private var pendingCount: Int {
        let allStates = ContentStatusFilter.allCases
        let blogPending = allStates.reduce(0) { sum, state in
            sum + library.blogs(in: state).filter { library.pendingBadge(forBlogPath: $0.path) != nil }.count
        }
        let talkPending = allStates.reduce(0) { sum, state in
            sum + library.talks(in: state).filter { library.pendingBadge(forTalkID: $0.id) != nil }.count
        }
        return blogPending + talkPending
    }

    private var activeBlogCount: Int {
        library.blogs(in: .published).count + library.blogs(in: .unpublished).count
    }

    private var activeTalkCount: Int {
        library.talks(in: .published).count + library.talks(in: .unpublished).count
    }

    private var activePhotoCount: Int {
        library.photos(in: .published).count + library.photos(in: .unpublished).count
    }

    private var accountSummaryText: String {
        if isSyncingOffline {
            if let syncProgress {
                let pct = Int((syncProgress.overallFraction * 100).rounded())
                return pct > 0 ? "正在同步离线副本 · \(pct)%" : "正在同步离线副本…"
            }
            return "正在同步离线副本…"
        }
        if offlineError != nil {
            return "离线同步异常 · 可前往备份与恢复重试"
        }
        if store.isSignedIn {
            let total = activeBlogCount + activeTalkCount + activePhotoCount
            if total > 0 {
                let base = "博客 \(activeBlogCount) · 说说 \(activeTalkCount) · 照片 \(activePhotoCount)"
                return pendingCount > 0 ? "\(base) · 待推 \(pendingCount)" : base
            }
            return "已连接仓库 · skqfly/skqfly.github.io"
        }
        return "未登录 · 登录后自动拉取并缓存仓库内容"
    }

    private var appearanceLabel: String {
        switch appearance {
        case "light": "浅色"
        case "dark": "深色"
        default: "跟随系统"
        }
    }

    private var isCurrentlyDark: Bool {
        switch appearance {
        case "dark": return true
        case "light": return false
        default: return colorScheme == .dark
        }
    }

    private var quickActionLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    private var quickCardFill: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color.appSurface
        #endif
    }

    private var neutralIconColor: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemGray)
        #else
        Color.gray
        #endif
    }

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                    .motionSheetContent(index: 0)
                siteAndContentSection
                    .motionSheetContent(index: 1)
                preferencesSection
                    .motionSheetContent(index: 2)
                quickActionsSection
                    .motionSheetContent(index: 3)
            }
            .formStyle(.grouped)
            .appNavigationTitle("个人中心")
            #if DEBUG
            .navigationDestination(isPresented: $showsLogin) {
                GitHubLoginScreen(store: store)
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Text("完成")
                            .font(.body.weight(.medium))
                    }
                    .accessibilityLabel("完成")
                    .accessibilityIdentifier("account-done")
                }
            }
        }
        .presentationCornerRadius(30)
        .tint(Color.appAccent)
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        .task { await store.restore() }
    }

    // MARK: - Sections

    private var accountSection: some View {
        Section {
            NavigationLink {
                GitHubLoginScreen(store: store)
            } label: {
                if store.isSignedIn {
                    AccountProfileView(
                        name: store.name,
                        avatarURL: store.avatarURL,
                        subtitle: "@skqfly · 账号与仓库授权"
                    )
                } else {
                    HStack(spacing: 14) {
                        SettingsCircleIcon(
                            systemImage: "person.fill",
                            color: .blue,
                            size: accountAvatarSize
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            Text("登录 GitHub")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("连接网站仓库，管理博客、说说与照片")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            Link(destination: Self.siteURL) {
                HStack(spacing: 14) {
                    SettingsCircleIcon(systemImage: "globe", color: .teal, size: 32)
                        .frame(width: accountAvatarSize)

                    Text("个人网站")
                        .font(.body)
                        .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        Text("mmddskq.top")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .accessibilityHidden(true)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("打开个人网站 mmddskq.top")
        } footer: {
            Text(accountSummaryText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
        }
    }

    private var siteAndContentSection: some View {
        Section {
            if let openStudio {
                Button {
                    Haptics.light()
                    openStudio()
                } label: {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "tray.and.arrow.up.fill", color: .blue)
                        Text("发布工作台")
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        if pendingCount > 0 {
                            MonochromeStatusPill(text: "\(pendingCount) 项待推", tone: .solidProminent)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
            }

            NavigationLink {
                TrashScreen(library: library)
            } label: {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "trash.fill", color: .red)
                    Text("回收站")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if deletedCount > 0 {
                        MonochromeStatusPill(text: "\(deletedCount)", tone: .solidDestructive)
                    }
                }
            }

            NavigationLink {
                WebsiteSettingsScreen()
            } label: {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "globe", color: .teal)
                    Text("网站与部署信息")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text("mmddskq.top")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            NavigationLink {
                BackupScreen(
                    canSyncWebsite: store.isSignedIn,
                    offlineError: offlineError,
                    isSyncingOffline: isSyncingOffline,
                    syncProgress: syncProgress,
                    refreshOffline: refreshOffline
                )
            } label: {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "icloud.and.arrow.up.fill", color: .green)
                    Text("备份与恢复")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if isSyncingOffline {
                        ProgressView()
                            .controlSize(.small)
                    } else if offlineError != nil {
                        MonochromeStatusPill(text: "同步异常", tone: .solidDestructive)
                    }
                }
            }
        } header: {
            Text("站点与内容")
        } footer: {
            Text("管理待推送的本地改动、回收站内容，以及站点部署与离线备份。")
        }
    }

    private var preferencesSection: some View {
        Section {
            NavigationLink {
                AISettingsScreen()
            } label: {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "sparkles", color: .purple)
                    Text("AI 写作助手")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(AISettingsStore.shared.isConfigured ? "已配置" : "未配置")
                        .font(.subheadline)
                        .foregroundStyle(AISettingsStore.shared.isConfigured ? Color.green : Color.secondary)
                }
            }

            NavigationLink {
                AppearanceSettingsScreen()
            } label: {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "paintbrush.fill", color: .indigo)
                    Text("外观")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(appearanceLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            NavigationLink {
                AppInformationScreen()
            } label: {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "info", color: neutralIconColor)
                    Text("关于栖页")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(AppVersionInfo.displayTag)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("偏好")
        } footer: {
            Text("配置 AI 写作模型与密钥、深浅色外观及当前应用版本信息。")
        }
    }

    private var quickActionsSection: some View {
        Section {
            quickActionLayout {
                quickActionCard(
                    title: isSyncingOffline ? "同步中" : "更新离线",
                    systemImage: "arrow.clockwise",
                    isLoading: isSyncingOffline,
                    isDisabled: !store.isSignedIn || isSyncingOffline
                ) {
                    Haptics.light()
                    Task { await refreshOffline() }
                }

                quickActionCard(
                    title: isCurrentlyDark ? "浅色模式" : "深色模式",
                    systemImage: isCurrentlyDark ? "sun.max.fill" : "moon.stars.fill"
                ) {
                    Haptics.selection()
                    withAnimation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion)) {
                        appearance = isCurrentlyDark ? "light" : "dark"
                    }
                }

                quickActionCard(
                    title: "部署日志",
                    systemImage: "bolt.horizontal.circle.fill"
                ) {
                    Haptics.light()
                    openURL(DashboardService.actionsURL)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        }
    }

    private func quickActionCard(
        title: String,
        systemImage: String,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 6) {
                Group {
                    if isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.blue)
                    } else {
                        Image(systemName: systemImage)
                            .font(.system(size: 18, weight: .medium))
                    }
                }
                .frame(height: 22)

                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(isDisabled ? Color.secondary : Color.blue)
            .frame(maxWidth: .infinity, minHeight: 68)
            .padding(.horizontal, 8)
            .background(quickCardFill, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(CollectionPressStyle())
        .disabled(isDisabled)
    }
}
