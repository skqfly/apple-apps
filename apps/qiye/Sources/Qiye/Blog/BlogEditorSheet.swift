import SwiftUI
import PhotosUI
import Observation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Curated Markdown Article Templates

struct BlogMarkdownTemplate: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
    let category: String
    let defaultTags: [String]
    let summaryPlaceholder: String
    let body: String

    static let presets: [BlogMarkdownTemplate] = [
        BlogMarkdownTemplate(
            id: "tech-ops",
            name: "技术部署",
            symbol: "terminal",
            category: "Linux",
            defaultTags: ["Linux", "运维"],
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

            > [!TIP]
            > 记录容易踩坑的边界条件或自动续期检查命令，后续回看一目了然。

            - [ ] 检查服务状态与日志输出
            - [ ] 验证重启后自启动是否生效
            """
        ),
        BlogMarkdownTemplate(
            id: "math-computing",
            name: "数学与计算",
            symbol: "function",
            category: "Math",
            defaultTags: ["计算数学", "数值实验"],
            summaryPlaceholder: "整理问题建模、离散格式推导与数值实验收敛结果。",
            body: """
            ## 1. 问题描述与记号

            设区域 $\\Omega \\subset \\mathbb{R}^2$ 具有光滑边界 $\\partial\\Omega$，考虑边值问题：

            $$
            -\\Delta u + c u = f \\quad \\text{in } \\Omega, \\qquad u = 0 \\quad \\text{on } \\partial\\Omega.
            $$

            ## 2. 弱形式与离散格式

            取测试函数 $v \\in H_0^1(\\Omega)$，积分分部后得到双线性形式 $a(u, v) = (f, v)$。

            > [!NOTE]
            > 网格满足形状正则性假设时，$P_1$ 有限元在 $L^2$ 范数下具有二阶收敛。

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
            defaultTags: ["项目", "架构"],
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
            defaultTags: ["随笔"],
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
            defaultTags: [],
            summaryPlaceholder: "",
            body: ""
        )
    ]
}

// MARK: - Crash-Safe Local Draft Recovery

private struct BlogDraftRecoverySnapshot: Codable, Equatable, Sendable {
    var title: String
    var slug: String
    var description: String
    var category: String
    var tags: [String]
    var coverSource: String
    var coverAlt: String
    var body: String
    var savedAt: Date
}

private enum BlogDraftRecoveryStore {
    private static var directory: URL {
        let base = URL.applicationSupportDirectory.appendingPathComponent("BlogRecoveryDrafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static func fileURL(for slot: String) -> URL {
        let safe = slot.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? String($0) : "_" }.joined()
        return directory.appendingPathComponent("draft_\(safe.isEmpty ? "new_article" : safe).json")
    }

    static func slotKey(for post: BlogPost?) -> String {
        guard let post else { return "new_article" }
        return "edit_\(post.slug)"
    }

    static func load(for slot: String) -> BlogDraftRecoverySnapshot? {
        let url = fileURL(for: slot)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BlogDraftRecoverySnapshot.self, from: data)
    }

    static func save(_ snapshot: BlogDraftRecoverySnapshot, for slot: String) {
        let url = fileURL(for: slot)
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    static func remove(for slot: String) {
        let url = fileURL(for: slot)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

// MARK: - Apple Notes-Grade Cursor-Aware Markdown Controller & TextView

#if canImport(UIKit)
@Observable @MainActor
final class MarkdownEditorController {
    @ObservationIgnored weak var textView: UITextView?
    @ObservationIgnored private var cachedFormatInputView: UIInputView?

    private(set) var isFormatPanelOpen = false
    private(set) var activeHeadingLevel = 0
    private(set) var selectionLength = 0
    private(set) var cursorLocation = 0

    static let listMarkerRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(\s*)(- \[[ xX]\] |[-*+] |(\d{1,6})\. |> )"#
    )

    func syncSelectionState() {
        guard let tv = textView else { return }
        let text = tv.text ?? ""
        let ns = text as NSString
        let sel = tv.selectedRange
        cursorLocation = min(sel.location, ns.length)
        selectionLength = min(sel.length, max(0, ns.length - cursorLocation))

        let lineRange = ns.lineRange(for: NSRange(location: cursorLocation, length: 0))
        let currentLine = ns.substring(with: lineRange)
        var hashes = 0
        for ch in currentLine {
            if ch == "#" && hashes < 6 { hashes += 1 } else { break }
        }
        if hashes > 0, currentLine.dropFirst(hashes).first == " " {
            activeHeadingLevel = hashes
        } else {
            activeHeadingLevel = 0
        }
    }

    func toggleFormatPanel(buildPanel: () -> UIInputView) {
        guard let tv = textView else { return }
        if tv.inputView != nil {
            tv.inputView = nil
            isFormatPanelOpen = false
        } else {
            let panel = cachedFormatInputView ?? buildPanel()
            cachedFormatInputView = panel
            tv.inputView = panel
            isFormatPanelOpen = true
            syncSelectionState()
        }
        Haptics.selection()
        if tv.isFirstResponder {
            tv.reloadInputViews()
        } else {
            tv.becomeFirstResponder()
        }
    }

    func closeFormatPanelIfNeeded() {
        guard let tv = textView, tv.inputView != nil else {
            isFormatPanelOpen = false
            return
        }
        tv.inputView = nil
        isFormatPanelOpen = false
        if tv.isFirstResponder {
            tv.reloadInputViews()
        }
    }

    func handleEndEditing() {
        if let tv = textView, tv.inputView != nil {
            tv.inputView = nil
        }
        isFormatPanelOpen = false
    }

    func currentSelectionSnapshot() -> (range: NSRange, text: String) {
        guard let tv = textView else { return (NSRange(location: 0, length: 0), "") }
        let ns = (tv.text ?? "") as NSString
        var sel = tv.selectedRange
        if sel.location > ns.length || sel.location + sel.length > ns.length {
            sel = NSRange(location: ns.length, length: 0)
        }
        return (sel, sel.length > 0 ? ns.substring(with: sel) : "")
    }

    func replaceIfUnchanged(range: NSRange, original: String, with replacement: String) {
        guard let tv = textView else { return }
        let ns = (tv.text ?? "") as NSString
        if range.location + range.length <= ns.length,
           ns.substring(with: range) == original {
            replace(in: tv, range: range, with: replacement, selectOffset: 0, selectLength: replacement.utf16.count)
        } else {
            insertTextAtCursor(replacement)
        }
    }

    func wrapSelection(prefix: String, suffix: String, placeholder: String) {
        guard let tv = textView else { return }
        let ns = (tv.text ?? "") as NSString
        var range = tv.selectedRange
        if range.location > ns.length || range.location + range.length > ns.length {
            range = NSRange(location: ns.length, length: 0)
        }
        let selected = range.length > 0 ? ns.substring(with: range) : ""
        let inner = selected.isEmpty ? placeholder : selected
        let replacement = prefix + inner + suffix
        if selected.isEmpty {
            replace(in: tv, range: range, with: replacement, selectOffset: prefix.utf16.count, selectLength: inner.utf16.count)
        } else {
            replace(in: tv, range: range, with: replacement, selectOffset: replacement.utf16.count, selectLength: 0)
        }
    }

    func applyHeadingPrefix(_ prefix: String) {
        transformSelectedLines { line, _ in
            let stripped = Self.stripHeading(line)
            if !prefix.isEmpty && line.hasPrefix(prefix) && !line.dropFirst(prefix.count).hasPrefix("#") {
                return stripped
            }
            return prefix + stripped
        }
        syncSelectionState()
    }

    func toggleListMarker(_ marker: String) {
        guard let tv = textView else { return }
        let text = tv.text ?? ""
        let ns = text as NSString
        let safeRange = clampRange(tv.selectedRange, length: ns.length)
        let blockRange = ns.lineRange(for: safeRange)
        let blockString = ns.substring(with: blockRange)
        let lines = blockString.components(separatedBy: "\n")
        let isNumbered = marker == "1. "
        let isChecklist = marker.hasPrefix("- [")

        var allMarked = true
        for line in lines where !line.isEmpty {
            let lineNS = line as NSString
            let match = Self.listMarkerRegex?.firstMatch(in: line, range: NSRange(location: 0, length: lineNS.length))
            let existing = match.map { lineNS.substring(with: $0.range(at: 2)) }
            let same: Bool
            if isNumbered {
                same = match != nil && match!.range(at: 3).location != NSNotFound
            } else if isChecklist {
                same = existing?.hasPrefix("- [") == true
            } else {
                same = existing == marker
            }
            if !same { allMarked = false; break }
        }

        transformSelectedLines { line, idx in
            if line.isEmpty && lines.count > 1 { return line }
            let lineNS = line as NSString
            if let match = Self.listMarkerRegex?.firstMatch(in: line, range: NSRange(location: 0, length: lineNS.length)) {
                let indent = lineNS.substring(with: match.range(at: 1))
                let content = lineNS.substring(from: match.range.length)
                if allMarked { return indent + content }
                let resolvedPrefix = isNumbered ? "\(idx + 1). " : marker
                return indent + resolvedPrefix + content
            } else {
                let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
                let content = String(line.dropFirst(indent.count))
                if allMarked { return indent + content }
                let resolvedPrefix = isNumbered ? "\(idx + 1). " : marker
                return indent + resolvedPrefix + content
            }
        }
    }

    func shiftIndent(increase: Bool) {
        transformSelectedLines { line, _ in
            if increase { return line.isEmpty ? line : "  " + line }
            if line.hasPrefix("  ") { return String(line.dropFirst(2)) }
            if line.hasPrefix(" ") || line.hasPrefix("\t") { return String(line.dropFirst(1)) }
            return line
        }
    }

    func insertTextAtCursor(_ text: String) {
        guard let tv = textView else { return }
        let ns = (tv.text ?? "") as NSString
        let range = clampRange(tv.selectedRange, length: ns.length)
        replace(in: tv, range: range, with: text, selectOffset: text.utf16.count, selectLength: 0)
    }

    func insertBlock(_ snippet: String, cursorOffsetFromStart: Int? = nil) {
        guard let tv = textView else { return }
        let ns = (tv.text ?? "") as NSString
        let range = clampRange(tv.selectedRange, length: ns.length)
        let needsLeadingNewline = range.location > 0 && ns.substring(with: NSRange(location: range.location - 1, length: 1)) != "\n"
        let prefix = needsLeadingNewline ? "\n\n" : ""
        let full = prefix + snippet + "\n"
        let caret = prefix.utf16.count + (cursorOffsetFromStart ?? snippet.utf16.count)
        replace(in: tv, range: range, with: full, selectOffset: caret, selectLength: 0)
    }

    func insertCodeBlock(language: String) {
        guard let tv = textView else { return }
        let ns = (tv.text ?? "") as NSString
        let range = clampRange(tv.selectedRange, length: ns.length)
        let selected = range.length > 0 ? ns.substring(with: range) : ""
        var fence = "```"
        while selected.contains(fence) { fence += "`" }
        let header = "\(fence)\(language)\n"
        if selected.isEmpty {
            insertBlock("\(header)\n\(fence)", cursorOffsetFromStart: header.utf16.count)
        } else {
            let needsLeading = range.location > 0 && ns.substring(with: NSRange(location: range.location - 1, length: 1)) != "\n"
            let lead = needsLeading ? "\n\n" : ""
            let wrapped = "\(lead)\(header)\(selected)\n\(fence)\n"
            replace(in: tv, range: range, with: wrapped, selectOffset: wrapped.utf16.count, selectLength: 0)
        }
    }

    func insertCallout(kind: MarkdownBlock.CalloutKind) {
        let placeholder = "在这里输入\(kind.defaultTitle)内容"
        let snippet = "> [!\(kind.rawValue)]\n> \(placeholder)"
        let offset = "> [!\(kind.rawValue)]\n> ".utf16.count
        insertBlock(snippet, cursorOffsetFromStart: offset)
    }

    func insertTable(rows: Int, columns: Int) {
        let safeRows = min(max(rows, 1), 30)
        let safeCols = min(max(columns, 1), 12)
        var lines: [String] = []
        let header = "| " + (1...safeCols).map { "列 \($0)" }.joined(separator: " | ") + " |"
        let sep = "| " + Array(repeating: "---", count: safeCols).joined(separator: " | ") + " |"
        lines.append(header)
        lines.append(sep)
        for r in 1...safeRows {
            let row = "| " + (1...safeCols).map { "内容 \(r)-\($0)" }.joined(separator: " | ") + " |"
            lines.append(row)
        }
        insertBlock(lines.joined(separator: "\n"))
    }

    func insertDetails() {
        let snippet = "<details>\n<summary>折叠标题</summary>\n\n在这里填写展开后可见的详细内容。\n\n</details>"
        insertBlock(snippet, cursorOffsetFromStart: "<details>\n<summary>".utf16.count)
    }

    func dismissKeyboard() {
        closeFormatPanelIfNeeded()
        textView?.resignFirstResponder()
    }

    private func transformSelectedLines(_ transform: (String, Int) -> String) {
        guard let tv = textView else { return }
        let ns = (tv.text ?? "") as NSString
        let sel = clampRange(tv.selectedRange, length: ns.length)
        let block = ns.lineRange(for: sel)
        let original = ns.substring(with: block)
        let trailingNewline = original.hasSuffix("\n")
        let core = trailingNewline ? String(original.dropLast()) : original
        let lines = core.components(separatedBy: "\n")
        let transformed = lines.enumerated().map { transform($0.element, $0.offset) }
        let replacement = transformed.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        let firstDelta = (transformed.first?.utf16.count ?? 0) - (lines.first?.utf16.count ?? 0)
        let newSelection: NSRange
        if sel.length > 0 {
            newSelection = NSRange(location: block.location, length: max(0, replacement.utf16.count - (trailingNewline ? 1 : 0)))
        } else {
            let caret = max(block.location, sel.location + firstDelta)
            newSelection = NSRange(location: caret, length: 0)
        }
        replaceRaw(in: tv, range: block, with: replacement, selection: newSelection)
    }

    private static func stripHeading(_ line: String) -> String {
        var count = 0
        for ch in line {
            if ch == "#" && count < 6 { count += 1 } else { break }
        }
        if count > 0, line.dropFirst(count).first == " " {
            return String(line.dropFirst(count + 1))
        }
        return line
    }

    private func clampRange(_ range: NSRange, length: Int) -> NSRange {
        let loc = min(max(0, range.location), length)
        let len = min(max(0, range.length), length - loc)
        return NSRange(location: loc, length: len)
    }

    private func replace(in tv: UITextView, range: NSRange, with replacement: String,
                         selectOffset: Int, selectLength: Int, baseLocation: Int? = nil) {
        let origin = baseLocation ?? range.location
        replaceRaw(in: tv, range: range, with: replacement, selection: NSRange(location: origin + selectOffset, length: selectLength))
    }

    func replaceRaw(in tv: UITextView, range: NSRange, with replacement: String, selection: NSRange) {
        tv.undoManager?.beginUndoGrouping()
        if let start = tv.position(from: tv.beginningOfDocument, offset: range.location),
           let end = tv.position(from: start, offset: range.length),
           let textRange = tv.textRange(from: start, to: end) {
            tv.replace(textRange, withText: replacement)
        } else {
            let ns = (tv.text ?? "") as NSString
            tv.text = ns.replacingCharacters(in: range, with: replacement)
        }
        tv.undoManager?.endUndoGrouping()
        let newLen = ((tv.text ?? "") as NSString).length
        let clampedLoc = min(max(0, selection.location), newLen)
        let clampedLen = min(max(0, selection.length), newLen - clampedLoc)
        tv.selectedRange = NSRange(location: clampedLoc, length: clampedLen)
        syncSelectionState()
        Haptics.selection()
    }
}

private struct HighlightedMarkdownEditor: UIViewRepresentable {
    @Binding var text: String
    let controller: MarkdownEditorController
    let colorScheme: ColorScheme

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
        tv.textContainerInset = UIEdgeInsets(top: 14, left: 10, bottom: 20, right: 10)
        tv.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 140, right: 0)
        tv.font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        controller.textView = tv
        context.coordinator.applyHighlighting(to: tv, text: text, scheme: colorScheme)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        controller.textView = tv

        // Dynamic writing room: keep the last line comfortably above the dock & keyboard.
        let room = max(120, floor(tv.bounds.height * 0.42))
        if tv.bounds.height > 120, abs(tv.contentInset.bottom - room) > 2 {
            var inset = tv.contentInset
            inset.bottom = room
            tv.contentInset = inset
        }

        // Never overwrite text or attributes during active Chinese Pinyin / IME composition!
        guard tv.markedTextRange == nil else { return }
        if tv.text != text {
            let savedSelection = tv.selectedRange
            tv.text = text
            context.coordinator.applyHighlighting(to: tv, text: text, scheme: colorScheme)
            let clamped = min(savedSelection.location, (text as NSString).length)
            tv.selectedRange = NSRange(location: clamped, length: 0)
            controller.syncSelectionState()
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

        // Apple Notes-like smart Return: continue list/checklist/quote items, exit on empty item.
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", range.length == 0, textView.markedTextRange == nil else { return true }
            let body = (textView.text ?? "") as NSString
            guard range.location <= body.length else { return true }
            let lineRange = body.lineRange(for: NSRange(location: range.location, length: 0))
            var lineEnd = NSMaxRange(lineRange)
            if lineEnd > lineRange.location, body.character(at: lineEnd - 1) == 0x0A {
                lineEnd -= 1
            }
            guard range.location == lineEnd else { return true }
            let currentLine = body.substring(with: NSRange(location: lineRange.location, length: lineEnd - lineRange.location))
            let currentNS = currentLine as NSString
            guard let match = MarkdownEditorController.listMarkerRegex?.firstMatch(
                in: currentLine,
                range: NSRange(location: 0, length: currentNS.length)
            ) else { return true }

            let rest = currentNS.substring(from: match.range.length).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                parent.controller.replaceRaw(
                    in: textView,
                    range: NSRange(location: lineRange.location, length: currentNS.length),
                    with: "",
                    selection: NSRange(location: lineRange.location, length: 0)
                )
                return false
            }

            let indent = currentNS.substring(with: match.range(at: 1))
            var marker = currentNS.substring(with: match.range(at: 2))
            if match.range(at: 3).location != NSNotFound,
               let num = Int(currentNS.substring(with: match.range(at: 3))) {
                marker = "\(num + 1). "
            } else if marker.hasPrefix("- [") {
                marker = "- [ ] "
            }
            let insertion = "\n\(indent)\(marker)"
            parent.controller.replaceRaw(
                in: textView,
                range: range,
                with: insertion,
                selection: NSRange(location: range.location + insertion.utf16.count, length: 0)
            )
            return false
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isUpdatingAttributes else { return }
            parent.text = textView.text ?? ""
            parent.controller.syncSelectionState()
            guard textView.markedTextRange == nil else { return }
            applyHighlighting(to: textView, text: parent.text, scheme: parent.colorScheme)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isUpdatingAttributes else { return }
            parent.controller.syncSelectionState()
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.controller.handleEndEditing()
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
            let calloutColor = isDark ? UIColor(red: 0.98, green: 0.76, blue: 0.36, alpha: 1) : UIColor(red: 0.78, green: 0.45, blue: 0.05, alpha: 1)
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
            style(#"^>\s+\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\].*$"#, options: [.anchorsMatchLines, .caseInsensitive], color: calloutColor, font: boldFont)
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
    }
}

// MARK: - Apple Notes-Style Aa Format Panel (Hosted inside UIInputView)

private struct MarkdownFormatPanel: View {
    let controller: MarkdownEditorController
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let codeLanguages = ["bash", "python", "swift", "latex", "nginx", "yaml", "json", "matlab", "sql", "typescript"]

    private var accent: Color { Color.adaptiveAccent(colorScheme) }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("格式")
                    .font(.headline.weight(.bold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭格式面板")
            }

            // Row 1: Paragraph & Heading styles (live highlight matching current line)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    headingButton("二级标题", prefix: "## ", level: 2, fontSize: 17)
                    headingButton("三级标题", prefix: "### ", level: 3, fontSize: 15.5)
                    headingButton("四级标题", prefix: "#### ", level: 4, fontSize: 14.5)
                    headingButton("正文", prefix: "", level: 0, fontSize: 14.5)

                    Menu {
                        ForEach(codeLanguages, id: \.self) { lang in
                            Button(lang) { controller.insertCodeBlock(language: lang) }
                        }
                        Button("自动识别语言") { controller.insertCodeBlock(language: "") }
                    } label: {
                        Text("代码块")
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 13)
                            .frame(height: 40)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }

            // Row 2: Inline styles
            HStack(spacing: 8) {
                iconKey("bold", label: "粗体") {
                    controller.wrapSelection(prefix: "**", suffix: "**", placeholder: "粗体文字")
                }
                iconKey("italic", label: "斜体") {
                    controller.wrapSelection(prefix: "*", suffix: "*", placeholder: "斜体文字")
                }
                iconKey("strikethrough", label: "删除线") {
                    controller.wrapSelection(prefix: "~~", suffix: "~~", placeholder: "删除线")
                }
                iconKey("chevron.left.forwardslash.chevron.right", label: "行内代码") {
                    controller.wrapSelection(prefix: "`", suffix: "`", placeholder: "code")
                }
                iconKey("link", label: "链接") {
                    controller.wrapSelection(prefix: "[", suffix: "](https://)", placeholder: "链接标题")
                }
            }

            // Row 3: Lists & Indentation
            HStack(spacing: 8) {
                iconKey("list.bullet", label: "无序列表") { controller.toggleListMarker("- ") }
                iconKey("list.number", label: "有序列表") { controller.toggleListMarker("1. ") }
                iconKey("checklist", label: "待办清单") { controller.toggleListMarker("- [ ] ") }
                iconKey("text.quote", label: "引用") { controller.toggleListMarker("> ") }
                iconKey("decrease.indent", label: "减少缩进") { controller.shiftIndent(increase: false) }
                iconKey("increase.indent", label: "增加缩进") { controller.shiftIndent(increase: true) }
            }

            // Row 4: Rich Markdown blocks (Callout, Formula, Collapsible Details, Divider)
            HStack(spacing: 8) {
                Menu {
                    ForEach([MarkdownBlock.CalloutKind.note, .tip, .important, .warning, .caution], id: \.rawValue) { kind in
                        Button {
                            controller.insertCallout(kind: kind)
                        } label: {
                            Label(kind.defaultTitle, systemImage: kind.symbol)
                        }
                    }
                } label: {
                    blockKeyLabel("提示卡片", symbol: "exclamationmark.bubble")
                }

                Menu {
                    Button {
                        controller.wrapSelection(prefix: "$", suffix: "$", placeholder: "E = mc^2")
                    } label: {
                        Label("行内公式 ($ … $)", systemImage: "character")
                    }
                    Button {
                        controller.insertBlock("$$\n\\int_0^\\infty f(x)\\,dx\n$$", cursorOffsetFromStart: 3)
                    } label: {
                        Label("独立公式块 ($$ … $$)", systemImage: "function")
                    }
                } label: {
                    blockKeyLabel("公式", symbol: "function")
                }

                Button {
                    controller.insertDetails()
                } label: {
                    blockKeyLabel("折叠块", symbol: "chevron.down.square")
                }
                .buttonStyle(.plain)

                Button {
                    controller.insertBlock("---")
                } label: {
                    blockKeyLabel("分割线", symbol: "minus")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func headingButton(_ title: String, prefix: String, level: Int, fontSize: CGFloat) -> some View {
        let isActive = controller.activeHeadingLevel == level
        return Button {
            controller.applyHeadingPrefix(prefix)
        } label: {
            Text(title)
                .font(.system(size: fontSize, weight: level > 0 ? .bold : .regular))
                .foregroundStyle(isActive ? accent : .primary)
                .padding(.horizontal, 13)
                .frame(height: 40)
                .background(
                    isActive ? Color.appAccent.opacity(0.20) : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    private func iconKey(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func blockKeyLabel(_ title: String, symbol: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
            Text(title)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}
#endif

// MARK: - Full Markdown Article Studio Sheet

@MainActor
struct BlogEditorSheet: View {
    let post: BlogPost?
    let library: ContentLibraryStore
    let existingCategories: [String]
    let existingTags: [String]
    let defaultAuthor: String
    let onSaved: (BlogPost, ContentStatusFilter) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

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
    @State private var tags: [String]
    @State private var newTagInput = ""
    @State private var author: String
    @State private var date: Date
    @State private var coverSource: String
    @State private var coverAlt: String
    @State private var bodyText: String
    @State private var publishState: ContentStatusFilter
    @State private var selectedTemplateID: String?
    @State private var showsTemplateStrip: Bool
    @State private var showsMetadataInspector: Bool
    @State private var pendingTemplate: BlogMarkdownTemplate?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var inlineImagePickerItem: PhotosPickerItem?
    @State private var showsInlinePhotoSheet = false
    @State private var showsSitePhotoCoverPicker = false
    @State private var showsSitePhotoInlinePicker = false
    @State private var showsDiscardConfirm = false
    @State private var showsTableAlert = false
    @State private var tableRowsText = "3"
    @State private var tableColsText = "3"
    @State private var showsCustomAIAlert = false
    @State private var customAIInstruction = ""
    @State private var showsAISettings = false
    @State private var activeAIRequest: AIWritingRequest?
    @State private var recoveryCandidate: BlogDraftRecoverySnapshot?
    @State private var didCheckRecovery = false
    @State private var previewTargetBlockIndex: Int?
    @State private var autosaveTask: Task<Void, Never>?
    @State private var busy = false
    @State private var error: String?
    @State private var editorController = MarkdownEditorController()

    private let initialSnapshot: String
    private let recoverySlot: String

    init(
        post: BlogPost?,
        library: ContentLibraryStore,
        existingCategories: [String] = [],
        existingTags: [String] = [],
        defaultAuthor: String = "skqfly",
        onSaved: @escaping (BlogPost, ContentStatusFilter) -> Void = { _, _ in }
    ) {
        self.post = post
        self.library = library
        self.existingCategories = existingCategories
        self.existingTags = existingTags
        self.defaultAuthor = defaultAuthor
        self.onSaved = onSaved

        let existingState = post.map { library.stateOfBlog($0.path) } ?? .unpublished
        let initTitle = post?.title ?? ""
        let initSlug = post?.slug ?? ""
        let initDesc = post?.description ?? ""
        let initCat = post?.category ?? "Notes"
        let initTags = post?.tags ?? []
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
        _tags = State(initialValue: initTags)
        _author = State(initialValue: initAuthor)
        _date = State(initialValue: initDate)
        _coverSource = State(initialValue: initCover)
        _coverAlt = State(initialValue: initAlt)
        _bodyText = State(initialValue: initBody)
        _publishState = State(initialValue: initState)
        _showsTemplateStrip = State(initialValue: post == nil)
        _showsMetadataInspector = State(initialValue: post == nil)

        recoverySlot = BlogDraftRecoveryStore.slotKey(for: post)
        initialSnapshot = Self.makeSnapshotKey(
            title: initTitle, slug: initSlug, description: initDesc,
            category: initCat, tags: initTags, cover: initCover, body: initBody, state: initState
        )
    }

    private static func makeSnapshotKey(
        title: String, slug: String, description: String, category: String,
        tags: [String], cover: String, body: String, state: ContentStatusFilter
    ) -> String {
        "\(title)|\(slug)|\(description)|\(category)|\(tags.joined(separator: ","))|\(cover)|\(body)|\(state.rawValue)"
    }

    private var currentSnapshot: String {
        Self.makeSnapshotKey(
            title: title, slug: slug, description: description,
            category: category, tags: tags, cover: coverSource, body: bodyText, state: publishState
        )
    }

    private var isDirty: Bool { currentSnapshot != initialSnapshot }
    private var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !busy }
    private var accent: Color { Color.adaptiveAccent(colorScheme) }

    private var suggestedCategories: [String] {
        let base = ["Notes", "Linux", "Game", "Math", "Projects", "Tools"]
        return Array(Set(base + existingCategories)).sorted()
    }

    private var suggestedTags: [String] {
        let lowerActive = Set(tags.map { $0.lowercased() })
        return BlogPost.normalizeTags(existingTags + ["SwiftUI", "Linux", "Math", "AI", "笔记"])
            .filter { !lowerActive.contains($0.lowercased()) }
    }

    private var previewPost: BlogPost {
        let resolvedPath = post?.path ?? BlogPost.makePath(slug: slug.isEmpty ? title : slug, fallbackDate: date)
        var meta: [String: String] = [
            "title": title.isEmpty ? "未命名文章" : title,
            "pubDate": ContentDate.string(date),
            "description": description,
            "author": author.isEmpty ? "skqfly" : author,
            "category": category.isEmpty ? "Notes" : category,
            "image.url": coverSource.isEmpty ? BlogPost.defaultImageSource : coverSource,
            "image.alt": coverAlt
        ]
        if !tags.isEmpty {
            meta["tags"] = BlogPost.encodeTags(tags)
        }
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
                        if isDirty { showsDiscardConfirm = true } else { cleanupAndDismiss() }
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
                Button("保留本地恢复草稿并退出") {
                    persistRecoveryNow()
                    dismiss()
                }
                Button("放弃并清除草稿", role: .destructive) {
                    cleanupAndDismiss()
                }
                Button("继续编辑", role: .cancel) { }
            } message: {
                Text("你可以保留恢复草稿以便下次继续，或直接放弃本次修改。")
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
            .alert("发现未保存的本地草稿", isPresented: Binding(get: { recoveryCandidate != nil }, set: { if !$0 { recoveryCandidate = nil } })) {
                Button("放弃草稿", role: .destructive) {
                    BlogDraftRecoveryStore.remove(for: recoverySlot)
                    recoveryCandidate = nil
                }
                Button("恢复草稿") {
                    if let snap = recoveryCandidate {
                        title = snap.title
                        slug = snap.slug
                        description = snap.description
                        category = snap.category
                        tags = snap.tags
                        coverSource = snap.coverSource
                        coverAlt = snap.coverAlt
                        bodyText = snap.body
                    }
                    recoveryCandidate = nil
                }
            } message: {
                Text("检测到上次编辑未保存的本地恢复草稿，是否立即恢复？")
            }
            .alert("插入 Markdown 表格", isPresented: $showsTableAlert) {
                TextField("行数（不含表头，默认 3）", text: $tableRowsText)
                    .keyboardType(.numberPad)
                TextField("列数（默认 3）", text: $tableColsText)
                    .keyboardType(.numberPad)
                Button("插入") {
                    editorController.insertTable(
                        rows: Int(tableRowsText) ?? 3,
                        columns: Int(tableColsText) ?? 3
                    )
                }
                Button("取消", role: .cancel) { }
            } message: {
                Text("指定需要生成的表格行数与列数。")
            }
            .alert("AI 自定义指令", isPresented: $showsCustomAIAlert) {
                TextField("例如：改写为更简洁的技术表达", text: $customAIInstruction)
                Button("生成") {
                    let instruction = customAIInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
                    customAIInstruction = ""
                    if !instruction.isEmpty { runCustomAI(instruction: instruction) }
                }
                Button("取消", role: .cancel) { customAIInstruction = "" }
            } message: {
                Text(editorController.selectionLength > 0 ? "将作用于当前选中的文字，确认后替换所选内容。" : "以全文为参考，确认后插入到光标位置。")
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
            .sheet(isPresented: $showsSitePhotoInlinePicker) {
                SitePhotoPicker(photos: library.photos(in: .published), limit: 1) { chosen in
                    if let first = chosen.first {
                        let alt = (first.alt?.isEmpty == false) ? first.alt! : "文章配图"
                        let snippet = "![\(alt)](\(first.src))"
                        editorController.insertBlock(snippet)
                        if !bodyText.contains(first.src) {
                            bodyText = bodyText.isEmpty ? snippet : (bodyText + "\n\n" + snippet)
                        }
                    }
                }
            }
            .sheet(isPresented: $showsAISettings) {
                NavigationStack {
                    AISettingsScreen(isPresentedInSheet: true)
                }
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
            .sheet(item: $activeAIRequest) { request in
                AIResultSheet(request: request)
            }
            .onChange(of: coverPickerItem) { _, item in
                guard let item else { return }
                Task { await importCoverPhoto(item) }
            }
            .onChange(of: inlineImagePickerItem) { _, item in
                guard let item else { return }
                Task { await importInlinePhoto(item) }
            }
            .onChange(of: currentSnapshot) { _, _ in
                scheduleAutosave()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .inactive || phase == .background {
                    persistRecoveryNow()
                }
            }
            .onAppear {
                checkRecoveryDraftIfNeeded()
            }
            .onDisappear {
                autosaveTask?.cancel()
            }
        }
    }

    // MARK: - Top Mode & Starter Template Strip

    private var topModeAndTemplateStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("编辑模式", selection: $mode) {
                    ForEach(EditorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        showsTemplateStrip.toggle()
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(showsTemplateStrip ? accent : .secondary)
                        .frame(width: 34, height: 32)
                        .background(
                            showsTemplateStrip ? Color.appAccent.opacity(0.16) : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换 Markdown 模板栏")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, showsTemplateStrip ? 0 : 8)

            if showsTemplateStrip {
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
    }

    // MARK: - Write Workspace + Floating Apple Notes Dock

    private var writeWorkspace: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                TextField("文章标题", text: $title)
                    .font(.title3.weight(.bold))
                    .accessibilityIdentifier("blog-editor-title")

                TextField("简短摘要（支持使用 AI 一键生成或润色）", text: $description)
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
                            .foregroundStyle(accent)
                        if !tags.isEmpty {
                            Text("· \(tags.count) 标签")
                        }
                        Spacer()
                        Text("约 \(previewPost.estimatedReadingMinutes) 分钟")
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                        Text(showsMetadataInspector ? "收起" : "属性与标签")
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
                    Text("开始撰写 Markdown 正文… 列表行末回车自动续行，点下方 Aa 切换 Apple Notes 风格格式面板，点 ✨ 调用 AI 写作助手。")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 16)
                        .padding(.top, 15)
                        .allowsHitTesting(false)
                }

                #if canImport(UIKit)
                HighlightedMarkdownEditor(
                    text: $bodyText,
                    controller: editorController,
                    colorScheme: colorScheme
                )
                #else
                TextEditor(text: $bodyText)
                #endif
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            floatingEditorDock
        }
    }

    private var floatingEditorDock: some View {
        HStack(spacing: 0) {
            #if canImport(UIKit)
            dockButton(
                symbol: "textformat",
                label: "格式面板",
                highlighted: editorController.isFormatPanelOpen
            ) {
                editorController.toggleFormatPanel {
                    buildFormatInputView()
                }
            }

            dockButton(symbol: "checklist", label: "核对清单") {
                editorController.toggleListMarker("- [ ] ")
            }

            dockButton(symbol: "tablecells", label: "插入表格") {
                showsTableAlert = true
            }

            Menu {
                Button {
                    showsInlinePhotoSheet = true
                } label: {
                    Label("从相册插入图片", systemImage: "photo.on.rectangle")
                }
                Button {
                    showsSitePhotoInlinePicker = true
                } label: {
                    Label("从照片墙插入图片", systemImage: "square.grid.2x2")
                }
                Menu {
                    ForEach(["bash", "python", "swift", "latex", "nginx", "yaml", "json", "matlab", "sql", "typescript"], id: \.self) { lang in
                        Button(lang) { editorController.insertCodeBlock(language: lang) }
                    }
                    Button("自动识别语言") { editorController.insertCodeBlock(language: "") }
                } label: {
                    Label("插入代码块", systemImage: "curlybraces")
                }
                Button {
                    editorController.wrapSelection(prefix: "[", suffix: "](https://)", placeholder: "链接标题")
                } label: {
                    Label("插入链接", systemImage: "link")
                }
            } label: {
                dockIconView(symbol: "paperclip", highlighted: false)
            }
            .accessibilityLabel("插入媒体与代码块")

            Menu {
                aiMenuContent
            } label: {
                dockIconView(symbol: "sparkles", highlighted: AISettingsStore.shared.isConfigured)
            }
            .accessibilityLabel("AI 写作助手")

            dockButton(symbol: "eye", label: "预览文章") {
                openAnchoredPreview()
            }

            dockButton(symbol: "keyboard.chevron.compact.down", label: "收起键盘") {
                editorController.dismissKeyboard()
            }
            #endif
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .liquidGlassCapsule(interactive: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func dockButton(symbol: String, label: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            dockIconView(symbol: symbol, highlighted: highlighted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func dockIconView(symbol: String, highlighted: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16.5, weight: highlighted ? .semibold : .medium))
            .foregroundStyle(highlighted ? accent : .primary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .contentShape(Rectangle())
    }

    #if canImport(UIKit)
    private func buildFormatInputView() -> UIInputView {
        let inputView = UIInputView(frame: CGRect(x: 0, y: 0, width: 390, height: 296), inputViewStyle: .keyboard)
        inputView.allowsSelfSizing = false
        let host = UIHostingController(
            rootView: MarkdownFormatPanel(controller: editorController) {
                editorController.closeFormatPanelIfNeeded()
            }
        )
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        inputView.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: inputView.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: inputView.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: inputView.safeAreaLayoutGuide.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: inputView.safeAreaLayoutGuide.trailingAnchor)
        ])
        return inputView
    }
    #endif

    // MARK: - AI Assistant Menu

    @ViewBuilder
    private var aiMenuContent: some View {
        let configured = AISettingsStore.shared.isConfigured
        let hasBody = !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSummary = !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSelection = editorController.selectionLength > 0

        if !configured {
            Button {
                showsAISettings = true
            } label: {
                Label("配置 AI 写作助手…", systemImage: "gearshape")
            }
        } else {
            Section("元数据辅助") {
                Button {
                    runAIGenerateSummary()
                } label: {
                    Label("生成文章摘要", systemImage: "text.quote")
                }
                .disabled(!hasBody)

                Button {
                    runAIPolishSummary()
                } label: {
                    Label("润色现有摘要", systemImage: "wand.and.sparkles")
                }
                .disabled(!hasSummary)

                Button {
                    runAIRecommendTags()
                } label: {
                    Label("智能推荐标签", systemImage: "number")
                }
                .disabled(!hasBody && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    runAISuggestTitle()
                } label: {
                    Label("优化文章标题", systemImage: "textformat.abc")
                }
                .disabled(!hasBody)
            }

            Section("正文写作") {
                Button {
                    runAIPolishBody()
                } label: {
                    Label(hasSelection ? "润色选中文字" : "润色全文", systemImage: "wand.and.stars")
                }
                .disabled(!hasBody)

                Button {
                    runAIContinueWriting()
                } label: {
                    Label("从光标处续写", systemImage: "text.append")
                }

                Button {
                    showsCustomAIAlert = true
                } label: {
                    Label("自定义指令…", systemImage: "text.bubble")
                }
            }

            Section {
                Button {
                    showsAISettings = true
                } label: {
                    Label("AI 模型设置（\(AISettingsStore.shared.model)）", systemImage: "gearshape")
                }
            }
        }
    }

    // MARK: - Metadata, Tags & Cover Inspector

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

            // Tags section
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("标签")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        ForEach(tags, id: \.self) { tag in
                            HStack(spacing: 3) {
                                Text("#\(tag)")
                                Button {
                                    Haptics.selection()
                                    tags.removeAll { $0 == tag }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.appAccent.opacity(colorScheme == .dark ? 0.22 : 0.12), in: Capsule())
                        }

                        TextField("输入标签回车", text: $newTagInput)
                            .font(.caption)
                            .frame(width: 96)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { appendTagInput() }

                        if !newTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("添加") { appendTagInput() }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent)
                        }

                        if AISettingsStore.shared.isConfigured && !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                runAIRecommendTags()
                            } label: {
                                Label("AI推荐", systemImage: "sparkles")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.appAccent.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !suggestedTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(suggestedTags.prefix(8), id: \.self) { candidate in
                                Button("+ #\(candidate)") {
                                    Haptics.selection()
                                    tags = BlogPost.normalizeTags(tags + [candidate])
                                }
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.05), in: Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                    }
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

    private func appendTagInput() {
        let parsed = BlogPost.parseTags(newTagInput)
        guard !parsed.isEmpty else { return }
        Haptics.selection()
        tags = BlogPost.normalizeTags(tags + parsed)
        newTagInput = ""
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

    // MARK: - Live Preview (With Caret Anchor Scroll) & Frontmatter Workspaces

    private var livePreviewWorkspace: some View {
        let preview = previewPost
        let blocks = MarkdownBlock.parse(preview.body)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            if let cat = preview.category, !cat.isEmpty {
                                Text(cat)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accent)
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

                        if !preview.tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(preview.tags, id: \.self) { tag in
                                        Text("#\(tag)")
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(accent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.appAccent.opacity(colorScheme == .dark ? 0.16 : 0.09), in: Capsule())
                                    }
                                }
                            }
                        }

                        if !preview.description.isEmpty {
                            Text(preview.description)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineSpacing(4)
                        }
                    }
                    .id("preview-top")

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

                    if blocks.isEmpty {
                        Text("暂无正文内容")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        MarkdownBlocks(preview.body, baseURL: preview.websiteURL)
                            .lineSpacing(6)
                    }

                    Color.clear.frame(height: 1).id("preview-bottom")
                }
                .padding(16)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if let target = previewTargetBlockIndex, !blocks.isEmpty {
                    let ratio = min(1.0, max(0.0, Double(target) / Double(max(1, bodyText.utf16.count))))
                    let blockIndex = min(blocks.count - 1, max(0, Int(Double(blocks.count) * ratio)))
                    if blockIndex > 0 {
                        proxy.scrollTo("md-block-\(blockIndex)", anchor: .top)
                    }
                    previewTargetBlockIndex = nil
                }
            }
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

    // MARK: - AI Operations

    private func runAIGenerateSummary() {
        let prompt = AIWritingPrompts.blogSummary(title: title, body: bodyText)
        activeAIRequest = AIWritingRequest(
            title: "生成文章摘要",
            applyTitle: "填入摘要",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            description = result
        }
    }

    private func runAIPolishSummary() {
        let prompt = AIWritingPrompts.blogPolishSummary(title: title, summary: description)
        activeAIRequest = AIWritingRequest(
            title: "润色文章摘要",
            applyTitle: "替换摘要",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            description = result
        }
    }

    private func runAIRecommendTags() {
        let prompt = AIWritingPrompts.blogRecommendTags(
            title: title,
            category: category,
            body: bodyText,
            existingTags: existingTags
        )
        activeAIRequest = AIWritingRequest(
            title: "智能推荐标签",
            applyTitle: "加入标签",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            let parsed = BlogPost.parseTags(result)
            if !parsed.isEmpty {
                tags = BlogPost.normalizeTags(tags + parsed)
                showsMetadataInspector = true
            }
        }
    }

    private func runAISuggestTitle() {
        let prompt = AIWritingPrompts.blogSuggestTitle(title: title, body: bodyText)
        activeAIRequest = AIWritingRequest(
            title: "优化文章标题",
            applyTitle: "采用标题",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            title = result.trimmingCharacters(in: CharacterSet(charactersIn: "《》\"'「」"))
        }
    }

    private func runAIPolishBody() {
        let snapshot = editorController.currentSelectionSnapshot()
        let fullLength = (bodyText as NSString).length
        let hasSelection = snapshot.range.length > 0
        let targetRange = hasSelection ? snapshot.range : NSRange(location: 0, length: fullLength)
        let originalText = hasSelection ? snapshot.text : bodyText
        let prompt = AIWritingPrompts.blogPolishBody(originalText)
        activeAIRequest = AIWritingRequest(
            title: hasSelection ? "润色选中文字" : "润色全文",
            applyTitle: hasSelection ? "替换所选" : "替换全文",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            if hasSelection {
                editorController.replaceIfUnchanged(range: targetRange, original: originalText, with: result)
            } else {
                bodyText = result
            }
        }
    }

    private func runAIContinueWriting() {
        let ns = bodyText as NSString
        let caret = min(editorController.cursorLocation + editorController.selectionLength, ns.length)
        let before = ns.substring(to: caret)
        let insertionRange = NSRange(location: caret, length: 0)
        let prompt = AIWritingPrompts.blogContinue(title: title, beforeCursor: before)
        activeAIRequest = AIWritingRequest(
            title: "从光标处续写",
            applyTitle: "插入光标处",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            let glue = caret > 0 && !before.hasSuffix("\n") ? "\n\n" : ""
            editorController.replaceIfUnchanged(range: insertionRange, original: "", with: glue + result)
        }
    }

    private func runCustomAI(instruction: String) {
        let snapshot = editorController.currentSelectionSnapshot()
        let hasSelection = snapshot.range.length > 0
        let prompt = AIWritingPrompts.blogCustom(
            instruction: instruction,
            title: title,
            selection: hasSelection ? snapshot.text : nil,
            fullBody: bodyText
        )
        activeAIRequest = AIWritingRequest(
            title: "AI 自定义指令",
            applyTitle: hasSelection ? "替换所选" : "插入光标处",
            system: AIWritingPrompts.blogSystem,
            prompt: prompt
        ) { result in
            editorController.replaceIfUnchanged(range: snapshot.range, original: snapshot.text, with: result)
        }
    }

    // MARK: - Actions & Draft Recovery

    private func openAnchoredPreview() {
        editorController.dismissKeyboard()
        previewTargetBlockIndex = editorController.cursorLocation
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            mode = .preview
        }
    }

    private func checkRecoveryDraftIfNeeded() {
        guard !didCheckRecovery else { return }
        didCheckRecovery = true
        guard let saved = BlogDraftRecoveryStore.load(for: recoverySlot) else { return }
        let savedKey = Self.makeSnapshotKey(
            title: saved.title, slug: saved.slug, description: saved.description,
            category: saved.category, tags: saved.tags, cover: saved.coverSource,
            body: saved.body, state: publishState
        )
        if savedKey != currentSnapshot && !(saved.title.isEmpty && saved.body.isEmpty) {
            recoveryCandidate = saved
        }
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        if !isDirty {
            BlogDraftRecoveryStore.remove(for: recoverySlot)
            return
        }
        autosaveTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            persistRecoveryNow()
        }
    }

    private func persistRecoveryNow() {
        guard isDirty else {
            BlogDraftRecoveryStore.remove(for: recoverySlot)
            return
        }
        let snap = BlogDraftRecoverySnapshot(
            title: title,
            slug: slug,
            description: description,
            category: category,
            tags: tags,
            coverSource: coverSource,
            coverAlt: coverAlt,
            body: bodyText,
            savedAt: .now
        )
        BlogDraftRecoveryStore.save(snap, for: recoverySlot)
    }

    private func cleanupAndDismiss() {
        autosaveTask?.cancel()
        BlogDraftRecoveryStore.remove(for: recoverySlot)
        dismiss()
    }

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
        if tags.isEmpty && !template.defaultTags.isEmpty {
            tags = template.defaultTags
        }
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
        appendTagInput()
        do {
            let saved = try library.saveBlog(
                title: title,
                slug: slug,
                date: date,
                category: category,
                tags: tags,
                author: author,
                description: description,
                body: bodyText,
                coverSource: coverSource,
                coverAlt: coverAlt,
                editing: post,
                targetState: publishState
            )
            autosaveTask?.cancel()
            BlogDraftRecoveryStore.remove(for: recoverySlot)
            onSaved(saved, publishState)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
