import Foundation
import Observation

// Queue and library share one atomic document, so a failed write changes neither.
enum ContentStatusFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case published, unpublished, deleted
    var id: String { rawValue }
    var title: String {
        switch self {
        case .published: return "已发表"
        case .unpublished: return "未发表"
        case .deleted: return "已删除"
        }
    }
}

struct LibraryTalkRecord: Codable, Sendable {
    var post: TalkPost
    var state: ContentStatusFilter
    var remote: TalkPost?
    var publishedSources: [String]? = nil
    var purged = false
    var order: Int? = nil
}

struct LibraryPhotoRecord: Codable, Sendable {
    var photo: WebsitePhoto
    var state: ContentStatusFilter
    var remote: WebsitePhoto?
    var publishedSource: String? = nil
    var purged = false
    var order: Int? = nil
    // Keep the last acknowledged website order separate from local drag order.
    // This lets undo compare against GitHub instead of the already-moved wall.
    var remoteOrder: Int? = nil
}

struct LibraryBlogRecord: Codable, Sendable {
    var post: BlogPost
    var state: ContentStatusFilter
    var remote: BlogPost?
    var publishedSources: [String]? = nil
    var purged = false
}

struct PublishingDocument: Codable {
    var version = 1
    var changes: [PendingChange] = []
    var talks: [String: LibraryTalkRecord] = [:]
    var photos: [String: LibraryPhotoRecord] = [:]
    var blogs: [String: LibraryBlogRecord] = [:]
    var talkUndo: [String: LibraryTalkRecord] = [:]
    var photoUndo: [String: LibraryPhotoRecord] = [:]
    var blogUndo: [String: LibraryBlogRecord] = [:]
    var purgedTalkIDs: Set<String> = []
    var purgedPhotoIDs: Set<String> = []
    var purgedBlogPaths: Set<String> = []
    // Written before a network attempt. After a crash/reply loss these operations
    // must be retried, not silently cancelled as though they never reached GitHub.
    var unresolvedIDs: Set<UUID> = []

    init() {}

    private enum CodingKeys: String, CodingKey {
        case version, changes, talks, photos, blogs
        case talkUndo, photoUndo, blogUndo
        case purgedTalkIDs, purgedPhotoIDs, purgedBlogPaths, unresolvedIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        changes = try c.decodeIfPresent([PendingChange].self, forKey: .changes) ?? []
        talks = try c.decodeIfPresent([String: LibraryTalkRecord].self, forKey: .talks) ?? [:]
        photos = try c.decodeIfPresent([String: LibraryPhotoRecord].self, forKey: .photos) ?? [:]
        blogs = try c.decodeIfPresent([String: LibraryBlogRecord].self, forKey: .blogs) ?? [:]
        talkUndo = try c.decodeIfPresent([String: LibraryTalkRecord].self, forKey: .talkUndo) ?? [:]
        photoUndo = try c.decodeIfPresent([String: LibraryPhotoRecord].self, forKey: .photoUndo) ?? [:]
        blogUndo = try c.decodeIfPresent([String: LibraryBlogRecord].self, forKey: .blogUndo) ?? [:]
        purgedTalkIDs = try c.decodeIfPresent(Set<String>.self, forKey: .purgedTalkIDs) ?? []
        purgedPhotoIDs = try c.decodeIfPresent(Set<String>.self, forKey: .purgedPhotoIDs) ?? []
        purgedBlogPaths = try c.decodeIfPresent(Set<String>.self, forKey: .purgedBlogPaths) ?? []
        unresolvedIDs = try c.decodeIfPresent(Set<UUID>.self, forKey: .unresolvedIDs) ?? []
    }
}

@Observable @MainActor
final class ContentLibraryStore {
    @ObservationIgnored private let pending: PendingChangesStore
    var revision: Int { pending.revision }
    var error: String? { pending.error }

    init(pending: PendingChangesStore) { self.pending = pending }

    // MARK: - Blogs

    func syncBlogs(_ posts: [BlogPost], authoritative: Bool = true) {
        do {
            try pending.transaction { document in
                for post in posts where BlogPost.isValidPostPath(post.path) && !document.purgedBlogPaths.contains(post.path) {
                    if var record = document.blogs[post.path] {
                        guard authoritative else { continue }
                        guard !record.purged, record.state == .published,
                              !document.hasChanges(for: "blog:" + post.path) else { continue }
                        record.remote = post
                        if let cover = post.rawImageSource {
                            record.publishedSources = Array(Set((record.publishedSources ?? []) + [cover]))
                        }
                        if record.state == .published { record.post = post }
                        document.blogs[post.path] = record
                    } else {
                        let initialSources = post.rawImageSource.map { [$0] } ?? []
                        document.blogs[post.path] = .init(
                            post: post,
                            state: .published,
                            remote: post,
                            publishedSources: initialSources
                        )
                    }
                }
            }
        } catch { pending.report(error) }
    }

    func blogs(in state: ContentStatusFilter) -> [BlogPost] {
        _ = revision
        return pending.document.blogs.values
            .filter { !$0.purged && $0.state == state }
            .map(\.post)
            .sorted { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
    }

    func visibleBlogs() -> [BlogPost] {
        _ = revision
        return pending.document.blogs.values
            .filter { !$0.purged && $0.state != .deleted }
            .map(\.post)
            .sorted { $0.date == $1.date ? $0.path < $1.path : $0.date > $1.date }
    }

    func stateOfBlog(_ path: String) -> ContentStatusFilter {
        _ = revision
        return pending.document.blogs[path]?.state ?? .published
    }

    func pendingBadge(forBlogPath path: String) -> String? {
        _ = revision
        guard let change = pending.pendingChange(forContentKey: "blog:" + path) else { return nil }
        switch change.kind {
        case .saveBlog:
            return pending.document.blogs[path]?.remote == nil ? "待发布" : "待更新"
        case .unpublishBlog:
            return "待下架"
        case .deleteBlog:
            return "待删除"
        default:
            return nil
        }
    }

    func pendingBadge(forTalkID id: String) -> String? {
        _ = revision
        guard let change = pending.pendingChange(forContentKey: "talk:" + id) else { return nil }
        switch change.kind {
        case .addTalk: return "待发布"
        case .editTalk: return "待更新"
        case .unpublishTalk: return "待下架"
        case .deleteTalk: return "待删除"
        default: return nil
        }
    }

    func setBlogState(_ post: BlogPost, to state: ContentStatusFilter) throws {
        try pending.transaction { document in
            var record = document.blogs[post.path] ?? .init(post: post, state: .published, remote: post)
            guard !record.purged else { throw PendingChangesStore.StagingFailure.purgedContent }
            document.rememberBlogUndo(record)
            record.state = state
            document.blogs[post.path] = record
            try pending.reconcileBlog(post.path, in: &document)
        }
        pending.collectUnusedImages()
    }

    func restoreBlog(_ post: BlogPost) throws {
        try setBlogState(post, to: .unpublished)
    }

    func purgeBlog(_ post: BlogPost) throws {
        try pending.transaction { document in
            guard var record = document.blogs[post.path], record.state == .deleted else {
                throw PendingChangesStore.StagingFailure.mustDeleteFirst
            }
            document.rememberBlogUndo(record)
            record.purged = true
            document.blogs[post.path] = record
            try pending.reconcileBlog(post.path, in: &document)
        }
        pending.collectUnusedImages()
    }

    /// Stores a JPEG asset in Qiye's local staging directory and returns its local `file://` URL,
    /// which is automatically rewritten to `/posts/qiye-<slug>/<name>` upon publishing.
    func storeBlogAttachment(jpeg: Data) throws -> URL {
        guard !jpeg.isEmpty else { throw PendingChangesStore.StagingFailure.missingImage }
        let name = "\(UUID().uuidString.lowercased()).jpg"
        try pending.store(image: jpeg, named: name)
        return pending.imageURL(named: name)
    }

    @discardableResult
    func saveBlog(
        title: String,
        slug: String,
        date: Date,
        category: String,
        tags: [String] = [],
        author: String,
        description: String,
        body: String,
        coverSource: String?,
        coverAlt: String?,
        editing: BlogPost?,
        targetState: ContentStatusFilter
    ) throws -> BlogPost {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw GitHubError.invalidContent("请填写文章标题。")
        }
        let path: String
        if let editing {
            path = editing.path
        } else {
            let candidatePath = BlogPost.makePath(slug: slug.isEmpty ? trimmedTitle : slug, fallbackDate: date)
            if let existing = pending.document.blogs[candidatePath], !existing.purged {
                throw GitHubError.invalidContent("已存在同名路径文章（\(existing.post.slug)），请换一个路径标识。")
            }
            path = candidatePath
        }
        guard BlogPost.isValidPostPath(path) else {
            throw GitHubError.invalidContent("文章路径标识无效，请使用英文字母、数字或连字符。")
        }

        let resolvedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Notes" : category.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "skqfly" : author.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCover = (coverSource?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? BlogPost.defaultImageSource
        let resolvedAlt = (coverAlt?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (resolvedCover == BlogPost.defaultImageSource ? BlogPost.defaultImageAlt : trimmedTitle)

        var meta = editing?.metadata ?? [:]
        meta["title"] = trimmedTitle
        meta["pubDate"] = ContentDate.string(date)
        meta["description"] = description.trimmingCharacters(in: .whitespacesAndNewlines)
        meta["author"] = resolvedAuthor
        meta["category"] = resolvedCategory
        let normalizedTags = BlogPost.normalizeTags(tags)
        if normalizedTags.isEmpty {
            meta.removeValue(forKey: "tags")
        } else {
            meta["tags"] = BlogPost.encodeTags(normalizedTags)
        }
        meta["image.url"] = resolvedCover
        meta["image.alt"] = resolvedAlt
        meta.removeValue(forKey: "image")
        meta.removeValue(forKey: "draft")
        meta.removeValue(forKey: "published")

        let updatedPost = BlogPost(
            title: trimmedTitle,
            date: date,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            path: path,
            body: body.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines),
            metadata: meta
        )

        do {
            try pending.transaction { document in
                let original = document.blogs[path] ?? editing.map { LibraryBlogRecord(post: $0, state: .published, remote: $0) }
                if let original {
                    guard !original.purged else { throw PendingChangesStore.StagingFailure.purgedContent }
                    document.rememberBlogUndo(original)
                }
                document.purgedBlogPaths.remove(path)
                document.blogs[path] = .init(
                    post: updatedPost,
                    state: targetState,
                    remote: original?.remote,
                    publishedSources: original?.publishedSources
                )
                try pending.reconcileBlog(path, in: &document)
            }
            return updatedPost
        } catch {
            pending.collectUnusedImages()
            throw error
        }
    }

    // MARK: - Talks & Photos

    func syncTalks(_ posts: [TalkPost], authoritative: Bool = true) {
        do {
            try pending.transaction { document in
                for (offset, post) in posts.enumerated() where !document.purgedTalkIDs.contains(post.id) {
                    if var record = document.talks[post.id] {
                        guard authoritative else { continue }
                        guard !record.purged, record.state == .published,
                              !document.hasChanges(for: "talk:" + post.id) else { continue }
                        record.remote = post
                        record.order = offset
                        record.publishedSources = Array(Set((record.publishedSources ?? []) + post.images.map(\.src)))
                        if record.state == .published { record.post = post }
                        document.talks[post.id] = record
                    } else {
                        document.talks[post.id] = .init(post: post, state: .published, remote: post,
                                                        publishedSources: post.images.map(\.src), order: offset)
                    }
                }
            }
        } catch { pending.report(error) }
    }

    func syncPhotos(_ photos: [WebsitePhoto], authoritative: Bool = true) {
        do {
            try pending.transaction { document in
                let hasPendingOrder = document.hasChanges(for: "photo-order")
                for (offset, photo) in photos.enumerated() where !document.purgedPhotoIDs.contains(photo.id) {
                    if var record = document.photos[photo.id] {
                        guard authoritative else { continue }
                        guard !record.purged, record.state == .published,
                              !document.hasChanges(for: "photo:" + photo.id) else { continue }
                        record.remote = photo
                        record.publishedSource = photo.sourcePath
                        record.remoteOrder = offset
                        if !hasPendingOrder { record.order = offset }
                        if record.state == .published { record.photo = photo }
                        document.photos[photo.id] = record
                    } else {
                        let localOrder = hasPendingOrder
                            ? (document.photos.values.filter { $0.state == .published }.compactMap(\.order).max() ?? -1) + 1
                            : offset
                        document.photos[photo.id] = .init(photo: photo, state: .published, remote: photo,
                                                          publishedSource: photo.sourcePath, order: localOrder,
                                                          remoteOrder: offset)
                    }
                }
            }
        } catch { pending.report(error) }
    }

    func talks(in state: ContentStatusFilter) -> [TalkPost] {
        _ = revision
        return pending.document.talks.values.filter { !$0.purged && $0.state == state }.sorted {
            if $0.post.date != $1.post.date { return $0.post.date > $1.post.date }
            if $0.order != $1.order { return ($0.order ?? Int.max) < ($1.order ?? Int.max) }
            return $0.post.id < $1.post.id
        }.map(\.post)
    }

    /// Talks shown on the homepage and timeline, sorted with newest on top.
    func visibleTalks() -> [TalkPost] {
        _ = revision
        return pending.document.talks.values.filter { !$0.purged && $0.state != .deleted }.sorted {
            if $0.post.date != $1.post.date { return $0.post.date > $1.post.date }
            if $0.order != $1.order { return ($0.order ?? Int.max) < ($1.order ?? Int.max) }
            return $0.post.id < $1.post.id
        }.map(\.post)
    }

    func photos(in state: ContentStatusFilter) -> [WebsitePhoto] {
        _ = revision
        return pending.document.photos.values.filter { !$0.purged && $0.state == state }.sorted {
            if $0.order != $1.order { return ($0.order ?? Int.max) < ($1.order ?? Int.max) }
            return $0.photo.id < $1.photo.id
        }.map(\.photo)
    }

    func localPreviewURL(for id: String) -> URL? {
        guard let record = pending.document.photos[id], !record.purged else { return nil }
        let name: String
        if record.photo.src.isFileURL {
            name = record.photo.src.lastPathComponent
        } else if let source = record.publishedSource, !source.isEmpty {
            name = URL(fileURLWithPath: source).lastPathComponent
        } else {
            return nil
        }
        guard !name.isEmpty else { return nil }
        return pending.existingLocalImageURL(named: name)
    }

    func localImageURL(for url: URL) -> URL? {
        pending.localImageURL(forRemoteURL: url)
    }

    func movePhoto(_ id: String, before destinationID: String?) throws {
        try pending.transaction { document in
            guard let moving = document.photos[id], !moving.purged else { throw PendingChangesStore.StagingFailure.purgedContent }
            var records = document.photos.values.filter { !$0.purged && $0.state == moving.state }.sorted {
                if $0.order != $1.order { return ($0.order ?? Int.max) < ($1.order ?? Int.max) }
                return $0.photo.id < $1.photo.id
            }
            guard let source = records.firstIndex(where: { $0.photo.id == id }) else { return }
            let photo = records.remove(at: source)
            let destination = destinationID.flatMap { target in records.firstIndex { $0.photo.id == target } } ?? records.count
            records.insert(photo, at: destination)
            for (offset, record) in records.enumerated() {
                document.photos[record.photo.id]?.order = offset
            }
            guard moving.state == .published else { return }
            try pending.reconcilePhotoOrder(in: &document)
        }
    }

    /// Persists a completed drag-to-reorder sequence in a single atomic transaction
    /// so intermediate drag frames never block the main thread with disk I/O.
    func reorderPhotos(_ orderedIDs: [String], in state: ContentStatusFilter) throws {
        let current = photos(in: state).map(\.id)
        let currentSet = Set(current)
        var seen = Set<String>()
        var resolved: [String] = []
        resolved.reserveCapacity(current.count)
        for id in orderedIDs where currentSet.contains(id) && seen.insert(id).inserted {
            resolved.append(id)
        }
        for id in current where seen.insert(id).inserted {
            resolved.append(id)
        }
        guard resolved != current else { return }

        try pending.transaction { document in
            for (offset, id) in resolved.enumerated() {
                document.photos[id]?.order = offset
            }
            guard state == .published else { return }
            try pending.reconcilePhotoOrder(in: &document)
        }
    }

    func stateOfTalk(_ id: String) -> ContentStatusFilter {
        _ = revision
        return pending.document.talks[id]?.state ?? .published
    }

    func stateOfPhoto(_ id: String) -> ContentStatusFilter {
        _ = revision
        return pending.document.photos[id]?.state ?? .published
    }

    func setTalkState(_ post: TalkPost, to state: ContentStatusFilter) throws {
        try pending.transaction { document in
            var record = document.talks[post.id] ?? .init(post: post, state: .published, remote: post)
            guard !record.purged else { throw PendingChangesStore.StagingFailure.purgedContent }
            document.rememberTalkUndo(record)
            record.state = state
            document.talks[post.id] = record
            try pending.reconcileTalk(post.id, in: &document)
        }
        pending.collectUnusedImages()
    }

    func setPhotoState(_ photo: WebsitePhoto, to state: ContentStatusFilter) throws {
        try pending.transaction { document in
            var record = document.photos[photo.id] ?? .init(photo: photo, state: .published, remote: photo)
            guard !record.purged else { throw PendingChangesStore.StagingFailure.purgedContent }
            document.rememberPhotoUndo(record)
            record.state = state
            document.photos[photo.id] = record
            try pending.reconcilePhoto(photo.id, in: &document)
        }
    }

    func restoreTalk(_ post: TalkPost) throws { try setTalkState(post, to: .unpublished) }
    func restorePhoto(_ photo: WebsitePhoto) throws { try setPhotoState(photo, to: .unpublished) }

    func purgeTalk(_ post: TalkPost) throws {
        try pending.transaction { document in
            guard var record = document.talks[post.id], record.state == .deleted else {
                throw PendingChangesStore.StagingFailure.mustDeleteFirst
            }
            document.rememberTalkUndo(record)
            record.purged = true
            document.talks[post.id] = record
            try pending.reconcileTalk(post.id, in: &document)
        }
        pending.collectUnusedImages()
    }

    func purgePhoto(_ photo: WebsitePhoto) throws {
        try pending.transaction { document in
            guard var record = document.photos[photo.id], record.state == .deleted else {
                throw PendingChangesStore.StagingFailure.mustDeleteFirst
            }
            document.rememberPhotoUndo(record)
            record.purged = true
            document.photos[photo.id] = record
            try pending.reconcilePhoto(photo.id, in: &document)
        }
        pending.collectUnusedImages()
    }

    func saveTalk(text: String, date: Date, kept: [TalkImage], newImages: [(jpeg: Data, width: Int, height: Int)], editing: TalkPost?, targetState: ContentStatusFilter? = nil) throws {
        let id = editing?.id ?? "qiye-\(UUID().uuidString.lowercased())"
        let kept = try kept.map { image -> TalkImage in
            guard let url = image.originalURL, url.isFileURL else { return image }
            let owned = pending.imageURL(named: url.lastPathComponent)
            guard url.standardizedFileURL != owned.standardizedFileURL else { return image }
            let name = "\(UUID().uuidString.lowercased()).jpg"
            try pending.store(image: Data(contentsOf: url), named: name)
            return TalkImage(src: pending.imageURL(named: name).absoluteString,
                             width: image.width, height: image.height, alt: image.alt, preview: nil, previewLarge: nil)
        }
        let images = try pending.storeTalkImages(talkID: id, images: newImages)
        let localImages = images.map { image in
            TalkImage(src: pending.imageURL(named: image.imageName).absoluteString,
                      width: image.width, height: image.height, alt: "说说照片", preview: nil, previewLarge: nil)
        }
        do {
            try pending.transaction { document in
                let original = document.talks[id] ?? editing.map { LibraryTalkRecord(post: $0, state: .published, remote: $0) }
                if let original {
                    guard !original.purged else { throw PendingChangesStore.StagingFailure.purgedContent }
                    document.rememberTalkUndo(original)
                }
                let post = TalkPost(id: id, date: date, description: text, images: kept + localImages)
                let resolvedState = targetState ?? (original?.state ?? .unpublished)
                document.talks[id] = .init(post: post, state: resolvedState,
                                           remote: original?.remote, publishedSources: original?.publishedSources,
                                           order: original?.order ?? ((document.talks.values.compactMap(\.order).min() ?? 0) - 1))
                try pending.reconcileTalk(id, in: &document)
            }
        } catch {
            pending.collectUnusedImages()
            throw error
        }
    }

    func importPhoto(draft: PhotoDraft, url: URL) async throws {
        let id = "qiye-\(draft.id.uuidString.lowercased())"
        if pending.document.photos[id] != nil || pending.document.purgedPhotoIDs.contains(id) { return }
        #if canImport(ImageIO)
        let prepared = try await PhotoUploadPreparation.prepare(url: url)
        let data = prepared.data
        let width = prepared.width
        let height = prepared.height
        #else
        let data = try Data(contentsOf: url)
        let width = draft.width
        let height = draft.height
        #endif
        if pending.document.photos[id] != nil || pending.document.purgedPhotoIDs.contains(id) { return }
        let name = "\(id)-\(UUID().uuidString.lowercased()).jpg"
        try pending.store(image: data, named: name)
        let ownURL = pending.imageURL(named: name)
        let photo = WebsitePhoto(id: id, sourcePath: "/photos/\(name)", src: ownURL,
                                 width: width, height: height, alt: draft.title,
                                 preview: ownURL, previewLarge: ownURL)
        do {
            try pending.transaction { document in
                document.photos[id] = .init(photo: photo, state: .unpublished, remote: nil,
                                            order: (document.photos.values.compactMap(\.order).min() ?? 0) - 1)
            }
        } catch {
            pending.collectUnusedImages()
            throw error
        }
    }
}

extension PublishingDocument {
    func hasChanges(for key: String) -> Bool { changes.contains { $0.kind.contentKey == key } }

    mutating func rememberTalkUndo(_ record: LibraryTalkRecord) {
        let key = "talk:" + record.post.id
        if !hasChanges(for: key) { talkUndo[record.post.id] = record }
    }

    mutating func rememberPhotoUndo(_ record: LibraryPhotoRecord) {
        let key = "photo:" + record.photo.id
        if !hasChanges(for: key) { photoUndo[record.photo.id] = record }
    }

    mutating func rememberBlogUndo(_ record: LibraryBlogRecord) {
        let key = "blog:" + record.post.path
        if !hasChanges(for: key) { blogUndo[record.post.path] = record }
    }
}
