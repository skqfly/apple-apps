import SwiftUI

@MainActor
struct AISettingsScreen: View {
    var store: AISettingsStore = .shared
    var isPresentedInSheet: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var apiProtocol: AIProtocol
    @State private var modelIDs: [String] = []
    @State private var modelSearch = ""
    @State private var showsModels = false
    @State private var isFetching = false
    @State private var modelFeedback: String?
    @State private var modelTask: Task<Void, Never>?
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
        _apiProtocol = State(initialValue: store.apiProtocol)
        _baseURL = State(initialValue: store.baseURL)
        _model = State(initialValue: store.model)
        _apiKey = State(initialValue: store.readAPIKey())
    }

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var destructiveColor: Color {
        colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive
    }

    var body: some View {
        Form {
            Section("接口协议") {
                Picker("协议", selection: $apiProtocol) {
                    ForEach(AIProtocol.allCases, id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                }
                .onChange(of: apiProtocol) { old, new in
                    if baseURL.isEmpty || baseURL == old.defaultBase { baseURL = new.defaultBase }
                    apiKey = ""
                    revealKey = false
                }

                Button("使用官方 /v1 地址") {
                    if URL(string: baseURL)?.host != URL(string: apiProtocol.defaultBase)?.host {
                        apiKey = ""
                        revealKey = false
                    }
                    baseURL = apiProtocol.defaultBase
                }
            }
            .disabled(isFetching || isTesting)

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("HTTPS 接口地址")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(apiProtocol.defaultBase, text: $baseURL)
                        .font(.system(.callout, design: .monospaced))
                        .keyboardType(.URL)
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
                        .privacySensitive()

                        Button {
                            Haptics.selection()
                            revealKey.toggle()
                        } label: {
                            Image(systemName: revealKey ? "eye.slash" : "eye")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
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
                Text("密钥保存在本机钥匙串。使用写作功能时，相关文字会发送到所填接口。")
            }
            .disabled(isFetching || isTesting)

            Section("写作模型") {
                TextField("输入模型 ID", text: $model)
                    .font(.system(.callout, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(isTesting)

                Button {
                    guard !isFetching else { return }
                    isFetching = true
                    modelTask = Task { await fetchModels() }
                } label: {
                    if isFetching {
                        ProgressView("正在获取模型…")
                    } else {
                        Label("获取模型列表", systemImage: "list.bullet")
                    }
                }
                .disabled(isFetching || isTesting || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          AISettingsStore.endpoint(for: baseURL, protocol: apiProtocol) == nil)

                if !modelIDs.isEmpty {
                    Button("选择模型（\(modelIDs.count)）") { showsModels = true }
                        .disabled(isFetching || isTesting)
                }
                if let modelFeedback {
                    Text(modelFeedback).font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    Haptics.medium()
                    guard !isTesting else { return }
                    isTesting = true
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
                            Label("保存并测试连接", systemImage: "link")
                        }
                        Spacer()
                    }
                }
                .contentActionStyle(.prominent, size: .large)
                .disabled(isTesting || isFetching)
                .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))

                if let feedback {
                    HStack(alignment: .top, spacing: 12) {
                        SettingsCircleIcon(
                            systemImage: feedback.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                            color: feedback.ok ? .green : .red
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
                            SettingsCircleIcon(systemImage: "trash.fill", color: .red)
                            Text("清除已保存密钥")
                                .foregroundStyle(destructiveColor)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(isFetching || isTesting)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .onChange(of: baseURL) { old, new in
            if let oldHost = URL(string: old)?.host, oldHost != URL(string: new)?.host {
                apiKey = ""
                revealKey = false
            }
            resetModelList()
            feedback = nil
        }
        .onChange(of: apiKey) { _, _ in resetModelList() }
        .onChange(of: apiProtocol) { _, _ in resetModelList() }
        .onDisappear { modelTask?.cancel() }
        .sheet(isPresented: $showsModels) { modelPicker }
        .appNavigationTitle("AI 写作助手")
        .toolbar {
            if isPresentedInSheet {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        dismiss()
                    } label: {
                        Text("完成")
                            .font(.body.weight(.medium))
                    }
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
                resetModelList()
            }
        } message: {
            Text("将从本机钥匙串移除已保存的 API 密钥，接口地址与模型名称会保留。")
        }
    }

    private var modelPicker: some View {
        NavigationStack {
            List(modelIDs.filter { modelSearch.isEmpty || $0.localizedStandardContains(modelSearch) }, id: \.self) { id in
                Button {
                    model = id
                    feedback = nil
                    showsModels = false
                } label: {
                    HStack {
                        Text(id)
                            .foregroundStyle(.primary)
                        Spacer()
                        if id == model {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(id == model ? [.isSelected] : [])
            }
            .searchable(text: $modelSearch, prompt: "搜索模型")
            .appNavigationTitle("选择模型", onLeadingClose: { showsModels = false })
        }
    }

    private func resetModelList() {
        modelIDs = []
        modelFeedback = nil
    }

    private func fetchModels() async {
        defer { isFetching = false }
        modelFeedback = nil
        do {
            let ids = try await store.listModels(baseURL: baseURL, apiKey: apiKey, protocol: apiProtocol)
            try Task.checkCancellation()
            modelIDs = ids
            modelSearch = ""
            if ids.isEmpty {
                modelFeedback = "接口未返回模型，可手动输入模型 ID。"
            } else {
                showsModels = true
            }
        } catch {
            guard !Task.isCancelled else { return }
            modelFeedback = error.localizedDescription
        }
    }

    private func saveAndTest() async {
        feedback = nil
        defer { isTesting = false }
        do {
            try store.save(baseURL: baseURL, model: model, apiKey: apiKey, protocol: apiProtocol)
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
