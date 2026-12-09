import SwiftUI

struct GitHubLoginScreen: View {
    let store: AccountStore
    var onClose: (() -> Void)? = nil
    @State private var token = ""
    @State private var confirmsLogout = false
    @State private var showsClassicToken = false
    @State private var loginTask: Task<Void, Never>?
    @FocusState private var tokenFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var destructiveColor: Color {
        colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive
    }

    var body: some View {
        Form {
            if store.isSignedIn {
                Section {
                    AccountProfileView(name: store.name, avatarURL: store.avatarURL)

                    LabeledContent {
                        MonochromeStatusPill(text: "已连接仓库", tone: .accented)
                    } label: {
                        HStack(spacing: 12) {
                            SettingsCircleIcon(systemImage: "checkmark.shield.fill", color: .green)
                            Text("授权状态")
                                .foregroundStyle(.primary)
                        }
                    }

                    FormInfoRow(title: "凭据存储", systemImage: "lock.shield.fill", value: "仅本机钥匙串", iconColor: .blue)
                } header: {
                    Text("当前账户")
                }

                Section {
                    Button(role: .destructive) {
                        Haptics.light()
                        confirmsLogout = true
                    } label: {
                        HStack(spacing: 12) {
                            SettingsCircleIcon(systemImage: "rectangle.portrait.and.arrow.right", color: .red)
                            Text("退出登录")
                                .font(.body.weight(.medium))
                                .foregroundStyle(destructiveColor)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Personal Access Token")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            SecureField("GitHub Personal Access Token", text: $token)
                                .font(.system(.callout, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.asciiCapable)
                                .privacySensitive()
                                .focused($tokenFocused)
                                .submitLabel(.go)
                                .onSubmit(signIn)
                                .disabled(store.isLoading)
                                .accessibilityIdentifier("github-token-field")

                            if !token.isEmpty && !store.isLoading {
                                Button {
                                    Haptics.selection()
                                    token = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("清除 Token")
                            }
                        }
                    }
                    .padding(.vertical, 2)

                    Button {
                        signIn()
                    } label: {
                        HStack(spacing: 8) {
                            Spacer()
                            if store.isLoading {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.secondary)
                                Text("正在验证…")
                            } else {
                                Label("验证并登录", systemImage: "arrow.right.circle.fill")
                            }
                            Spacer()
                        }
                    }
                    .contentActionStyle(.prominent, size: .large)
                    .disabled(store.isLoading || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                } header: {
                    Text("使用 Token 登录")
                } footer: {
                    Text("仅登录 skqfly 账号；验证成功后保存在设备钥匙串中，不会上传或同步到云端。")
                }

                Section {
                    FormExternalLinkRow(
                        title: "前往 GitHub 创建 Fine-grained Token",
                        subtitle: "github.com/settings/personal-access-tokens",
                        systemImage: "key.fill",
                        iconColor: .blue,
                        destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!
                    )

                    guideStepRow(number: "1", text: "Resource owner 选择 skqfly，仅勾选 skqfly.github.io 仓库。")
                    guideStepRow(number: "2", text: "权限设置：Contents 选 Read and write，Actions 选 Read-only。")

                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            Haptics.selection()
                            showsClassicToken.toggle()
                        } label: {
                            HStack(spacing: 8) {
                                Text("也可以使用 Classic Token")
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .rotationEffect(.degrees(showsClassicToken ? 90 : 0))
                                    .animation(
                                        MotionTokens.shared.accordionAnimation(expanding: showsClassicToken, reduceMotion: reduceMotion),
                                        value: showsClassicToken
                                    )
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        MotionAccordionContent(isExpanded: showsClassicToken) {
                            FormExternalLinkRow(
                                title: "创建 Classic Token",
                                subtitle: "仅需勾选 public_repo 权限范围",
                                systemImage: "key.fill",
                                iconColor: .orange,
                                destination: URL(string: "https://github.com/settings/tokens/new?scopes=public_repo&description=Qiye")!
                            )
                            .padding(.top, 10)
                        }
                    }
                } header: {
                    Text("创建 Token 指引")
                }
            }

            if let error = store.error {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        SettingsCircleIcon(systemImage: "exclamationmark.triangle.fill", color: .red)
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(destructiveColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("提示")
                }
            }
        }
        .formStyle(.grouped)
        .appNavigationTitle("GitHub 账户", onLeadingClose: onClose)
        .alert("退出 GitHub 登录？", isPresented: $confirmsLogout) {
            Button("取消", role: .cancel) { }
            Button("退出登录", role: .destructive) {
                Haptics.medium()
                store.logout()
            }
        } message: {
            Text("退出后会清除本机钥匙串中的登录凭据，未推送的本地草稿仍会保留。")
        }
        .onDisappear {
            token = ""
            loginTask?.cancel()
        }
    }

    private func guideStepRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                .frame(width: 22, height: 22)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                    in: Circle()
                )
                .padding(.top, 1)
                .accessibilityHidden(true)

            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    private func signIn() {
        guard !store.isLoading else { return }
        tokenFocused = false
        Haptics.medium()
        loginTask = Task {
            if await store.signIn(token: token) {
                token = ""
                Haptics.success()
            } else {
                Haptics.error()
            }
        }
    }
}
