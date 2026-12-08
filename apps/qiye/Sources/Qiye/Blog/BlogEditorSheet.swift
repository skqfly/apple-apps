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

    func focusBody() {
        textView?.becomeFirstResponder()
    }

    /// Returns the caret offset while actively editing, or the first visible character
    /// in the editor viewport when scrolled with keyboard dismissed (longBlog-style anchor).
    func currentPreviewFocusOffset() -> Int {
        guard let tv = textView else { return cursorLocation }
        let total = (tv.text ?? "").utf16.count
        guard total > 0 else { return 0 }
        if tv.isFirstResponder {
            return min(max(0, tv.selectedRange.location), total)
        }
        let topPoint = CGPoint(
            x: tv.textContainerInset.left + 4,
            y: max(0, tv.contentOffset.y) + tv.textContainerInset.top + 4
        )
        if let visiblePos = tv.closestPosition(to: topPoint) {
            let offset = tv.offset(from: tv.beginningOfDocument, to: visiblePos)
            return min(max(0, offset), total)
        }
        return min(max(0, cursorLocation), total)
    }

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
        tv.tintColor = UIColor(Color.adaptiveAccent(colorScheme))
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.autocapitalizationType = .sentences
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.textContainerInset = UIEdgeInsets(top: 14, left: 16, bottom: 20, right: 16)
        tv.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 140, right: 0)
        tv.font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        controller.textView = tv
        context.coordinator.applyHighlighting(to: tv, text: text, scheme: colorScheme)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        controller.textView = tv
        tv.tintColor = UIColor(Color.adaptiveAccent(colorScheme))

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
        private var highlightWorkItem: DispatchWorkItem?

        private static let headingRegex = try? NSRegularExpression(pattern: #"^#{1,6}\s+.*$"#, options: [.anchorsMatchLines])
        private static let headingMarkerRegex = try? NSRegularExpression(pattern: #"^(#{1,6})\s+"#, options: [.anchorsMatchLines])
        private static let quoteRegex = try? NSRegularExpression(pattern: #"^>\s+.*$"#, options: [.anchorsMatchLines])
        private static let calloutRegex = try? NSRegularExpression(pattern: #"^>\s+\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\].*$"#, options: [.anchorsMatchLines, .caseInsensitive])
        private static let boldRegex = try? NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*"#)
        private static let inlineCodeRegex = try? NSRegularExpression(pattern: #"`[^`\n]+`"#)
        private static let fencedCodeRegex = try? NSRegularExpression(pattern: #"```[\s\S]*?```"#)
        private static let mathRegex = try? NSRegularExpression(pattern: #"(?<!\\)\$[^$\n]+\$|\$\$[\s\S]*?\$\$"#)
        private static let linkRegex = try? NSRegularExpression(pattern: #"!?\[[^\]]*\]\([^)]+\)"#)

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
            let currentText = textView.text ?? ""
            parent.text = currentText
            parent.controller.syncSelectionState()
            guard textView.markedTextRange == nil else { return }
            highlightWorkItem?.cancel()
            if currentText.utf16.count <= 1_500 {
                applyHighlighting(to: textView, text: currentText, scheme: parent.colorScheme)
            } else {
                let scheme = parent.colorScheme
                let item = DispatchWorkItem { [weak self, weak textView] in
                    guard let self, let textView, textView.markedTextRange == nil else { return }
                    self.applyHighlighting(to: textView, text: textView.text ?? "", scheme: scheme)
                }
                highlightWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: item)
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isUpdatingAttributes else { return }
            parent.controller.syncSelectionState()
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            highlightWorkItem?.cancel()
            parent.controller.handleEndEditing()
        }

        func applyHighlighting(to textView: UITextView, text: String, scheme: ColorScheme) {
            guard textView.markedTextRange == nil else { return }
            let ns = text as NSString
            guard ns.length <= 80_000 else { return }
            isUpdatingAttributes = true
            defer { isUpdatingAttributes = false }
            lastScheme = scheme

            let baseFont = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            let boldFont = UIFont.monospacedSystemFont(ofSize: 15.5, weight: .bold)
            let headingFont = UIFont.monospacedSystemFont(ofSize: 16, weight: .bold)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 5.5

            let isDark = scheme == .dark
            let plainColor = isDark ? UIColor(white: 0.92, alpha: 1) : UIColor(white: 0.13, alpha: 1)
            let headingColor = isDark ? UIColor(white: 0.99, alpha: 1) : UIColor(white: 0.05, alpha: 1)
            let markerColor = isDark ? UIColor(white: 0.45, alpha: 1) : UIColor(white: 0.56, alpha: 1)
            let codeColor = isDark ? UIColor(red: 0.85, green: 0.65, blue: 0.52, alpha: 1) : UIColor(red: 0.54, green: 0.28, blue: 0.14, alpha: 1)
            let quoteColor = isDark ? UIColor(white: 0.58, alpha: 1) : UIColor(white: 0.44, alpha: 1)
            let calloutColor = isDark ? UIColor(red: 0.88, green: 0.70, blue: 0.36, alpha: 1) : UIColor(red: 0.64, green: 0.40, blue: 0.08, alpha: 1)
            let linkColor = isDark ? UIColor(red: 0.56, green: 0.74, blue: 0.95, alpha: 1) : UIColor(red: 0.18, green: 0.38, blue: 0.64, alpha: 1)
            let mathColor = isDark ? UIColor(red: 0.74, green: 0.66, blue: 0.92, alpha: 1) : UIColor(red: 0.40, green: 0.28, blue: 0.60, alpha: 1)

            let storage = textView.textStorage
            let full = NSRange(location: 0, length: storage.length)
            guard full.length == ns.length else { return }

            let baseAttrs: [NSAttributedString.Key: Any] = [
                .font: baseFont,
                .foregroundColor: plainColor,
                .paragraphStyle: paragraph
            ]
            textView.typingAttributes = baseAttrs

            storage.beginEditing()
            storage.setAttributes(baseAttrs, range: full)

            func style(_ regex: NSRegularExpression?, color: UIColor, font: UIFont? = nil, group: Int = 0) {
                guard let regex else { return }
                for m in regex.matches(in: text, range: full) {
                    let target = m.range(at: group)
                    guard target.location != NSNotFound, NSMaxRange(target) <= full.length else { continue }
                    storage.addAttribute(.foregroundColor, value: color, range: target)
                    if let font { storage.addAttribute(.font, value: font, range: target) }
                }
            }

            style(Self.headingRegex, color: headingColor, font: headingFont)
            style(Self.headingMarkerRegex, color: markerColor, group: 1)
            style(Self.quoteRegex, color: quoteColor)
            style(Self.calloutRegex, color: calloutColor, font: boldFont)
            style(Self.boldRegex, color: headingColor, font: boldFont)
            style(Self.inlineCodeRegex, color: codeColor, font: baseFont)
            style(Self.fencedCodeRegex, color: codeColor, font: baseFont)
            style(Self.mathRegex, color: mathColor)
            style(Self.linkRegex, color: linkColor)

            storage.endEditing()
        }
    }
}

// MARK: - Apple Notes-Style Aa Format Panel (Hosted inside UIInputView)

private struct MarkdownFormatPanel: View {
    let controller: MarkdownEditorController
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let codeLanguages = ["bash", "python", "swift", "latex", "nginx", "yaml", "json", "matlab", "sql", "typescript"]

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
                        Section("代码语言") {
                            ForEach(codeLanguages, id: \.self) { lang in
                                Button {
                                    controller.insertCodeBlock(language: lang)
                                } label: {
                                    Label(lang, systemImage: "chevron.left.forwardslash.chevron.right")
                                }
                            }
                        }
                        Section {
                            Button {
                                controller.insertCodeBlock(language: "")
                            } label: {
                                Label("自动识别语言", systemImage: "sparkles")
                            }
                        }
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
            .motionStaggeredEntrance(index: 0, kind: .tabSheet)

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
            .motionStaggeredEntrance(index: 1, kind: .tabSheet)

            // Row 3: Lists & Indentation
            HStack(spacing: 8) {
                iconKey("list.bullet", label: "无序列表") { controller.toggleListMarker("- ") }
                iconKey("list.number", label: "有序列表") { controller.toggleListMarker("1. ") }
                iconKey("checklist", label: "待办清单") { controller.toggleListMarker("- [ ] ") }
                iconKey("text.quote", label: "引用") { controller.toggleListMarker("> ") }
                iconKey("decrease.indent", label: "减少缩进") { controller.shiftIndent(increase: false) }
                iconKey("increase.indent", label: "增加缩进") { controller.shiftIndent(increase: true) }
            }
            .motionStaggeredEntrance(index: 2, kind: .tabSheet)

            // Row 4: Rich Markdown blocks (Callout, Formula, Collapsible Details, Divider)
            HStack(spacing: 8) {
                Menu {
                    Section("提示卡片") {
                        ForEach([MarkdownBlock.CalloutKind.note, .tip, .important, .warning, .caution], id: \.rawValue) { kind in
                            Button {
                                controller.insertCallout(kind: kind)
                            } label: {
                                Label(kind.defaultTitle, systemImage: kind.symbol)
                            }
                        }
                    }
                } label: {
                    blockKeyLabel("提示卡片", symbol: "exclamationmark.bubble")
                }

                Menu {
                    Section("插入公式") {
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
            .motionStaggeredEntrance(index: 3, kind: .tabSheet)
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
                .foregroundStyle(isActive ? Color.adaptiveOnAccent(colorScheme) : .primary)
                .padding(.horizontal, 13)
                .frame(height: 40)
                .background(
                    isActive ? Color.adaptiveAccent(colorScheme) : Color.primary.opacity(0.08),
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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var title: String
    @State private var slug: String
    @State private var description: String
    @State private var category: String
    @State private var tags: [String]
    @State private var author: String
    @State private var date: Date
    @State private var coverSource: String
    @State private var coverAlt: String
    @State private var bodyText: String
    @State private var publishState: ContentStatusFilter
    @State private var selectedTemplateID: String?

    @State private var showsArticleInfoSheet = false
    @State private var showsPreviewSheet = false
    @State private var previewFocusOffset = 0

    @State private var coverPickerItem: PhotosPickerItem?
    @State private var inlineImagePickerItem: PhotosPickerItem?
    @State private var showsInlinePhotoSheet = false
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

    private var hasCustomCover: Bool {
        let trimmed = coverSource.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.lowercased() != BlogPost.defaultImageSource
    }

    private var resolvedCategoryName: String {
        let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Notes" : trimmed
    }

    private var suggestedCategories: [String] {
        let base = ["Notes", "Linux", "Game", "Math", "Projects", "Tools"]
        let trimmed = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let seed = existingCategories + base + (trimmed.isEmpty ? [] : [trimmed])
        return BlogCategoryRegistry.mergedCategories(with: seed)
    }

    private var previewPost: BlogPost {
        let resolvedPath = post?.path ?? BlogPost.makePath(slug: slug.isEmpty ? title : slug, fallbackDate: date)
        var meta: [String: String] = [
            "title": title.isEmpty ? "未命名文章" : title,
            "pubDate": ContentDate.string(date),
            "description": description,
            "author": author.isEmpty ? "skqfly" : author,
            "category": resolvedCategoryName,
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
            writeCanvas
                .appPageBackground()
                .motionBackdropRecede(showsTableAlert || showsCustomAIAlert)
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

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Haptics.light()
                            editorController.dismissKeyboard()
                            showsArticleInfoSheet = true
                        } label: {
                            ToolbarActionIcon("文章信息", systemImage: "slider.horizontal.3")
                        }
                        .accessibilityIdentifier("blog-editor-info")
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
                .alert("未保存的文章修改", isPresented: $showsDiscardConfirm) {
                    Button("保留本地恢复草稿并退出") {
                        persistRecoveryNow()
                        dismiss()
                    }
                    Button("放弃修改", role: .destructive) {
                        cleanupAndDismiss()
                    }
                    Button("继续编辑", role: .cancel) { }
                } message: {
                    Text("可保留本地恢复草稿以便下次继续编辑，或直接放弃本次修改。")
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
                .overlay {
                    MotionCenteredPanelOverlay(
                        isPresented: $showsTableAlert,
                        title: "插入 Markdown 表格",
                        message: "指定需要生成的表格行数与列数。"
                    ) {
                        VStack(spacing: 10) {
                            TextField("行数（不含表头，默认 3）", text: $tableRowsText)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            TextField("列数（默认 3）", text: $tableColsText)
                                .keyboardType(.numberPad)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            HStack(spacing: 10) {
                                Button("取消") { showsTableAlert = false }
                                    .contentActionStyle(.standard, size: .medium)
                                    .frame(maxWidth: .infinity)
                                Button("插入") {
                                    editorController.insertTable(
                                        rows: Int(tableRowsText) ?? 3,
                                        columns: Int(tableColsText) ?? 3
                                    )
                                    showsTableAlert = false
                                }
                                .contentActionStyle(.prominent, size: .medium)
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                .overlay {
                    MotionCenteredPanelOverlay(
                        isPresented: $showsCustomAIAlert,
                        title: "AI 自定义指令",
                        message: editorController.selectionLength > 0
                            ? "将作用于当前选中的文字，确认后替换所选内容。"
                            : "以全文为参考，确认后插入到光标位置。"
                    ) {
                        VStack(spacing: 12) {
                            TextField("例如：改写为更简洁的技术表达", text: $customAIInstruction)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            HStack(spacing: 10) {
                                Button("取消") {
                                    customAIInstruction = ""
                                    showsCustomAIAlert = false
                                }
                                .contentActionStyle(.standard, size: .medium)
                                .frame(maxWidth: .infinity)

                                Button("生成") {
                                    let instruction = customAIInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
                                    customAIInstruction = ""
                                    showsCustomAIAlert = false
                                    if !instruction.isEmpty { runCustomAI(instruction: instruction) }
                                }
                                .contentActionStyle(.prominent, size: .medium)
                                .disabled(customAIInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                .photosPicker(isPresented: $showsInlinePhotoSheet, selection: $inlineImagePickerItem, matching: .images)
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
                .sheet(isPresented: $showsArticleInfoSheet) {
                    BlogArticleInfoSheet(
                        publishState: $publishState,
                        category: $category,
                        date: $date,
                        slug: $slug,
                        description: $description,
                        tags: $tags,
                        coverSource: $coverSource,
                        coverAlt: $coverAlt,
                        coverPickerItem: $coverPickerItem,
                        selectedTemplateID: $selectedTemplateID,
                        isNewArticle: post == nil,
                        title: title,
                        bodyText: bodyText,
                        estimatedReadingMinutes: previewPost.estimatedReadingMinutes,
                        existingCategories: suggestedCategories,
                        existingTags: existingTags,
                        sitePhotos: library.photos(in: .published),
                        isImportingCover: busy,
                        onApplyTemplate: { template, replaceBody in
                            applyTemplate(template, replaceBody: replaceBody)
                        }
                    )
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                }
                .sheet(isPresented: $showsPreviewSheet) {
                    BlogArticlePreviewSheet(
                        post: previewPost,
                        isDraft: publishState == .unpublished,
                        focusUTF16Offset: previewFocusOffset
                    )
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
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

    // MARK: - Calm, Distraction-Free Writing Canvas

    private var writeCanvas: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("文章标题", text: $title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.primary)
                .tint(accent)
                .submitLabel(.next)
                .onSubmit { editorController.focusBody() }
                .accessibilityIdentifier("blog-editor-title")
                .padding(.horizontal, 20)
                .padding(.top, 14)

            metadataTriggerStrip
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 12)

            Rectangle()
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.065))
                .frame(height: 0.5)
                .padding(.horizontal, 20)

            if let error {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                    Text(error)
                        .font(.caption)
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }

            ZStack(alignment: .topLeading) {
                if bodyText.isEmpty {
                    Text("开始撰写正文…")
                        .font(.system(size: 15, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 21)
                        .padding(.top, 14)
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

    /// Whisper-quiet single-line metadata summary that opens the native grouped
    /// `文章信息` inspector sheet on tap — keeping the writing canvas uncluttered.
    private var metadataTriggerStrip: some View {
        Button {
            Haptics.light()
            editorController.dismissKeyboard()
            showsArticleInfoSheet = true
        } label: {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4.5) {
                            if publishState == .published {
                                Circle()
                                    .fill(accent)
                                    .frame(width: 6, height: 6)
                            } else {
                                Circle()
                                    .strokeBorder(Color.secondary, lineWidth: 1.2)
                                    .frame(width: 6, height: 6)
                            }
                            Text(publishState == .published ? "已发表" : "未发表")
                                .fontWeight(.medium)
                                .foregroundStyle(.primary.opacity(0.76))
                        }

                        metadataDot
                        Text(resolvedCategoryName)

                        metadataDot
                        Text(ContentDate.string(date))
                            .monospacedDigit()

                        if !tags.isEmpty {
                            metadataDot
                            Text("\(tags.count) 个标签")
                        }

                        if hasCustomCover {
                            metadataDot
                            HStack(spacing: 3) {
                                Image(systemName: "photo")
                                    .font(.system(size: 10.5, weight: .medium))
                                Text("封面")
                            }
                        }

                        if !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            metadataDot
                            Text("摘要")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .allowsHitTesting(false)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("blog-editor-metadata-strip")
        .accessibilityLabel("文章信息，\(publishState == .published ? "已发表" : "未发表")，分类 \(resolvedCategoryName)")
        .accessibilityHint("轻点编辑状态、分类、日期、标签、摘要与封面")
    }

    private var metadataDot: some View {
        Text("·")
            .foregroundStyle(.quaternary)
    }

    // MARK: - Floating Apple Notes Liquid Glass Dock

    private var floatingEditorDock: some View {
        HStack(spacing: 0) {
            #if canImport(UIKit)
            dockButton(
                symbol: "textformat",
                label: "格式面板",
                activePill: editorController.isFormatPanelOpen
            ) {
                editorController.toggleFormatPanel {
                    buildFormatInputView()
                }
            }
            .motionToolbarButton(index: 0)

            dockButton(symbol: "checklist", label: "核对清单") {
                editorController.toggleListMarker("- [ ] ")
            }
            .motionToolbarButton(index: 1)

            dockButton(symbol: "tablecells", label: "插入表格") {
                showsTableAlert = true
            }
            .motionToolbarButton(index: 2)

            Menu {
                Section("插入图片") {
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
                }

                Section("内容块") {
                    Menu {
                        Section("代码语言") {
                            ForEach(["bash", "python", "swift", "latex", "nginx", "yaml", "json", "matlab", "sql", "typescript"], id: \.self) { lang in
                                Button {
                                    editorController.insertCodeBlock(language: lang)
                                } label: {
                                    Label(lang, systemImage: "chevron.left.forwardslash.chevron.right")
                                }
                            }
                        }
                        Section {
                            Button {
                                editorController.insertCodeBlock(language: "")
                            } label: {
                                Label("自动识别语言", systemImage: "sparkles")
                            }
                        }
                    } label: {
                        Label("插入代码块", systemImage: "curlybraces")
                    }
                    Button {
                        editorController.wrapSelection(prefix: "[", suffix: "](https://)", placeholder: "链接标题")
                    } label: {
                        Label("插入链接", systemImage: "link")
                    }
                }
            } label: {
                dockIconView(symbol: "paperclip", activePill: false)
            }
            .motionToolbarButton(index: 3)
            .accessibilityLabel("插入媒体与代码块")

            Menu {
                aiMenuContent
            } label: {
                dockIconView(symbol: "sparkles", activePill: false)
            }
            .motionToolbarButton(index: 4)
            .accessibilityLabel("AI 写作助手")

            dockButton(symbol: "eye", label: "预览文章") {
                openAnchoredPreview()
            }
            .motionToolbarButton(index: 5)
            .accessibilityIdentifier("blog-editor-preview")

            dockButton(symbol: "keyboard.chevron.compact.down", label: "收起键盘") {
                editorController.dismissKeyboard()
            }
            .motionToolbarButton(index: 6)
            #endif
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .liquidGlassCapsule(interactive: true)
        .motionFloatingToolbar(fromBottom: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func dockButton(symbol: String, label: String, activePill: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            dockIconView(symbol: symbol, activePill: activePill)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func dockIconView(symbol: String, activePill: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16.5, weight: activePill ? .semibold : .medium))
            .foregroundStyle(activePill ? Color.adaptiveOnAccent(colorScheme) : .primary)
            .frame(width: 38, height: 34)
            .background {
                if activePill {
                    Capsule().fill(Color.adaptiveAccent(colorScheme))
                        .transition(.scale(scale: 0.86).combined(with: .opacity))
                }
            }
            .animation(
                MotionTokens.shared.easeOutCurve(duration: MotionTokens.shared.duration(0.20, for: .toolbar)),
                value: activePill
            )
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
        Haptics.light()
        previewFocusOffset = editorController.currentPreviewFocusOffset()
        editorController.dismissKeyboard()
        showsPreviewSheet = true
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
            editorController.insertBlock(markdownSnippet)
            if !bodyText.contains(localURL.absoluteString) {
                bodyText = bodyText.isEmpty ? markdownSnippet : (bodyText + "\n\n" + markdownSnippet)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveArticle() {
        Haptics.medium()
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let saved = try library.saveBlog(
                title: title,
                slug: slug,
                date: date,
                category: trimmedCategory,
                tags: tags,
                author: author,
                description: description,
                body: bodyText,
                coverSource: coverSource,
                coverAlt: coverAlt,
                editing: post,
                targetState: publishState
            )
            if !trimmedCategory.isEmpty {
                BlogCategoryRegistry.add(trimmedCategory)
            }
            autosaveTask?.cancel()
            BlogDraftRecoveryStore.remove(for: recoverySlot)
            onSaved(saved, publishState)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Dedicated longBlog-Style Editorial Preview Sheet

@MainActor
private struct BlogArticlePreviewSheet: View {
    let post: BlogPost
    let isDraft: Bool
    let focusUTF16Offset: Int
    private let blocks: [MarkdownBlock]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewingCover = false
    @State private var didAnchorScroll = false

    init(post: BlogPost, isDraft: Bool, focusUTF16Offset: Int) {
        self.post = post
        self.isDraft = isDraft
        self.focusUTF16Offset = focusUTF16Offset
        self.blocks = MarkdownBlock.parse(post.body)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    ArticleEditorialView(
                        post: post,
                        blocks: blocks,
                        isDraft: isDraft,
                        emptyBodyText: "暂无正文内容"
                    ) {
                        Haptics.light()
                        viewingCover = true
                    }
                    .motionSheetContent(index: 0)
                }
                .onAppear {
                    guard !didAnchorScroll else { return }
                    didAnchorScroll = true
                    if let targetID = MarkdownBlock.blockID(atUTF16Offset: focusUTF16Offset, in: blocks) {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 50_000_000)
                            proxy.scrollTo("md-block-\(targetID)", anchor: UnitPoint(x: 0.5, y: 0.24))
                        }
                    }
                }
            }
            .appPageBackground()
            .appNavigationTitle("预览")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Haptics.light()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    .accessibilityIdentifier("blog-preview-close")
                    .accessibilityLabel("关闭预览")
                }
            }
            .fullScreenCover(isPresented: $viewingCover) {
                if let url = post.imageURL {
                    MediaViewer(items: [MediaViewerItem(id: "preview-cover-\(post.id)", url: url)])
                }
            }
        }
        .environment(\.photoLightbox, nil)
    }
}

// MARK: - Native Inset-Grouped Article Metadata Inspector Sheet

private struct CompactChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
                .font(.system(size: 10.5, weight: .bold))
            configuration.title
        }
    }
}

@MainActor
private struct BlogArticleInfoSheet: View {
    @Binding var publishState: ContentStatusFilter
    @Binding var category: String
    @Binding var date: Date
    @Binding var slug: String
    @Binding var description: String
    @Binding var tags: [String]
    @Binding var coverSource: String
    @Binding var coverAlt: String
    @Binding var coverPickerItem: PhotosPickerItem?
    @Binding var selectedTemplateID: String?

    let isNewArticle: Bool
    let title: String
    let bodyText: String
    let estimatedReadingMinutes: Int
    let existingCategories: [String]
    let existingTags: [String]
    let sitePhotos: [WebsitePhoto]
    let isImportingCover: Bool
    let onApplyTemplate: (BlogMarkdownTemplate, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite

    @State private var availableCategories: [String]
    @State private var showingNewCategoryAlert = false
    @State private var newCategoryDraft = ""
    @State private var newTagInput = ""
    @State private var showsSitePhotoPicker = false
    @State private var viewingCover = false
    @State private var pendingTemplate: BlogMarkdownTemplate?
    @State private var activeAIRequest: AIWritingRequest?
    @State private var showsAISettings = false

    init(
        publishState: Binding<ContentStatusFilter>,
        category: Binding<String>,
        date: Binding<Date>,
        slug: Binding<String>,
        description: Binding<String>,
        tags: Binding<[String]>,
        coverSource: Binding<String>,
        coverAlt: Binding<String>,
        coverPickerItem: Binding<PhotosPickerItem?>,
        selectedTemplateID: Binding<String?>,
        isNewArticle: Bool,
        title: String,
        bodyText: String,
        estimatedReadingMinutes: Int,
        existingCategories: [String],
        existingTags: [String],
        sitePhotos: [WebsitePhoto],
        isImportingCover: Bool,
        onApplyTemplate: @escaping (BlogMarkdownTemplate, Bool) -> Void
    ) {
        self._publishState = publishState
        self._category = category
        self._date = date
        self._slug = slug
        self._description = description
        self._tags = tags
        self._coverSource = coverSource
        self._coverAlt = coverAlt
        self._coverPickerItem = coverPickerItem
        self._selectedTemplateID = selectedTemplateID
        self.isNewArticle = isNewArticle
        self.title = title
        self.bodyText = bodyText
        self.estimatedReadingMinutes = estimatedReadingMinutes
        self.existingCategories = existingCategories
        self.existingTags = existingTags
        self.sitePhotos = sitePhotos
        self.isImportingCover = isImportingCover
        self.onApplyTemplate = onApplyTemplate

        let initialCategory = category.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let seedCategories = existingCategories + (initialCategory.isEmpty ? [] : [initialCategory])
        self._availableCategories = State(
            initialValue: BlogCategoryRegistry.mergedCategories(with: seedCategories)
        )
    }

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var onAccent: Color { Color.adaptiveOnAccent(colorScheme) }

    private var trimmedCategory: String {
        category.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isInlineCategoryNew: Bool {
        let trimmed = trimmedCategory
        guard !trimmed.isEmpty else { return false }
        return !availableCategories.contains {
            $0.caseInsensitiveCompare(trimmed) == .orderedSame
        }
    }

    private var hasBody: Bool {
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasSummary: Bool {
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasCustomCover: Bool {
        let trimmed = coverSource.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.lowercased() != BlogPost.defaultImageSource
    }

    private var coverURL: URL? {
        let trimmed = coverSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("file://"), let local = URL(string: trimmed) {
            return local
        }
        return URL(string: trimmed, relativeTo: GitHubRepository.websiteURL)
            .map { WebsiteMedia.currentURL($0.absoluteURL) }
    }

    private var suggestedTags: [String] {
        let lowerActive = Set(tags.map { $0.lowercased() })
        return BlogPost.normalizeTags(existingTags + ["SwiftUI", "Linux", "Math", "AI", "笔记"])
            .filter { !lowerActive.contains($0.lowercased()) }
    }

    var body: some View {
        NavigationStack {
            Form {
                publishingSection
                    .motionSheetContent(index: 0)
                summarySection
                    .motionSheetContent(index: 1)
                tagsSection
                    .motionSheetContent(index: 2)
                coverSection
                    .motionSheetContent(index: 3)
                if isNewArticle {
                    templatesSection
                        .motionSheetContent(index: 4)
                }
            }
            .formStyle(.grouped)
            .appNavigationTitle("文章信息")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        commitInlineCategoryIfNeeded(playHaptics: false)
                        appendTagInput()
                        Haptics.light()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(accent)
                    .accessibilityIdentifier("blog-info-done")
                }
            }
            .onAppear {
                refreshAvailableCategories()
            }
            .onDisappear {
                commitInlineCategoryIfNeeded(playHaptics: false)
                appendTagInput()
            }
            .sheet(isPresented: $showsSitePhotoPicker) {
                SitePhotoPicker(photos: sitePhotos, limit: 1) { chosen in
                    if let first = chosen.first {
                        coverSource = first.src
                        if let alt = first.alt, !alt.isEmpty {
                            coverAlt = alt
                        }
                    }
                }
            }
            .sheet(item: $activeAIRequest) { request in
                AIResultSheet(request: request)
            }
            .sheet(isPresented: $showsAISettings) {
                NavigationStack {
                    AISettingsScreen(isPresentedInSheet: true)
                }
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
            .fullScreenCover(isPresented: $viewingCover) {
                if let url = coverURL {
                    MediaViewer(items: [MediaViewerItem(id: "info-cover", url: url)])
                }
            }
            .alert(
                "套用「\(pendingTemplate?.name ?? "")」模板？",
                isPresented: Binding(get: { pendingTemplate != nil }, set: { if !$0 { pendingTemplate = nil } }),
                presenting: pendingTemplate
            ) { template in
                Button("追加到正文末尾") {
                    onApplyTemplate(template, false)
                    pendingTemplate = nil
                    dismiss()
                }
                Button("替换当前正文", role: .destructive) {
                    onApplyTemplate(template, true)
                    pendingTemplate = nil
                    dismiss()
                }
                Button("取消", role: .cancel) {
                    pendingTemplate = nil
                }
            } message: { _ in
                Text("当前文章已有正文内容，可选择追加到末尾或替换当前正文。")
            }
            .alert("新建分类", isPresented: $showingNewCategoryAlert) {
                TextField("输入分类名称，如 随笔 / Swift", text: $newCategoryDraft)
                Button("取消", role: .cancel) {
                    newCategoryDraft = ""
                }
                Button("添加") {
                    let draft = newCategoryDraft
                    newCategoryDraft = ""
                    commitCategory(draft, playHaptics: true)
                }
                .disabled(newCategoryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("新建分类将自动保存，供后续文章与筛选复用。")
            }
        }
    }

    // MARK: - Grouped Sections

    private var publishingSection: some View {
        Section {
            Picker("发布状态", selection: $publishState) {
                Text("已发表").tag(ContentStatusFilter.published)
                Text("未发表").tag(ContentStatusFilter.unpublished)
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))

            DatePicker("发布日期", selection: $date, displayedComponents: .date)

            categoryRow

            if isNewArticle {
                HStack {
                    Text("路径标识")
                    Spacer(minLength: 12)
                    TextField("英文 slug（留空自动生成）", text: $slug)
                        .font(.subheadline.monospaced())
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            LabeledContent("篇幅估算") {
                Text("\(bodyText.count) 字符 · 约 \(estimatedReadingMinutes) 分钟")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("发布与归类")
        } footer: {
            Text(publishState == .published
                 ? "保存后将加入发布队列，可在首页一键推送至线上网站。"
                 : "保存为本地未发表草稿，随时可在博客列表继续编辑或上架。")
        }
    }

    private var categoryRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("分类")
                    .foregroundStyle(.primary)
                    .fixedSize()

                TextField("输入或选择分类", text: $category)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.primary)
                    .submitLabel(.done)
                    .onSubmit {
                        commitInlineCategoryIfNeeded(playHaptics: true)
                    }
                    .accessibilityIdentifier("blog-editor-category-field")

                if isInlineCategoryNew {
                    Button("添加") {
                        commitInlineCategoryIfNeeded(playHaptics: true)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(accent, in: Capsule())
                    .fixedSize()
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("blog-editor-category-inline-add")
                } else if !trimmedCategory.isEmpty {
                    Button {
                        Haptics.selection()
                        category = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除分类")
                    .accessibilityIdentifier("blog-editor-category-clear")
                }
            }

            EditorialFlowLayout(spacing: 7, lineSpacing: 7) {
                ForEach(availableCategories, id: \.self) { item in
                    let active = !trimmedCategory.isEmpty
                        && trimmedCategory.caseInsensitiveCompare(item) == .orderedSame
                    categoryChip(item, isSelected: active)
                }

                addCategoryChip
            }
        }
        .padding(.vertical, 4)
    }

    private func categoryChip(_ item: String, isSelected: Bool) -> some View {
        Button {
            Haptics.selection()
            category = isSelected ? "" : item
        } label: {
            Text(item)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(isSelected ? onAccent : .primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(
                    isSelected ? accent : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(isSelected ? "再次轻点清除分类" : "轻点选择此分类")
    }

    private var addCategoryChip: some View {
        Button {
            Haptics.light()
            newCategoryDraft = ""
            showingNewCategoryAlert = true
        } label: {
            Label("新建分类", systemImage: "plus")
                .labelStyle(CompactChipLabelStyle())
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(accent)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.025))
                )
                .overlay {
                    Capsule()
                        .strokeBorder(
                            accent.opacity(colorScheme == .dark ? 0.42 : 0.34),
                            style: StrokeStyle(lineWidth: 1, dash: [3.5, 2.5])
                        )
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("blog-editor-add-category")
        .accessibilityLabel("新建分类")
    }

    private var summarySection: some View {
        Section {
            TextField("输入文章摘要，将展示于列表卡片与文章导语中…", text: $description, axis: .vertical)
                .lineLimit(3...6)
                .font(.subheadline)

            if AISettingsStore.shared.isConfigured {
                Button {
                    runGenerateSummary()
                } label: {
                    Label("AI 生成文章摘要", systemImage: "sparkles")
                }
                .disabled(!hasBody)

                if hasSummary {
                    Button {
                        runPolishSummary()
                    } label: {
                        Label("AI 润色当前摘要", systemImage: "wand.and.sparkles")
                    }
                }
            } else {
                Button {
                    showsAISettings = true
                } label: {
                    Label("配置 AI 写作助手以自动生成摘要…", systemImage: "sparkles")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("摘要")
        }
    }

    private var tagsSection: some View {
        Section {
            if !tags.isEmpty {
                EditorialFlowLayout(spacing: 7, lineSpacing: 7) {
                    ForEach(tags, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text("#\(tag)")
                            Button {
                                Haptics.selection()
                                tags.removeAll { $0 == tag }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("移除标签 \(tag)")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(accent, in: Capsule())
                    }
                }
                .padding(.vertical, 4)
            }

            HStack(spacing: 10) {
                TextField("输入新标签，回车或逗号分隔", text: $newTagInput)
                    .submitLabel(.done)
                    .onSubmit { appendTagInput() }

                if !newTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("添加") { appendTagInput() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                        .buttonStyle(.plain)
                }
            }

            if !suggestedTags.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("历史与常用标签")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    EditorialFlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(suggestedTags.prefix(12), id: \.self) { candidate in
                            Button("+ #\(candidate)") {
                                Haptics.selection()
                                tags = BlogPost.normalizeTags(tags + [candidate])
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                in: Capsule()
                            )
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            if AISettingsStore.shared.isConfigured {
                Button {
                    runRecommendTags()
                } label: {
                    Label("AI 智能推荐标签", systemImage: "sparkles")
                }
                .disabled(!hasBody && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text("标签")
        }
    }

    private var coverSection: some View {
        Section {
            if isImportingCover {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在处理封面图片…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if hasCustomCover, let url = coverURL {
                let local = url.isFileURL ? url : offlineWebsite?.imageURL(for: url)
                if let local, local.pathExtension.lowercased() == "svg" {
                    DirectorySVG(url: local) { Color.clear }
                        .frame(maxWidth: .infinity)
                        .frame(height: 168)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                } else {
                    Button {
                        Haptics.light()
                        viewingCover = true
                    } label: {
                        Group {
                            if let local {
                                LocalPhotoImage(url: local, maximumPixelSize: 1_200)
                            } else {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image {
                                        image.resizable().scaledToFill()
                                    } else {
                                        Color.primary.opacity(0.05)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 168)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                                    lineWidth: 0.75
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                    .accessibilityLabel("预览封面图片")
                    .accessibilityHint("轻点全屏查看")
                }

                TextField("封面描述（Alt，可选）", text: $coverAlt)
                    .font(.subheadline)
            }

            let coverButtonTitle = hasCustomCover ? "从相册更换封面" : "从相册选择封面"
            PhotosPicker(selection: $coverPickerItem, matching: .images) {
                Label(coverButtonTitle, systemImage: "photo.on.rectangle")
            }

            Button {
                showsSitePhotoPicker = true
            } label: {
                Label("从照片墙选择封面", systemImage: "square.grid.2x2")
            }

            if hasCustomCover {
                Button(role: .destructive) {
                    Haptics.selection()
                    coverSource = BlogPost.defaultImageSource
                    coverAlt = BlogPost.defaultImageAlt
                } label: {
                    Label("移除封面图片", systemImage: "trash")
                }
            }
        } header: {
            Text("封面图片")
        }
    }

    private var templatesSection: some View {
        Section {
            ForEach(BlogMarkdownTemplate.presets) { template in
                let isSelected = selectedTemplateID == template.id
                Button {
                    selectTemplate(template)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: template.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(isSelected ? accent : .secondary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(templateSubtitle(template))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("起始模板")
        } footer: {
            Text("选择模板快速填充文章结构与推荐分类；若已写正文，可选择追加或替换。")
        }
    }

    private func templateSubtitle(_ template: BlogMarkdownTemplate) -> String {
        if template.defaultTags.isEmpty {
            return template.category
        }
        return "\(template.category) · " + template.defaultTags.map { "#\($0)" }.joined(separator: " ")
    }

    // MARK: - Inspector Helpers

    private func refreshAvailableCategories(including extra: String? = nil) {
        var seed = existingCategories
        let current = trimmedCategory
        if !current.isEmpty {
            seed.append(current)
        }
        if let extra {
            let cleaned = extra.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                seed.append(cleaned)
            }
        }
        availableCategories = BlogCategoryRegistry.mergedCategories(with: seed)
    }

    private func commitCategory(_ rawName: String, playHaptics: Bool) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let existingMatch = availableCategories.first {
            $0.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        let persisted = BlogCategoryRegistry.add(existingMatch ?? trimmed)
        let target = persisted ?? existingMatch ?? trimmed

        refreshAvailableCategories(including: target)
        let canonical = availableCategories.first {
            $0.caseInsensitiveCompare(target) == .orderedSame
        } ?? target
        category = canonical
        if playHaptics {
            Haptics.selection()
        }
    }

    private func commitInlineCategoryIfNeeded(playHaptics: Bool) {
        let trimmed = trimmedCategory
        guard !trimmed.isEmpty else { return }
        if isInlineCategoryNew {
            commitCategory(trimmed, playHaptics: playHaptics)
        } else if let canonical = availableCategories.first(where: {
            $0.caseInsensitiveCompare(trimmed) == .orderedSame
        }), category != canonical {
            category = canonical
            if playHaptics {
                Haptics.selection()
            }
        }
    }

    private func appendTagInput() {
        let parsed = BlogPost.parseTags(newTagInput)
        guard !parsed.isEmpty else { return }
        Haptics.selection()
        tags = BlogPost.normalizeTags(tags + parsed)
        newTagInput = ""
    }

    private func selectTemplate(_ template: BlogMarkdownTemplate) {
        Haptics.selection()
        let trimmedBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchesExistingPreset = BlogMarkdownTemplate.presets.contains {
            $0.body.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedBody
        }
        if trimmedBody.isEmpty || matchesExistingPreset {
            onApplyTemplate(template, true)
            dismiss()
        } else if !template.body.isEmpty {
            pendingTemplate = template
        } else {
            selectedTemplateID = template.id
        }
    }

    private func runGenerateSummary() {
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

    private func runPolishSummary() {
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

    private func runRecommendTags() {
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
            }
        }
    }
}
