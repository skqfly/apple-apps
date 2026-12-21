import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct BackupScreen: View {
    let canSyncWebsite: Bool
    let offlineError: String?
    let isSyncingOffline: Bool
    var syncProgress: OfflineSyncProgress? = nil
    let refreshOffline: () async -> Void
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsFolderExporter = false
    @State private var showsImporter = false
    @State private var exportFolderURL: URL?
    @State private var message: String?
    @State private var showsMessage = false
    @State private var isWorking = false
    @State private var revealPassword = false

    @AppStorage("webdavURL") private var webdavURL = ""
    @AppStorage("webdavUsername") private var webdavUsername = ""
    @AppStorage("webdavFolderName") private var webdavFolderName = ""
    @State private var webdavPassword = ""

    private let keychain = WebDAVKeychain()
    private let service = BackupService()

    private var destructiveColor: Color {
        colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive
    }

    var body: some View {
        Form {
            Section {
                if let syncProgress, isSyncingOffline || !syncProgress.isFinished {
                    RepoSyncProgressCard(progress: syncProgress, errorMessage: offlineError) {
                        Task { await refreshOffline() }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
                    .listRowBackground(Color.clear)
                } else if isSyncingOffline {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "arrow.triangle.2.circlepath", color: .blue)
                        Text("正在保存网站内容…")
                            .foregroundStyle(.primary)
                        Spacer()
                        ProgressView()
                            .controlSize(.small)
                    }
                } else if let offlineError {
                    HStack(alignment: .top, spacing: 12) {
                        SettingsCircleIcon(systemImage: "exclamationmark.triangle.fill", color: .red)
                        Text(offlineError)
                            .font(.subheadline)
                            .foregroundStyle(destructiveColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                } else {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(
                            systemImage: "internaldrive.fill",
                            color: offlineWebsite != nil ? .green : .gray
                        )
                        Text(offlineWebsite == nil ? "尚未保存网站内容" : "已保存网站内容")
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        MonochromeStatusPill(
                            text: offlineWebsite == nil ? "未同步" : "就绪",
                            tone: offlineWebsite == nil ? .subtle : .accented
                        )
                    }
                }

                if canSyncWebsite {
                    Button {
                        Haptics.light()
                        Task { await refreshOffline() }
                    } label: {
                        HStack(spacing: 12) {
                            SettingsCircleIcon(systemImage: "arrow.clockwise", color: .blue)
                            Text("更新离线副本")
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(isSyncingOffline || isWorking)
                }
            } header: {
                Text("网站离线副本")
            } footer: {
                Text("登录 GitHub 后自动保存文章和站内图片。导出与 WebDAV 备份会带上最近一次保存成功的副本。")
            }

            Section {
                Button {
                    Haptics.light()
                    Task { await exportToFiles() }
                } label: {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "square.and.arrow.up", color: .indigo)
                        Text("导出备份到文件")
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .disabled(isWorking)

                Button {
                    Haptics.light()
                    showsImporter = true
                } label: {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "square.and.arrow.down", color: .teal)
                        Text("从文件恢复备份")
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .disabled(isWorking)
            } header: {
                Text("iCloud Drive / 文件")
            } footer: {
                Text("备份文件夹包含草稿、发布记录和已保存的网站内容，可存到 iCloud Drive 或其他位置。恢复后请重新打开栖页。")
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("服务器地址")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("https://dav.example.com/dav/", text: $webdavURL)
                        .font(.system(.callout, design: .monospaced))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text("用户名")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("输入 WebDAV 用户名", text: $webdavUsername)
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text("密码（仅存本机钥匙串）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Group {
                            if revealPassword {
                                TextField("输入 WebDAV 密码", text: $webdavPassword)
                            } else {
                                SecureField("输入 WebDAV 密码", text: $webdavPassword)
                            }
                        }
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        Button {
                            Haptics.selection()
                            revealPassword.toggle()
                        } label: {
                            Image(systemName: revealPassword ? "eye.slash" : "eye")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(revealPassword ? "隐藏密码" : "显示密码")
                    }
                }
                .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text("备份文件夹名")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("上传后自动记住文件夹名", text: $webdavFolderName)
                        .font(.system(.callout, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.vertical, 2)
            } header: {
                Text("WebDAV")
            } footer: {
                Text("密码仅保存在设备钥匙串。上传后会记住文件夹名，下载时使用同一个名字。")
            }

            Section {
                Button {
                    Haptics.light()
                    Task { await uploadToWebDAV() }
                } label: {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "arrow.up.circle.fill", color: .blue)
                        Text("上传备份到 WebDAV")
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .disabled(isWorking)

                Button {
                    Haptics.light()
                    Task { await downloadFromWebDAV() }
                } label: {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "arrow.down.circle.fill", color: .green)
                        Text("从 WebDAV 下载并恢复")
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .disabled(isWorking)

                if isWorking {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在处理…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("备份与恢复")
        .task { webdavPassword = keychain.read() ?? "" }
        .sheet(isPresented: $showsFolderExporter) {
            if let exportFolderURL {
                FolderExporter(folderURL: exportFolderURL, isPresented: $showsFolderExporter) { error in
                    try? FileManager.default.removeItem(at: exportFolderURL)
                    self.exportFolderURL = nil
                    if let error { report(error.localizedDescription) }
                }
            }
        }
        .fileImporter(
            isPresented: $showsImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            Task { await handleImport(result) }
        }
        .alert("备份与恢复", isPresented: $showsMessage) {
            Button("好", role: .cancel) { }
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - Files

    private func exportToFiles() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let folder = try await makeTempBackupFolder()
            exportFolderURL = folder
            showsFolderExporter = true
        } catch {
            report(error.localizedDescription)
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) async {
        isWorking = true
        defer { isWorking = false }
        do {
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                try await service.restore(from: url)
                report("已恢复。请退出并重新打开栖页让数据生效。")
            case .failure(let error):
                report(error.localizedDescription)
            }
        } catch {
            report(error.localizedDescription)
        }
    }

    private func makeTempBackupFolder() async throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("QiyeBackups", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let folder = directory.appendingPathComponent(folderName(), isDirectory: true)
        do {
            try await service.prepareBackupFolder(to: folder)
            return folder
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private func folderName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "栖页备份-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(8))"
    }

    // MARK: - WebDAV

    private func currentServer() throws -> WebDAVServer {
        let trimmed = webdavURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw BackupError.invalidServerURL
        }
        guard !webdavUsername.isEmpty, !webdavPassword.isEmpty else {
            throw BackupError.noServer
        }
        return WebDAVServer(baseURL: url, username: webdavUsername, password: webdavPassword)
    }

    private func uploadToWebDAV() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let server = try currentServer()
            keychain.save(webdavPassword)
            let folder = try await makeTempBackupFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let name = folder.lastPathComponent
            try await service.webDAVUpload(folderURL: folder, folderName: name, to: server)
            webdavFolderName = name
            report("已上传到 WebDAV。")
        } catch {
            report(error.localizedDescription)
        }
    }

    private func downloadFromWebDAV() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let server = try currentServer()
            keychain.save(webdavPassword)
            let name = webdavFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw BackupError.noServer }
            let folder = try await service.webDAVDownload(folderName: name, from: server)
            defer { try? FileManager.default.removeItem(at: folder) }
            try await service.restore(from: folder)
            report("已下载并恢复。请退出并重新打开栖页让数据生效。")
        } catch {
            report(error.localizedDescription)
        }
    }

    private func report(_ text: String) {
        message = text
        showsMessage = true
    }
}

/// Exports a directory via the system document picker so the user can save the
/// whole backup folder to iCloud Drive or any Files location.
private struct FolderExporter: UIViewControllerRepresentable {
    let folderURL: URL
    @Binding var isPresented: Bool
    let onCompletion: (Error?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> PresenterController {
        PresenterController(folderURL: folderURL, coordinator: context.coordinator)
    }

    func updateUIViewController(_ controller: PresenterController, context: Context) {
        controller.folderURL = folderURL
        controller.coordinator = context.coordinator
    }

    final class PresenterController: UIViewController {
        var folderURL: URL
        weak var coordinator: Coordinator?
        private var didPresent = false

        init(folderURL: URL, coordinator: Coordinator) {
            self.folderURL = folderURL
            self.coordinator = coordinator
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !didPresent else { return }
            didPresent = true
            let picker = UIDocumentPickerViewController(forExporting: [folderURL], asCopy: true)
            picker.delegate = coordinator
            present(picker, animated: false)
        }
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private var parent: FolderExporter
        init(_ parent: FolderExporter) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.isPresented = false
            parent.onCompletion(nil)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.isPresented = false
            parent.onCompletion(nil)
        }
    }
}
