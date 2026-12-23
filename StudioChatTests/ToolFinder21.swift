import Foundation

extension StudioChatTests {
    @MainActor static func toolFinder21() async throws {
        let initial = total, previous = failures.count
        try restrictedAgentEditDirectory()
        let all = StudioToolFinder.entries
        check(Set(all.map(\.id)) == Set(StudioToolScope.contracts.keys),"A05 finder indexed exactly executable scoped edits")
        check(!all.contains { ActionApplier.appPresets.contains($0.id) },"A05 finder excludes authority-bearing effects")
        let found = StudioToolFinder.matches("样式")
        check(found.count >= StudioToolFinder.pageSize,"A05 fixture covers realistic multi-command category")
        check(StudioToolFinder.matches("style_link").first?.id == "style_link","A05 exact IDs rank above related contract text")
        check(StudioToolFinder.matches("关联共享样式").first?.id == "style_link","A05 exact labels rank above related text")
        for entry in all {
            check(StudioToolFinder.id(entry.id) == entry.id,"A05 stable ID roundtrip " + entry.id)
            let collisions = StudioToolFinder.titles[StudioToolFinder.folded(entry.title)] ?? []
            if collisions.count == 1 { check(StudioToolFinder.id(entry.title) == entry.id,"A05 unambiguous name resolves exact ID " + entry.id) }
            else { check(StudioToolFinder.id(entry.title) == nil,"A05 ambiguous name doesn't select executor " + entry.title) }
        }
        for malformed in ["查找AI工具 a;b","查找 AI 工具 a/b","查找ai工具","检查AI工具 a/b","检查AI工具 " + String(repeating:"某",count:120)] {
            let p = StudioDiscovery.localPlan(malformed)
            check(p?.actions.isEmpty == true && p?.reply.isEmpty == false,"A05 malformed read stays local and refuses")
        }
        let p1 = try XCToolPlan("查找AI工具 样式")
        let p2 = try XCToolPlan("查找AI工具 样式 第2页")
        let p3 = try XCToolPlan("检查AI工具 关联共享样式")
        check(p1.shape == "tool_lookup" && p2.target == "样式 第2页" && p3.target == "style_link","A05 finder strict typed lookup")
        let pg1 = StudioDiscovery.answer(p1,in:Project())
        let pg2 = StudioDiscovery.answer(p2,in:Project())
        let listing = { (v:String) in v.split(separator:"\n").filter { $0.hasPrefix("- ") }.map(String.init) }
        check(listing(pg1).count == StudioToolFinder.pageSize && !listing(pg2).isEmpty &&
              Set(listing(pg1)).isDisjoint(with:Set(listing(pg2))),"A05 deterministic disjoint pages")
        check(pg1.contains("查找AI工具 样式 第2页") && pg2.contains("详情：检查AI工具"),"A05 readable pagination and detail route")
        let detail = StudioDiscovery.answer(p3,in:Project())
        check(detail.contains("needs_shared_style") && detail.contains("requiresReview"),"A05 actual project gate before any selected tool")
        let body = "新建共享样式 黄昏 填色:#FA7534；关联共享样式 窗口 0 黄昏 填色"
        let command = "仅用工具 新建共享样式，关联共享样式：" + body
        if case .selected(let scope) = StudioToolScope.parse(command) {
            check(scope.ids == ["style_new","style_link"] && scope.body == body,"A05 aliases canonicalize exact ordered IDs")
            let brief = StudioDeviceBrief.make(prompt:command,context:PlannerContext(project:Project()))
            check(brief?.instructions.contains("style_new, style_link") == true,"A05 Apple planner contract uses canonical IDs")
        } else { check(false,"A05 unambiguous alias sequence") }
        #if ANIMUSE_CONTROLLER_HOST
        for chat in [true,false] {
            let vm = AppModel()
            var source = Project(name:"窗灯")
            source.canvasWidth = 320; source.canvasHeight = 180; source.fps = 24; source.duration = 2
            let bounds = Rect(center:Vec2(100,85),size:Vec2(120,90))
            let art = VectorArt(shapes:[VectorShape(fillHex:"#23354C",commands:Shapes.rect(bounds))])
            source.layers = [Layer(name:"窗口",kind:.vector,art:art,pivot:bounds.center,bounds:bounds)]
            vm.project = source; vm.plannerKind = .cloud
            func send(_ s:String) async {
                if chat { await vm.sendChat(s) } else { await vm.generateAnimation(s,inChat:false) }
            }
            await send("查找 AI 工具 样式")
            if let handoff = vm.pendingStudioHandoff, case .inspection(let actual) = handoff.kind {
                check(actual == StudioDiscovery.answer(p1,in:source) && vm.lookupCount == 0 && vm.project == source,"A05 both controllers search locally even with cloud selected")
                vm.finishStudioHandoff(handoff,confirm:false)
            } else { check(false,"A05 no local finder handoff"); continue }
            vm.plannerKind = .builtin
            await send(command)
            guard let draft = vm.pendingStudioReview else { check(false,"A05 aliases did not get review"); continue }
            check(draft.plan.actions.map(\.preset) == ["style_new","style_link"] && vm.project == source,
                  "A05 alias target writes only to exact preview")
            vm.finishStudioReview(draft,apply:true)
            let changed = vm.project
            check(changed != source && vm.lastStudioReceipt?.tools == draft.plan.actions.map(\.preset),"A05 AI receipt holds canonical IDs")
            let out = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"].map { URL(fileURLWithPath:$0).appendingPathComponent("A05-ToolFinder") }
            if let out {
                try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
                let stem = chat ? "Chat" : "Panel"
                let pack = out.appendingPathComponent(stem + ".animuse-pack")
                try ProjectPack.save(changed,audioURL:nil,to:pack)
                let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
                check(reopened == changed,"A05 discovery-selected edit reopens")
                try StandaloneSVG.encode(reopened,time:0).write(to:out.appendingPathComponent(stem + ".svg"))
            }
            vm.undo()
            check(vm.project == source && !vm.history.canUndo,"A05 alias route one undo")
            await send("仅用工具 多平面镜头,移焦：景深强度设为12；镜头从5米移焦到8米，持续1秒")
            if let focus = vm.pendingStudioReview {
                check(focus.plan.actions.map(\.preset) == ["multiplane","rack_focus"] && vm.project == source,
                      "A05 legacy camera route also waits for exact review")
                vm.finishStudioReview(focus,apply:true)
                check(vm.lastStudioReceipt?.tools == ["multiplane","rack_focus"] &&
                      vm.project.camera.multiplane?.focus.value(at:1) == 8,
                      "A05 legacy focus goes through real sampling and receipt")
                vm.undo()
                check(vm.project == source,"A05 one undo restores legacy camera")
            } else { check(false,"A05 missing legacy camera review " + (vm.chatMessages.last?.text ?? vm.notices.last ?? "")) }
        }
        #endif
        if failures.count == previous { print("PASS A05 Finder: \(total-initial) checks; local read-only search/gates, exact aliases, same typed transaction and native reopen.") }
    }

    @MainActor private static func restrictedAgentEditDirectory() throws {
        let project = Project()
        // "template" left with the stock templates (5c10e5e); the Agent restriction list follows.
        let restricted:Set<String> = ["remove","media_detach"]
        let manifest = try JSONSerialization.jsonObject(with:Data(StudioInventory.manifest(project).utf8)) as? [String:Any]
        check(manifest?["excludedAgentEditToolIDs"] as? [String] == restricted.sorted(),
              "A05 manifest distinguishes generic Agent from explicit requests")
        let blocked = StudioToolFinder.entries.filter { !StudioToolScope.allowsAgentEdit($0.id) }
        check(Set(blocked.map(\.id)) == restricted,"A05 no wider privilege change")
        for id in restricted.sorted() {
            let item = StudioDirectory.items.first { $0.id == id }
            let note = StudioToolScope.separateRequestNote
            check(item?.separateRequest == true && item?.description.contains(note) == true &&
                  StudioToolFinder.report(id,project:project).contains(note),"A05 separate request label " + id)
            let detail = try JSONSerialization.jsonObject(with:Data(StudioToolScope.detail(id,in:project).utf8)) as? [String:Any]
            check(detail?["agentApplyEdit"] as? Bool == false && detail?["requiresReview"] as? Bool == true,
                  "A05 separate request retains review " + id)
            if case .selected(let scope) = StudioToolScope.parse("仅用工具 " + id + "：请核对目标") {
                check(scope.ids == [id],"A05 explicit selector survives " + id)
            } else { check(false,"A05 lost explicit selector " + id) }
            #if ANIMUSE_CONTROLLER_HOST
            var stage = AnimationAgent.Stage(project:project,goal:"检查工具",at:0)
            func call(_ name:String,_ arguments:[String:Any]) throws -> StudioToolCall {
                try StudioToolCall(id:UUID().uuidString,name:name,arguments:arguments)
            }
            var route:String?
            var page = 1, limit = 1
            while page <= limit {
                let result = stage.read(try call("find_capabilities",["query":id,"page":page]))
                limit = result["page_count"] as? Int ?? 0
                let items = result["items"] as? [[String:Any]] ?? []
                if let row = items.first(where:{ $0["id"] as? String == id }) {
                    route = row["route"] as? String; break
                }
                page += 1
            }
            check(route == "local_only","A05 not offered as generic edit " + id)
            let list = stage.read(try call("find_tools",["query":id,"page":1]))
            let expected = StudioToolFinder.matches(id).filter { !restricted.contains($0.id) }
            let ids = (list["tools"] as? [[String:String]])?.compactMap { $0["id"] }
            check(list["total"] as? Int == expected.count && ids == expected.prefix(8).map(\.id),
                  "A05 excludes before pagination " + id)
            let described = stage.read(try call("describe_tool",["id":id,"page":1]))
            check(described["ok"] as? Bool == false && !stage.discovered.contains(id) && stage.draft == project,
                  "A05 no generic grant by guessed ID " + id)
            #endif
        }
    }

    private static func XCToolPlan(_ text:String) throws -> ActionSpec {
        guard let a = StudioDiscovery.localPlan(text)?.actions.first else { throw URLError(.badServerResponse) }
        return a
    }
}
