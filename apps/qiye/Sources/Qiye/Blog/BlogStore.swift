import Foundation
import Observation

enum BlogCategoryRegistry {
    static let storageKey = "qiye.blog.customCategories"

    static func customCategories() -> [String] {
        let stored = UserDefaults.standard.stringArray(forKey: storageKey) ?? []
        return deduplicated(stored)
    }

    @discardableResult
    static func add(_ rawName: String) -> String? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var existing = customCategories()
        if let match = existing.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return match
        }

        existing.append(trimmed)
        let normalized = deduplicated(existing)
        UserDefaults.standard.set(normalized, forKey: storageKey)
        return trimmed
    }

    static func mergedCategories(with postCategories: [String]) -> [String] {
        deduplicated(customCategories() + postCategories).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    private static func deduplicated(_ values: [String]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for raw in values {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}

@Observable @MainActor
final class BlogStore {
    private(set) var posts: [BlogPost] = []
    private(set) var customCategories: [String] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var hasRemoteSnapshot = false
    var query = ""
    private let repository: GitHubRepository
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private var snapshotRevision = 0

    init(repository: GitHubRepository) {
        self.repository = repository
        self.customCategories = BlogCategoryRegistry.customCategories()
        guard AppLaunchMode.allowsDemoContent else { return }
        let bundle = Bundle.main
        if let index = bundle.url(forResource: "blog-index", withExtension: "json", subdirectory: "BlogSnapshot")
            ?? bundle.url(forResource: "blog-index", withExtension: "json"),
           let data = try? Data(contentsOf: index),
           let paths = try? JSONDecoder().decode([String].self, from: data) {
            posts = paths.compactMap { path -> BlogPost? in
                let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                let ext = URL(fileURLWithPath: path).pathExtension
                guard !name.hasPrefix("_"),
                      let url = bundle.url(forResource: name, withExtension: ext, subdirectory: "BlogSnapshot")
                        ?? bundle.url(forResource: name, withExtension: ext),
                      let markdown = try? String(contentsOf: url, encoding: .utf8) else { return nil }
                let post = BlogPost.parse(markdown, path: path)
                guard post.metadata["draft"]?.lowercased() != "true",
                      post.metadata["published"]?.lowercased() != "false" else { return nil }
                return post
            }.sorted { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
        }
    }

    var filteredPosts: [BlogPost] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else { return posts }
        return posts.filter {
            $0.title.localizedStandardContains(search) || $0.description.localizedStandardContains(search) ||
            ($0.category?.localizedStandardContains(search) ?? false) || $0.body.localizedStandardContains(search)
        }
    }

    @discardableResult
    func addCustomCategory(_ rawName: String) -> String? {
        let added = BlogCategoryRegistry.add(rawName)
        reloadCustomCategories()
        return added
    }

    func reloadCustomCategories() {
        let latest = BlogCategoryRegistry.customCategories()
        if customCategories != latest {
            customCategories = latest
        }
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        let cached = await repository.cachedBlogPosts()
        if !cached.isEmpty { posts = cached }
        await refresh()
    }

    func useOfflineSnapshot(_ snapshot: OfflineWebsite, authoritative: Bool = false) {
        guard let saved = try? snapshot.blogPosts() else { return }
        snapshotRevision += 1
        posts = saved
        if authoritative { hasRemoteSnapshot = true }
        error = nil
        hasLoaded = true
    }

    func applySyncedPosts(_ synced: [BlogPost]) {
        snapshotRevision += 1
        posts = synced
        hasRemoteSnapshot = true
        error = nil
        hasLoaded = true
    }

    func clear() {
        snapshotRevision += 1
        posts = []
        hasRemoteSnapshot = false
        error = nil
        hasLoaded = false
    }

    func refresh() async {
        guard !isLoading else { return }
        let revision = snapshotRevision
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await repository.fetchBlogPosts()
            guard revision == snapshotRevision else { return }
            posts = fetched
            hasRemoteSnapshot = true
            error = nil
            hasLoaded = true
        } catch is CancellationError { }
        catch {
            if !Task.isCancelled, revision == snapshotRevision {
                self.error = "\(error.localizedDescription)\(posts.isEmpty ? "" : " 正在显示上次读取的文章。")"
            }
        }
    }
}
