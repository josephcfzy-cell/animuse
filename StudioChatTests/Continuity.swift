import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
extension StudioChatTests {
    static let continuityWire = #"[{"preset":"set_continuity","target":"甲景","hint":"甲光","switchTo":"乙景","text":"乙光"}]"#
    @MainActor static func continuity11(session:URLSession) async throws -> Set<String> {
        let phrase = "同步布景灯光 甲景 甲光 到 乙景 乙光", text = try PlanParser.parse(continuityWire)
        var p = Project(name:"布景和照明")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 4
        for (i,name) in ["甲景","甲光","乙景","乙光"].enumerated() {
            let color = ["#102044","#EDBF27","#C35E68","#76D7D9"][i]
            let plate = i.isMultiple(of:2) ? "矩形 中心160,90 尺寸300,160" : "椭圆 中心220,75 尺寸64,64"
            p = try await edited("绘制几何 \(name) \(plate) 填色\(color) 描边- 宽0",p)
        }
        guard p.layers.count == 4 else { check(false,"missing continuity fixture"); return [] }
        for i in p.layers.indices {
            p.layers[i].anim.opacity.keys = [
                Keyframe(time:0,value:i<2 ? 1:0,easing:.linear),
                Keyframe(time:2,value:i<2 ? 0:1,easing:.linear)]
            if i >= 2 { p.layers[i].anim.x.setKey(time:2,value:-7) }
        }
        let context = PlannerContext(project:p)
        let original0 = try StandaloneSVG.encode(p,time:0), original2 = try StandaloneSVG.encode(p,time:2)
        check(StudioDeviceBrief.make(prompt:phrase,context:context)?.instructions.contains("set_continuity:") == true,"device continuity")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/continuity11/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
            let response = try await planner.plan(prompt:phrase,context:context)
            let unsolicited = try await planner.plan(prompt:"看看布景",context:context)
            check(response.actions == text.actions && unsolicited.actions.isEmpty,"explicit continuity \(provider)")
        }
        let vm = AppModel(); vm.project = p; vm.scrub(to:2)
        await vm.sendChat(phrase)
        guard let first = vm.pendingStudioReview else { check(false,"missing continuity stage"); return [] }
        vm.finishStudioReview(first,apply:false)
        check(vm.project == p && !vm.history.canUndo,"cancel without writes")
        await vm.sendChat(phrase)
        guard let second = vm.pendingStudioReview else { check(false,"missing continuity retry"); return [] }
        vm.finishStudioReview(second,apply:true)
        let bytes = try JSONEncoder().encode(vm.project)
        let q = try ProjectFile.decode(bytes)
        let synced0 = try StandaloneSVG.encode(q,time:0), synced2 = try StandaloneSVG.encode(q,time:2)
        check(q == vm.project && q.camera == p.camera && q.layers.map(\.anim) == p.layers.map(\.anim),"timing/camera unchanged")
        check(q.layers[2].art == p.layers[0].art && q.layers[3].art == p.layers[1].art && original0 == synced0 && original2 != synced2,"two plates transferred with rendered proof")
        if let folder = performanceFolder {
            let dir = folder.appendingPathComponent("C09")
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            try bytes.write(to:dir.appendingPathComponent("两镜.animuse"))
            try original0.write(to:dir.appendingPathComponent("A.svg"))
            try original2.write(to:dir.appendingPathComponent("B-before.svg"))
            try synced2.write(to:dir.appendingPathComponent("B-after.svg"))
        }
        vm.undo()
        check(vm.project == p && !vm.history.canUndo,"joint undo")
        var bad = p; bad.layers[3].pivot = .zero
        let rejected = PreparedPlan.baked(text, project: bad, at: 0)
        check(rejected.editedProject == nil || rejected.editedProject == bad,"invalid light -> no backdrop transfer")
        let tested = try await continuity12(session:session,seed:p)
        return Set(second.plan.actions.map(\.preset)).union(tested)
    }
}

extension StudioChatTests {
    static let continuity12Cases: [(id:String, prompt:String, wire:String)] = [
        ("light", "照明键 甲光 0秒 灯心0.3,0.5 半径0.55 颜色#FFE737 强度1；照明键 甲光 2秒 灯心0.7,0.5 半径0.55 颜色#65E8FF 强度1",
         ##"[{"preset":"light_key","target":"甲光","from":0,"x":0.3,"y":0.5,"size":0.55,"color":"#FFE737","value":1},{"preset":"light_key","target":"甲光","from":2,"x":0.7,"y":0.5,"size":0.55,"color":"#65E8FF","value":1}]"##),
        ("bind","关联布景灯光 甲景 甲光 到 乙景 乙光 偏移0.5秒",
         #"[{"preset":"link_continuity","target":"甲景","hint":"甲光","switchTo":"乙景","text":"乙光","from":0.5}]"#),
        ("other","关联布景灯光 甲景 甲光 到 乙景 乙光 偏移-0.5秒",
         #"[{"preset":"link_continuity","target":"甲景","hint":"甲光","switchTo":"乙景","text":"乙光","from":-0.5}]"#),
        ("local","照明键 乙光 2.5秒 灯心0.7,0.5 半径0.55 颜色#FF4455 强度1",
         ##"[{"preset":"light_key","target":"乙光","from":2.5,"x":0.7,"y":0.5,"size":0.55,"color":"#FF4455","value":1}]"##),
        ("restore","还原布景灯光 乙景 乙光",#"[{"preset":"restore_continuity","target":"乙景","hint":"乙光"}]"#),
        ("detach","解除布景灯光 乙景 乙光",#"[{"preset":"detach_continuity","target":"乙景","hint":"乙光"}]"#)
    ]
    static func continuity12Reply(_ request:URLRequest) -> String {
        continuity12Cases.first { request.url?.path.contains("/continuity12-" + $0.id + "/") == true }?.wire ?? "[]"
    }

    @MainActor static func continuity12(session:URLSession,seed:Project) async throws -> Set<String> {
        let start = total
        var proven = Set<String>()
        let dir = performanceFolder?.appendingPathComponent("C09-Linked")
        if let dir { try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true) }
        func save(_ p:Project, _ stem:String, _ time:Double) throws {
            let data = try JSONEncoder().encode(p)
            let back = try ProjectFile.decode(data)
            check(p == back,"C09 \(stem) survives save/reopen")
            if let dir {
                try data.write(to:dir.appendingPathComponent(stem + ".animuse"))
                try StandaloneSVG.encode(back,time:time).write(to:dir.appendingPathComponent(stem + ".svg"))
            }
        }
        @MainActor func chat(_ key:String, _ p:Project) async throws -> Project {
            guard let job = continuity12Cases.first(where:{ $0.id == key }) else { fatalError("bad C09 test") }
            let expected = try PlanParser.parse(job.wire)
            let context = PlannerContext(project:p)
            check(StudioDeviceBrief.make(prompt:job.prompt,context:context)?.instructions.contains(expected.actions[0].preset + ":") == true,"C09 device \(key)")
            for provider in [CloudProvider.openAI,.anthropic] {
                let planner = CloudPlanner(baseURL:"https://example.invalid/continuity12-\(key)/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
                let model = try await planner.plan(prompt:job.prompt,context:context)
                let injected = try await planner.plan(prompt:"布景灯光怎么样",context:context)
                check(model.actions == expected.actions && injected.actions.isEmpty,"C09 exact request \(key) \(provider) \(model.reply)")
            }
            let vm = AppModel(); vm.project = p
            await vm.sendChat(job.prompt)
            guard let pending = vm.pendingStudioReview else { check(false,"C09 missing preview: " + key); return p }
            check(pending.plan.actions == expected.actions && vm.project == p && pending.proposed != p && !vm.history.canUndo,"C09 staged \(key)")
            var history = History()
            check(pending.accept(current:p,time:0,epoch:pending.epoch,revision:pending.revision+1,history:&history) == nil &&
                  !history.canUndo, "C09 stale request \(key)")
            vm.finishStudioReview(pending,apply:false)
            check(vm.project == p && !vm.history.canUndo, "C09 cancel \(key)")
            await vm.sendChat(job.prompt)
            guard let review = vm.pendingStudioReview else { check(false,"C09 retry \(key)"); return p }
            vm.finishStudioReview(review,apply:true)
            let accepted = vm.project
            check(accepted == review.proposed && vm.history.undoStack.count == 1, "C09 one transaction \(key)")
            vm.undo()
            check(vm.project == p && !vm.history.canUndo, "C09 undo \(key)")
            if accepted != p { proven.formUnion(review.plan.actions.map(\.preset)) }
            return accepted
        }

        var source = seed
        source.name = "灯光母景"
        source.layers = Array(seed.layers.prefix(2))
        for i in source.layers.indices { source.layers[i].anim = LayerAnimation() }
        source = try await chat("light",source)
        guard let lamp = source.layers[1].art?.shapes.first?.paintStyle else { check(false,"missing native radial keys"); return proven }
        check(lamp.keys.map(\.time) == [0,2],"editable cues")
        try save(source,"Master0",0)
        try save(source,"Master2",2)
        func shot(_ sign:Double) throws -> Project {
            var host = seed
            host.name = sign < 0 ? "镜头一" : "镜头二"
            host.layers = Array(seed.layers.suffix(2))
            host.duration = sign < 0 ? 4 : 5
            host.fps = sign < 0 ? 24 : 30
            host.camera.x.setKey(time:0,value:host.canvasWidth / 2 + sign * 7)
            host.camera.y.setKey(time:0,value:host.canvasHeight / 2)
            host.markers = [Marker(time:1,name:host.name)]
            for i in host.layers.indices {
                host.layers[i].anim = LayerAnimation()
                host.layers[i].anim.opacity.setKey(time:0,value:1)
                host.layers[i].anim.opacity.setKey(time:3.5,value:1)
            }
            _ = try LinkedScenes.attach(source:source,sourceID:"Master0",hostID:host.name,to:&host)
            if let id = host.linkedSceneList.first?.groupID, let j = host.layerIndex(id) { host.layers[j].visible = false }
            return host
        }
        let preA = try shot(-1), preB = try shot(1)
        let a = try await chat("bind",preA), b = try await chat("other",preB)
        guard let left = a.linkedSceneList.first, let right = b.linkedSceneList.first,
              let pair = left.plateList.first, let paint = a.layers[1].art?.shapes[0].paintStyle,
              let early = b.layers[1].art?.shapes[0].paintStyle else { check(false,"C09 pair or shifted paint missing"); return proven }
        check(pair.sourceSet == source.layers[0].id && pair.targetLight == a.layers[1].id &&
              right.plateList.first?.sourceLight == source.layers[1].id,"links by stable IDs")
        check(paint.keys.map(\.time) == [0.5,2.5] && early.keys.map(\.time) == [1.5],"hold and negative preroll")
        for i in 0...24 {
            let t = Double(i) / 8
            check(paint.sample(at:t) == lamp.sample(at:max(0,t - 0.5)), "late sample \(t)")
            let cropped = early.sample(at:t), original = lamp.sample(at:t+0.5)
            let u = HexColor.parse(cropped.fromHex), v = HexColor.parse(original.fromHex)
            check(abs(u.r-v.r) < 0.004 && abs(u.g-v.g) < 0.004 && abs(u.b-v.b) < 0.004 &&
                  nearly(cropped.start?.x ?? -1,original.start?.x ?? -2),"advanced sample \(t)")
        }
        let inspected = try await builtin("检查引用组",a)
        let note = inspected.actions.first.flatMap { StudioWorkspaceReadback.answer($0,in:a,at:0) }
        check(note?.contains("link_continuity 甲景 甲光 → 乙景 乙光") == true,"C09 inspect active mappings")
        try save(a,"A0",0)
        try save(a,"A25",2.5)
        try save(b,"B15",1.5)
        let overridden = try await chat("local",a)
        try save(overridden,"A-local",2.5)
        var next = source
        next.layers[0].name = "源景改名"
        next.layers[1].name = "源光改名"
        next.layers[0].art?.shapes[0].fillHex = "#2D703D"
        try LinkedScenes.Continuity.lightKey(next.layers[1].id,at:2,center:Vec2(0.7,0.5),radius:0.55,rgb:"#EFADFA",gain:1,in:&next)
        try save(next,"Master-next",2)
        var q = try ProjectFile.decode(JSONEncoder().encode(overridden))
        var r = try ProjectFile.decode(JSONEncoder().encode(b))
        try LinkedScenes.refresh(left.id,source:next,hostID:q.name,in:&q)
        try LinkedScenes.refresh(right.id,source:next,hostID:r.name,in:&r)
        for (item,start) in [(q,preA),(r,preB)] {
            check(item.camera == start.camera && item.markers == start.markers && item.fps == start.fps && item.duration == start.duration,"per-shot clock and framing")
            check(item.layers.map(\.id) == start.layers.map(\.id) && item.layers.map(\.order) == start.layers.map(\.order) &&
                  item.layers.map(\.anim) == start.layers.map(\.anim) && item.layers.map(\.visible) == start.layers.map(\.visible),"stable local setup")
            check(item.layers[0].art == next.layers[0].art && item.layers[0].name == "乙景","both backdrops updated through stable IDs")
        }
        check(q.layers[1].art == overridden.layers[1].art && r.layers[1].art != b.layers[1].art,"local cue shields only A light")
        try save(q,"A-next",2.5)
        try save(r,"B-next",1.5)
        let restored = try await chat("restore",q)
        check(restored.layers[1].art != q.layers[1].art && restored.linkedSceneList[0].plateList == left.plateList,"restore retains live mapping")
        try save(restored,"A-restored",2.5)
        var detached = try await chat("detach",restored)
        check(detached.layers == restored.layers && detached.linkedSceneList[0].platePairs == nil,"detach while preserving final art")
        try LinkedScenes.refresh(left.id,source:source,hostID:detached.name,in:&detached)
        check(detached.layers.prefix(2) == restored.layers.prefix(2),"detached pair ignores future refresh")
        var missing = source; missing.layers.removeLast()
        let backup = q
        do { try LinkedScenes.refresh(left.id,source:missing,hostID:q.name,in:&q); check(false,"deleted source accepted") }
        catch { check(q == backup,"deleted source rolls back both plates") }
        for phrase in ["关联布景灯光 甲景 甲光 到 乙景 乙光 偏移0秒","照明键 甲光 0秒 灯心0.5,0.5 半径0.5 颜色#FF22AA 强度1",
                       "关联布景灯光 ../私有 甲光 到 乙景 乙光","解除布景灯光 乙光 乙景",
                       "还原布景灯光 乙景 乙光；照明键 不存在 1秒 灯心0.5,0.5 半径0.5 颜色#FFAA22 强度0.8"] {
            let plan = try await builtin(phrase,q)
            let candidate = PreparedPlan.baked(plan, project: q, at: 0)
            check(candidate.editedProject == nil || candidate.editedProject == q,"C09 rejection atomic \(phrase)")
        }
        print("C09-Linked: \(total-start) checks exercised, \(proven.sorted()) via native chat.")
        return proven
    }
}
