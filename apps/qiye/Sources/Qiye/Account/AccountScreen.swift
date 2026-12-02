import SwiftUI

@MainActor
struct AccountScreen: View {
    let store: AccountStore
    let library: ContentLibraryStore
    let offlineError: String?
    let isSyncingOffline: Bool
    let refreshOffline: () async -> Void
    var openStudio: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = "dark"
    #if DEBUG
    @State private var showsLogin = ProcessInfo.processInfo.arguments.contains("--login")
    #endif

    private var deletedCount: Int {
        library.blogs(in: .deleted).count + library.photos(in: .deleted).count + library.talks(in: .deleted).count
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
            List {
                Section {
                    NavigationLink {
                        GitHubLoginScreen(store: store)
                    } label: {
                        if store.isSignedIn {
                            AccountProfileView(name: store.name, avatarURL: store.avatarURL)
                        } else {
                            Label {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("登录 GitHub").font(.headline)
                                    Text("连接网站仓库，管理博客、说说与照片")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "person.crop.circle").font(.title)
                            }
                            .padding(.vertical, 8)
                        }
                    }
                }

                Section("站点与内容") {
                    if let openStudio {
                        Button(action: openStudio) {
                            HStack {
                                Label("发布工作台", systemImage: "tray.and.arrow.up")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }

                    NavigationLink {
                        TrashScreen(library: library)
                    } label: {
                        HStack {
                            Label("回收站", systemImage: "trash")
                            Spacer()
                            if deletedCount > 0 {
                                Text("\(deletedCount)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.red)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.red.opacity(0.12), in: Capsule())
                            }
                        }
                    }

                    NavigationLink {
                        WebsiteSettingsScreen()
                    } label: {
                        Label("网站与部署信息", systemImage: "globe")
                    }

                    NavigationLink {
                        BackupScreen(canSyncWebsite: store.isSignedIn, offlineError: offlineError,
                                     isSyncingOffline: isSyncingOffline, refreshOffline: refreshOffline)
                    } label: {
                        Label("备份与恢复", systemImage: "externaldrive.badge.icloud")
                    }
                }

                Section("偏好") {
                    NavigationLink {
                        AISettingsScreen()
                    } label: {
                        HStack {
                            Label("AI 写作助手", systemImage: "sparkles")
                            Spacer()
                            Text(AISettingsStore.shared.isConfigured ? "已配置" : "未配置")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AISettingsStore.shared.isConfigured ? Color.appAccent : .secondary)
                        }
                    }

                    NavigationLink {
                        AppearanceSettingsScreen()
                    } label: {
                        HStack {
                            Label("外观", systemImage: "circle.lefthalf.filled")
                            Spacer()
                            Text(appearanceLabel)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    NavigationLink {
                        AppInformationScreen()
                    } label: {
                        Label("关于栖页", systemImage: "info.circle")
                    }
                }
            }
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
                        dismiss()
                    } label: {
                        ToolbarActionIcon("完成", systemImage: "checkmark")
                    }
                    .toolbarConfirmationStyle()
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
        .tint(Color.appAccent)
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        .task { await store.restore() }
    }
}
