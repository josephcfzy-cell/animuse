import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// CloudWire only needs this production error enum; the complete app is built separately.
enum PlannerError: Error { case notConfigured, unavailable, badStatus(String), empty, parse(String) }
func require(_ result: @autoclosure () -> Bool, _ label: String) {
    if !result() { fatalError(label) }
}
let open = "https://api.openai.com"
let claude = "https://api.anthropic.com"
let glm = "https://open.bigmodel.cn/api/coding/paas/v4"
require(CloudWire.modelsURL(provider: .auto, baseURL: claude)?.absoluteString == claude + "/v1/models", "auto Anthropic URL")
require(CloudWire.modelsURL(provider: .openAI, baseURL: open)?.absoluteString == open + "/v1/models", "OpenAI official root")
require(CloudWire.chatURL(provider: .openAI, baseURL: glm + "/models")?.absoluteString == glm + "/chat/completions", "custom API prefix")
require(CloudWire.modelsURL(provider: .anthropic, baseURL: claude + "/v1/messages/")?.absoluteString == claude + "/v1/models", "full endpoint")
require(CloudWire.modelsURL(provider: .openAI, baseURL: open + "?key=secret") == nil, "query credentials")
require(CloudWire.modelsURL(provider: .openAI, baseURL: "api.openai.com") == nil, "missing scheme")
let req = CloudWire.modelsRequest(provider: .auto, baseURL: claude, apiKey: "fixture-key")!
require(req.value(forHTTPHeaderField: "x-api-key") == "fixture-key", "Anthropic authentication")
require(req.value(forHTTPHeaderField: "Authorization") == nil, "wrong auth header")
let http = HTTPURLResponse(url: req.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
let error = Data(#"{"error":{"type":"permission_error","code":"1234","message":"fixture-key and private user text"}}"#.utf8)
let summary = CloudWire.responseDiagnostic(http, data: error)
require(summary.contains("HTTP 403") && summary.contains("permission_error") && summary.contains("1234"), "status and safe error metadata")
require(!summary.contains("fixture-key") && !summary.contains("private user text"), "no server message")
require(CloudWire.responseDiagnostic(http, data: Data("<html>secret</html>".utf8)).contains("非 JSON"), "HTML gateway response")
require(CloudWire.errorDiagnostic(URLError(.timedOut)).contains("超时"), "timeout classification")
require(!CloudWire.endpointDiagnostic(URL(string: "https://user:secret@example.com/private-secret/v1/models?key=hidden")).contains("secret"), "endpoint privacy")
require(CloudWire.parseModels(data: Data(#"{"data":[{"id":"a"},{"id":"a"},{"id":"b"}]}"#.utf8)) == ["a","b"], "model list deduplication")
require(!DiagLog.redacted("x-api-key: fixture-secret").contains("fixture-secret"), "header redaction")
require(CloudWire.trimmedBase(glm + "/chat/completions/") == glm, "StudioDispatch compatibility")
require(CloudWire.trimmedBase(open + "/v1/responses") == open + "/v1/responses", "preserve Responses endpoint")
// Offline wire contract, not evidence of live model access or visual quality.
// Construct the actual app request, but never hand a request to a URLSession.
func checkZhipuArtWire() throws {
    let base = "https://open.bigmodel.cn/api/anthropic"
    typealias Preset = CloudWire.GLM54Messages
    require(Preset.matches(.anthropic,base,"glm-5.4") &&
            Preset.matches(.auto,Preset.address+"/messages","GLM-5.4"),"GLM Messages accepts base and endpoint")
    require(!Preset.matches(.anthropic,"https://example.invalid/api/anthropic/v1",Preset.model) &&
            !Preset.matches(.openAI,Preset.address,Preset.model) &&
            !Preset.matches(.anthropic,Preset.address,"another-model") &&
            !Preset.matches(.anthropic,Preset.address+"/proxy",Preset.model),"scope GLM defaults to the selected service")
    var probe=CloudWire.ChatInput(provider:.anthropic,baseURL:Preset.address,apiKey:"dummy-offline-only",
                                  model:Preset.model,system:"test",user:"测绘")
    probe.generation = .init(reasoning:.standard,requiredMaxTokens:Preset.outputBudget)
    let message=CloudWire.chatRequest(probe)
    let content=try JSONSerialization.jsonObject(with:message.httpBody ?? Data()) as? [String:Any]
    require(message.url?.absoluteString==base+"/v1/messages" &&
            content?["model"] as? String=="glm-5.4" && content?["max_tokens"] as? Int==16384 &&
            message.value(forHTTPHeaderField:"x-api-key")=="dummy-offline-only","GLM Messages preset sends an explicit request budget")
    let contract = "Return one editable native art block as JSON."
    let brief = "画一片石壁。"
    let drawing = ##"{"id":"cliff","name":"石壁","marks":[{"path":"M 4 8 L 24 5 L 19 21 Z","fill":"#736655"}]}"##
    for provider in [CloudProvider.anthropic, .auto] {
        let resolved = CloudProvider.resolved(provider, baseURL: base)
        require(resolved == .anthropic, "Zhipu path must select Anthropic wire")
        var input = CloudWire.ChatInput(provider: provider, baseURL: base, apiKey: "dummy-offline-only",
                                        model: "glm-5.4", system: contract, user: brief)
        input.drawingJSON = true
        require(CloudWire.chatRequest(input).httpBody == nil, "missing required Anthropic output limit")
        input.generation = .init(requiredMaxTokens: 4096) // fixture value, not a provider specification
        let req = CloudWire.chatRequest(input)
        require(req.url?.absoluteString == base + "/v1/messages" && req.httpMethod == "POST", "Zhipu Messages route")
        require(req.value(forHTTPHeaderField: "x-api-key") == "dummy-offline-only" &&
                req.value(forHTTPHeaderField: "Authorization") == nil &&
                req.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01", "Zhipu Messages headers")
        guard let data = req.httpBody,
              let body = try JSONSerialization.jsonObject(with: data) as? [String:Any] else { fatalError("missing request JSON") }
        require(body["model"] as? String == "glm-5.4" && body["max_tokens"] as? Int == 4096, "Zhipu model and output budget")
        require(body["system"] as? String == AnimuseTaskManual.cloud + contract, "manual must precede art contract exactly once")
        require(body["messages"] as? [[String:String]] == [["role":"user","content":brief]], "separate user input")
        require(body["response_format"] == nil, "OpenAI-only JSON option leaked into Anthropic")
        let response = try JSONSerialization.data(withJSONObject:[
            "type":"message", "stop_reason":"end_turn", "content":[
                ["type":"thinking", "thinking":"fixture ignored", "text":"not art"],
                ["type":"text", "text":drawing]
            ]
        ])
        let returned = try CloudWire.extractText(provider: resolved, data: response)
        require(returned == drawing && !CloudWire.stoppedAtLimit(provider: resolved, data: response),
                "return only the native block's JSON text, never auxiliary blocks")
    }
}
try checkZhipuArtWire()
print("Cloud diagnostics tests passed (including offline glm-5.4 Anthropic Messages art contract)")
