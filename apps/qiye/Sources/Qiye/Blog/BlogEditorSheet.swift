import SwiftUI
import PhotosUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Curated Markdown Article Templates

struct BlogMarkdownTemplate: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    let category: String
    let summaryPlaceholder: String
    let body: String

    static let presets: [BlogMarkdownTemplate] = [
        BlogMarkdownTemplate(
            id: "tech-ops",
            name: "技术部署",
            symbol: "terminal",
            category: "Linux",
            summaryPlaceholder: "记录服务部署、反向代理与验证步骤，便于后续复现。",
            body: """
            ## 1. 环境与目标

            简要说明运行环境（例如 Ubuntu 24.04）与本文希望达成的目标。

            ```bash
            uname -a
            sudo ss -lntp
            ```

            ## 2. 核心配置步骤

            按顺序列出关键配置与注意事项：

            ```nginx
            server {
                listen 443 ssl http2;
                server_name example.com;

                location / {
                    proxy_pass http://127.0.0.1:8080;
                    proxy_set_header Host $host;
                }
            }
            ```

            ## 3. 验证与排障记录

            > 提示：记录容易踩坑的边界条件或自动续期检查命令。

            - 检查服务状态与日志输出
            - 验证重启后自启动是否生效
            """
        ),
        BlogMarkdownTemplate(
            id: "math-computing",
            name: "数学与计算",
            symbol: "function",
            category: "Math",
            summaryPlaceholder: "整理问题建模、离散格式推导与数值实验收敛结果。",
            body: """
            ## 1. 问题描述与记号

            设区域 $\\Omega \\subset \\mathbb{R}^2$ 具有光滑边界 $\\partial\\Omega$，考虑边值问题：

            $$
            -\\Delta u + c u = f \\quad \\text{in } \\Omega, \\qquad u = 0 \\quad \\text{on } \\partial\\Omega.
            $$

            ## 2. 弱形式与离散格式

            取测试函数 $v \\in H_0^1(\\Omega)$，积分分部后得到双线性形式 $a(u, v) = (f, v)$。

            ## 3. 数值实验与实现

            ```python
            import numpy as np

            h_list = np.array([1/8, 1/16, 1/32, 1/64])
            errors = 0.42 * h_list ** 2
            orders = np.log(errors[:-1] / errors[1:]) / np.log(2.0)
            print("Convergence orders:", np.round(orders, 3))
            ```

            | 网格尺度 $h$ | $L^2$ 误差 | 收敛阶 |
            | --- | --- | --- |
            | 1/16 | 1.64e-3 | — |
            | 1/32 | 4.11e-4 | 2.00 |
            | 1/64 | 1.03e-4 | 2.00 |
            """
        ),
        BlogMarkdownTemplate(
            id: "project-log",
            name: "项目复盘",
            symbol: "hammer",
            category: "Projects",
            summaryPlaceholder: "梳理项目背景、核心架构取舍与关键实现片段。",
            body: """
            ## 背景与动机

            为什么要做这个项目，解决了日常工作流中的哪个具体问题。

            ## 核心设计与取舍

            - **轻量优先**：减少不必要的外部依赖
            - **可复现性**：配置与数据格式保持清晰透明

            ```swift
            struct PipelineConfig: Codable {
                let name: String
                let maxConcurrency: Int
            }
            ```

            ## 后续迭代计划

            - [x] 完成核心链路原型与基础验证
            - [ ] 补充边界异常测试与文档说明
            """
        ),
        BlogMarkdownTemplate(
            id: "essay-note",
            name: "随笔札记",
            symbol: "quote.opening",
            category: "Notes",
            summaryPlaceholder: "记录一段阅读摘录、日常观察或阶段性思考。",
            body: """
            > 在公式、代码与日常记录之间，把模糊的想法整理成可以回看的线索。

            ## 记录脉络

            写下触发这次思考的具体场景、问题或观察细节。

            ## 小结与延伸

            总结核心收获，或附上后续值得继续深挖的参考链接。
            """
        ),
        BlogMarkdownTemplate(
            id: "blank",
            name: "空白文档",
            symbol: "doc.plaintext",
            category: "Notes",
            summaryPlaceholder: "文章简短摘要…",
            body: ""
        )
    ]
}

// MARK: - Cursor-Aware Syntax-Tinted Markdown TextView

#if canImport(UIKit)
@MainActor
final class MarkdownEditorController {
    weak var textView: UITextView?

    func wrapSelection(prefix: String, suffix: String, placeholder: String) {
        guard let tv = textView else { return }
        let range = tv.selectedRange
        let ns = tv.text as NSString
        let selected = range.length > 0 ? ns.substring(with: range) : ""
        let inner = selected.isEmpty ? placeholder : selected
        let replacement = prefix + inner + suffix
        replace(in: tv, range: range, with: replacement, selectOffset: prefix.utf16.count, selectLength: inner.utf16.count)
    }

    func insertLinePrefix(_ prefix: String) {
        guard let tv = textView else { return }
        let range = tv.selectedRange
        let ns = tv.text as NSString
        let lineRange = ns.lineRange(for: NSRange(location: range.location, length: 0))
        let existingLine = ns.substring(with: lineRange)
        if existingLine.hasPrefix(prefix) {
            replace(in: tv, range: NSRange(location: lineRange.location, length: prefix.utf16.count),
                    with: "", selectOffset: max(0, range.location - prefix.utf16.count - lineRange.location), selectLength: 0, baseLocation: lineRange.location)
        } else {
            replace(in: tv, range: NSRange(location: lineRange.location, length: 0),
                    with: prefix, selectOffset: range.location - lineRange.location + prefix.utf16.count, selectLength: 0, baseLocation: lineRange.location)
        }
    }

    func insertBlock(_ snippet: String, cursorOffsetFromStart: Int? = nil) {
        guard let tv = textView else { return }
        let range = tv.selectedRange
        let ns = tv.text as NSString
        let needsLeadingNewline = range.location > 0 && ns.substring(with: NSRange(location: range.location - 1, length: 1)) != "\n"
        let prefix = needsLeadingNewline ? "\n\n" : ""
        let full = prefix + snippet + "\n"
        let caret = prefix.utf16.count + (cursorOffsetFromStart ?? snippet.utf16.count)
        replace(in: tv, range: range, with: full, selectOffset: caret, selectLength: 0)
    }

    func dismissKeyboard() {
        textView?.resignFirstResponder()
    }

    private func replace(in tv: UITextView, range: NSRange, with replacement: String,
                         selectOffset: Int, selectLength: Int, baseLocation: Int? = nil) {
        guard let start = tv.position(from: tv.beginningOfDocument, offset: range.location),
              let end = tv.position(from: start, offset: range.length),
              let textRange = tv.textRange(from: start, to: end) else { return }
        tv.replace(textRange, withText: replacement)
        let origin = baseLocation ?? range.location
        tv.selectedRange = NSRange(location: origin + selectOffset, length: selectLength)
        Haptics.selection()
    }
}

private struct HighlightedMarkdownEditor: UIViewRepresentable {
    @Binding var text: String
    let controller: MarkdownEditorController
    let colorScheme: ColorScheme
    let onInsertImage: () -> Void
    let onInsertCodeFence: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = .clear
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.autocapitalizationType = .sentences
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.textContainerInset = UIEdgeInsets(top: 14, left: 10, bottom: 28, right: 10)
        tv.font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        tv.inputAccessoryView = context.coordinator.makeAccessoryToolbar()
        controller.textView = tv
        context.coordinator.applyHighlighting(to: tv, text: text, scheme: colorScheme)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        controller.textView = tv
        // Never overwrite text or styling during active Chinese Pinyin / IME composition!
        guard tv.markedTextRange == nil else { return }
        if tv.text != text {
            let savedSelection = tv.selectedRange
            tv.text = text
            context.coordinator.applyHighlighting(to: tv, text: text, scheme: colorScheme)
            let clamped = min(savedSelection.location, (text as NSString).length)
            tv.selectedRange = NSRange(location: clamped, length: 0)
        } else if context.coordinator.lastScheme != colorScheme {
            context.coordinator.applyHighlighting(to: tv, text: text, scheme: colorScheme)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: HighlightedMarkdownEditor
        var lastScheme: ColorScheme?
        private var isUpdatingAttributes = false

        init(parent: HighlightedMarkdownEditor) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isUpdatingAttributes else { return }
            parent.text = textView.text ?? ""
            guard textView.markedTextRange == nil else { return }
            applyHighlighting(to: textView, text: parent.text, scheme: parent.colorScheme)
        }

        func applyHighlighting(to textView: UITextView, text: String, scheme: ColorScheme) {
            guard textView.markedTextRange == nil else { return }
            let ns = text as NSString
            guard ns.length <= 80_000 else { return }
            isUpdatingAttributes = true
            defer { isUpdatingAttributes = false }
            lastScheme = scheme

            let selected = textView.selectedRange
            let baseFont = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            let boldFont = UIFont.monospacedSystemFont(ofSize: 15.5, weight: .bold)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 5

            let isDark = scheme == .dark
            let plainColor = isDark ? UIColor(white: 0.92, alpha: 1) : UIColor(white: 0.12, alpha: 1)
            let headingColor = isDark ? UIColor(red: 0.45, green: 0.86, blue: 0.74, alpha: 1) : UIColor(red: 0.13, green: 0.46, blue: 0.37, alpha: 1)
            let codeColor = isDark ? UIColor(red: 0.95, green: 0.66, blue: 0.46, alpha: 1) : UIColor(red: 0.70, green: 0.28, blue: 0.10, alpha: 1)
            let quoteColor = isDark ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.42, alpha: 1)
            let linkColor = isDark ? UIColor(red: 0.52, green: 0.78, blue: 1.0, alpha: 1) : UIColor(red: 0.12, green: 0.38, blue: 0.72, alpha: 1)
            let mathColor = isDark ? UIColor(red: 0.82, green: 0.68, blue: 0.98, alpha: 1) : UIColor(red: 0.45, green: 0.22, blue: 0.68, alpha: 1)

            let attr = NSMutableAttributedString(string: text, attributes: [
                .font: baseFont,
                .foregroundColor: plainColor,
                .paragraphStyle: paragraph
            ])
            let full = NSRange(location: 0, length: ns.length)

            func style(_ pattern: String, options: NSRegularExpression.Options = [], color: UIColor, font: UIFont? = nil) {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
                for m in regex.matches(in: text, range: full) {
                    attr.addAttribute(.foregroundColor, value: color, range: m.range)
                    if let font { attr.addAttribute(.font, value: font, range: m.range) }
                }
            }

            style(#"^#{1,6}\s+.*$"#, options: [.anchorsMatchLines], color: headingColor, font: boldFont)
            style(#"^>\s+.*$"#, options: [.anchorsMatchLines], color: quoteColor)
            style(#"\*\*[^*\n]+\*\*"#, color: plainColor, font: boldFont)
            style(#"`[^`\n]+`"#, color: codeColor)
            style(#"```[\s\S]*?```"#, color: codeColor)
            style(#"(?<!\\)\$[^$\n]+\$|\$\$[\s\S]*?\$\$"#, color: mathColor)
            style(#"!?\[[^\]]*\]\([^)]+\)"#, color: linkColor)

            textView.attributedText = attr
            if selected.location + selected.length <= ns.length {
                textView.selectedRange = selected
            }
        }

        @MainActor
        func makeAccessoryToolbar() -> UIView {
            let host = UIHostingController(rootView: MarkdownKeyboardBar(
                controller: parent.controller,
                onInsertImage: { [weak self] in self?.parent.onInsertImage() },
                onInsertCodeFence: { [weak self] lang in self?.parent.onInsertCodeFence(lang) }
            ))
            host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 46)
            host.view.backgroundColor = .clear
            host.view.autoresizingMask = [.flexibleWidth]
            return host.view
        }
    }
}

private struct MarkdownKeyboardBar: View {
    let controller: MarkdownEditorController
    let onInsertImage: () -> Void
    let onInsertCodeFence: (String) -> Void

    private let codeLanguages = ["bash", "python", "swift", "latex", "nginx", "yaml", "json", "matlab", "sql", "typescript"]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    barButton("H2", label: "二级标题") { controller.insertLinePrefix("## ") }
                    barButton("H3", label: "三级标题") { controller.insertLinePrefix("### ") }
                    barIcon("bold", label: "粗体") { controller.wrapSelection(prefix: "**", suffix: "**", placeholder: "重点文字") }
                    barIcon("italic", label: "斜体") { controller.wrapSelection(prefix: "*", suffix: "*", placeholder: "强调") }
                    barIcon("chevron.left.forwardslash.chevron.right", label: "行内代码") {
                        controller.wrapSelection(prefix: "`", suffix: "`", placeholder: "code")
                    }

                    Menu {
                        ForEach(codeLanguages, id: \.self) { lang in
                            Button(lang) { onInsertCodeFence(lang) }
                        }
                        Button("无语言标签") { onInsertCodeFence("") }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "curlybraces")
                            Text("代码块")
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(.thinMaterial, in: Capsule())
                    }
                    .foregroundStyle(.primary)

                    barButton("$$", label: "数学公式") {
                        controller.insertBlock("$$\n\\nabla \\cdot u = 0\n$$", cursorOffsetFromStart: 3)
                    }
                    barIcon("text.quote", label: "引用") { controller.insertLinePrefix("> ") }
                    barIcon("list.bullet", label: "无序列表") { controller.insertLinePrefix("- ") }
                    barIcon("checklist", label: "待办列表") { controller.insertLinePrefix("- [ ] ") }
                    barIcon("link", label: "插入链接") {
                        controller.wrapSelection(prefix: "[", suffix: "](https://)", placeholder: "链接标题")
                    }
                    barIcon("photo", label: "插入图片", action: onInsertImage)
                    barIcon("tablecells", label: "插入表格") {
                        controller.insertBlock("| 列 1 | 列 2 | 列 3 |\n| --- | --- | --- |\n| 内容 | 内容 | 内容 |")
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
            }

            Divider().frame(height: 22)

            Button {
                controller.dismissKeyboard()
            } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 42, height: 42)
            }
            .accessibilityLabel("收起键盘")
        }
        .frame(height: 46)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func barButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold).monospaced())
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func barIcon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
#endif

// MARK: - Full Markdown Article Studio Sheet

@MainActor
struct BlogEditorSheet: View {
    let post: BlogPost?
    let library: ContentLibraryStore
    let existingCategories: [String]
    let defaultAuthor: String
    let onSaved: (BlogPost, ContentStatusFilter) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum EditorTab: String, CaseIterable, Identifiable {
        case write = "编写"
        case preview = "预览"
        case raw = "Frontmatter"
        var id: String { rawValue }
    }

    @State private var mode: EditorTab = .write
    @State private var title: String
    @State private var slug: String
    @State private var description: String
    @State private var category: String
    @State private var author: String
    @State private var date: Date
    @State private var coverSource: String
    @State private var coverAlt: String
    @State private var bodyText: String
    @State private var publishState: ContentStatusFilter
    @State private var selectedTemplateID: String?
    @State private var showsMetadataInspector: Bool
    @State private var pendingTemplate: BlogMarkdownTemplate?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var inlineImagePickerItem: PhotosPickerItem?
    @State private var showsSitePhotoCoverPicker = false
    @State private var showsDiscardConfirm = false
    @State private var busy = false
    @State private var error: String?
    @State private var editorController = MarkdownEditorController()

    private let initialSnapshot: String

    init(
        post: BlogPost?,
        library: ContentLibraryStore,
        existingCategories: [String] = [],
        defaultAuthor: String = "skqfly",
        onSaved: @escaping (BlogPost, ContentStatusFilter) -> Void = { _, _ in }
    ) {
        self.post = post
        self.library = library
        self.existingCategories = existingCategories
        self.defaultAuthor = defaultAuthor
        self.onSaved = onSaved

        let existingState = post.map { library.stateOfBlog($0.path) } ?? .unpublished
        let initTitle = post?.title ?? ""
        let initSlug = post?.slug ?? ""
        let initDesc = post?.description ?? ""
        let initCat = post?.category ?? "Notes"
        let initAuthor = post?.author ?? (defaultAuthor.isEmpty ? "skqfly" : defaultAuthor)
        let initDate = (post?.date == .distantPast ? nil : post?.date) ?? .now
        let initCover = post?.rawImageSource ?? BlogPost.defaultImageSource
        let initAlt = post?.imageAlt ?? ""
        let initBody = post?.body ?? ""
        let initState: ContentStatusFilter = existingState == .deleted ? .unpublished : existingState

        _title = State(initialValue: initTitle)
        _slug = State(initialValue: initSlug)
        _description = State(initialValue: initDesc)
        _category = State(initialValue: initCat)
        _author = State(initialValue: initAuthor)
        _date = State(initialValue: initDate)
        _coverSource = State(initialValue: initCover)
        _coverAlt = State(initialValue: initAlt)
        _bodyText = State(initialValue: initBody)
        _publishState = State(initialValue: initState)
        _showsMetadataInspector = State(initialValue: post == nil)

        initialSnapshot = "\(initTitle)|\(initSlug)|\(initDesc)|\(initCat)|\(initCover)|\(initBody)|\(initState.rawValue)"
    }

    private var currentSnapshot: String {
        "\(title)|\(slug)|\(description)|\(category)|\(coverSource)|\(bodyText)|\(publishState.rawValue)"
    }

    private var isDirty: Bool { currentSnapshot != initialSnapshot }
    private var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy }

    private var suggestedCategories: [String] {
        let base = ["Notes", "Linux", "Game", "Math", "Projects", "Tools"]
        return Array(Set(base + existingCategories)).sorted()
    }

    private var previewPost: BlogPost {
        let resolvedPath = post?.path ?? BlogPost.makePath(slug: slug.isEmpty ? title : slug, fallbackDate: date)
        let meta: [String: String] = [
            "title": title.isEmpty ? "未命名文章" : title,
            "pubDate": ContentDate.string(date),
            "description": description,
            "author": author.isEmpty ? "skqfly" : author,
            "category": category.isEmpty ? "Notes" : category,
            "image.url": coverSource.isEmpty ? BlogPost.defaultImageSource : coverSource,
            "image.alt": coverAlt
        ]
        return BlogPost(
            title: title.isEmpty ? "未命名文章" : title,
            date: date,
            description: description,
            path: resolvedPath,
            body: bodyText,
            metadata: meta
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topModeAndTemplateStrip

                Divider()

                switch mode {
                case .write:
                    writeWorkspace
                case .preview:
                    livePreviewWorkspace
                case .raw:
                    rawFrontmatterWorkspace
                }
            }
            .appPageBackground()
            .appNavigationTitle(post == nil ? "新建文章" : "编辑文章")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if isDirty { showsDiscardConfirm = true } else { dismiss() }
                    } label: {
                        ToolbarActionIcon("取消", systemImage: "xmark")
                    }
                    .disabled(busy)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: saveArticle) {
                        ToolbarActionIcon(
                            publishState == .published ? "上架保存" : "保存草稿",
                            systemImage: publishState == .published ? "paperplane" : "checkmark"
                        )
                    }
                    .toolbarConfirmationStyle()
                    .disabled(!canSave)
                    .accessibilityIdentifier("blog-editor-save")
                }
            }
            .interactiveDismissDisabled(isDirty || busy)
            .confirmationDialog("放弃未保存的文章修改？", isPresented: $showsDiscardConfirm, titleVisibility: .visible) {
                Button("放弃修改", role: .destructive) { dismiss() }
            }
            .confirmationDialog(
                "套用「\(pendingTemplate?.name ?? "")」模板",
                isPresented: Binding(get: { pendingTemplate != nil }, set: { if !$0 { pendingTemplate = nil } }),
                titleVisibility: .visible
            ) {
                if let template = pendingTemplate {
                    Button("追加到当前正文末尾") {
                        applyTemplate(template, replaceBody: false)
                        pendingTemplate = nil
                    }
                    Button("替换当前正文", role: .destructive) {
                        applyTemplate(template, replaceBody: true)
                        pendingTemplate = nil
                    }
                }
                Button("取消", role: .cancel) { pendingTemplate = nil }
            }
            .photosPicker(isPresented: $showsInlinePhotoSheet, selection: $inlineImagePickerItem, matching: .images)
            .sheet(isPresented: $showsSitePhotoCoverPicker) {
                SitePhotoPicker(photos: library.photos(in: .published), limit: 1) { chosen in
                    if let first = chosen.first {
                        coverSource = first.src
                        if let alt = first.alt, !alt.isEmpty { coverAlt = alt }
                    }
                }
            }
            .onChange(of: coverPickerItem) { _, item in
                guard let item else { return }
                Task { await importCoverPhoto(item) }
            }
            .onChange(of: inlineImagePickerItem) { _, item in
                guard let item else { return }
                Task { await importInlinePhoto(item) }
            }
        }
    }

    // MARK: - Top Mode & Starter Template Strip

    private var topModeAndTemplateStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Picker("编辑模式", selection: $mode) {
                    ForEach(EditorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                PhotosPicker(selection: $inlineImagePickerItem, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        .frame(width: 34, height: 32)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .accessibilityLabel("向正文插入图片")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Text("模板")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)

                    ForEach(BlogMarkdownTemplate.presets) { template in
                        let active = selectedTemplateID == template.id
                        Button {
                            selectTemplate(template)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: template.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(template.name)
                                    .font(.caption.weight(.medium))
                            }
                            .foregroundStyle(active ? Color.white : Color.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                active ? Color.appAccent : Color.primary.opacity(0.06),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }

    // MARK: - Write Workspace

    @State private var showsInlinePhotoSheet = false

    private var writeWorkspace: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("文章标题", text: $title)
                    .font(.title3.weight(.bold))
                    .accessibilityIdentifier("blog-editor-title")

                TextField("简短摘要（显示在博客列表卡片）", text: $description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        showsMetadataInspector.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(publishState == .published ? Color(red: 0.18, green: 0.72, blue: 0.48) : Color.orange)
                            .frame(width: 6.5, height: 6.5)
                        Text(publishState == .published ? "上架发表" : "未发表草稿")
                            .fontWeight(.semibold)
                        Text("·")
                        Text(category.isEmpty ? "Notes" : category)
                            .foregroundStyle(Color.adaptiveAccent(colorScheme))
                        Text("·")
                        Text("\(post?.slug ?? BlogPost.sanitizeSlug(slug.isEmpty ? title : slug, fallbackDate: date)).md")
                            .lineLimit(1)
                        Spacer()
                        Text(showsMetadataInspector ? "收起属性" : "属性与封面")
                        Image(systemName: showsMetadataInspector ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                if showsMetadataInspector {
                    metadataInspectorPanel
                }

                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.appSurface.opacity(0.65))

            Divider()

            ZStack(alignment: .topLeading) {
                if bodyText.isEmpty {
                    Text("使用 Markdown 开始写作，点上方可一键套用模板，键盘上方工具栏支持插入代码块、LaTeX 公式与表格…")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 16)
                        .padding(.top, 15)
                        .allowsHitTesting(false)
                }

                HighlightedMarkdownEditor(
                    text: $bodyText,
                    controller: editorController,
                    colorScheme: colorScheme,
                    onInsertImage: { showsInlinePhotoSheet = true },
                    onInsertCodeFence: { lang in
                        let header = "```\(lang)\n"
                        editorController.insertBlock("\(header)\n```", cursorOffsetFromStart: header.utf16.count)
                    }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var metadataInspectorPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("状态")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                stateChip("上架发表", value: .published)
                stateChip("未发表草稿", value: .unpublished)
                Spacer()
                DatePicker("", selection: $date, displayedComponents: .date)
                    .labelsHidden()
                    .controlSize(.small)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("分类")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    ForEach(suggestedCategories, id: \.self) { item in
                        let active = category == item
                        Button(item) {
                            Haptics.selection()
                            category = item
                        }
                        .font(.caption.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? .white : .primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(active ? Color.appAccent : Color.primary.opacity(0.06), in: Capsule())
                        .buttonStyle(.plain)
                    }
                    TextField("自定义分类", text: $category)
                        .font(.caption)
                        .frame(width: 88)
                        .textFieldStyle(.roundedBorder)
                }
            }

            if post == nil {
                HStack(spacing: 8) {
                    Text("路径标识")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    TextField("英文 slug（留空自动生成）", text: $slug)
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            HStack(spacing: 8) {
                Text("封面")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    Label("相册选图", systemImage: "photo")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    showsSitePhotoCoverPicker = true
                } label: {
                    Label("照片墙", systemImage: "square.grid.2x2")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)

                if coverSource != BlogPost.defaultImageSource && !coverSource.isEmpty {
                    Button("恢复默认") {
                        coverSource = BlogPost.defaultImageSource
                        coverAlt = BlogPost.defaultImageAlt
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(12)
        .collectionSurface(radius: 14)
    }

    private func stateChip(_ label: String, value: ContentStatusFilter) -> some View {
        let selected = publishState == value
        return Button {
            Haptics.selection()
            publishState = value
        } label: {
            Text(label)
                .font(.caption.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(selected ? Color.appAccent : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Live Preview & Raw Frontmatter Workspaces

    private var livePreviewWorkspace: some View {
        let preview = previewPost
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let cat = preview.category, !cat.isEmpty {
                            Text(cat)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.appAccent.opacity(colorScheme == .dark ? 0.22 : 0.10), in: Capsule())
                        }
                        Text(preview.date, format: .dateTime.year().month().day())
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text("· 约 \(preview.estimatedReadingMinutes) 分钟")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text(preview.title).appContentTitle()

                    if !preview.description.isEmpty {
                        Text(preview.description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                    }
                }

                if preview.hasCustomCover, let url = preview.imageURL {
                    Group {
                        if url.isFileURL {
                            LocalPhotoImage(url: url, maximumPixelSize: 1_600)
                        } else if let local = offlineWebsite?.imageURL(for: url) {
                            LocalPhotoImage(url: local, maximumPixelSize: 1_600)
                        } else {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { Color.secondary.opacity(0.08) }
                            }
                        }
                    }
                    .frame(height: 200)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                Divider()

                if preview.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("暂无正文内容")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    MarkdownBlocks(preview.body, baseURL: preview.websiteURL)
                        .lineSpacing(6)
                }
            }
            .padding(16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var rawFrontmatterWorkspace: some View {
        let rawMarkdown = previewPost.serializedMarkdown()
        let highlighted = CodeSyntaxHighlighter.highlight(rawMarkdown, language: .yaml, scheme: colorScheme)
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(previewPost.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(rawMarkdown.count) 字符")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Text(highlighted)
                    .font(.system(.footnote, design: .monospaced))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .collectionSurface(radius: 16)
            }
            .padding(16)
        }
    }

    // MARK: - Actions

    private func selectTemplate(_ template: BlogMarkdownTemplate) {
        Haptics.selection()
        let trimmedBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchesExistingPreset = BlogMarkdownTemplate.presets.contains {
            $0.body.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedBody
        }
        if trimmedBody.isEmpty || matchesExistingPreset {
            applyTemplate(template, replaceBody: true)
        } else if !template.body.isEmpty {
            pendingTemplate = template
        } else {
            selectedTemplateID = template.id
        }
    }

    private func applyTemplate(_ template: BlogMarkdownTemplate, replaceBody: Bool) {
        selectedTemplateID = template.id
        category = template.category
        if description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            description = template.summaryPlaceholder
        }
        if replaceBody {
            bodyText = template.body
        } else if !template.body.isEmpty {
            bodyText = bodyText.trimmingCharacters(in: .newlines) + "\n\n" + template.body
        }
    }

    private func importCoverPhoto(_ item: PhotosPickerItem) async {
        busy = true
        defer { busy = false; coverPickerItem = nil }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let draft = TalkImageConverter.convert(raw) else {
                error = "无法读取所选封面图片。"
                return
            }
            let localURL = try library.storeBlogAttachment(jpeg: draft.jpeg)
            coverSource = localURL.absoluteString
            if coverAlt.isEmpty || coverAlt == BlogPost.defaultImageAlt {
                coverAlt = title.isEmpty ? "文章封面" : title
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func importInlinePhoto(_ item: PhotosPickerItem) async {
        busy = true
        defer { busy = false; inlineImagePickerItem = nil }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let draft = TalkImageConverter.convert(raw) else {
                error = "无法读取所选配图。"
                return
            }
            let localURL = try library.storeBlogAttachment(jpeg: draft.jpeg)
            let markdownSnippet = "![文章配图](\(localURL.absoluteString))"
            if mode == .write {
                editorController.insertBlock(markdownSnippet)
                if !bodyText.contains(localURL.absoluteString) {
                    bodyText = bodyText.isEmpty ? markdownSnippet : (bodyText + "\n\n" + markdownSnippet)
                }
            } else {
                bodyText = bodyText.isEmpty ? markdownSnippet : (bodyText + "\n\n" + markdownSnippet)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveArticle() {
        Haptics.medium()
        do {
            let saved = try library.saveBlog(
                title: title,
                slug: slug,
                date: date,
                category: category,
                author: author,
                description: description,
                body: bodyText,
                coverSource: coverSource,
                coverAlt: coverAlt,
                editing: post,
                targetState: publishState
            )
            onSaved(saved, publishState)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
