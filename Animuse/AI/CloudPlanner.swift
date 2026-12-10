import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol Planner {
    var name: String { get }
    func plan(prompt: String, context: PlannerContext) async throws -> PlanSpec
}

/// Shared instructions describing bones / layers / presets for any LLM planner.
public enum PlannerPrompts {
    public static func shared(_ context: PlannerContext) -> String {
        let presets = MotionLibrary.catalog.map { "\($0.name): \($0.description)" }.joined(separator: "\n")
        return """
        You are the animation director of a 2D cut-out animation app (think Moho / Spine). A rigged character exists already.
        Convert the user's request into animation actions for the existing bones and layers. Use the motion presets whenever one fits,
        because presets contain proper anticipation and follow-through; use "raw" keyframes only for things no preset covers.
        Bones (name): \(context.boneNames.joined(separator: ", "))
        Layers (name): \(context.layerNames.joined(separator: ", "))
        Presets:
        \(presets)
        Clip length: \(context.duration) s at \(context.fps) fps. Coordinate system: x right, y down.
        \(context.scene.isEmpty ? "" : "On stage now: \(context.scene)")
        The user only types requests and never edits by hand: when the request is about exporting, saving, opening projects,
        importing files, undoing, clip length, colours, size or position, use the chat-level presets instead of inventing keyframes.
        When asked what is possible, answer with a short "reply" and an empty action list (or the help preset).
        """
    }
}

public final class CloudPlanner: Planner {
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public let name = "Cloud"
    private let session: URLSession

    public init(baseURL: String, apiKey: String, model: String, session: URLSession = .shared) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.model = model; self.session = session
    }

    public var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespaces).isEmpty && !apiKey.isEmpty && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var endpoint: URL? {
        var s = baseURL.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/chat/completions") { return URL(string: s) }
        return URL(string: s + "/chat/completions")
    }

    public static let example = """
    {"title":"greeting","clearFirst":false,"actions":[
     {"preset":"gradient","start":0,"color":"#0B1D3A","color2":"#2B1055","value":90},
     {"preset":"particles","start":0,"shape":"stars","repeatCount":40},
     {"preset":"text","start":0.1,"text":"Hello!","size":140,"color":"#FFFFFF","y":420,"duration":1},
     {"preset":"blink","target":"eyes","start":0,"duration":3,"repeatCount":3},
     {"preset":"talk","target":"mouth","start":0.2,"duration":2},
     {"preset":"wave","target":"arm_l_fore","start":0.3,"duration":1.6,"repeatCount":3,"side":"left"},
     {"preset":"effect","target":"","shape":"glow","color":"#9FD8FF","start":0},
     {"preset":"raw","target":"head","start":0.3,"duration":0.6,"hold":0.5,"rotate":-8}]}
    """

    public static func systemPrompt(context: PlannerContext) -> String {
        PlannerPrompts.shared(context) + "\n\n" + PlanSchema.description + "\nExample:\n" + example
    }

    public func plan(prompt: String, context: PlannerContext) async throws -> PlanSpec {
        guard isConfigured, let url = endpoint else { throw PlannerError.notConfigured }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 90
        var messages: [[String: String]] = [
            ["role": "system", "content": Self.systemPrompt(context: context)],
            ["role": "user", "content": prompt],
        ]
        if !context.feedback.isEmpty {
            messages.append(["role": "user", "content": "Result of your previous attempt: " + context.feedback.joined(separator: "; ")
                + ". Fix the failed ones (check the bone and layer names) and answer again with the complete corrected action list."])
        }
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "messages": messages,
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PlannerError.badStatus("no HTTP response") }
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(String(data: data, encoding: .utf8)?.prefix(300) ?? "")
            throw PlannerError.badStatus("\(http.statusCode) \(snippet)")
        }
        struct ChatResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { var content: String? }
                var message: Message
            }
            var choices: [Choice]
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content, !content.isEmpty else { throw PlannerError.empty }
        return try PlanParser.parse(content)
    }
}
