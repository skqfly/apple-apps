import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct MarkdownBlocks: View {
    private let blocks: [MarkdownBlock]
    private let baseURL: URL
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.colorScheme) private var colorScheme
    @State private var activeFigure: ArticleFigureSelection?

    init(_ markdown: String, baseURL: URL = GitHubRepository.websiteURL) {
        blocks = MarkdownBlock.parse(markdown)
        self.baseURL = baseURL
    }

    private struct ArticleFigureSelection: Identifiable {
        let id = UUID()
        let initialIndex: Int
    }

    private var galleryItems: [MediaViewerItem] {
        blocks.compactMap { block in
            guard case let .image(_, source, link) = block.kind,
                  link == nil,
                  let url = imageURL(source),
                  url.pathExtension.lowercased() != "svg" else { return nil }
            return MediaViewerItem(id: "md-img-\(block.id)", url: url)
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            ForEach(blocks) { block in
                blockView(block)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id("md-block-\(block.id)")
            }
        }
        .textSelection(.enabled)
        .tint(Color.adaptiveAccent(colorScheme))
        .fullScreenCover(item: $activeFigure) { selection in
            MediaViewer(items: galleryItems, initialIndex: selection.initialIndex)
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case let .heading(level, text):
            Text(inline(text))
                .font(headingFont(level)).fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, level < 3 ? 12 : 6)
        case let .paragraph(text):
            Text(inline(text)).font(.body).lineSpacing(5)
        case let .code(language, source):
            MarkdownCodeCard(language: language, source: source)
        case let .quote(text):
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(Color.adaptiveAccent(colorScheme)).frame(width: 3)
                Text(inline(text)).foregroundStyle(.secondary).lineSpacing(4)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
        case let .callout(kind, title, body):
            calloutCard(kind: kind, title: title, body: body)
        case let .details(summary, body):
            MarkdownDetailsCard(summary: summary, bodyText: body, baseURL: baseURL)
        case let .listItem(marker, text, depth):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if marker == "☐" || marker == "☑" {
                    Image(systemName: marker == "☑" ? "checkmark.square.fill" : "square")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(marker == "☑" ? Color.adaptiveAccent(colorScheme) : .secondary)
                        .accessibilityHidden(true)
                } else {
                    Text(verbatim: marker).foregroundStyle(.secondary)
                }
                Text(inline(text))
                    .strikethrough(marker == "☑", color: .secondary)
                    .foregroundStyle(marker == "☑" ? .secondary : .primary)
                    .lineSpacing(4)
            }
            .padding(.leading, Double(depth) * 16)
        case let .image(alt, source, link):
            if let url = imageURL(source) {
                if let link, let destination = imageURL(link) {
                    Link(destination: destination) { markdownImage(url: url, alt: alt) }
                } else if url.pathExtension.lowercased() == "svg" {
                    markdownImage(url: url, alt: alt)
                } else {
                    Button {
                        Haptics.light()
                        let itemID = "md-img-\(block.id)"
                        let index = galleryItems.firstIndex { $0.id == itemID } ?? 0
                        activeFigure = ArticleFigureSelection(initialIndex: index)
                    } label: {
                        markdownImage(url: url, alt: alt)
                    }
                    .buttonStyle(CollectionPressStyle())
                }
            } else {
                Label(alt.isEmpty ? "图片地址不可用" : alt, systemImage: "photo")
                    .foregroundStyle(.secondary)
            }
        case .rule:
            Divider().padding(.vertical, 8)
        case let .table(source):
            MarkdownTable(source: source, baseURL: baseURL)
        }
    }

    private func inline(_ text: String) -> AttributedString {
        func markdown(_ value: String) -> AttributedString {
            (try? AttributedString(markdown: value,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace), baseURL: baseURL)) ?? AttributedString(value)
        }
        // Keep LaTeX commands intact rather than allowing Markdown escapes to alter them.
        let pattern = #"(?<!\\)\$[^$\n]+\$|\\\([^\n]*?\\\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return markdown(text) }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return markdown(text) }
        var result = AttributedString()
        var cursor = 0
        for match in matches {
            result.append(markdown(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
            var formula = AttributedString(ns.substring(with: match.range))
            formula.font = .system(.body, design: .monospaced)
            result.append(formula)
            cursor = NSMaxRange(match.range)
        }
        result.append(markdown(ns.substring(from: cursor)))
        return result
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title
        case 2: return .title2
        case 3: return .title3
        default: return .headline
        }
    }

    private func calloutColor(_ kind: MarkdownBlock.CalloutKind) -> Color {
        switch kind {
        case .note: return .blue
        case .tip: return Color.adaptiveAccent(colorScheme)
        case .important: return .purple
        case .warning: return .orange
        case .caution: return .red
        }
    }

    private func calloutCard(kind: MarkdownBlock.CalloutKind, title: String, body: String) -> some View {
        let tint = calloutColor(kind)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
            }
            if !body.isEmpty {
                Text(inline(body))
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineSpacing(4)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(colorScheme == .dark ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(colorScheme == .dark ? 0.34 : 0.22), lineWidth: 1)
        }
    }

    private func imageURL(_ path: String) -> URL? {
        if path.hasPrefix("file://"), let local = URL(string: path), local.isFileURL {
            return local
        }
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              ["https", "http"].contains(url.scheme ?? "") else { return nil }
        return WebsiteMedia.currentURL(url)
    }

    private func markdownImage(url: URL, alt: String) -> some View {
        Group {
            if url.isFileURL {
                LocalPhotoImage(url: url, contentMode: .fit, maximumPixelSize: 1_600)
            } else if let local = offlineWebsite?.imageURL(for: url) {
                if local.pathExtension.lowercased() == "svg" {
                    DirectorySVG(url: local) { Color.clear }.frame(height: 180)
                } else {
                    LocalPhotoImage(url: local, contentMode: .fit, maximumPixelSize: 1_600)
                }
            } else {
                remoteMarkdownImage(url: url)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 600)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06),
                    lineWidth: 1
                )
        }
        .accessibilityLabel(alt.isEmpty ? "文章图片" : alt)
        .accessibilityHint("轻点在应用内全屏查看")
    }

    private func remoteMarkdownImage(url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case let .success(image):
                image.resizable().scaledToFit()
            case .failure:
                Label("图片暂时无法加载", systemImage: "photo")
                    .font(.callout).foregroundStyle(.secondary).padding(24)
            default:
                ProgressView().frame(maxWidth: .infinity).frame(height: 180)
            }
        }
    }
}

private struct MarkdownDetailsCard: View {
    let summary: String
    let bodyText: String
    let baseURL: URL
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if !bodyText.isEmpty {
                MarkdownBlocks(bodyText, baseURL: baseURL)
                    .padding(.top, 8)
            }
        } label: {
            Text(summary)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(14)
        .collectionSurface(radius: 14)
    }
}

private struct MarkdownCodeCard: View {
    let language: String
    let source: String
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme

    private var recognition: CodeSyntaxHighlighter.Recognition {
        CodeSyntaxHighlighter.recognize(hint: language, source: source)
    }

    private var highlightedSource: AttributedString {
        CodeSyntaxHighlighter.highlight(source, language: recognition.language, scheme: colorScheme)
    }

    var body: some View {
        let info = recognition
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    if info.isAutoDetected {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    }
                    Text(info.displayLabel)
                        .font(.caption.weight(.semibold).monospaced())
                        .foregroundStyle(info.language == .plain ? .secondary : Color.adaptiveAccent(colorScheme))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.055), in: Capsule())

                Spacer()

                Button {
                    copyCode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copied ? "已复制" : "复制")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(copied ? Color.adaptiveAccent(colorScheme) : .secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .textSelection(.disabled)
                .accessibilityLabel(copied ? "已复制代码" : "复制代码")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                Text(highlightedSource)
                    .font(.system(.callout, design: .monospaced))
                    .lineSpacing(3)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.bottom, 2)
            }
            .accessibilityLabel("\(info.displayLabel) 代码")
        }
        .padding(14)
        .collectionSurface(radius: 16)
        .onDisappear { resetTask?.cancel() }
    }

    private func copyCode() {
        #if canImport(UIKit)
        UIPasteboard.general.string = source
        #endif
        Haptics.selection()
        copied = true
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

private struct MarkdownTable: View {
    let source: String
    let baseURL: URL

    private var rows: [[String]] {
        source.components(separatedBy: "\n").enumerated().compactMap { index, line in
            guard index != 1 else { return nil }
            var cells = line.components(separatedBy: "|")
            if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
            if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
            return cells.map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 12) {
                ForEach(Array(rows.enumerated()), id: \.offset) { row in
                    GridRow {
                        ForEach(Array(row.element.enumerated()), id: \.offset) { cell in
                            Text((try? AttributedString(markdown: cell.element, baseURL: baseURL)) ?? AttributedString(cell.element))
                                .font(row.offset == 0 ? .headline : .body)
                                .frame(minWidth: 100, maxWidth: 300, alignment: .leading)
                        }
                    }
                    if row.offset == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                }
            }
            .padding(14)
        }
        .collectionSurface(radius: 14)
    }
}
