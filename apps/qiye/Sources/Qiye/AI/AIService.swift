import Foundation
import Observation
import Security

/// Device-only Keychain storage for the AI provider API key (never synced to iCloud or UserDefaults).
struct AIAPIKeychain: Sendable {
    private let service = (Bundle.main.bundleIdentifier ?? "top.mmddskq.qiye") + ".ai-writing-assistant"
    private let account = "ai-api-key"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
    }

    func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    func save(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete()
            return
        }
        let values: [String: Any] = [
            kSecValueData as String: Data(trimmed.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let attrs = baseQuery.merging(values) { _, new in new }
            guard SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess else {
                throw AIWritingError.keychainUnavailable
            }
        } else if status != errSecSuccess {
            throw AIWritingError.keychainUnavailable
        }
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

struct AIProviderPreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let baseURL: String
    let suggestedModel: String

    static let presets: [AIProviderPreset] = [
        AIProviderPreset(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", suggestedModel: "deepseek-chat"),
        AIProviderPreset(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", suggestedModel: "gpt-4o-mini"),
        AIProviderPreset(id: "siliconflow", name: "硅基流动", baseURL: "https://api.siliconflow.cn/v1", suggestedModel: "Qwen/Qwen2.5-72B-Instruct"),
        AIProviderPreset(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", suggestedModel: "openai/gpt-4o-mini")
    ]
}

enum AIWritingError: LocalizedError, Sendable {
    case notConfigured
    case invalidEndpoint
    case invalidAPIKey
    case keychainUnavailable
    case http(Int, String?)
    case invalidResponse(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "请先在「个人中心 → AI 写作助手」中配置接口地址、模型与密钥。"
        case .invalidEndpoint:
            return "AI 接口地址必须是有效的 HTTPS 链接（例如 https://api.deepseek.com/v1）。"
        case .invalidAPIKey:
            return "API 密钥格式无效，不能包含空格或换行符。"
        case .keychainUnavailable:
            return "无法将密钥安全写入设备钥匙串，请稍后重试。"
        case .http(let status, let detail):
            let reason: String
            switch status {
            case 401, 403: reason = "API 密钥无效或没有访问权限"
            case 404: reason = "接口地址或模型名称不存在"
            case 429: reason = "请求过于频繁或账户额度不足"
            default: reason = "AI 服务返回 HTTP \(status)"
            }
            if let detail, !detail.isEmpty {
                return "\(reason)：\(detail)"
            }
            return reason
        case .invalidResponse(let message):
            return message
        case .network(let message):
            return message
        }
    }
}

@Observable @MainActor
final class AISettingsStore {
    static let shared = AISettingsStore()

    private static let baseURLKey = "qiye.ai.baseURL"
    private static let modelKey = "qiye.ai.model"
    private let keychain = AIAPIKeychain()

    private(set) var baseURL: String
    private(set) var model: String
    private(set) var hasAPIKey: Bool

    var isConfigured: Bool {
        !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && Self.endpoint(for: baseURL) != nil
            && hasAPIKey
    }

    init() {
        let defaults = UserDefaults.standard
        baseURL = defaults.string(forKey: Self.baseURLKey) ?? ""
        model = defaults.string(forKey: Self.modelKey) ?? ""
        hasAPIKey = keychain.read()?.isEmpty == false
    }

    func readAPIKey() -> String {
        keychain.read() ?? ""
    }

    /// Validates an OpenAI-compatible HTTPS base URL and appends `/chat/completions` when omitted.
    nonisolated static func endpoint(for base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            return nil
        }
        if !trimmed.hasSuffix("/chat/completions") {
            trimmed += "/chat/completions"
        }
        return URL(string: trimmed)
    }

    func save(baseURL rawBase: String, model rawModel: String, apiKey rawKey: String) throws {
        let cleanBase = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if !cleanBase.isEmpty && Self.endpoint(for: cleanBase) == nil {
            throw AIWritingError.invalidEndpoint
        }
        if cleanKey.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            throw AIWritingError.invalidAPIKey
        }

        let defaults = UserDefaults.standard
        if cleanBase.isEmpty { defaults.removeObject(forKey: Self.baseURLKey) }
        else { defaults.set(cleanBase, forKey: Self.baseURLKey) }

        if cleanModel.isEmpty { defaults.removeObject(forKey: Self.modelKey) }
        else { defaults.set(cleanModel, forKey: Self.modelKey) }

        try keychain.save(cleanKey)
        baseURL = cleanBase
        model = cleanModel
        hasAPIKey = !cleanKey.isEmpty
    }

    func clearAPIKey() {
        keychain.delete()
        hasAPIKey = false
    }

    /// One-token probe verifying URL, model, and API key with minimal token usage.
    func testConnection() async throws -> String {
        guard isConfigured else { throw AIWritingError.notConfigured }
        _ = try await AIStreamingClient.stream(
            system: "Reply with OK.",
            prompt: "ping",
            maxTokens: 1,
            onDelta: { _ in }
        )
        return "连接成功 · 模型 \(model) 可用"
    }
}

/// Streams OpenAI-compatible Chat Completions over SSE with automatic JSON fallback
/// and ~40ms delta coalescing so SwiftUI stays smooth during rapid token generation.
enum AIStreamingClient {
    private static let maxOutputCharacters = 120_000

    static func stream(
        system: String,
        prompt: String,
        maxTokens: Int? = nil,
        onDelta: @MainActor @escaping (String) -> Void
    ) async throws -> String {
        let (base, model, apiKey) = await MainActor.run {
            let store = AISettingsStore.shared
            return (store.baseURL, store.model, store.readAPIKey())
        }
        guard let url = AISettingsStore.endpoint(for: base),
              !model.isEmpty, !apiKey.isEmpty else {
            throw AIWritingError.notConfigured
        }

        var payload: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": prompt]
            ]
        ]
        if let maxTokens, maxTokens > 0 {
            payload["max_tokens"] = maxTokens
        }

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            throw AIWritingError.invalidResponse("无法编码 AI 请求内容，请检查输入文字。")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let err as URLError where err.code == .cancelled {
            throw CancellationError()
        } catch let err as URLError where err.code == .timedOut {
            throw AIWritingError.network("AI 请求超时，请检查网络或更换响应更快的模型。")
        } catch {
            throw AIWritingError.network("网络连接失败，请检查网络与 AI 接口地址。")
        }

        guard let http = response as? HTTPURLResponse else {
            throw AIWritingError.invalidResponse("无法解析 AI 服务器响应。")
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let isEventStream = contentType.contains("text/event-stream")

        if http.statusCode != 200 || !isEventStream {
            var raw = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                raw.append(byte)
                if raw.count >= 256 * 1024 { break }
            }
            if http.statusCode != 200 {
                throw AIWritingError.http(http.statusCode, serverErrorMessage(from: raw))
            }
            if let message = extractFullMessage(from: raw) {
                await onDelta(message)
                return message
            }
            if let errMsg = serverErrorMessage(from: raw) {
                throw AIWritingError.invalidResponse(errMsg)
            }
            throw AIWritingError.invalidResponse("无法识别的响应格式，请确认接口兼容 OpenAI Chat Completions。")
        }

        var accumulated = ""
        var pendingBuffer = ""
        var lastFlush = Date()

        func flushBuffer(force: Bool = false) async {
            guard !pendingBuffer.isEmpty else { return }
            let now = Date()
            guard force || now.timeIntervalSince(lastFlush) >= 0.04 else { return }
            let chunk = pendingBuffer
            pendingBuffer = ""
            lastFlush = now
            await onDelta(chunk)
        }

        do {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.hasPrefix("data:") else { continue }
                var value = String(trimmed.dropFirst(5))
                if value.hasPrefix(" ") { value.removeFirst() }
                if value == "[DONE]" { break }

                guard let data = value.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                if json["error"] != nil {
                    let message = serverErrorMessage(from: data) ?? "AI 服务返回流式错误，请稍后重试。"
                    throw AIWritingError.invalidResponse(message)
                }
                if let choices = json["choices"] as? [[String: Any]],
                   let first = choices.first,
                   let delta = first["delta"] as? [String: Any],
                   let content = delta["content"] as? String,
                   !content.isEmpty {
                    if accumulated.count + content.count > maxOutputCharacters {
                        throw AIWritingError.invalidResponse("AI 输出过长，请缩小生成范围后重试。")
                    }
                    accumulated += content
                    pendingBuffer += content
                    await flushBuffer()
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let err as AIWritingError {
            throw err
        } catch let err as URLError where err.code == .cancelled {
            throw CancellationError()
        } catch {
            if accumulated.isEmpty {
                throw AIWritingError.network("流式传输中断，请检查网络连接后重试。")
            }
        }

        await flushBuffer(force: true)
        return accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractFullMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else { return nil }
        return content
    }

    private static func serverErrorMessage(from data: Data) -> String? {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let message: String?
        if let err = json["error"] as? [String: Any] {
            message = err["message"] as? String
        } else {
            message = json["error"] as? String ?? json["message"] as? String
        }
        guard let text = message?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text.count > 160 ? String(text.prefix(160)) + "…" : text
    }
}

/// Curated Chinese prompts for Qiye's blog and talk writing workflows.
enum AIWritingPrompts {
    static let maxInputLength = 24_000

    static let blogSystem = """
    你是一位细腻专业的中文博客写作助手。严格只输出结果本身，不要任何解释、前言、多余标题、引号或外层代码围栏。保持原文中的 Markdown 语法、链接、图片、LaTeX 公式与代码块不被破坏，不编造事实。
    """

    static let talkSystem = """
    你是一位自然克制的中文个人说说与灵感记录助手。严格只输出结果本身，不要任何解释或前言。保留作者真实口吻，不过度华丽或营销化，保留或恰当使用 #标签 格式。
    """

    private static func clip(_ text: String) -> String {
        guard text.count > maxInputLength else { return text }
        return String(text.prefix(maxInputLength)) + "\n\n（后文过长已省略）"
    }

    static func blogSummary(title: String, body: String) -> String {
        "请为下面这篇博客文章写一段用于文章列表的摘要：80～140 字，一段话，自然克制，不使用 Markdown，不以“本文”开头。\n\n标题：\(title)\n\n正文：\n\(clip(body))"
    }

    static func blogPolishSummary(title: String, summary: String) -> String {
        "润色下面这段博客文章摘要：保持原意与相近长度，语言更精炼流畅，不使用 Markdown。\n\n标题：\(title)\n\n摘要：\n\(summary)"
    }

    static func blogRecommendTags(title: String, category: String, body: String, existingTags: [String]) -> String {
        let existingHint = existingTags.isEmpty ? "" : "\n站点已有参考标签（可优先复用匹配的）：\(existingTags.prefix(20).joined(separator: "、"))"
        return "请根据下面文章提炼 3～5 个简洁精准的文章标签（中文或常见英文技术词，不含 # 号），只输出用英文逗号分隔的标签列表（例如：SwiftUI, Markdown, 工程实践），不要任何解释。\(existingHint)\n\n标题：\(title)\n分类：\(category)\n\n正文：\n\(clip(body))"
    }

    static func blogSuggestTitle(title: String, body: String) -> String {
        "请根据下面的草稿内容，给出 1 个更清晰、准确且有吸引力的博客标题。只输出标题文字本身，不加书名号或引号。\n\n当前标题：\(title)\n\n正文：\n\(clip(body))"
    }

    static func blogPolishBody(_ text: String) -> String {
        "润色下面的 Markdown 文本：修正错别字、标点和语病，让表达更流畅自然；严格保持作者语气、段落结构、所有 Markdown 语法、LaTeX 公式与代码块不变，不要增删观点。\n\n\(clip(text))"
    }

    static func blogContinue(title: String, beforeCursor: String) -> String {
        let context = beforeCursor.count > maxInputLength ? String(beforeCursor.suffix(maxInputLength)) : beforeCursor
        return "下面是一篇博客文章（Markdown）在光标之前的内容。请顺着作者的语气和思路自然续写 1～3 段，只输出新增的内容，保持 Markdown 风格一致。\n\n标题：\(title)\n\n\(context)"
    }

    static func blogCustom(instruction: String, title: String, selection: String?, fullBody: String) -> String {
        if let selection, !selection.isEmpty {
            return "指令：\(instruction)\n\n请按指令处理下面选中的文本，只输出处理后的结果，保留原有 Markdown 语法：\n\n\(clip(selection))"
        }
        return "指令：\(instruction)\n\n以下是文章标题与当前正文，仅供参考；请只输出可以直接插入光标处的 Markdown 内容。\n\n标题：\(title)\n\n\(clip(fullBody))"
    }

    static func talkPolish(_ text: String) -> String {
        "润色下面这条个人说说：保持真实自然的个人口吻与原有 #标签，修正错别字和不通顺之处，不要强行扩写。\n\n\(text)"
    }

    static func talkExpand(_ text: String) -> String {
        "在保持自然真实口吻的前提下，稍微丰富下面这条说说的画面感与细节（控制在 2～4 句以内），保留原有 #标签。\n\n\(text)"
    }

    static func talkRecommendTags(text: String, existingTags: [String]) -> String {
        let hint = existingTags.isEmpty ? "" : "\n已有常用标签：\(existingTags.prefix(20).map { "#\($0)" }.joined(separator: " "))"
        return "根据下面这条说说提炼 2～4 个简短的 #标签，只输出以空格分隔的 #标签（例如：#日常 #效率 #灵感），不要任何多余文字。\(hint)\n\n\(text)"
    }

    static func talkCustom(instruction: String, text: String) -> String {
        "指令：\(instruction)\n\n参考说说原文（若为空则直接按指令撰写），只输出可直接发表的说说文字：\n\n\(text)"
    }
}
