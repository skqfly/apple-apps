import SwiftUI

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
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("appearance") private var appearance = "dark"
    #if DEBUG
    @State private var showsLogin = ProcessInfo.processInfo.arguments.contains("--login")
    #endif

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

    private var appearanceLabel: String {
        switch appearance {
        case "light": "浅色"
        case "dark": "深色"
        default: "跟随系统"
        }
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
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .appPageBackground()
            .appNavigationTitle("个人中心")
            #if DEBUG
            .navigationDestination(isPresented: $showsLogin) {
                GitHubLoginScreen(store: store)
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        ToolbarActionIcon("完成", systemImage: "checkmark")
                    }
                    .toolbarConfirmationStyle()
                    .accessibilityLabel("完成")
                    .accessibilityIdentifier("account-done")
                }
            }
        }
        .presentationDragIndicator(.visible)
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
                    AccountProfileView(name: store.name, avatarURL: store.avatarURL)
                } else {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                                .frame(width: 50, height: 50)
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        }
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("登录 GitHub")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("连接网站仓库，管理博客、说说与照片")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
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
                        MonochromeFormIcon(
                            systemImage: "tray.and.arrow.up",
                            isProminent: pendingCount > 0
                        )
                        Text("发布工作台")
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        if pendingCount > 0 {
                            MonochromeStatusPill(text: "\(pendingCount) 项待推", tone: .prominent)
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
                    MonochromeFormIcon(
                        systemImage: "trash",
                        isDestructive: deletedCount > 0
                    )
                    Text("回收站")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if deletedCount > 0 {
                        MonochromeStatusPill(text: "\(deletedCount)", tone: .destructive)
                    }
                }
            }

            NavigationLink {
                WebsiteSettingsScreen()
            } label: {
                HStack(spacing: 12) {
                    MonochromeFormIcon(systemImage: "globe")
                    Text("网站与部署信息")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text("mmddskq.top")
                        .font(.caption.monospaced())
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
                    MonochromeFormIcon(systemImage: "externaldrive.badge.icloud")
                    Text("备份与恢复")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if isSyncingOffline {
                        ProgressView()
                            .controlSize(.small)
                    } else if offlineError != nil {
                        MonochromeStatusPill(text: "同步异常", tone: .destructive)
                    }
                }
            }
        } header: {
            Text("站点与内容")
        }
    }

    private var preferencesSection: some View {
        Section {
            NavigationLink {
                AISettingsScreen()
            } label: {
                HStack(spacing: 12) {
                    MonochromeFormIcon(systemImage: "sparkles")
                    Text("AI 写作助手")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    MonochromeStatusPill(
                        text: AISettingsStore.shared.isConfigured ? "已配置" : "未配置",
                        tone: AISettingsStore.shared.isConfigured ? .accented : .subtle
                    )
                }
            }

            NavigationLink {
                AppearanceSettingsScreen()
            } label: {
                HStack(spacing: 12) {
                    MonochromeFormIcon(systemImage: "circle.lefthalf.filled")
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
                    MonochromeFormIcon(systemImage: "info.circle")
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
        }
    }
}
