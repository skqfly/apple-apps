import Foundation

struct BlogPost: Identifiable, Hashable, Codable, Sendable {
    static let defaultImageSource = "/logo.svg"
    static let defaultImageAlt = "skqfly 标志"

    var id: String { path }
    let title: String
    let date: Date
    let description: String
    let path: String
    let body: String
    let metadata: [String: String]

    var slug: String {
        URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    var author: String {
        metadata["author"].flatMap { $0.isEmpty ? nil : $0 } ?? "skqfly"
    }

    var category: String? { metadata["category"] }
    var imageAlt: String? { metadata["image.alt"] }

    var tags: [String] {
        guard let raw = metadata["tags"], !raw.isEmpty else { return [] }
        return Self.parseTags(raw)
    }

    static func normalizeTags(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in values {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, cleaned.count <= 32 else { continue }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                result.append(cleaned)
            }
        }
        return result
    }

    static func parseTags(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.hasPrefix("["),
           let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            return normalizeTags(decoded)
        }
        let inner = (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))
            ? String(trimmed.dropFirst().dropLast())
            : trimmed
        let parts = inner
            .replacingOccurrences(of: "，", with: ",")
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { part -> String in
                let s = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
                if s.count >= 2, (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
                    return String(s.dropFirst().dropLast())
                }
                return s
            }
        return normalizeTags(parts)
    }

    static func encodeTags(_ values: [String]) -> String {
        let normalized = normalizeTags(values)
        guard !normalized.isEmpty else { return "" }
        let items = normalized.map(yamlQuoted).joined(separator: ", ")
        return "[\(items)]"
    }

    var rawImageSource: String? {
        guard let value = metadata["image.url"] ?? metadata["image"],
              !value.hasPrefix("{"), !value.isEmpty else { return nil }
        return value
    }

    var imageURL: URL? {
        guard let value = rawImageSource else { return nil }
        if value.hasPrefix("file://"), let local = URL(string: value) {
            return local
        }
        return URL(string: value, relativeTo: GitHubRepository.websiteURL).map { WebsiteMedia.currentURL($0.absoluteURL) }
    }

    /// Distinguishes an article-specific cover illustration from the site-wide `/logo.svg` fallback.
    var hasCustomCover: Bool {
        guard let url = imageURL else { return false }
        if url.isFileURL { return true }
        return url.path.lowercased() != Self.defaultImageSource
    }

    var websiteURL: URL {
        GitHubRepository.websiteURL.appending(path: "blog/\(slug)")
    }

    /// Estimates reading duration in minutes for mixed Chinese/English technical articles.
    var estimatedReadingMinutes: Int {
        var units = 0
        var inAsciiWord = false
        for scalar in body.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar) {
                inAsciiWord = false
            } else if scalar.value >= 0x2E80 {
                units += 1
                inAsciiWord = false
            } else if !inAsciiWord {
                units += 1
                inAsciiWord = true
            }
        }
        return max(1, Int(ceil(Double(units) / 340.0)))
    }

    static func isValidPostPath(_ path: String) -> Bool {
        guard path.hasPrefix("src/content/posts/"),
              !path.contains("\\"), !path.contains("%") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 4,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              let file = parts.last,
              !file.hasPrefix("_"), !file.hasPrefix(".") else { return false }
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return ext == "md" || ext == "mdx"
    }

    static func sanitizeSlug(_ raw: String, fallbackDate: Date = .now) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var slug = ""
        var previousDash = false
        for scalar in lowered.unicodeScalars {
            if (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 48 && scalar.value <= 57) {
                slug.unicodeScalars.append(scalar)
                previousDash = false
            } else if scalar == "-" || scalar == "_" || scalar == " " {
                if !slug.isEmpty && !previousDash {
                    slug.append("-")
                    previousDash = true
                }
            }
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if slug.hasPrefix("_") { slug = String(slug.dropFirst()).trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
        if slug.isEmpty {
            let suffix = String(UUID().uuidString.lowercased().prefix(6))
            slug = "post-\(ContentDate.string(fallbackDate))-\(suffix)"
        }
        return String(slug.prefix(80))
    }

    static func makePath(slug: String, fallbackDate: Date = .now) -> String {
        "src/content/posts/\(sanitizeSlug(slug, fallbackDate: fallbackDate)).md"
    }

    /// Serializes Astro-validated YAML frontmatter (`src/content.config.ts`) and Markdown body.
    func serializedMarkdown(coverSourceOverride: String? = nil, bodyOverride: String? = nil) -> String {
        let resolvedCategory = (category?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "Notes"
        let resolvedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "skqfly" : author.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawCover = coverSourceOverride ?? rawImageSource ?? Self.defaultImageSource
        let resolvedCover = rawCover.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Self.defaultImageSource : rawCover
        let resolvedAlt: String = {
            if let alt = imageAlt?.trimmingCharacters(in: .whitespacesAndNewlines), !alt.isEmpty { return alt }
            return resolvedCover == Self.defaultImageSource ? Self.defaultImageAlt : title
        }()
        let dateText = date == .distantPast ? ContentDate.string(.now) : ContentDate.string(date)
        let imageJSON = "{\"url\":\(Self.yamlQuoted(resolvedCover)),\"alt\":\(Self.yamlQuoted(resolvedAlt))}"

        var lines = [
            "---",
            "title: \(Self.yamlQuoted(title))",
            "pubDate: \(dateText)",
            "description: \(Self.yamlQuoted(description))",
            "author: \(Self.yamlQuoted(resolvedAuthor))",
            "category: \(Self.yamlQuoted(resolvedCategory))",
            "image: \(imageJSON)"
        ]
        let normalizedTags = tags
        if !normalizedTags.isEmpty {
            lines.append("tags: \(Self.encodeTags(normalizedTags))")
        }
        if let wordCount = metadata["wordCount"], let count = Int(wordCount) {
            lines.append("wordCount: \(count)")
        }
        lines.append("---")
        lines.append("")
        let content = (bodyOverride ?? body).replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .newlines)
        if !content.isEmpty {
            lines.append(content)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func yamlQuoted(_ value: String) -> String {
        if let data = try? JSONEncoder().encode(value),
           let encoded = String(data: data, encoding: .utf8) {
            return encoded.replacingOccurrences(of: "\\/", with: "/")
        }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    static func parse(_ markdown: String, path: String) -> BlogPost {
        let parsed = Frontmatter.parse(markdown)
        let fallbackTitle = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        return BlogPost(
            title: parsed.metadata["title"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle,
            date: ContentDate.parse(parsed.metadata["pubDate"] ?? parsed.metadata["date"] ?? "") ?? .distantPast,
            description: parsed.metadata["description"] ?? "",
            path: path, body: parsed.body, metadata: parsed.metadata
        )
    }
}

enum Frontmatter {
    struct Parsed: Sendable { let metadata: [String: String]; let body: String }

    /// Supports scalar fields, quoted values, YAML literal/folded multiline fields,
    /// and the website's JSON/nested `image: {url, alt}` convention.
    static func parse(_ markdown: String) -> Parsed {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        let lines = normalized.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" || $0 == "..." }) else {
            return Parsed(metadata: [:], body: normalized)
        }
        var fields: [String: String] = [:]
        var index = 1
        var parentKey: String?
        while index < end {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let colon = trimmed.firstIndex(of: ":") else {
                index += 1; continue
            }
            let key = String(trimmed[..<colon])
            let rawValue = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            let isIndented = line.first?.isWhitespace == true
            let field = isIndented ? parentKey.map { "\($0).\(key)" } ?? key : key
            if !isIndented { parentKey = rawValue.isEmpty ? key : nil }
            if ["|", "|-", "|+", ">", ">-", ">+"].contains(rawValue) {
                var values: [String] = []
                index += 1
                while index < end {
                    let next = lines[index]
                    if !next.isEmpty && next.first?.isWhitespace != true { break }
                    values.append(next.trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                fields[field] = values.joined(separator: rawValue.hasPrefix(">") ? " " : "\n").trimmingCharacters(in: .newlines)
                continue
            }
            if rawValue.isEmpty, index + 1 < end,
               lines[index + 1].trimmingCharacters(in: .whitespaces).hasPrefix("- ") {
                var listItems: [String] = []
                index += 1
                while index < end {
                    let nextTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty { index += 1; continue }
                    guard nextTrimmed.hasPrefix("- ") else { break }
                    let item = String(nextTrimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    listItems.append(scalar(item))
                    index += 1
                }
                fields[field] = BlogPost.encodeTags(listItems)
                continue
            }
            fields[field] = scalar(rawValue)
            if key == "image", let data = rawValue.data(using: .utf8),
               let image = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                fields["image.url"] = image["url"]
                fields["image.alt"] = image["alt"]
            }
            index += 1
        }
        return Parsed(metadata: fields, body: lines.dropFirst(end + 1).joined(separator: "\n").trimmingCharacters(in: .newlines))
    }

    private static func scalar(_ raw: String) -> String {
        guard raw.count >= 2 else { return raw }
        if raw.hasPrefix("\""), raw.hasSuffix("\"") {
            if let data = raw.data(using: .utf8), let value = try? JSONDecoder().decode(String.self, from: data) { return value }
            return String(raw.dropFirst().dropLast())
        }
        if raw.hasPrefix("'"), raw.hasSuffix("'") {
            return String(raw.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return raw.components(separatedBy: " #").first ?? raw
    }
}
