#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends through the real sendChat -> CloudPlanner -> CloudWire stack. Only
/// the HTTP transport is replaced; the injected fixture has no real endpoint.
private final class TaskChatTransport: URLProtocol {
    @MainActor static var packets: [(system:String,user:String)] = []
    @MainActor static var whileSending: (() -> Void)?
    @MainActor static var responseText = #"{"actions":[],"reply":"PRIVATE_ASSISTANT_TRANSCRIPT"}"#
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        // The Anthropic wire reads the model listing before its first request.
        if serveFixtureModelListing() { return }
        Task { @MainActor in
            guard let url = request.url, url.host == "example.invalid",
                  let body = fixtureUploadBody(request), let object = try? JSONSerialization.jsonObject(with:body) as? [String:Any],
                  let messages = object["messages"] as? [[String:Any]],
                  let user = messages.last?["content"] as? String, messages.last?["role"] as? String == "user",
                  let system = object["system"] as? String ?? messages.first?["content"] as? String,
                  let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)
            else { client?.urlProtocol(self,didFailWithError:URLError(.badURL)); return }
            Self.packets.append((system,user))
            Self.whileSending?()
            let result: [String:Any] = url.path.hasSuffix("/messages")
                ? ["content":[["type":"text","text":Self.responseText]]]
                : ["choices":[["message":["content":Self.responseText]]]]
            client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:result))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

extension StudioChatTests {
    @MainActor static func taskConversation() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TaskChatTransport.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        for provider in [CloudProvider.openAI,.anthropic] {
            TaskChatTransport.packets = []
            let model = CloudPlanner(baseURL:"https://example.invalid/v1",apiKey:"test-token",
                                     model:"fixture",provider:provider,session:session)
            let vm = AppModel()
            vm.cloudAPIKey = model.apiKey; vm.cloudBaseURL = model.baseURL; vm.cloudProvider = provider
            vm.plannerKind = .cloud; vm.taskTestPlanner = model
            let original = vm.activeChatSessionID, stage = vm.project
            let first = "月夜森林，小狐狸一直戴蓝围巾", adjust = "把夜景改成雨夜"
            TaskChatTransport.whileSending = {
                check(!vm.newChatSession() && !vm.clearCurrentChatSession(),"no switching while planner runs")
            }
            await vm.sendChat(first)
            TaskChatTransport.whileSending = nil
            check(TaskChatTransport.packets.last?.user == first,"fresh task sends one current request")
            await vm.sendChat("只用本机，内部试验甲")
            await vm.sendChat("不要上传，内部试验乙")
            check(TaskChatTransport.packets.count == 1,"local turns bypass remote transport")
            vm.chatMessages.append(.init(role:.user,text:"附件 /local/HIDDEN_FILE.png"))
            vm.chatDraft = "PRIVATE_DRAFT"
            await vm.sendChat(adjust)
            let packet = TaskChatTransport.packets.last
            check(packet?.user.hasSuffix(adjust) == true && packet?.user.contains(first) == true &&
                  packet?.system.contains(first) == false,"task facts only in user reference")
            check(!["PRIVATE_ASSISTANT_TRANSCRIPT","PRIVATE_DRAFT","内部试验","HIDDEN_FILE"].contains(where:{
                packet?.user.contains($0) == true || packet?.system.contains($0) == true
            }),"transcript and private turns excluded")
            check(vm.newChatSession() && vm.project == stage,"new task does not mutate canvas")
            await vm.sendChat("让它慢一点")
            check(TaskChatTransport.packets.last?.user == "让它慢一点","same canvas different task no reference")
            check(vm.selectChatSession(original),"switch back to original task")
            await vm.sendChat("保持蓝围巾")
            let old = TaskChatTransport.packets.last?.user ?? ""
            check(old.contains(first) && old.contains(adjust) && !old.contains("让它慢一点"),"A remembers A only")
            vm.chatCloudScope = UUID()
            await vm.sendChat("换一个雨夜")
            check(TaskChatTransport.packets.last?.user == "换一个雨夜","changed account cannot inherit")
            check(vm.clearCurrentChatSession(),"clear current session")
            await vm.sendChat("继续")
            check(TaskChatTransport.packets.last?.user == "继续","clear removes references")
        }
    }
}
#endif
