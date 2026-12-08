import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

@MainActor
struct MarkdownBlocks: View {
    private let blocks: [MarkdownBlock]
    private let baseURL: URL
    private let zoomNamespace: Namespace.ID?
    private let onSelectImage: ((String) -> Void)?
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.photoLightbox) private var photoLightbox
    @State private var activeFigure: ArticleFigureSelection?
    @State private var activeFigureSourceID: String?
    @Namespace private var fallbackZoom

    init(
        _ markdown: String,
        baseURL: URL = GitHubRepository.websiteURL,
        zoomNamespace: Namespace.ID? = nil,
        onSelectImage: ((String) -> Void)? = nil
    ) {
        self.blocks = MarkdownBlock.parse(markdown)
        self.baseURL = baseURL
        self.zoomNamespace = zoomNamespace
        self.onSelectImage = onSelectImage
    }

    init(
        blocks: [MarkdownBlock],
        baseURL: URL = GitHubRepository.websiteURL,
        zoomNamespace: Namespace.ID? = nil,
        onSelectImage: ((String) -> Void)? = nil
    ) {
        self.blocks = blocks
        self.baseURL = baseURL
        self.zoomNamespace = zoomNamespace
        self.onSelectImage = onSelectImage
    }

    static func imageURL(_ path: String, relativeTo baseURL: URL) -> URL? {
        if path.hasPrefix("file://"), let local = URL(string: path), local.isFileURL {
            return local
        }
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              ["https", "http"].contains(url.scheme ?? "") else { return nil }
        return WebsiteMedia.currentURL(url)
    }

    static func mediaItems(in blocks: [MarkdownBlock], baseURL: URL) -> [MediaViewerItem] {
        blocks.compactMap { block in
            guard case let .image(_, source, link) = block.kind,
                  link == nil,
                  let url = imageURL(source, relativeTo: baseURL),
                  url.pathExtension.lowercased() != "svg" else { return nil }
            return MediaViewerItem(id: "md-img-\(block.id)", url: url)
        }
    }

    private struct ArticleFigureSelection: Identifiable {
        let id = UUID()
        let initialIndex: Int
        let sourceID: String
    }

    private var galleryItems: [MediaViewerItem] {
        Self.mediaItems(in: blocks, baseURL: baseURL)
    }

    private var bodyInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.90) : Color.black.opacity(0.86)
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                blockView(block)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, topSpacing(at: index))
                    .id("md-block-\(block.id)")
            }
        }
        .textSelection(.enabled)
        .tint(Color.adaptiveAccent(colorScheme))
        .fullScreenCover(item: $activeFigure, onDismiss: { activeFigureSourceID = nil }) { selection in
            let items = galleryItems
            MediaViewer(
                items: items,
                initialIndex: selection.initialIndex,
                onIndexChange: { newIndex in
                    if items.indices.contains(newIndex) {
                        activeFigureSourceID = items[newIndex].id
                    }
                }
            )
            .collectionZoomDestination(
                id: activeFigureSourceID ?? selection.sourceID,
                namespace: zoomNamespace ?? fallbackZoom,
                enabled: !reduceMotion
            )
        }
    }

    /// Editorial vertical rhythm inspired by longBlog: tight pairing between headings
    /// and their first paragraph, compact consecutive list rows, generous breathing
    /// room around major section headings and visual blocks.
    private func topSpacing(at index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        let previous = blocks[index - 1].kind
        let current = blocks[index].kind

        switch current {
        case let .heading(level, _):
            if level <= 2 { return 28 }
            if level == 3 { return 22 }
            return 16
        case .listItem:
            if case .listItem = previous { return 7 }
            if case .heading = previous { return 10 }
            return 14
        case .rule:
            return 24
        case .code, .mathBlock, .table, .callout, .details, .quote, .image:
            if case .heading = previous { return 12 }
            return 18
        case .paragraph:
            if case .heading = previous { return 10 }
            if case .rule = previous { return 20 }
            return 15
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case let .heading(level, text):
            Text(inline(text))
                .font(headingFont(level))
                .foregroundStyle(level >= 5 ? .secondary : .primary)
                .lineSpacing(3)
                .accessibilityAddTraits(.isHeader)

        case let .paragraph(text):
            Text(inline(text))
                .font(.body)
                .foregroundStyle(bodyInk)
                .lineSpacing(7)

        case let .code(language, source):
            MarkdownCodeCard(language: language, source: source)

        case let .mathBlock(formula):
            MarkdownMathCard(formula: formula)

        case let .quote(text):
            quoteView(text)

        case let .callout(kind, title, body):
            calloutCard(kind: kind, title: title, body: body)

        case let .details(summary, body):
            MarkdownDetailsCard(summary: summary, bodyText: body, baseURL: baseURL)

        case let .listItem(marker, text, depth):
            listItemView(marker: marker, text: text, depth: depth)

        case let .image(alt, source, link):
            imageBlockView(blockID: block.id, alt: alt, source: source, link: link)

        case .rule:
            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.09))
                .frame(height: 0.75)
                .padding(.vertical, 4)

        case let .table(source):
            MarkdownTable(source: source, baseURL: baseURL)
        }
    }

    private func quoteView(_ text: String) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 2,
            bottomLeadingRadius: 2,
            bottomTrailingRadius: 10,
            topTrailingRadius: 10,
            style: .continuous
        )
        return HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(Color.adaptiveAccent(colorScheme).opacity(colorScheme == .dark ? 0.72 : 0.80))
                .frame(width: 3)

            Text(inline(text))
                .font(.body)
                .foregroundStyle(.secondary)
                .lineSpacing(6)
                .padding(.vertical, 11)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.032),
            in: shape
        )
        .clipShape(shape)
    }

    private func listItemView(marker: String, text: String, depth: Int) -> some View {
        let isChecklist = marker == "☐" || marker == "☑"
        let isChecked = marker == "☑"
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            if isChecklist {
                ZStack {
                    if isChecked {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(Color.adaptiveAccent(colorScheme))
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                    } else {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(colorScheme == .dark ? 0.32 : 0.28),
                                lineWidth: 1.4
                            )
                    }
                }
                .frame(width: 17, height: 17)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.bottom] - 2 }
                .accessibilityHidden(true)
            } else {
                Text(verbatim: marker)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: marker == "•" ? 12 : 20, alignment: .leading)
            }

            Text(inline(text))
                .font(.body)
                .strikethrough(isChecked, color: .secondary)
                .foregroundStyle(isChecked ? .secondary : bodyInk)
                .lineSpacing(6.5)
        }
        .padding(.leading, CGFloat(depth) * 18)
    }

    @ViewBuilder
    private func imageBlockView(blockID: Int, alt: String, source: String, link: String?) -> some View {
        if let url = imageURL(source) {
            let trimmedAlt = alt.trimmingCharacters(in: .whitespacesAndNewlines)
            let showsCaption = !trimmedAlt.isEmpty && trimmedAlt != "文章配图" && trimmedAlt != "图片"
            VStack(spacing: 8) {
                if let link, let destination = imageURL(link) {
                    Link(destination: destination) { markdownImage(url: url, alt: alt) }
                } else if url.pathExtension.lowercased() == "svg" {
                    markdownImage(url: url, alt: alt)
                } else {
                    let itemID = "md-img-\(blockID)"
                    Button {
                        if let onSelectImage {
                            onSelectImage(itemID)
                        } else {
                            let items = galleryItems
                            let index = items.firstIndex { $0.id == itemID } ?? 0
                            if let photoLightbox {
                                photoLightbox.present(items: items, initialIndex: index)
                            } else {
                                activeFigureSourceID = itemID
                                activeFigure = ArticleFigureSelection(initialIndex: index, sourceID: itemID)
                            }
                        }
                    } label: {
                        markdownImage(url: url, alt: alt)
                            .photoHeroSource(
                                id: itemID,
                                cornerRadius: 12,
                                contentMode: .fit
                            )
                    }
                    .buttonStyle(CollectionPressStyle())
                    .accessibilityIdentifier("markdown-image-\(blockID)")
                }

                if showsCaption {
                    Text(trimmedAlt)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
            }
        } else {
            Label(alt.isEmpty ? "图片地址不可用" : alt, systemImage: "photo")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
        }
    }

    private static let inlineNotesMarkupRegex = try? NSRegularExpression(
        pattern: #"(?<!\\)\$[^$\n]+\$|\\\([^\n]*?\\\)|<u>([^<\n]+)</u>|<mark>([^<\n]+)</mark>|==([^=\n]+)=="#,
        options: [.caseInsensitive]
    )

    private func inline(_ text: String) -> AttributedString {
        let codeBg = Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065)
        let accentLink = Color.adaptiveAccent(colorScheme)
        let highlightBg = colorScheme == .dark
            ? Color(red: 0.72, green: 0.42, blue: 0.88).opacity(0.32)
            : Color(red: 0.82, green: 0.50, blue: 0.96).opacity(0.28)

        func markdown(_ value: String) -> AttributedString {
            guard !value.isEmpty else { return AttributedString() }
            let original = (try? AttributedString(
                markdown: value,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace),
                baseURL: baseURL
            )) ?? AttributedString(value)

            var parsed = original
            for run in original.runs {
                if run.inlinePresentationIntent?.contains(.code) == true {
                    parsed[run.range].font = Font.system(.callout, design: .monospaced)
                    parsed[run.range].backgroundColor = codeBg
                }
                if run.link != nil {
                    parsed[run.range].foregroundColor = accentLink
                    parsed[run.range][AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = .single
                }
            }
            return parsed
        }

        // Preserve LaTeX math and render Apple Notes underline (<u>) & highlight (<mark> / ==) cleanly.
        guard let regex = Self.inlineNotesMarkupRegex else { return markdown(text) }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return markdown(text) }
        var result = AttributedString()
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                result.append(markdown(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
            }
            if match.range(at: 1).location != NSNotFound {
                var underlined = markdown(ns.substring(with: match.range(at: 1)))
                underlined[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = .single
                result.append(underlined)
            } else if match.range(at: 2).location != NSNotFound {
                var highlighted = markdown(ns.substring(with: match.range(at: 2)))
                highlighted.backgroundColor = highlightBg
                result.append(highlighted)
            } else if match.range(at: 3).location != NSNotFound {
                var highlighted = markdown(ns.substring(with: match.range(at: 3)))
                highlighted.backgroundColor = highlightBg
                result.append(highlighted)
            } else {
                var formula = AttributedString(ns.substring(with: match.range))
                formula.font = .system(.callout, design: .monospaced)
                formula.backgroundColor = Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04)
                result.append(formula)
            }
            cursor = NSMaxRange(match.range)
        }
        if cursor < ns.length {
            result.append(markdown(ns.substring(from: cursor)))
        }
        return result
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title.weight(.bold)
        case 2: return .title2.weight(.bold)
        case 3: return .title3.weight(.semibold)
        case 4: return .headline.weight(.semibold)
        default: return .subheadline.weight(.semibold)
        }
    }

    private func calloutColor(_ kind: MarkdownBlock.CalloutKind) -> Color {
        switch kind {
        case .note: return Color(red: 0.24, green: 0.49, blue: 0.78)
        case .tip: return Color.adaptiveAccent(colorScheme)
        case .important: return Color(red: 0.48, green: 0.35, blue: 0.76)
        case .warning: return Color(red: 0.78, green: 0.54, blue: 0.14)
        case .caution: return Color(red: 0.78, green: 0.24, blue: 0.26)
        }
    }

    private func calloutCard(kind: MarkdownBlock.CalloutKind, title: String, body: String) -> some View {
        let tint = calloutColor(kind)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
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
                    .foregroundStyle(bodyInk)
                    .lineSpacing(5.5)
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            tint.opacity(colorScheme == .dark ? 0.11 : 0.055),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 0.85)
        }
    }

    private func imageURL(_ path: String) -> URL? {
        Self.imageURL(path, relativeTo: baseURL)
    }

    private func markdownImage(url: URL, alt: String) -> some View {
        let local = url.isFileURL ? url : (localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url))
        return Group {
            if let local {
                if local.pathExtension.lowercased() == "svg" {
                    DirectorySVG(url: local) { Color.clear }.frame(height: 180)
                } else {
                    LocalPhotoImage(url: local, contentMode: .fit, maximumPixelSize: 1_600)
                }
            } else {
                CachedMarkdownImage(url: url)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 600)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                    lineWidth: 0.75
                )
        }
        .shadow(
            color: colorScheme == .dark ? .clear : Color.black.opacity(0.05),
            radius: 12, y: 4
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel(alt.isEmpty ? "文章图片" : alt)
        .accessibilityHint("轻点在应用内全屏查看")
    }
}

@MainActor
private struct CachedMarkdownImage: View {
    let url: URL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedImage: UIImage?
    @State private var loadedURL: URL?
    @State private var failed = false

    init(url: URL) {
        self.url = url
        let resolved = WebsiteMedia.currentURL(url)
        let cached = RemoteImageCache.shared.anyCachedImage(for: resolved, preferredPixelSize: 1_600)
        _loadedImage = State(initialValue: cached)
        _loadedURL = State(initialValue: cached != nil ? resolved : nil)
    }

    var body: some View {
        Group {
            if let loadedImage {
                Image(uiImage: loadedImage)
                    .resizable()
                    .scaledToFit()
            } else if failed {
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.title3)
                    Text("图片暂时无法加载")
                        .font(.callout)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 160)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035))
            } else {
                Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035)
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                    .overlay { ProgressView() }
            }
        }
        .task(id: WebsiteMedia.currentURL(url)) {
            let resolved = WebsiteMedia.currentURL(url)
            if let exact = RemoteImageCache.shared.image(for: resolved, maximumPixelSize: 1_600) {
                loadedImage = exact
                loadedURL = resolved
                failed = false
                return
            }
            if loadedURL != resolved {
                let warm = RemoteImageCache.shared.anyCachedImage(for: resolved, preferredPixelSize: 1_600)
                loadedImage = warm
                loadedURL = warm != nil ? resolved : nil
            }
            failed = false
            do {
                let decoded = try await RemoteImageCache.shared.loadImage(from: resolved, maximumPixelSize: 1_600)
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    loadedImage = decoded
                    loadedURL = resolved
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                if loadedImage == nil {
                    failed = true
                }
            }
        }
    }
}

private struct MarkdownDetailsCard: View {
    let summary: String
    let bodyText: String
    let baseURL: URL
    @State private var expanded = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                Haptics.selection()
                expanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .animation(
                            MotionTokens.shared.accordionAnimation(expanding: expanded, reduceMotion: reduceMotion),
                            value: expanded
                        )
                        .frame(width: 16)
                    Text(summary)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !bodyText.isEmpty {
                MotionAccordionContent(isExpanded: expanded) {
                    VStack(alignment: .leading, spacing: 0) {
                        Rectangle()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.07))
                            .frame(height: 0.5)
                            .padding(.horizontal, 14)

                        MarkdownBlocks(bodyText, baseURL: baseURL)
                            .padding(.horizontal, 14)
                            .padding(.top, 12)
                            .padding(.bottom, 14)
                    }
                }
            }
        }
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.032),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08),
                    lineWidth: 0.75
                )
        }
    }
}

private struct MarkdownMathCard: View {
    let formula: String
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme

    private var highlightedFormula: AttributedString {
        CodeSyntaxHighlighter.highlight(formula, language: .latex, scheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("LaTeX")
                    .font(.caption2.weight(.medium).monospaced())
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    copyFormula()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(copied ? "已复制" : "复制")
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(copied ? Color.adaptiveAccent(colorScheme) : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
                .textSelection(.disabled)
                .accessibilityLabel(copied ? "已复制公式" : "复制 LaTeX 公式")
            }
            .padding(.horizontal, 13)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(highlightedFormula)
                    .font(.system(size: 14, weight: .regular, design: .monospaced))
                    .lineSpacing(5)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 14)
            }
        }
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.032),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.075),
                    lineWidth: 0.75
                )
        }
        .onDisappear { resetTask?.cancel() }
    }

    private func copyFormula() {
        #if canImport(UIKit)
        UIPasteboard.general.string = formula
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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    if info.isAutoDetected {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                    Text(info.displayLabel)
                        .font(.caption.weight(.medium).monospaced())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    copyCode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copied ? "已复制" : "复制")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(copied ? Color.adaptiveAccent(colorScheme) : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .textSelection(.disabled)
                .accessibilityLabel(copied ? "已复制代码" : "复制代码")
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8)

            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.065))
                .frame(height: 0.5)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(highlightedSource)
                    .font(.system(size: 13.5, weight: .regular, design: .monospaced))
                    .lineSpacing(4.5)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
            }
            .accessibilityLabel("\(info.displayLabel) 代码")
        }
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.038),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08),
                    lineWidth: 0.75
                )
        }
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
    @Environment(\.colorScheme) private var colorScheme

    private enum ColumnAlignment {
        case leading, center, trailing

        var frameAlignment: Alignment {
            switch self {
            case .leading: return .leading
            case .center: return .center
            case .trailing: return .trailing
            }
        }

        var textAlignment: TextAlignment {
            switch self {
            case .leading: return .leading
            case .center: return .center
            case .trailing: return .trailing
            }
        }
    }

    private var parsed: (alignments: [ColumnAlignment], rows: [[String]]) {
        let lines = source.components(separatedBy: "\n")
        var alignments: [ColumnAlignment] = []
        var rows: [[String]] = []
        for (index, line) in lines.enumerated() {
            var cells = line.components(separatedBy: "|")
            if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
            if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
            let trimmedCells = cells.map { $0.trimmingCharacters(in: .whitespaces) }
            if index == 1 {
                alignments = trimmedCells.map { cell in
                    let left = cell.hasPrefix(":")
                    let right = cell.hasSuffix(":")
                    if left && right { return .center }
                    if right { return .trailing }
                    return .leading
                }
                continue
            }
            rows.append(trimmedCells)
        }
        return (alignments, rows)
    }

    private func cellAlignment(at col: Int, alignments: [ColumnAlignment]) -> ColumnAlignment {
        col < alignments.count ? alignments[col] : .leading
    }

    private func parsedCell(_ cell: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: cell, options: options, baseURL: baseURL))
            ?? AttributedString(cell)
    }

    private func cellView(
        _ cell: String,
        isHeader: Bool,
        align: ColumnAlignment,
        headerBg: Color
    ) -> some View {
        let textColor: Color = isHeader
            ? .primary
            : Color.primary.opacity(colorScheme == .dark ? 0.88 : 0.86)
        let font: Font = isHeader ? .subheadline.weight(.semibold) : .callout
        return Text(parsedCell(cell))
            .font(font)
            .foregroundStyle(textColor)
            .multilineTextAlignment(align.textAlignment)
            .lineSpacing(3)
            .padding(.horizontal, 13)
            .padding(.vertical, isHeader ? 10 : 9)
            .frame(minWidth: 96, maxWidth: 280, alignment: align.frameAlignment)
            .background(isHeader ? headerBg : Color.clear)
    }

    var body: some View {
        let table = parsed
        let headerBg = Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045)
        let border = Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08)

        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIndex, cell in
                            let align = cellAlignment(at: colIndex, alignments: table.alignments)
                            cellView(cell, isHeader: rowIndex == 0, align: align, headerBg: headerBg)
                        }
                    }

                    if rowIndex < table.rows.count - 1 {
                        Rectangle()
                            .fill(border)
                            .frame(height: rowIndex == 0 ? 1 : 0.5)
                            .gridCellUnsizedAxes(.horizontal)
                    }
                }
            }
        }
        .background(
            Color.appSurface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(border, lineWidth: 0.75)
        }
    }
}
