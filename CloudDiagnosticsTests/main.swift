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
print("Cloud diagnostics tests passed")
