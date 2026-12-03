import SwiftUI

@MainActor
struct AISettingsScreen: View {
    var store: AISettingsStore = .shared
    var isPresentedInSheet: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var baseURL: String
    @State private var model: String
    @State private var apiKey: String
    @State private var revealKey = false
    @State private var isTesting = false
    @State private var feedback: (ok: Bool, text: String)?
    @State private var confirmsClearKey = false

    init(store: AISettingsStore = .shared, isPresentedInSheet: Bool = false) {
        self.store = store
        self.isPresentedInSheet = isPresentedInSheet
        _baseURL = State(initialValue: store.baseURL)
        _model = State(initialValue: store.model)
        _apiKey = State(initialValue: store.readAPIKey())
    }

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }
    private var destructiveColor: Color {
        colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(onAccent)
                        .frame(width: 40, height: 40)
                        .background(
                            accent,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("AI 写作助手")
                                .font(.headline)
                            MonochromeStatusPill(
                                text: store.isConfigured ? "已配置" : "未配置",
                                tone: store.isConfigured ? .accented : .subtle
                            )
                        }
                        Text("兼容 OpenAI Chat Completions 协议（DeepSeek、OpenAI、硅基流动、自建代理等）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 8) {
                    Text("常用服务商预设")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    EditorialFlowLayout(spacing: 7, lineSpacing: 7) {
                        ForEach(AIProviderPreset.presets) { preset in
                            let selected = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                                .lowercased()
                                .hasPrefix(preset.baseURL.lowercased())
                            Button {
                                Haptics.selection()
                                baseURL = preset.baseURL
                                if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                    AIProviderPreset.presets.contains(where: { $0.suggestedModel == model }) {
                                    model = preset.suggestedModel
                                }
                                feedback = nil
                            } label: {
                                Text(preset.name)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .foregroundStyle(selected ? onAccent : .primary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5.5)
                                    .background(
                                        selected ? accent : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? [.isSelected] : [])
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("HTTPS 接口地址")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("https://api.deepseek.com/v1", text: $baseURL)
                        .font(.system(.callout, design: .monospaced))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text("模型名称")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("deepseek-chat / gpt-4o-mini", text: $model)
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text("API 密钥（仅存本机钥匙串）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Group {
                            if revealKey {
                                TextField("sk-...", text: $apiKey)
                            } else {
                                SecureField("sk-...", text: $apiKey)
                            }
                        }
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        Button {
                            Haptics.selection()
                            revealKey.toggle()
                        } label: {
                            Image(systemName: revealKey ? "eye.slash" : "eye")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(revealKey ? "隐藏密钥" : "显示密钥")
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("连接配置")
            } footer: {
                Text("接口必须使用 HTTPS，自动补全 /chat/completions。API 密钥仅写入本机钥匙串且不同步 iCloud。使用 AI 辅助时会将当前标题、摘要或所选正文发送至你配置的接口。")
            }

            Section {
                Button {
                    Haptics.medium()
                    Task { await saveAndTest() }
                } label: {
                    HStack(spacing: 8) {
                        Spacer()
                        if isTesting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.secondary)
                            Text("正在验证模型连接…")
                        } else {
                            Label("保存并测试连接", systemImage: "bolt.horizontal.circle.fill")
                        }
                        Spacer()
                    }
                }
                .contentActionStyle(.prominent, size: .large)
                .disabled(isTesting)
                .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))

                if let feedback {
                    HStack(alignment: .top, spacing: 12) {
                        MonochromeFormIcon(
                            systemImage: feedback.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                            isDestructive: !feedback.ok
                        )
                        Text(feedback.text)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(feedback.ok ? accent : destructiveColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }

                if store.hasAPIKey {
                    Button(role: .destructive) {
                        Haptics.light()
                        confirmsClearKey = true
                    } label: {
                        HStack(spacing: 12) {
                            MonochromeFormIcon(systemImage: "trash", isDestructive: true)
                            Text("清除已保存密钥")
                                .foregroundStyle(destructiveColor)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("AI 写作助手")
        .toolbar {
            if isPresentedInSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        ToolbarActionIcon("完成", systemImage: "checkmark")
                    }
                    .toolbarConfirmationStyle()
                    .accessibilityLabel("完成")
                }
            }
        }
        .alert("清除本地 AI 密钥？", isPresented: $confirmsClearKey) {
            Button("取消", role: .cancel) { }
            Button("清除密钥", role: .destructive) {
                Haptics.medium()
                store.clearAPIKey()
                apiKey = ""
                feedback = (true, "已从本机钥匙串清除 API 密钥。")
            }
        } message: {
            Text("将从本机钥匙串移除已保存的 API 密钥，接口地址与模型名称会保留。")
        }
    }

    private func saveAndTest() async {
        isTesting = true
        feedback = nil
        defer { isTesting = false }
        do {
            try store.save(baseURL: baseURL, model: model, apiKey: apiKey)
            guard store.isConfigured else {
                feedback = (false, "已保存部分内容，请填全接口地址、模型名称与 API 密钥后再测试。")
                return
            }
            let message = try await store.testConnection()
            Haptics.success()
            feedback = (true, message)
        } catch {
            Haptics.error()
            feedback = (false, error.localizedDescription)
        }
    }
}
