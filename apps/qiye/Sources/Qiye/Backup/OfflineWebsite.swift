import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Per-module download/cache progress reported while pulling the GitHub website repository locally.
struct OfflineSyncProgress: Equatable, Sendable {
    enum ModuleKind: String, CaseIterable, Identifiable, Sendable {
        case site
        case blogs
        case talks
        case photos

        var id: String { rawValue }

        var title: String {
            switch self {
            case .site: return "站点与目录"
            case .blogs: return "博客文章"
            case .talks: return "说说与配图"
            case .photos: return "相册与媒体"
            }
        }

        var shortTitle: String {
            switch self {
            case .site: return "站点"
            case .blogs: return "博客"
            case .talks: return "说说"
            case .photos: return "相册"
            }
        }

        var symbol: String {
            switch self {
            case .site: return "square.grid.2x2"
            case .blogs: return "doc.text"
            case .talks: return "text.bubble"
            case .photos: return "photo.on.rectangle"
            }
        }
    }

    enum ModuleState: Equatable, Sendable {
        case waiting
        case syncing(completed: Int, total: Int)
        case completed(total: Int)
        case failed(String)

        var fraction: Double {
            switch self {
            case .waiting: return 0
            case .syncing(let completed, let total):
                guard total > 0 else { return 0.1 }
                return min(1.0, max(0.04, Double(completed) / Double(total)))
            case .completed: return 1.0
            case .failed: return 0
            }
        }

        var isCompleted: Bool {
            if case .completed = self { return true }
            return false
        }

        var isActive: Bool {
            switch self {
            case .waiting, .syncing: return true
            case .completed, .failed: return false
            }
        }

        var countText: String {
            switch self {
            case .waiting: return "等待中"
            case .syncing(let completed, let total):
                return total > 0 ? "\(completed)/\(total)" : "拉取中…"
            case .completed(let total):
                return total > 0 ? "已缓存 \(total) 项" : "已就绪"
            case .failed:
                return "拉取失败"
            }
        }
    }

    var commitShort: String?
    var modules: [ModuleKind: ModuleState]
    var summary: String
    var isSilentCheck: Bool

    init(
        commitShort: String? = nil,
        modules: [ModuleKind: ModuleState] = [
            .site: .waiting,
            .blogs: .waiting,
            .talks: .waiting,
            .photos: .waiting
        ],
        summary: String = "正在连接 GitHub 仓库…",
        isSilentCheck: Bool = false
    ) {
        self.commitShort = commitShort
        self.modules = modules
        self.summary = summary
        self.isSilentCheck = isSilentCheck
    }

    func state(for kind: ModuleKind) -> ModuleState {
        modules[kind] ?? .waiting
    }

    var overallFraction: Double {
        let all = ModuleKind.allCases
        guard !all.isEmpty else { return 0 }
        let sum = all.reduce(0.0) { $0 + state(for: $1).fraction }
        return min(1.0, max(0.0, sum / Double(all.count)))
    }

    var isFinished: Bool {
        ModuleKind.allCases.allSatisfy { state(for: $0).isCompleted }
    }

    func activeDisplayInfo(preferred: ModuleKind? = nil) -> (label: String, fraction: Double) {
        if isFinished {
            return ("已同步到本地", 1.0)
        }
        if let preferred, case .syncing(let completed, let total) = state(for: preferred) {
            let suffix = total > 0 ? " \(completed)/\(total)" : ""
            return ("同步\(preferred.shortTitle)\(suffix)", state(for: preferred).fraction)
        }
        for kind in ModuleKind.allCases {
            if case .syncing(let completed, let total) = state(for: kind) {
                let suffix = total > 0 ? " \(completed)/\(total)" : ""
                return ("同步\(kind.shortTitle)\(suffix)", overallFraction)
            }
        }
        return ("检查仓库更新", max(0.06, overallFraction))
    }
}

/// Progressive partial payloads emitted while `OfflineWebsiteSync` downloads each module.
enum OfflineSyncPartialPayload: Sendable {
    case siteMetadata(talks: [TalkPost], photos: [WebsitePhoto], projects: [SiteDirectoryEntry], friends: [SiteDirectoryEntry])
    case blogs([BlogPost])
}

/// One completed website snapshot. Source paths and file bytes match the website repository.
struct OfflineWebsite: Sendable {
    static let backupFolderName = "Website"
    static let photoIndex = "src/data/photo-library.json"
    static let siteIndex = "src/data/site.json"
    private static let manifestName = "snapshot.json"
    private static let pointerName = "current"
    private static let activationLock = NSLock()
    static var storage: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OfflineWebsite", isDirectory: true)
    }

    let directory: URL
    let manifest: Manifest
    /// Immutable in-memory index of files present on disk so scrolling image lookups avoid main-thread `stat`.
    private let verifiedPaths: Set<String>

    struct Manifest: Codable, Sendable {
        let commit: String
        let files: [String: String]
    }

    enum Install {
        case update(previous: URL?)
        case restore
    }

    private struct Pointer: Codable {
        let active: UUID
        let previous: UUID?
    }

    init(directory: URL) throws {
        self.directory = directory
        manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appendingPathComponent(Self.manifestName)))
        guard manifest.files.keys.allSatisfy(Self.isManagedPath),
              manifest.files[Self.siteIndex] != nil, manifest.files[Self.photoIndex] != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let fm = FileManager.default
        var existing: Set<String> = []
        existing.reserveCapacity(manifest.files.count)
        for path in manifest.files.keys {
            let url = directory.appending(path: path)
            if fm.fileExists(atPath: url.path) {
                existing.insert(path)
            }
        }
        self.verifiedPaths = existing
    }

    static func current(in storage: URL = Self.storage) -> Self? {
        guard let pointer = readPointer(in: storage) else { return nil }
        return try? Self(directory: storage.appendingPathComponent(pointer.active.uuidString, isDirectory: true))
    }

    private static func readPointer(in storage: URL) -> Pointer? {
        guard let data = try? Data(contentsOf: storage.appendingPathComponent(pointerName)) else { return nil }
        return try? JSONDecoder().decode(Pointer.self, from: data)
    }

    static func withCurrent<T>(_ body: (Self?) throws -> T) rethrows -> T {
        try activationLock.withLock { try body(current()) }
    }

    static func validatedComponents(_ path: String) -> [String]? {
        let parts = path.components(separatedBy: "/")
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") &&
            !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }) else { return nil }
        return parts
    }

    static func isPostPath(_ path: String) -> Bool {
        path.hasPrefix("src/content/posts/") &&
            ["md", "mdx"].contains((path as NSString).pathExtension.lowercased())
    }

    static func isManagedPath(_ path: String) -> Bool {
        guard validatedComponents(path) != nil else { return false }
        if path == photoIndex || path == siteIndex || path == "src/content/posts.json" || isPostPath(path) {
            return true
        }
        return (path.hasPrefix("public/") || path.hasPrefix("src/assets/")) &&
            ["jpg", "jpeg", "png", "webp", "heic", "gif", "svg", "avif", "ico"].contains((path as NSString).pathExtension.lowercased())
    }

    func file(_ path: String) -> URL? {
        guard verifiedPaths.contains(path) else { return nil }
        return directory.appending(path: path)
    }

    func data(_ path: String) throws -> Data {
        guard let url = file(path) else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: url)
    }

    func blogPosts() throws -> [BlogPost] {
        try manifest.files.keys.filter(Self.isPostPath).compactMap { path -> BlogPost? in
            guard !(path as NSString).lastPathComponent.hasPrefix("_") else { return nil }
            let markdown = try data(path)
            guard let text = String(data: markdown, encoding: .utf8) else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            let post = BlogPost.parse(text, path: path)
            guard post.metadata["draft"]?.lowercased() != "true",
                  post.metadata["published"]?.lowercased() != "false" else { return nil }
            return post
        }.sorted { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
    }

    func talks() throws -> [TalkPost] {
        struct Document: Decodable {
            struct Page: Decodable { let entries: [TalkPost] }
            let talksPageContent: Page
        }
        return try JSONDecoder().decode(Document.self, from: data(Self.siteIndex)).talksPageContent.entries
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }

    func validateFiles() throws {
        guard manifest.files.keys.allSatisfy({ file($0) != nil }) else { throw CocoaError(.fileNoSuchFile) }
        _ = try WebsitePhoto.decode(data(Self.photoIndex), relativeTo: GitHubRepository.websiteURL)
        _ = try JSONDecoder().decode(SiteDirectoryDocument.self, from: data(Self.siteIndex))
        _ = try blogPosts()
        _ = try talks()
    }

    func imageURL(for url: URL) -> URL? {
        WebsiteMedia.storedPaths(for: url).lazy.compactMap { self.file($0) }.first
    }

    /// Merges a freshly published local commit (new images, updated JSON/Markdown, deletions)
    /// directly into a new local snapshot so newly published talks, blogs, and photos render
    /// immediately from disk without waiting for GitHub Pages deployment or re-downloading.
    static func applyingLocalCommit(
        base: OfflineWebsite?,
        commitSHA: String,
        files committedFiles: [String: Data],
        deletions: [String],
        in storage: URL = Self.storage
    ) throws -> OfflineWebsite? {
        let fm = FileManager.default
        let filteredAdditions = committedFiles.filter { Self.isManagedPath($0.key) }
        let deletionSet = Set(deletions)
        let hasSiteIndex = filteredAdditions[Self.siteIndex] != nil || (base?.file(Self.siteIndex) != nil)
        let hasPhotoIndex = filteredAdditions[Self.photoIndex] != nil || (base?.file(Self.photoIndex) != nil)
        guard hasSiteIndex, hasPhotoIndex else { return nil }

        let staging = try createStagingDirectory(in: storage)
        do {
            var manifestFiles: [String: String] = [:]
            if let base {
                for (path, sha) in base.manifest.files where !deletionSet.contains(path) && filteredAdditions[path] == nil {
                    guard let source = base.file(path) else { continue }
                    let destination = staging.appending(path: path)
                    try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.copyItem(at: source, to: destination)
                    manifestFiles[path] = sha
                }
            }
            let localTag = "local-\(commitSHA.prefix(12))"
            for (path, data) in filteredAdditions {
                let destination = staging.appending(path: path)
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
                manifestFiles[path] = "\(localTag)-\(data.count)"
            }
            try writeManifest(.init(commit: commitSHA, files: manifestFiles), in: staging)
            let snapshot = try Self(directory: staging)
            try snapshot.validateFiles()
            try snapshot.writeTalkMarkdown(snapshot.talks())
            return try activate(staging, in: storage, operation: .update(previous: base?.directory))
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    static func createStagingDirectory(in storage: URL) throws -> URL {
        let directory = storage.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func activate(_ directory: URL, in storage: URL, operation: Install) throws -> Self {
        try activationLock.withLock {
            let snapshot = try Self(directory: directory)
            guard let id = UUID(uuidString: directory.lastPathComponent) else { throw CocoaError(.fileReadCorruptFile) }
            let old = readPointer(in: storage)
            if case let .update(previous) = operation, current(in: storage)?.directory != previous {
                throw CancellationError()
            }
            let pointer = Pointer(active: id, previous: old?.active)
            try JSONEncoder().encode(pointer).write(to: storage.appendingPathComponent(pointerName), options: .atomic)
            // Keep the previous snapshot for a view that still has an image open from it.
            if let obsolete = old?.previous {
                try? FileManager.default.removeItem(at: storage.appendingPathComponent(obsolete.uuidString))
            }
            return snapshot
        }
    }

    static func writeManifest(_ manifest: Manifest, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: directory.appendingPathComponent(manifestName), options: .atomic)
    }

    func writeTalkMarkdown(_ talks: [TalkPost]) throws {
        let folder = directory.appendingPathComponent("Talks", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, talk) in talks.enumerated() {
            let title = talk.title.isEmpty ? "说说" : talk.title
            var markdown = "# \(title)\n\n\(ContentDate.string(talk.date))\n\n\(talk.content)\n"
            for image in talk.images {
                guard let original = image.originalURL else { continue }
                let localPath = imageURL(for: original).flatMap {
                    String($0.path.dropFirst(directory.path.count)).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                }
                let link = localPath.map { ".." + $0 } ?? original.absoluteString
                let alt = (image.alt ?? "图片").replacingOccurrences(of: "]", with: "\\]")
                markdown += "\n![\(alt)](<\(link)>)\n"
            }
            try markdown.write(to: folder.appendingPathComponent(String(format: "%03d.md", index + 1)), atomically: true, encoding: .utf8)
        }
    }
}

actor OfflineWebsiteSync {
    private struct Reference: Decodable {
        struct Object: Decodable { let sha: String }
        let object: Object
    }

    private struct Tree: Decodable {
        struct Entry: Decodable, Sendable { let path: String; let sha: String; let mode: String; let type: String }
        let tree: [Entry]
        let truncated: Bool
    }

    private struct TalksEnvelope: Decodable {
        struct Page: Decodable { let entries: [TalkPost] }
        let talksPageContent: Page
    }

    private let storage: URL
    private let session: URLSession
    private var isSyncing = false

    init(storage: URL = OfflineWebsite.storage, session: URLSession = .shared) {
        self.storage = storage
        self.session = session
    }

    func sync(
        repository: GitHubRepository,
        silentWhenUpToDate: Bool = false,
        onProgress: (@Sendable (OfflineSyncProgress) -> Void)? = nil,
        onPartialUpdate: (@Sendable (OfflineSyncPartialPayload) -> Void)? = nil
    ) async throws -> OfflineWebsite? {
        guard !isSyncing else { return nil }
        isSyncing = true
        defer { isSyncing = false }

        let previous = OfflineWebsite.current(in: storage)
        var progress = OfflineSyncProgress(
            summary: "正在检查 GitHub 仓库最新提交…",
            isSilentCheck: silentWhenUpToDate && previous != nil
        )
        onProgress?(progress)

        let apiPath = "repos/\(GitHubRepository.owner)/\(GitHubRepository.name)"
        let branch = GitHubRepository.branch
        let refData = try await repository.getData(path: "\(apiPath)/git/ref/heads/\(branch)")
        let commit = try JSONDecoder().decode(Reference.self, from: refData).object.sha
        guard commit.utf8.count == 40, commit.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw GitHubError.invalidResponse
        }

        let shortSHA = String(commit.prefix(7))
        progress.commitShort = shortSHA

        if let previous, previous.manifest.commit == commit {
            if silentWhenUpToDate {
                return previous
            }
            let blogCount = previous.manifest.files.keys.filter(OfflineWebsite.isPostPath).count
            let talkCount = (try? previous.talks().count) ?? 0
            let mediaCount = previous.manifest.files.keys.filter { $0.hasPrefix("public/") || $0.hasPrefix("src/assets/") }.count
            progress.isSilentCheck = false
            progress.modules = [
                .site: .completed(total: 3),
                .blogs: .completed(total: blogCount),
                .talks: .completed(total: talkCount),
                .photos: .completed(total: mediaCount)
            ]
            progress.summary = "本地已是最新（\(shortSHA)）"
            onProgress?(progress)
            return previous
        }

        progress.isSilentCheck = false
        progress.summary = "正在获取仓库文件清单（\(shortSHA)）…"
        onProgress?(progress)

        let treeData = try await repository.getData(path: "\(apiPath)/git/trees/\(commit)?recursive=1")
        let tree = try JSONDecoder().decode(Tree.self, from: treeData)
        guard !tree.truncated else { throw GitHubError.invalidContent("网站目录过大，暂时无法生成完整离线副本。") }
        let entries = tree.tree.filter { $0.type == "blob" && $0.mode == "100644" && OfflineWebsite.isManagedPath($0.path) }

        let sitePaths: Set<String> = [OfflineWebsite.siteIndex, OfflineWebsite.photoIndex, "src/content/posts.json"]
        let siteEntries = entries.filter { sitePaths.contains($0.path) }
        let blogEntries = entries.filter { OfflineWebsite.isPostPath($0.path) }
        let mediaEntries = entries.filter { !sitePaths.contains($0.path) && !OfflineWebsite.isPostPath($0.path) }

        let staging = try OfflineWebsite.createStagingDirectory(in: storage)
        do {
            var files: [String: String] = [:]

            // Phase 1: Site indexes (site.json, photo-library.json, posts.json)
            progress.summary = "正在拉取站点配置与目录…"
            progress.modules[.site] = .syncing(completed: 0, total: siteEntries.count)
            onProgress?(progress)
            try await stageBatch(
                siteEntries,
                commit: commit,
                repository: repository,
                from: previous,
                to: staging,
                files: &files
            ) { done, total in
                progress.modules[.site] = .syncing(completed: done, total: total)
                onProgress?(progress)
            }
            progress.modules[.site] = .completed(total: siteEntries.count)
            onProgress?(progress)

            // Parse freshly staged site & photo indexes so UI updates immediately and we know talk images
            var parsedTalks: [TalkPost] = []
            var talkImagePaths: Set<String> = []
            if let siteData = try? Data(contentsOf: staging.appending(path: OfflineWebsite.siteIndex)),
               let photoData = try? Data(contentsOf: staging.appending(path: OfflineWebsite.photoIndex)) {
                if let talksDoc = try? JSONDecoder().decode(TalksEnvelope.self, from: siteData) {
                    parsedTalks = talksDoc.talksPageContent.entries.sorted {
                        $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date
                    }
                    for talk in parsedTalks {
                        for image in talk.images {
                            for candidate in [image.originalURL, image.url].compactMap({ $0 }) {
                                for stored in WebsiteMedia.storedPaths(for: candidate) {
                                    talkImagePaths.insert(stored)
                                }
                            }
                        }
                    }
                }
                let parsedPhotos = (try? WebsitePhoto.decode(photoData, relativeTo: GitHubRepository.websiteURL)) ?? []
                let directoryDoc = try? JSONDecoder().decode(SiteDirectoryDocument.self, from: siteData)
                onPartialUpdate?(.siteMetadata(
                    talks: parsedTalks,
                    photos: parsedPhotos,
                    projects: directoryDoc?.projectsPageContent.projects ?? [],
                    friends: directoryDoc?.friendsPageContent.friends ?? []
                ))
            }

            // Phase 2: Blog Markdown posts
            progress.summary = "正在拉取博客文章（共 \(blogEntries.count) 篇）…"
            progress.modules[.blogs] = .syncing(completed: 0, total: blogEntries.count)
            onProgress?(progress)
            try await stageBatch(
                blogEntries,
                commit: commit,
                repository: repository,
                from: previous,
                to: staging,
                files: &files
            ) { done, total in
                progress.modules[.blogs] = .syncing(completed: done, total: total)
                onProgress?(progress)
            }
            progress.modules[.blogs] = .completed(total: blogEntries.count)
            onProgress?(progress)

            // Emit parsed blogs immediately
            let stagedBlogs: [BlogPost] = blogEntries.compactMap { entry in
                guard !(entry.path as NSString).lastPathComponent.hasPrefix("_"),
                      let data = try? Data(contentsOf: staging.appending(path: entry.path)),
                      let text = String(data: data, encoding: .utf8) else { return nil }
                let post = BlogPost.parse(text, path: entry.path)
                guard post.metadata["draft"]?.lowercased() != "true",
                      post.metadata["published"]?.lowercased() != "false" else { return nil }
                return post
            }.sorted { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
            onPartialUpdate?(.blogs(stagedBlogs))

            // Partition media into Talks media vs Photos/Site media
            let talkMediaEntries = mediaEntries.filter {
                $0.path.hasPrefix("public/talks/") || talkImagePaths.contains($0.path)
            }
            let talkMediaPathSet = Set(talkMediaEntries.map(\.path))
            let photoMediaEntries = mediaEntries.filter { !talkMediaPathSet.contains($0.path) }

            // Phase 3: Talk images
            progress.summary = "正在拉取说说配图（共 \(talkMediaEntries.count) 张）…"
            progress.modules[.talks] = .syncing(completed: 0, total: max(talkMediaEntries.count, parsedTalks.count))
            onProgress?(progress)
            try await stageBatch(
                talkMediaEntries,
                commit: commit,
                repository: repository,
                from: previous,
                to: staging,
                files: &files
            ) { done, total in
                progress.modules[.talks] = .syncing(completed: done, total: total)
                onProgress?(progress)
            }
            progress.modules[.talks] = .completed(total: talkMediaEntries.count)
            onProgress?(progress)

            // Phase 4: Photo library & other site media
            progress.summary = "正在拉取相册与站内图片（共 \(photoMediaEntries.count) 项）…"
            progress.modules[.photos] = .syncing(completed: 0, total: photoMediaEntries.count)
            onProgress?(progress)
            try await stageBatch(
                photoMediaEntries,
                commit: commit,
                repository: repository,
                from: previous,
                to: staging,
                files: &files
            ) { done, total in
                progress.modules[.photos] = .syncing(completed: done, total: total)
                onProgress?(progress)
            }
            progress.modules[.photos] = .completed(total: photoMediaEntries.count)
            progress.summary = "正在写入本地缓存…"
            onProgress?(progress)

            try OfflineWebsite.writeManifest(.init(commit: commit, files: files), in: staging)
            let snapshot = try OfflineWebsite(directory: staging)
            try snapshot.validateFiles()
            try snapshot.writeTalkMarkdown(snapshot.talks())
            try Task.checkCancellation()
            let activated = try OfflineWebsite.activate(staging, in: storage, operation: .update(previous: previous?.directory))
            progress.summary = "已全部拉取并保存到本地（\(shortSHA)）"
            onProgress?(progress)
            return activated
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    private func stageBatch(
        _ entries: [Tree.Entry],
        commit: String,
        repository: GitHubRepository,
        from previous: OfflineWebsite?,
        to directory: URL,
        files: inout [String: String],
        onStep: (Int, Int) -> Void
    ) async throws {
        guard !entries.isEmpty else { return }
        var completed = 0
        let total = entries.count
        for offset in stride(from: 0, to: total, by: 4) {
            try Task.checkCancellation()
            let batch = Array(entries[offset..<min(offset + 4, total)])
            for entry in batch {
                files[entry.path] = entry.sha
            }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for entry in batch {
                    group.addTask {
                        try await self.stage(entry, commit: commit, repository: repository, from: previous, to: directory)
                    }
                }
                for try await _ in group {
                    completed += 1
                    onStep(completed, total)
                }
            }
        }
    }

    private func stage(
        _ entry: Tree.Entry,
        commit: String,
        repository: GitHubRepository,
        from previous: OfflineWebsite?,
        to directory: URL
    ) async throws {
        let destination = directory.appending(path: entry.path)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let previous, previous.manifest.files[entry.path] == entry.sha, let source = previous.file(entry.path) {
            try fm.copyItem(at: source, to: destination)
            return
        }
        // Prefer immutable raw URL first; fall back to authenticated GitHub Blob API if raw fails.
        let raw = URL(string: "https://raw.githubusercontent.com/\(GitHubRepository.owner)/\(GitHubRepository.name)/\(commit)")!
        let source = raw.appending(path: entry.path)
        do {
            let (temporary, response) = try await session.download(from: source)
            defer { try? fm.removeItem(at: temporary) }
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw GitHubError.network
            }
            try fm.copyItem(at: temporary, to: destination)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let blobData = try await repository.fetchBlobData(sha: entry.sha)
            try Task.checkCancellation()
            try blobData.write(to: destination, options: .atomic)
        }
    }
}
