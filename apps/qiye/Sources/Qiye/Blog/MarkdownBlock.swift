import Foundation

struct MarkdownBlock: Identifiable, Sendable {
    let id: Int
    let kind: Kind
    /// UTF-16 character range inside the normalized (`\n`) source Markdown.
    let sourceRange: Range<Int>

    init(id: Int, kind: Kind, sourceRange: Range<Int> = 0..<0) {
        self.id = id
        self.kind = kind
        self.sourceRange = sourceRange
    }

    enum CalloutKind: String, Sendable {
        case note = "NOTE"
        case tip = "TIP"
        case important = "IMPORTANT"
        case warning = "WARNING"
        case caution = "CAUTION"

        var defaultTitle: String {
            switch self {
            case .note: return "备注"
            case .tip: return "提示"
            case .important: return "重要"
            case .warning: return "警告"
            case .caution: return "注意"
            }
        }

        var symbol: String {
            switch self {
            case .note: return "info.circle.fill"
            case .tip: return "lightbulb.fill"
            case .important: return "exclamationmark.bubble.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .caution: return "exclamationmark.octagon.fill"
            }
        }
    }

    enum Kind: Sendable {
        case heading(Int, String)
        case paragraph(String)
        case code(language: String, source: String)
        case mathBlock(String)
        case quote(String)
        case callout(kind: CalloutKind, title: String, body: String)
        case details(summary: String, body: String)
        case listItem(marker: String, text: String, depth: Int)
        case image(alt: String, source: String, link: String?)
        case rule
        case table(String)
    }

    /// Maps an editor UTF-16 caret/viewport offset to the exact Markdown block ID
    /// so article preview opens directly at the section the author is editing.
    static func blockID(atUTF16Offset offset: Int, in blocks: [MarkdownBlock]) -> Int? {
        guard !blocks.isEmpty, offset > 0 else { return nil }
        if let direct = blocks.first(where: { $0.sourceRange.contains(offset) }) {
            return (direct.id == 0 && offset < 24) ? nil : direct.id
        }
        if let upcoming = blocks.first(where: { $0.sourceRange.lowerBound >= offset }) {
            return (upcoming.id == 0 && offset < 24) ? nil : upcoming.id
        }
        return blocks.last?.id
    }

    static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var lineStarts: [Int] = []
        var lineLengths: [Int] = []
        lineStarts.reserveCapacity(lines.count)
        lineLengths.reserveCapacity(lines.count)
        var cursorUTF16 = 0
        for line in lines {
            let len = line.utf16.count
            lineStarts.append(cursorUTF16)
            lineLengths.append(len)
            cursorUTF16 += len + 1
        }

        func rangeForLines(_ start: Int, _ endExclusive: Int) -> Range<Int> {
            guard start >= 0, start < lines.count else { return 0..<0 }
            let clampedEnd = min(max(start + 1, endExclusive), lines.count)
            let lo = lineStarts[start]
            let hi = lineStarts[clampedEnd - 1] + lineLengths[clampedEnd - 1]
            return lo..<max(lo, hi)
        }

        var blocks: [MarkdownBlock] = []
        var index = 0
        func append(_ kind: Kind, lines start: Int, _ endExclusive: Int) {
            blocks.append(MarkdownBlock(id: blocks.count, kind: kind, sourceRange: rangeForLines(start, endExclusive)))
        }

        while index < lines.count {
            let startLine = index
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { index += 1; continue }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = String(trimmed.prefix(while: { $0 == trimmed.first }))
                let language = String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
                index += 1
                var code: [String] = []
                while index < lines.count && !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(marker) {
                    code.append(lines[index]); index += 1
                }
                if index < lines.count { index += 1 }
                append(.code(language: language, source: code.joined(separator: "\n")), lines: startLine, index)
                continue
            }

            if trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[") {
                let delimiter = trimmed.hasPrefix("$$") ? "$$" : "\\]"
                var math = [line]
                let opensAndCloses = (trimmed.hasPrefix("$$") && trimmed.count > 4 && trimmed.hasSuffix("$$")) ||
                    (trimmed.hasPrefix("\\[") && trimmed.hasSuffix("\\]"))
                index += 1
                if !opensAndCloses {
                    while index < lines.count {
                        math.append(lines[index])
                        let closes = lines[index].trimmingCharacters(in: .whitespaces).hasSuffix(delimiter)
                        index += 1
                        if closes { break }
                    }
                }
                let cleaned = stripMathDelimiters(math.joined(separator: "\n"))
                append(.mathBlock(cleaned), lines: startLine, index)
                continue
            }

            if trimmed.lowercased().hasPrefix("<details") {
                var rawLines: [String] = [trimmed]
                index += 1
                while index < lines.count {
                    let current = lines[index]
                    rawLines.append(current)
                    index += 1
                    if current.lowercased().contains("</details>") { break }
                }
                let joined = rawLines.joined(separator: "\n")
                let parsedDetails = parseDetails(joined)
                append(.details(summary: parsedDetails.summary, body: parsedDetails.body), lines: startLine, index)
                continue
            }

            if let heading = heading(trimmed) {
                index += 1
                append(.heading(heading.0, heading.1), lines: startLine, index)
                continue
            }

            if index + 1 < lines.count {
                let underline = lines[index + 1].trimmingCharacters(in: .whitespaces)
                if underline.count >= 3, Set(underline).count == 1, underline.first == "=" || underline.first == "-" {
                    index += 2
                    append(.heading(underline.first == "=" ? 1 : 2, trimmed), lines: startLine, index)
                    continue
                }
            }

            if isRule(trimmed) {
                index += 1
                append(.rule, lines: startLine, index)
                continue
            }

            if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count && lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    quote.append(String(lines[index].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                if let callout = parseCallout(quote) {
                    append(.callout(kind: callout.kind, title: callout.title, body: callout.body), lines: startLine, index)
                } else {
                    append(.quote(quote.joined(separator: "\n")), lines: startLine, index)
                }
                continue
            }

            if let item = listItem(line) {
                var text = item.text
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty,
                      lines[index].first?.isWhitespace == true, listItem(lines[index]) == nil {
                    text += "\n" + lines[index].trimmingCharacters(in: .whitespaces)
                    index += 1
                }
                append(.listItem(marker: item.marker, text: text, depth: item.depth), lines: startLine, index)
                continue
            }

            if trimmed.hasPrefix("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
                var table: [String] = []
                while index < lines.count && lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    table.append(lines[index]); index += 1
                }
                append(.table(table.joined(separator: "\n")), lines: startLine, index)
                continue
            }

            if line.hasPrefix("    ") || line.hasPrefix("\t") {
                var code: [String] = []
                while index < lines.count && (lines[index].hasPrefix("    ") || lines[index].hasPrefix("\t")) {
                    code.append(String(lines[index].dropFirst(lines[index].hasPrefix("\t") ? 1 : 4)))
                    index += 1
                }
                append(.code(language: "", source: code.joined(separator: "\n")), lines: startLine, index)
                continue
            }

            var paragraph = [line]
            index += 1
            while index < lines.count {
                let next = lines[index].trimmingCharacters(in: .whitespaces)
                if next.isEmpty || heading(next) != nil || next.hasPrefix("```") || next.hasPrefix("~~~") ||
                    next.hasPrefix(">") || next.hasPrefix("$$") || next.hasPrefix("\\[") ||
                    next.lowercased().hasPrefix("<details") ||
                    listItem(lines[index]) != nil || isRule(next) ||
                    (next.hasPrefix("|") && index + 1 < lines.count && isTableSeparator(lines[index + 1])) { break }
                paragraph.append(lines[index]); index += 1
            }
            for kind in splitImages(paragraph.joined(separator: "\n")) {
                append(kind, lines: startLine, index)
            }
        }
        return blocks
    }

    private static func stripMathDelimiters(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("$$") && s.hasSuffix("$$") && s.count >= 4 {
            s = String(s.dropFirst(2).dropLast(2))
        } else if s.hasPrefix("\\[") && s.hasSuffix("\\]") && s.count >= 4 {
            s = String(s.dropFirst(2).dropLast(2))
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let normalized = line
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "－", with: "-")
            .trimmingCharacters(in: .whitespaces)
        guard normalized.contains("-") else { return false }
        let stripped = normalized.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
        let cells = stripped.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let core = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return core.count >= 2 && core.allSatisfy { $0 == "-" }
        }
    }

    private static func parseCallout(_ lines: [String]) -> (kind: CalloutKind, title: String, body: String)? {
        guard let first = lines.first else { return nil }
        let pattern = #"^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\](?:\s+(.*))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: first, range: NSRange(location: 0, length: (first as NSString).length)) else {
            return nil
        }
        let ns = first as NSString
        let rawKind = ns.substring(with: match.range(at: 1)).uppercased()
        guard let kind = CalloutKind(rawValue: rawKind) else { return nil }
        let customTitle = match.range(at: 2).location == NSNotFound
            ? ""
            : ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
        let title = customTitle.isEmpty ? kind.defaultTitle : customTitle
        let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (kind, title, body)
    }

    private static func parseDetails(_ html: String) -> (summary: String, body: String) {
        var summary = "展开详情"
        var remaining = html
        if let regex = try? NSRegularExpression(pattern: #"<summary[^>]*>([\s\S]*?)</summary>"#, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) {
            let ns = html as NSString
            let extracted = ns.substring(with: match.range(at: 1))
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !extracted.isEmpty { summary = extracted }
            if let range = Range(match.range, in: html) {
                remaining.removeSubrange(range)
            }
        }
        let body = remaining
            .replacingOccurrences(of: #"<details[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</details>"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</?p[^>]*>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (summary, body)
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let level = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(level), line.dropFirst(level).first == " " else { return nil }
        let text = line.dropFirst(level).trimmingCharacters(in: .whitespaces)
        return (level, text.replacingOccurrences(of: #"\s+#+\s*$"#, with: "", options: .regularExpression))
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        return compact.count >= 3 && Set(compact).count == 1 && ["-", "*", "_"].contains(String(compact.prefix(1)))
    }

    private static func listItem(_ line: String) -> (marker: String, text: String, depth: Int)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let depth = min((line.count - trimmed.count) / 2, 4)
        for prefix in ["- ", "* ", "+ "] where trimmed.hasPrefix(prefix) {
            var text = String(trimmed.dropFirst(2))
            var marker = "•"
            if text.hasPrefix("[ ] ") { marker = "☐"; text = String(text.dropFirst(4)) }
            if text.lowercased().hasPrefix("[x] ") { marker = "☑"; text = String(text.dropFirst(4)) }
            return (marker, text, depth)
        }
        let digits = trimmed.prefix(while: { $0.isNumber })
        let rest = trimmed.dropFirst(digits.count)
        guard !digits.isEmpty, rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return ("\(digits).", String(rest.dropFirst(2)), depth)
    }

    private static func splitImages(_ text: String) -> [Kind] {
        // Standalone and linked Markdown images. Text around an image becomes paragraphs.
        let pattern = #"(?:\[)?!\[([^\]]*)\]\(([^\s)]+)(?:\s+\"[^\"]*\")?\)(?:\]\(([^)]+)\))?"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [.paragraph(text)] }
        let ns = text as NSString
        let matches = expression.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [.paragraph(text)] }
        var result: [Kind] = []
        var cursor = 0
        for match in matches {
            let before = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !before.isEmpty { result.append(.paragraph(before)) }
            let link = match.range(at: 3).location == NSNotFound ? nil : ns.substring(with: match.range(at: 3))
            result.append(.image(alt: ns.substring(with: match.range(at: 1)), source: ns.substring(with: match.range(at: 2)), link: link))
            cursor = NSMaxRange(match.range)
        }
        let remainder = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
        if !remainder.isEmpty { result.append(.paragraph(remainder)) }
        return result
    }
}
