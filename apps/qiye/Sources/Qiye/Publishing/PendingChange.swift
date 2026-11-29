import Foundation

/// A single staged publishing operation. Everything here is committed at once from the home page.
struct PendingChange: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let kind: Kind

    enum Kind: Codable, Equatable, Sendable {
        /// Publish a local photo draft. `source` is the public path, e.g. `/photos/qiye-<id>.jpg`.
        case addPhoto(photoID: String, source: String, imageName: String, width: Int, height: Int, alt: String)
        /// Remove a photo from the public list, keeping the image file.
        case unpublishPhoto(photoID: String, source: String)
        /// Remove a photo and its Qiye-uploaded image file.
        case deletePhoto(photoID: String, source: String)
        /// Rewrite the public photo-library key order. The ordered IDs are published photos only.
        case reorderPhotos(orderedIDs: [String])
        /// Publish a new talk. Talks have text and optional images, no title.
        case addTalk(talkID: String, text: String, date: Date, images: [TalkImageSpec], reusedSources: [String])
        /// Replace an existing talk's text, date and images.
        case editTalk(talkID: String, text: String, date: Date, keptSources: [String], newImages: [TalkImageSpec])
        /// Remove a talk from the public list, keeping its images.
        case unpublishTalk(talkID: String)
        /// Remove a talk and any Qiye-uploaded images it owns.
        case deleteTalk(talkID: String, imageSources: [String])
        /// Create or update a published blog post Markdown file and register it in `src/content/posts.json`.
        case saveBlog(path: String, title: String, markdown: String, images: [BlogImageSpec])
        /// Unpublish a blog post from the website while keeping its draft in Qiye's local library.
        case unpublishBlog(path: String, title: String)
        /// Delete a blog post from the website and remove any Qiye-uploaded post images.
        case deleteBlog(path: String, title: String, imageSources: [String])

        struct TalkImageSpec: Codable, Equatable, Sendable {
            let imageName: String
            let width: Int
            let height: Int
        }

        struct BlogImageSpec: Codable, Equatable, Sendable {
            let imageName: String
            let publicSource: String
        }
    }

    init(kind: Kind) {
        id = UUID()
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey { case id, kind }
    private enum LegacyKeys: String, CodingKey { case addTalk }
    private struct LegacyAddTalk: Decodable {
        let talkID: String
        let text: String
        let date: Date
        let images: [Kind.TalkImageSpec]
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        do { kind = try values.decode(Kind.self, forKey: .kind) }
        catch {
            let originalError = error
            let nested = try values.nestedContainer(keyedBy: LegacyKeys.self, forKey: .kind)
            guard nested.contains(.addTalk) else { throw originalError }
            let old = try nested.decode(LegacyAddTalk.self, forKey: .addTalk)
            kind = .addTalk(talkID: old.talkID, text: old.text, date: old.date, images: old.images, reusedSources: [])
        }
    }
}

extension PendingChange.Kind {
    /// Human readable summary shown on the home page.
    var label: String {
        switch self {
        case .addPhoto: return "新增照片"
        case .unpublishPhoto: return "下架照片"
        case .deletePhoto: return "删除照片"
        case .reorderPhotos: return "调整照片顺序"
        case .addTalk: return "新增说说"
        case .editTalk: return "编辑说说"
        case .unpublishTalk: return "下架说说"
        case .deleteTalk: return "删除说说"
        case .saveBlog: return "发布博客"
        case .unpublishBlog: return "下架博客"
        case .deleteBlog: return "删除博客"
        }
    }

    /// The repository file path to delete, but only for images this app uploaded.
    /// Shared website assets are outside the app-owned photo, talk, and post directories.
    static func repoDeletionPath(forSource source: String) -> String? {
        guard !source.contains("%"), !source.contains("\\"),
              let components = URLComponents(string: source),
              components.user == nil, components.password == nil,
              components.path.split(separator: "/").allSatisfy({ $0 != "." && $0 != ".." }) else { return nil }
        if components.scheme != nil || components.host != nil {
            guard ["https", "http"].contains(components.scheme?.lowercased() ?? "https"),
                  components.host?.lowercased() == GitHubRepository.websiteURL.host?.lowercased(),
                  components.port == nil else { return nil }
        }
        let path = components.path.hasPrefix("public/") ? String(components.path.dropFirst(6)) : components.path
        guard path.hasPrefix("/photos/qiye-") || path.hasPrefix("/talks/qiye-") || path.hasPrefix("/posts/qiye-"),
              path.hasSuffix(".jpg") else { return nil }
        return "public" + path
    }
}

extension PendingChange.Kind {
    var contentKey: String {
        switch self {
        case .addTalk(let id, _, _, _, _), .editTalk(let id, _, _, _, _), .unpublishTalk(let id), .deleteTalk(let id, _):
            return "talk:" + id
        case .addPhoto(let id, _, _, _, _, _), .unpublishPhoto(let id, _), .deletePhoto(let id, _):
            return "photo:" + id
        case .reorderPhotos:
            return "photo-order"
        case .saveBlog(let path, _, _, _), .unpublishBlog(let path, _), .deleteBlog(let path, _, _):
            return "blog:" + path
        }
    }

    var imageNames: [String] {
        switch self {
        case .addPhoto(_, _, let name, _, _, _): return name.isEmpty ? [] : [name]
        case .addTalk(_, _, _, let images, _), .editTalk(_, _, _, _, let images): return images.map(\.imageName)
        case .saveBlog(_, _, _, let images): return images.map(\.imageName)
        default: return []
        }
    }

    static func talkSource(talkID: String, image: TalkImageSpec) -> String {
        "/talks/\(talkID)/\(image.imageName)"
    }

    static func blogImageSource(slug: String, imageName: String) -> String {
        let safeSlug = BlogPost.sanitizeSlug(slug)
        return "/posts/qiye-\(safeSlug)/\(imageName)"
    }
}
