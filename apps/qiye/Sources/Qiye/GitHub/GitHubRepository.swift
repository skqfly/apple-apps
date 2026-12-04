import Foundation

/// All writes target one non-forced commit on main. Credentials remain actor isolated.
actor GitHubRepository {
    static let owner = "skqfly"
    static let name = "skqfly.github.io"
    static let branch = "main"
    static let websiteURL = URL(string: "https://mmddskq.top")!

    private var token: String?
    private var credentialRevision = UUID()
    @TaskLocal private static var publishingCredentialRevision: UUID?
    private let session: URLSession
    private let repositoryPath = "repos/skqfly/skqfly.github.io"
    private var blogCache: [BlogPost] = []
    private var talksCache: [TalkPost] = []

    init(token: String? = nil, session: URLSession = .shared) {
        self.token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
    }

    func updateToken(_ token: String?) {
        let normalized = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.token != normalized else { return }
        self.token = normalized
        credentialRevision = UUID()
    }

    /// GitHub API endpoint, for example `user` or `repos/.../actions/runs?per_page=10`.
    /// Only api.github.com is accepted, so a token cannot be forwarded to another host.
    func getData(path: String) async throws -> Data {
        try await request(path: path)
    }

    /// Query GitHub GraphQL using the same actor-isolated credential.
    func graphQL(query: String, variables: [String: String] = [:]) async throws -> Data {
        try await request(path: "graphql", method: "POST", body: ["query": query, "variables": variables])
    }

    func getRepositoryFile(path: String) async throws -> Data {
        try await repositoryFile(path: path, ref: Self.branch)
    }

    /// Reads a file at an arbitrary ref, so a staged batch stays consistent with the commit it targets.
    func getRepositoryFile(path: String, ref: String) async throws -> Data {
        try await repositoryFile(path: path, ref: ref)
    }

    /// Reads an immutable Git blob by SHA using the authenticated repository credential.
    func fetchBlobData(sha: String) async throws -> Data {
        try await blob(sha: sha)
    }

    func cachedBlogPosts() -> [BlogPost] { blogCache }
    func cachedTalks() -> [TalkPost] { talksCache }

    func fetchBlogPosts() async throws -> [BlogPost] {
        // Prefer the public index even when signed in: a rate-limited API must not
        // prevent reading the public blog. Older deployments may not have an index.
        do { return try await fetchPublicBlogPosts() }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch { try Task.checkCancellation() }
        let head: Reference = try await decode(path: "\(repositoryPath)/git/ref/heads/\(Self.branch)")
        let tree: GitTree = try await decode(path: "\(repositoryPath)/git/trees/\(head.object.sha)?recursive=1")
        guard !tree.truncated else {
            throw GitHubError.invalidContent("博客目录过大，暂时无法完整读取。")
        }
        let files = tree.tree.filter {
            $0.type == "blob" && $0.path.hasPrefix("src/content/posts/") &&
            ["md", "mdx"].contains(URL(fileURLWithPath: $0.path).pathExtension.lowercased())
        }
        var posts: [BlogPost] = []
        // Read immutable blobs from the captured tree, avoiding a mixed snapshot if main moves.
        // Four requests at a time keeps large blogs responsive without overwhelming GitHub.
        for offset in stride(from: 0, to: files.count, by: 4) {
            let batch = Array(files[offset..<min(offset + 4, files.count)])
            let result = try await withThrowingTaskGroup(of: BlogPost.self) { group in
                for file in batch {
                    group.addTask {
                        let data = try await self.blob(sha: file.sha)
                        guard let markdown = String(data: data, encoding: .utf8) else {
                            throw GitHubError.invalidContent("文章不是有效的 UTF-8 文本。")
                        }
                        return BlogPost.parse(markdown, path: file.path)
                    }
                }
                var result: [BlogPost] = []
                for try await post in group { result.append(post) }
                return result
            }
            posts.append(contentsOf: result)
        }
        posts.sort { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
        blogCache = posts
        return posts
    }

    func fetchTalks() async throws -> [TalkPost] {
        let data = try await getRepositoryFile(path: "src/data/site.json")
        let snapshot: TalksDocument
        do { snapshot = try JSONDecoder().decode(TalksDocument.self, from: data) }
        catch { throw GitHubError.invalidContent("网站说说资料格式已变化，暂时无法读取。") }
        let posts = snapshot.talksPageContent.entries.sorted {
            $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date
        }
        talksCache = posts
        return posts
    }

    func fetchPhotos() async throws -> [WebsitePhoto] {
        let data = try await getRepositoryFile(path: "src/data/photo-library.json")
        do { return try WebsitePhoto.decode(data, relativeTo: Self.websiteURL) }
        catch { throw GitHubError.invalidContent("网站照片资料格式已变化，暂时无法读取。") }
    }

    private func repositoryFile(path: String, ref: String) async throws -> Data {
        if token == nil, ref == Self.branch,
           let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let url = URL(string: "https://raw.githubusercontent.com/skqfly/skqfly.github.io/main/" + encoded) {
            return try await publicData(url)
        }
        let encodedPath = path.split(separator: "/").map { Self.escape(String($0)) }.joined(separator: "/")
        let content: EncodedFile = try await decode(
            path: "\(repositoryPath)/contents/\(encodedPath)?ref=\(Self.escape(ref))"
        )
        guard content.encoding == "base64", let value = content.content,
              let data = Data(base64Encoded: value, options: .ignoreUnknownCharacters) else {
            // GitHub omits Contents API bodies above 1 MB; fetch its immutable blob instead.
            if let sha = content.sha { return try await blob(sha: sha) }
            throw GitHubError.invalidResponse
        }
        return data
    }

    private func fetchPublicBlogPosts() async throws -> [BlogPost] {
        let base = "https://raw.githubusercontent.com/skqfly/skqfly.github.io/main/"
        let indexURL = URL(string: base + "src/content/posts.json")!
        let data = try await publicData(indexURL)
        let index: [String]
        do { index = try JSONDecoder().decode([String].self, from: data) }
        catch { throw GitHubError.invalidContent("公开博客目录暂不可用，请稍后重试。") }
        var posts: [BlogPost] = []
        for path in Set(index).sorted() {
            let components = path.split(separator: "/", omittingEmptySubsequences: false)
            guard path.hasPrefix("src/content/posts/"),
                  components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  ["md", "mdx"].contains(URL(fileURLWithPath: path).pathExtension.lowercased()),
                  let url = URL(string: base + components.map { Self.escape(String($0)) }.joined(separator: "/")) else {
                throw GitHubError.invalidContent("公开博客目录含有无效文章路径。")
            }
            let data = try await publicData(url)
            guard let markdown = String(data: data, encoding: .utf8) else {
                throw GitHubError.invalidContent("文章不是有效的 UTF-8 文本。")
            }
            posts.append(BlogPost.parse(markdown, path: path))
        }
        posts.sort { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
        blogCache = posts
        return posts
    }

    private func publicData(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        request.cachePolicy = .reloadIgnoringLocalCacheData
        // One fast retry absorbs a transient drop while keeping the UI from waiting too long.
        var lastError: Error?
        for _ in 0...1 {
            do {
                let (data, response) = try await session.data(for: request)
                try Task.checkCancellation()
                guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
                    throw GitHubError.network
                }
                return data
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw lastError ?? GitHubError.network
    }

    private func blob(sha: String) async throws -> Data {
        let content: EncodedFile = try await decode(path: "\(repositoryPath)/git/blobs/\(sha)")
        guard content.encoding == "base64", let value = content.content,
              let data = Data(base64Encoded: value, options: .ignoreUnknownCharacters) else {
            throw GitHubError.invalidResponse
        }
        return data
    }

    private func decode<T: Decodable>(path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> T {
        let data = try await request(path: path, method: method, body: body)
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw GitHubError.invalidResponse }
    }

    private func checkPublishingCredential() throws {
        if let expected = Self.publishingCredentialRevision, expected != credentialRevision {
            throw GitHubError.signInRequired
        }
    }

    private func request(path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        try Task.checkCancellation()
        try checkPublishingCredential()
        let relative = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard !relative.hasPrefix("/"), !relative.contains("://"),
              let base = URL(string: "https://api.github.com/"),
              let url = URL(string: relative, relativeTo: base)?.absoluteURL,
              url.scheme == "https", url.host == "api.github.com", url.user == nil, url.password == nil else {
            throw GitHubError.invalidResponse
        }
        if method != "GET", token?.isEmpty != false { throw GitHubError.signInRequired }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 45
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Qiye-iOS", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw GitHubError.invalidResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw GitHubError.http(http.statusCode, rateLimited: http.statusCode == 429 ||
                    (http.statusCode == 403 && (http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" ||
                        http.value(forHTTPHeaderField: "Retry-After") != nil)))
            }
            return data
        } catch let error as GitHubError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch { throw GitHubError.network }
    }

    private static func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    }

    private struct EncodedFile: Decodable { let encoding: String; let content: String?; let sha: String? }
    private struct GitObject: Decodable { let sha: String }
    private struct Reference: Decodable { let object: GitObject }
    private struct Commit: Decodable { let sha: String; let tree: GitObject }
    private struct TreeEntry: Decodable, Sendable { let path: String; let type: String; let sha: String }
    private struct GitTree: Decodable { let tree: [TreeEntry]; let truncated: Bool }
    private struct TalksDocument: Decodable {
        struct Page: Decodable { let entries: [TalkPost] }
        let talksPageContent: Page
    }
}

extension GitHubRepository {
    /// A single non-forced commit that can create files, update JSON, and delete image blobs in one push.
    struct BatchChange: Sendable {
        var files: [String: Data] = [:]
        var deletions: [String] = []
    }

    struct PublishProgress: Equatable, Sendable {
        let fraction: Double
        let stage: String
        let detail: String?
        let completedSteps: Int
        let totalSteps: Int
    }

    @discardableResult
    func publishBatch(
        message: String,
        assets: [String: Data],
        onProgress: (@Sendable (PublishProgress) -> Void)? = nil,
        changes: @escaping (String) async throws -> BatchChange
    ) async throws -> String {
        guard token?.isEmpty == false else { throw GitHubError.signInRequired }
        return try await Self.$publishingCredentialRevision.withValue(credentialRevision) {
            try await publishBatchWithCurrentCredential(message: message, assets: assets, onProgress: onProgress, changes: changes)
        }
    }

    private func publishBatchWithCurrentCredential(
        message: String,
        assets: [String: Data],
        onProgress: (@Sendable (PublishProgress) -> Void)? = nil,
        changes: @escaping (String) async throws -> BatchChange
    ) async throws -> String {
        var assetSHAs: [String: String] = [:]
        let sortedAssetPaths = assets.keys.sorted()
        let totalAssets = sortedAssetPaths.count
        onProgress?(PublishProgress(
            fraction: 0.05,
            stage: totalAssets > 0 ? "准备上传 \(totalAssets) 个媒体资源…" : "正在连接 GitHub 仓库…",
            detail: nil,
            completedSteps: 0,
            totalSteps: max(1, totalAssets)
        ))
        for (index, path) in sortedAssetPaths.enumerated() {
            guard let data = assets[path] else { continue }
            let fileName = URL(fileURLWithPath: path).lastPathComponent
            let startFraction = 0.08 + (0.50 * Double(index) / Double(max(1, totalAssets)))
            onProgress?(PublishProgress(
                fraction: startFraction,
                stage: "上传媒体资源 (\(index + 1)/\(totalAssets))",
                detail: fileName,
                completedSteps: index,
                totalSteps: totalAssets
            ))
            let object: GitObject = try await decode(path: "\(repositoryPath)/git/blobs", method: "POST",
                body: ["content": data.base64EncodedString(), "encoding": "base64"])
            assetSHAs[path] = object.sha
            let endFraction = 0.08 + (0.50 * Double(index + 1) / Double(max(1, totalAssets)))
            onProgress?(PublishProgress(
                fraction: endFraction,
                stage: "已上传媒体资源 (\(index + 1)/\(totalAssets))",
                detail: fileName,
                completedSteps: index + 1,
                totalSteps: totalAssets
            ))
        }
        for attempt in 0..<3 {
            try Task.checkCancellation()
            onProgress?(PublishProgress(
                fraction: totalAssets > 0 ? 0.64 : 0.25,
                stage: attempt == 0 ? "读取远端分支基线…" : "检测到远端更新，重新合并基线…",
                detail: nil,
                completedSteps: totalAssets,
                totalSteps: max(1, totalAssets)
            ))
            let head: Reference = try await decode(path: "\(repositoryPath)/git/ref/heads/\(Self.branch)")
            let parent: Commit = try await decode(path: "\(repositoryPath)/git/commits/\(head.object.sha)")
            onProgress?(PublishProgress(
                fraction: totalAssets > 0 ? 0.70 : 0.42,
                stage: "合成文章、说说与相册清单…",
                detail: nil,
                completedSteps: totalAssets,
                totalSteps: max(1, totalAssets)
            ))
            let batch = try await changes(head.object.sha)
            var shas = assetSHAs
            let sortedFiles = batch.files.keys.sorted()
            for (fileIdx, path) in sortedFiles.enumerated() {
                guard let data = batch.files[path] else { continue }
                let progress = (totalAssets > 0 ? 0.74 : 0.52) + (0.14 * Double(fileIdx + 1) / Double(max(1, sortedFiles.count)))
                onProgress?(PublishProgress(
                    fraction: progress,
                    stage: "写入文件 (\(fileIdx + 1)/\(sortedFiles.count))",
                    detail: URL(fileURLWithPath: path).lastPathComponent,
                    completedSteps: fileIdx + 1,
                    totalSteps: sortedFiles.count
                ))
                let object: GitObject = try await decode(path: "\(repositoryPath)/git/blobs", method: "POST",
                    body: ["content": data.base64EncodedString(), "encoding": "base64"])
                shas[path] = object.sha
            }
            var treeEntries: [[String: Any]] = shas.keys.sorted().map {
                ["path": $0, "mode": "100644", "type": "blob", "sha": shas[$0] ?? ""]
            }
            if !batch.deletions.isEmpty,
               let existing: GitTree = try? await decode(path: "\(repositoryPath)/git/trees/\(parent.tree.sha)?recursive=1"),
               !existing.truncated {
                let paths = Set(existing.tree.filter { $0.type == "blob" }.map(\.path))
                let deletedPosts = Set(batch.deletions.filter(BlogPost.isValidPostPath))
                for postPath in deletedPosts where paths.contains(postPath) && shas[postPath] == nil {
                    treeEntries.append(["path": postPath, "mode": "100644", "type": "blob", "sha": NSNull()])
                }
                var blogContents: [String]? = []
                for file in existing.tree where file.type == "blob" && file.path.hasPrefix("src/content/posts/") &&
                    !deletedPosts.contains(file.path) &&
                    ["md", "mdx"].contains(URL(fileURLWithPath: file.path).pathExtension.lowercased()) {
                    if let updatedData = batch.files[file.path], let updatedText = String(data: updatedData, encoding: .utf8) {
                        blogContents?.append(updatedText)
                        continue
                    }
                    guard let data = try? await blob(sha: file.sha), let text = String(data: data, encoding: .utf8) else {
                        blogContents = nil
                        break
                    }
                    blogContents?.append(text)
                }
                for (filePath, fileData) in batch.files where BlogPost.isValidPostPath(filePath) && !paths.contains(filePath) {
                    if let text = String(data: fileData, encoding: .utf8) {
                        blogContents?.append(text)
                    }
                }
                // Incomplete trees or unreadable posts retain images without blocking publication.
                for path in Self.unreferencedImageDeletions(batch.deletions, blogContents: blogContents)
                    where paths.contains(path) && shas[path] == nil {
                    treeEntries.append(["path": path, "mode": "100644", "type": "blob", "sha": NSNull()])
                }
            }
            // If posts.json was not present on older repos yet, build it from the tree when saving/deleting posts.
            if batch.files.keys.contains(where: BlogPost.isValidPostPath) || batch.deletions.contains(where: BlogPost.isValidPostPath) {
                if batch.files["src/content/posts.json"] == nil,
                   let existing: GitTree = try? await decode(path: "\(repositoryPath)/git/trees/\(parent.tree.sha)?recursive=1"),
                   !existing.truncated {
                    var activePosts = Set(existing.tree.filter { $0.type == "blob" && BlogPost.isValidPostPath($0.path) }.map(\.path))
                    for deleted in batch.deletions where BlogPost.isValidPostPath(deleted) { activePosts.remove(deleted) }
                    for added in batch.files.keys where BlogPost.isValidPostPath(added) { activePosts.insert(added) }
                    let sortedPosts = Array(activePosts).sorted()
                    let indexData = try JSONSerialization.data(withJSONObject: sortedPosts, options: [.prettyPrinted, .withoutEscapingSlashes])
                    var formatted = indexData
                    formatted.append(0x0A)
                    let idxObj: GitObject = try await decode(path: "\(repositoryPath)/git/blobs", method: "POST",
                        body: ["content": formatted.base64EncodedString(), "encoding": "base64"])
                    treeEntries.append(["path": "src/content/posts.json", "mode": "100644", "type": "blob", "sha": idxObj.sha])
                }
            }
            onProgress?(PublishProgress(
                fraction: 0.92,
                stage: "创建原子 Git 提交并推送至 main…",
                detail: nil,
                completedSteps: sortedFiles.count,
                totalSteps: max(1, sortedFiles.count)
            ))
            let tree: GitObject = try await decode(path: "\(repositoryPath)/git/trees", method: "POST",
                body: ["base_tree": parent.tree.sha, "tree": treeEntries])
            let commit: GitObject = try await decode(path: "\(repositoryPath)/git/commits", method: "POST",
                body: ["message": message, "tree": tree.sha, "parents": [head.object.sha]])
            do {
                let _: Reference = try await decode(path: "\(repositoryPath)/git/refs/heads/\(Self.branch)", method: "PATCH",
                    body: ["sha": commit.sha, "force": false])
                onProgress?(PublishProgress(
                    fraction: 1.0,
                    stage: "推送完成",
                    detail: String(commit.sha.prefix(7)),
                    completedSteps: sortedFiles.count,
                    totalSteps: max(1, sortedFiles.count)
                ))
                return commit.sha
            } catch let error as GitHubError {
                switch error {
                case .http(let status, _) where status == 409 || status == 422:
                    let latest: Reference = try await decode(path: "\(repositoryPath)/git/refs/heads/\(Self.branch)")
                    guard latest.object.sha != head.object.sha else { throw error }
                    if attempt == 2 { throw GitHubError.conflict }
                    continue
                case .network, .invalidResponse:
                    if await containsCommit(commit.sha) { return commit.sha }
                    throw GitHubError.publishUncertain
                case .http(let status, _) where status >= 500:
                    if await containsCommit(commit.sha) { return commit.sha }
                    throw GitHubError.publishUncertain
                default: throw error
                }
            } catch is CancellationError {
                throw GitHubError.publishUncertain
            }
        }
        throw GitHubError.conflict
    }

    nonisolated static func unreferencedImageDeletions(_ candidates: [String], blogContents: [String]?) -> [String] {
        guard let blogContents else { return [] }
        // Match paths anywhere in frontmatter, Markdown or MDX. A false positive
        // keeps an unused image; it can never break an article's shared reference.
        let texts = blogContents.map { text in
            let unescaped = text.replacingOccurrences(of: "\\/", with: "/")
            return unescaped.removingPercentEncoding ?? unescaped
        }
        return Set(candidates).sorted().filter { path in
            guard path.hasPrefix("public/photos/qiye-") || path.hasPrefix("public/talks/qiye-") || path.hasPrefix("public/posts/qiye-"),
                  path.hasSuffix(".jpg"), !path.contains("%"), !path.contains("\\"),
                  path.split(separator: "/").allSatisfy({ $0 != "." && $0 != ".." }) else { return false }
            let source = String(path.dropFirst(6))
            return !texts.contains { $0.contains(source) }
        }
    }

    @discardableResult
    func addTalk(title: String, content: String, date: Date = .now) async throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !content.isEmpty else {
            throw GitHubError.invalidContent("请填写说说标题和正文。")
        }
        guard title.count <= 200, content.count <= 50_000 else {
            throw GitHubError.invalidContent("标题最多 200 字，正文最多 50,000 字。")
        }
        let id = "qiye-\(UUID().uuidString.lowercased())"
        let dateString = ContentDate.string(date)
        let sha = try await publish(message: "Add talk from Qiye", assets: [:]) { head in
            let data = try await self.repositoryFile(path: "src/data/site.json", ref: head)
            guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  var page = root["talksPageContent"] as? [String: Any],
                  var entries = page["entries"] as? [[String: Any]] else {
                throw GitHubError.invalidContent("网站说说数据结构已变化，本次未修改文件。")
            }
            entries.insert(["id": id, "title": title, "date": dateString,
                            "description": content, "images": [] as [String]], at: 0)
            page["entries"] = entries
            root["talksPageContent"] = page
            return ["src/data/site.json": try Self.json(root)]
        }
        return sha
    }

    func saveDirectoryEntry(_ draft: SiteDirectoryEntry, kind: DirectoryKind,
                            replacing original: SiteDirectoryEntry?) async throws -> SiteDirectoryEntry {
        let entry = try draft.validated(for: kind, replacing: original)
        _ = try await publish(message: "Update website \(kind.rawValue) from Qiye", assets: [:]) { head in
            let path = SiteDirectoryDocument.path
            let current = try await self.repositoryFile(path: path, ref: head)
            let updated = try SiteDirectoryDocument.applying(entry, kind: kind, replacing: original, to: current)
            return [path: try Self.json(updated)]
        }
        return entry
    }

    /// The caller supplies JPEG bytes (for example UIImage.jpegData), not HEIC/PNG bytes.
    /// `title` is stored only as accessibility alt text; it adds no visible photo caption.
    @discardableResult
    func addPhoto(data: Data, filename: String, width: Int, height: Int, title: String) async throws -> String {
        guard data.count >= 3, data.starts(with: [0xFF, 0xD8, 0xFF]), width > 0, height > 0 else {
            throw GitHubError.invalidContent("请选择有效的 JPEG 照片，且图片尺寸必须大于零。")
        }
        guard data.count <= 25 * 1024 * 1024 else {
            throw GitHubError.invalidContent("照片不能超过 25 MB，请压缩后重试。")
        }
        let id = "qiye-\(UUID().uuidString.lowercased())"
        let source = "/photos/\(id).jpg"
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let alt = trimmedTitle.isEmpty ? "照片" : String(trimmedTitle.prefix(500))
        return try await publish(message: "Add photo from Qiye", assets: ["public\(source)": data]) { head in
            let current = try await self.repositoryFile(path: "src/data/photo-library.json", ref: head)
            guard var library = try JSONSerialization.jsonObject(with: current) as? [String: Any],
                  library.values.allSatisfy({ $0 is [String: Any] }) else {
                throw GitHubError.invalidContent("网站照片清单结构已变化，本次未修改文件。")
            }
            library[id] = ["src": source, "preview": source, "previewLarge": source,
                           "width": width, "height": height, "alt": alt]
            return ["src/data/photo-library.json": try Self.json(library)]
        }
    }

    private static func json(_ value: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }

    private func publish(
        message: String, assets: [String: Data],
        manifest: (String) async throws -> [String: Data]
    ) async throws -> String {
        guard token?.isEmpty == false else { throw GitHubError.signInRequired }
        return try await Self.$publishingCredentialRevision.withValue(credentialRevision) {
            try await publishWithCurrentCredential(message: message, assets: assets, manifest: manifest)
        }
    }

    private func publishWithCurrentCredential(
        message: String, assets: [String: Data],
        manifest: (String) async throws -> [String: Data]
    ) async throws -> String {
        // Assets have stable UUID paths and immutable blobs, so they can be reused after a conflict.
        var assetSHAs: [String: String] = [:]
        for (path, data) in assets {
            let object: GitObject = try await decode(path: "\(repositoryPath)/git/blobs", method: "POST",
                body: ["content": data.base64EncodedString(), "encoding": "base64"])
            assetSHAs[path] = object.sha
        }
        for attempt in 0..<3 {
            try Task.checkCancellation()
            let head: Reference = try await decode(path: "\(repositoryPath)/git/ref/heads/\(Self.branch)")
            let parent: Commit = try await decode(path: "\(repositoryPath)/git/commits/\(head.object.sha)")
            let files = try await manifest(head.object.sha)
            var shas = assetSHAs
            for (path, data) in files {
                let object: GitObject = try await decode(path: "\(repositoryPath)/git/blobs", method: "POST",
                    body: ["content": data.base64EncodedString(), "encoding": "base64"])
                shas[path] = object.sha
            }
            let treeEntries: [[String: Any]] = shas.keys.sorted().map {
                ["path": $0, "mode": "100644", "type": "blob", "sha": shas[$0] ?? ""]
            }
            let tree: GitObject = try await decode(path: "\(repositoryPath)/git/trees", method: "POST",
                body: ["base_tree": parent.tree.sha, "tree": treeEntries])
            let commit: GitObject = try await decode(path: "\(repositoryPath)/git/commits", method: "POST",
                body: ["message": message, "tree": tree.sha, "parents": [head.object.sha]])
            do {
                let _: Reference = try await decode(path: "\(repositoryPath)/git/refs/heads/\(Self.branch)", method: "PATCH",
                    body: ["sha": commit.sha, "force": false])
                return commit.sha
            } catch let error as GitHubError {
                switch error {
                case .http(let status, _) where status == 409 || status == 422:
                    let latest: Reference = try await decode(path: "\(repositoryPath)/git/ref/heads/\(Self.branch)")
                    guard latest.object.sha != head.object.sha else { throw error }
                    if attempt == 2 { throw GitHubError.conflict }
                    // Reload the changed manifest on the new parent; never reuse stale JSON.
                    continue
                case .network, .invalidResponse:
                    if await containsCommit(commit.sha) { return commit.sha }
                    throw GitHubError.publishUncertain
                case .http(let status, _) where status >= 500:
                    if await containsCommit(commit.sha) { return commit.sha }
                    throw GitHubError.publishUncertain
                default: throw error
                }
            } catch is CancellationError {
                // The request might have reached GitHub before the connection was cancelled.
                throw GitHubError.publishUncertain
            }
        }
        throw GitHubError.conflict
    }

    private func containsCommit(_ sha: String) async -> Bool {
        struct Comparison: Decodable { let status: String }
        guard let comparison: Comparison = try? await decode(
            path: "\(repositoryPath)/compare/\(sha)...\(Self.branch)"
        ) else { return false }
        return comparison.status == "ahead" || comparison.status == "identical"
    }
}
