import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Which chat protocol a cloud endpoint speaks.
public enum CloudProvider: String, Codable, CaseIterable, Identifiable {
    case auto, openAI, anthropic
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .auto: return "自动"
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic"
        }
    }

    /// "auto" is decided from the host name; anything not obviously Anthropic is treated as OpenAI-compatible.
    public static func resolved(_ provider: CloudProvider, baseURL: String) -> CloudProvider {
        if provider != .auto { return provider }
        return baseURL.lowercased().contains("anthropic") ? .anthropic : .openAI
    }
}

/// Wire formats for chat and model listing. Pure functions so they are unit-tested off-device.
public enum CloudWire {
    public struct ChatInput {
        public var provider: CloudProvider
        public var baseURL: String
        public var apiKey: String
        public var model: String
        public var system: String
        public var user: String
        public var feedback: [String]
        public var maxTokens = 4096

        public init(provider: CloudProvider, baseURL: String, apiKey: String, model: String, system: String, user: String, feedback: [String] = []) {
            self.provider = provider; self.baseURL = baseURL; self.apiKey = apiKey; self.model = model
            self.system = system; self.user = user; self.feedback = feedback
        }
    }

    static func trimmedBase(_ baseURL: String) -> String {
        var s = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        // Accept a full endpoint pasted from the docs.
        for suffix in ["/chat/completions", "/messages"] where s.hasSuffix(suffix) { s.removeLast(suffix.count) }
        return s
    }

    /// Chat-completions or Messages endpoint, tolerating a base with or without "/v1".
    public static func chatURL(provider: CloudProvider, baseURL: String) -> URL? {
        let base = trimmedBase(baseURL)
        guard !base.isEmpty else { return nil }
        switch provider {
        case .anthropic:
            return URL(string: base + (base.hasSuffix("/v1") ? "/messages" : "/v1/messages"))
        case .openAI, .auto:
            return URL(string: base + "/chat/completions")
        }
    }

    public static func modelsURL(provider: CloudProvider, baseURL: String) -> URL? {
        let base = trimmedBase(baseURL)
        guard !base.isEmpty else { return nil }
        switch provider {
        case .anthropic:
            return URL(string: base + (base.hasSuffix("/v1") ? "/models" : "/v1/models"))
        case .openAI, .auto:
            return URL(string: base + "/models")
        }
    }

    public static func chatRequest(_ input: ChatInput) -> URLRequest {
        let url = chatURL(provider: input.provider, baseURL: input.baseURL) ?? URL(string: "https://invalid.local")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        let question = input.feedback.isEmpty
            ? input.user
            : input.user + "\n\nResult of your previous attempt: " + input.feedback.joined(separator: "; ")
                + ". Fix the failed ones (check the bone and layer names) and answer again with the complete corrected action list."
        if input.provider == .anthropic {
            req.setValue(input.apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "model": input.model,
                "max_tokens": input.maxTokens,
                "temperature": 0.3,
                "system": input.system,
                "messages": [["role": "user", "content": question]],
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        } else {
            req.setValue("Bearer \(input.apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "model": input.model,
                "temperature": 0.3,
                "messages": [
                    ["role": "system", "content": input.system],
                    ["role": "user", "content": question],
                ],
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    public static func modelsRequest(provider: CloudProvider, baseURL: String, apiKey: String) -> URLRequest? {
        guard let url = modelsURL(provider: provider, baseURL: baseURL) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 25
        // Match the chat request: a successful listing must test the same protocol.
        if CloudProvider.resolved(provider, baseURL: baseURL) == .anthropic {
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    /// The assistant's text from either response shape.
    public static func extractText(provider: CloudProvider, data: Data) throws -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlannerError.parse("response is not a JSON object")
        }
        if provider == .anthropic {
            guard let parts = obj["content"] as? [[String: Any]] else { throw PlannerError.parse("no content") }
            return parts.filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined()
        }
        guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first else {
            throw PlannerError.parse("no choices")
        }
        let message = first["message"] as? [String: Any] ?? [:]
        if let s = message["content"] as? String { return s }
        if let parts = message["content"] as? [[String: Any]] {
            return parts.compactMap { ($0["text"] as? String) ?? (($0["content"] as? String)) }.joined()
        }
        if let s = first["text"] as? String { return s }
        throw PlannerError.parse("no message content")
    }

    /// Model ids from {"data":[{"id":…}]}, a bare array, or {"models":[{"name":…}]}.
    public static func parseModels(data: Data) -> [String] {
        let obj = try? JSONSerialization.jsonObject(with: data)
        var items: [Any] = []
        if let list = obj as? [Any] { items = list }
        else if let dict = obj as? [String: Any] {
            if let list = dict["data"] as? [Any] { items = list }
            else if let list = dict["models"] as? [Any] { items = list }
        }
        var out: [String] = []
        var seen = Set<String>()
        for value in items {
            let item = value as? [String: Any] ?? [:]
            let raw = (value as? String) ?? (item["id"] as? String) ?? (item["name"] as? String) ?? (item["model"] as? String)
            guard let id = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty, seen.insert(id).inserted else { continue }
            out.append(id)
        }
        return out
    }

    /// Picks a chat model from a list: skips embeddings / speech / image models, prefers well-known chat families.
    public static func pickModel(_ names: [String]) -> String? {
        let skipped = ["embed", "tts", "whisper", "audio", "image", "img", "rerank", "realtime", "moderation", "transcri", "speech", "sora", "veo", "dall"]
        let chat = names.filter { n in let l = n.lowercased(); return !skipped.contains { l.contains($0) } }
        guard !chat.isEmpty else { return nil }
        let preferred = ["glm-5", "glm-4.7", "glm-4.6", "glm-4.5", "claude-sonnet", "claude-opus", "claude-haiku", "gpt-5", "gpt-4.1", "gpt-4o",
                         "deepseek-chat", "deepseek-v", "deepseek-r", "qwen", "kimi", "gemini", "glm", "claude", "gpt", "deepseek"]
        for key in preferred {
            if let hit = chat.first(where: { $0.lowercased().contains(key) }) { return hit }
        }
        return chat.first
    }
}
