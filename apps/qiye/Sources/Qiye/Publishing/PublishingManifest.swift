import Foundation

/// Pure Foundation transformation, also exercised by verify-library.swift.
enum PublishingManifest {
    static func apply(_ changes: [PendingChange], site: Data, photos: Data, postsIndex: Data? = nil,
                      talkImages: [String: [TalkImage]] = [:], retainedImageSources: [String] = []) throws -> GitHubRepository.BatchChange {
        guard var root = try JSONSerialization.jsonObject(with: site) as? [String: Any],
              var page = root["talksPageContent"] as? [String: Any],
              var entries = page["entries"] as? [[String: Any]] else {
            throw PendingChangesStore.StagingFailure.invalidSiteData
        }
        guard var library = try JSONSerialization.jsonObject(with: photos) as? [String: Any],
              library.values.allSatisfy({ $0 is [String: Any] }) else {
            throw PendingChangesStore.StagingFailure.invalidPhotoData
        }
        var postPaths: Set<String> = []
        if let postsIndex, let decoded = try? JSONDecoder().decode([String].self, from: postsIndex) {
            postPaths = Set(decoded.filter(BlogPost.isValidPostPath))
        }
        var candidates: Set<String> = []
        var postDeletions: Set<String> = []
        var postFiles: [String: Data] = [:]
        var siteChanged = false
        var photosChanged = false
        var blogsChanged = false
        var photoOrder: [String]? = nil
        for change in changes {
            switch change.kind {
            case .addTalk(let id, let text, let date, let images, let reused):
                siteChanged = true
                let previous = entries.first { $0["id"] as? String == id }
                let imageEntries = imageEntries(id: id, images: images, reused: reused, previous: previous, retained: talkImages[id] ?? [])
                let index = entries.firstIndex { $0["id"] as? String == id } ?? 0
                entries.removeAll { $0["id"] as? String == id }
                entries.insert(["id": id, "title": "", "date": ContentDate.string(date),
                                "description": text, "images": imageEntries], at: min(index, entries.count))
            case .editTalk(let id, let text, let date, let kept, let images):
                siteChanged = true
                let previous = entries.first { $0["id"] as? String == id }
                let replacement: [String: Any] = ["id": id, "title": "", "date": ContentDate.string(date),
                    "description": text, "images": imageEntries(id: id, images: images, reused: kept, previous: previous, retained: talkImages[id] ?? [])]
                let index = entries.firstIndex { $0["id"] as? String == id } ?? 0
                entries.removeAll { $0["id"] as? String == id }
                entries.insert(replacement, at: min(index, entries.count))
            case .unpublishTalk(let id):
                siteChanged = true
                entries.removeAll { $0["id"] as? String == id }
            case .deleteTalk(let id, let sources):
                siteChanged = true
                entries.removeAll { $0["id"] as? String == id }
                candidates.formUnion(sources.compactMap { PendingChange.Kind.repoDeletionPath(forSource: $0) })
            case .addPhoto(let id, let source, _, let width, let height, let alt):
                photosChanged = true
                let source = WebsiteMedia.currentSource(source)
                library[id] = ["src": source, "preview": source, "previewLarge": source,
                               "width": width, "height": height, "alt": alt]
            case .unpublishPhoto(let id, _):
                photosChanged = true
                library.removeValue(forKey: id)
            case .deletePhoto(let id, let source):
                photosChanged = true
                library.removeValue(forKey: id)
                if let path = PendingChange.Kind.repoDeletionPath(forSource: source) { candidates.insert(path) }
            case .reorderPhotos(let orderedIDs):
                photosChanged = true
                var ordered: [String: Any] = [:]
                var seen: Set<String> = []
                var keys: [String] = []
                for id in orderedIDs {
                    guard seen.insert(id).inserted, let entry = library[id] else { continue }
                    ordered[id] = entry
                    keys.append(id)
                }
                for id in library.keys.sorted() where !seen.contains(id) {
                    ordered[id] = library[id]
                    keys.append(id)
                }
                library = ordered
                photoOrder = keys
            case .saveBlog(let path, _, let markdown, _):
                guard BlogPost.isValidPostPath(path) else { continue }
                blogsChanged = true
                let normalized = markdown.hasSuffix("\n") ? markdown : markdown + "\n"
                postFiles[path] = Data(normalized.utf8)
                postDeletions.remove(path)
                postPaths.insert(path)
            case .unpublishBlog(let path, _):
                guard BlogPost.isValidPostPath(path) else { continue }
                blogsChanged = true
                postFiles.removeValue(forKey: path)
                postDeletions.insert(path)
                postPaths.remove(path)
            case .deleteBlog(let path, _, let sources):
                guard BlogPost.isValidPostPath(path) else { continue }
                blogsChanged = true
                postFiles.removeValue(forKey: path)
                postDeletions.insert(path)
                postPaths.remove(path)
                candidates.formUnion(sources.compactMap { PendingChange.Kind.repoDeletionPath(forSource: $0) })
            }
        }
        page["entries"] = entries
        root["talksPageContent"] = page
        let references = referencedPaths(in: root).union(referencedPaths(in: library))
            .union(retainedImageSources.compactMap { PendingChange.Kind.repoDeletionPath(forSource: $0) })
        var files: [String: Data] = postFiles
        if siteChanged { files["src/data/site.json"] = try json(root) }
        if photosChanged { files["src/data/photo-library.json"] = try orderedJSON(library, order: photoOrder) }
        if blogsChanged && postsIndex != nil {
            files["src/content/posts.json"] = postsIndexJSON(Array(postPaths).sorted())
        }
        let allDeletions = candidates.subtracting(references).union(postDeletions).sorted()
        return GitHubRepository.BatchChange(files: files, deletions: allDeletions)
    }

    private static func postsIndexJSON(_ paths: [String]) -> Data {
        guard !paths.isEmpty else { return Data("[]\n".utf8) }
        let items = paths.map { "  " + jsonEscaped($0) }.joined(separator: ",\n")
        return Data(("[\n" + items + "\n]\n").utf8)
    }

    private static func imageEntries(id: String, images: [PendingChange.Kind.TalkImageSpec], reused: [String], previous: [String: Any]?, retained: [TalkImage]) -> [[String: Any]] {
        var metadata: [String: [String: Any]] = [:]
        for var entry in previous?["images"] as? [[String: Any]] ?? [] {
            for key in ["src", "preview", "previewLarge"] {
                if let value = entry[key] as? String { entry[key] = WebsiteMedia.currentSource(value) }
            }
            if let src = entry["src"] as? String { metadata[src] = entry }
        }
        for image in retained {
            let src: String
            if let url = image.originalURL, url.isFileURL {
                src = PendingChange.Kind.talkSource(talkID: id, image: .init(imageName: url.lastPathComponent,
                    width: image.width ?? 1, height: image.height ?? 1))
            } else {
                src = WebsiteMedia.currentSource(image.src)
            }
            // Local previews cannot be published. Remote previews survive restore/reuse.
            func preview(_ value: String?) -> String {
                guard let value, URL(string: value)?.isFileURL != true else { return src }
                return WebsiteMedia.currentSource(value)
            }
            var entry: [String: Any] = ["src": src, "alt": image.alt ?? "说说照片",
                "preview": preview(image.preview), "previewLarge": preview(image.previewLarge ?? image.preview)]
            if let width = image.width { entry["width"] = width }
            if let height = image.height { entry["height"] = height }
            metadata[src] = entry
        }
        let uploaded = images.map { image -> String in
            let src = PendingChange.Kind.talkSource(talkID: id, image: image)
            if metadata[src] == nil {
                metadata[src] = ["src": src, "width": image.width, "height": image.height,
                                 "alt": "说说照片", "preview": src, "previewLarge": src]
            }
            return src
        }
        var seen: Set<String> = []
        return (reused.map(WebsiteMedia.currentSource) + uploaded).compactMap { src in
            guard seen.insert(src).inserted else { return nil }
            return metadata[src] ?? ["src": src, "alt": "说说照片", "preview": src, "previewLarge": src]
        }
    }

    private static func referencedPaths(in value: Any) -> Set<String> {
        if let string = value as? String {
            return PendingChange.Kind.repoDeletionPath(forSource: string).map { Set([$0]) } ?? []
        }
        if let object = value as? [String: Any] {
            return object.values.reduce(into: Set<String>()) { $0.formUnion(referencedPaths(in: $1)) }
        }
        if let array = value as? [Any] {
            return array.reduce(into: Set<String>()) { $0.formUnion(referencedPaths(in: $1)) }
        }
        return []
    }

    private static func json(_ value: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }

    /// Writes a JSON object whose top-level key order is meaningful: the website
    /// photo wall renders `Object.values(photoLibrary)` in this exact order.
    /// `JSONSerialization` may sort or reorder keys, so the top level is emitted
    /// by hand while each value still goes through the standard serializer.
    private static func orderedJSON(_ object: [String: Any], order: [String]? = nil) throws -> Data {
        var seen: Set<String> = []
        var keys: [String] = []
        if let order {
            keys += order.filter { seen.insert($0).inserted && object[$0] != nil }
        }
        keys += object.keys.filter { seen.insert($0).inserted }
        var body = "{"
        let count = keys.count
        for (index, key) in keys.enumerated() {
            guard let value = object[key], JSONSerialization.isValidJSONObject(value) else {
                throw PendingChangesStore.StagingFailure.invalidPhotoData
            }
            let valueJSON = try JSONSerialization.data(withJSONObject: value, options: .withoutEscapingSlashes)
            body += "\n  "
            body += jsonEscaped(key)
            body += ": "
            body += String(decoding: valueJSON, as: UTF8.self)
            if index + 1 < count { body += "," }
        }
        body += "\n}\n"
        return Data(body.utf8)
    }

    /// JSON-escapes a top-level key by hand. `JSONSerialization` rejects a bare
    /// string as a top-level object, so keys cannot be serialized through it.
    private static func jsonEscaped(_ string: String) -> String {
        var out = "\""
        for character in string {
            switch character {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if character.unicodeScalars.count == 1, character.unicodeScalars.first!.value < 0x20 {
                    out += String(format: "\\u%04x", character.unicodeScalars.first!.value)
                } else {
                    out.append(character)
                }
            }
        }
        out += "\""
        return out
    }
}
