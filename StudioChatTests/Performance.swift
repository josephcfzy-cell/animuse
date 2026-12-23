import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    typealias PerformanceScript = (id:String,prompt:String,wire:String)
    static let performanceScripts:[PerformanceScript] = [
        ("clock","设定帧率 24000/1001",#"[{"preset":"frame_rate","target":"timeline","hint":"24000/1001"}]"#),
        ("voice","口型校正 口型组 0帧起 12帧 拼音 ba ma；口型校正 口型组 12帧起 12帧 英文 map；口型校正 口型组 24帧起 4帧 指定 mouth_smile；口型校正 口型组 28帧起 4帧 映射0,2,1,3 音量 0321",#"""
        {"actions":[
          {"preset":"lip_patch","target":"口型组","from":0,"value":12,"shape":"pinyin","text":"ba ma"},
          {"preset":"lip_patch","target":"口型组","from":12,"value":12,"shape":"english","text":"map"},
          {"preset":"lip_patch","target":"口型组","from":24,"value":4,"shape":"variant","text":"mouth_smile"},
          {"preset":"lip_patch","target":"口型组","from":28,"value":4,"shape":"levels","text":"0321","switchTo":"0,2,1,3"}
        ]}
        """#),
        ("retake","口型校正 口型组 24帧起 4帧 平移 1；口型校正 口型组 30帧起 2帧 闭口",#"""
        {"actions":[
          {"preset":"lip_patch","target":"口型组","from":24,"value":4,"shape":"shift","text":"1"},
          {"preset":"lip_patch","target":"口型组","from":30,"value":2,"shape":"silence"}
        ]}
        """#),
        ("walk","落地步态 Walker 小腿 NearShin,FarShin 脚 NearFoot,FarFoot 臂 NearArm,FarArm 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠0.1 摆臂20",#"""
        [{"preset":"gait_bake","target":"Walker","switchTo":"NearShin,FarShin,NearFoot,FarFoot,NearArm,FarArm",
          "from":0,"to":48,"value":4,"x":160,"y":169,"size":12,"moveY":2,"moveX":0.1,"rotate":20}]
        """#),
        ("run","落地步态 Walker 小腿 NearShin,FarShin 脚 NearFoot,FarFoot 臂 -,- 0到48帧 4步 距离160 踝高169 抬脚12 起伏2 重叠-0.2 摆臂0",#"""
        [{"preset":"gait_bake","target":"Walker","switchTo":"NearShin,FarShin,NearFoot,FarFoot,-,-",
          "from":0,"to":48,"value":4,"x":160,"y":169,"size":12,"moveY":2,"moveX":-0.2,"rotate":0}]
        """#),
        ("outline","调整轮廓 墨迹 形状0 描边#2271AC 宽2；调整轮廓 墨迹 形状1 描边保留 宽3；调整轮廓 墨迹 形状1 描边#E07218BA 宽保留",#"""
        {"actions":[
          {"preset":"shape_outline","target":"墨迹","from":0,"shape":"both","color":"#2271AC","size":2},
          {"preset":"shape_outline","target":"墨迹","from":1,"shape":"width","size":3},
          {"preset":"shape_outline","target":"墨迹","from":1,"shape":"color","color":"#E07218BA","size":0}
        ]}
        """#),
        ("fill","调整填色 墨迹 形状0 #DA7139E6",##"[{"preset":"shape_fill","target":"墨迹","from":0,"color":"#DA7139E6"}]"##),
        ("depth","图层左影深度设为6米；图层右影深度设为6米；图层右眼深度设为18米；图层笑眼深度设为18米；调整层序 左影 置顶",#"""
        {"actions":[
          {"preset":"plane_depth","target":"左影","value":6},{"preset":"plane_depth","target":"右影","value":6},
          {"preset":"plane_depth","target":"右眼","value":18},{"preset":"plane_depth","target":"笑眼","value":18},
          {"preset":"layer_order","target":"左影","shape":"front"}
        ]}
        """#),
        ("skeleton","添加骨骼 尾根 根 位置100,100 长40 角度0；添加骨骼 尾中 父 尾根 位置40,0 长40 角度0；添加骨骼 尾尖 父 尾中 位置40,0 长40 角度0；添加骨骼 尾羽 父 尾尖 位置40,0 长20 角度0；添加骨骼 方向 根 位置20,20 长15 角度0",#"""
        {"actions":[
          {"preset":"bone_add","target":"尾根","shape":"root","x":100,"y":100,"size":40,"rotate":0},
          {"preset":"bone_add","target":"尾中","shape":"child","switchTo":"尾根","x":40,"y":0,"size":40,"rotate":0},
          {"preset":"bone_add","target":"尾尖","shape":"child","switchTo":"尾中","x":40,"y":0,"size":40,"rotate":0},
          {"preset":"bone_add","target":"尾羽","shape":"child","switchTo":"尾尖","x":40,"y":0,"size":20,"rotate":0},
          {"preset":"bone_add","target":"方向","shape":"root","x":20,"y":20,"size":15,"rotate":0}
        ]}
        """#),
        ("solve","IK链 尾尖 3节；第1秒IK链 尾尖 位置 170,140 权重 1；智能骨通道 尾羽 驱动 方向 角度30 boneRotation 增量25；智能骨转盘 方向 0秒 角度0 线性；智能骨转盘 方向 1秒 角度30 线性",#"""
        {"actions":[
          {"preset":"ik_chain","target":"尾尖","value":3},
          {"preset":"ik_key","target":"尾尖","shape":"both","x":170,"y":140,"value":1,"start":1},
          {"preset":"smart_channel","target":"尾羽","switchTo":"方向","rotate":30,"shape":"boneRotation","value":25},
          {"preset":"smart_driver","target":"方向","rotate":0,"from":0,"ease":"linear"},
          {"preset":"smart_driver","target":"方向","rotate":30,"from":1,"ease":"linear"}
        ]}
        """#)
    ] + inkScripts

    static let traceScripts:[PerformanceScript] = [
        ("onion","请把描摹采样设为相邻帧，每侧三张，不透明度0.4",#"[{"preset":"editor_desk","shape":"guide_sampling","target":"frames","value":3,"opacity":0.4}]"#),
        ("magnet","请把描摹采样切成选中关键帧，每侧两张，不透明度0.5",#"[{"preset":"editor_desk","shape":"guide_sampling","target":"selectedKeys","value":2,"opacity":0.5}]"#),
        ("scene","请把描摹采样切成场景关键帧，每侧两张，不透明度0.5",#"[{"preset":"editor_desk","shape":"guide_sampling","target":"sceneKeys","value":2,"opacity":0.5}]"#),
        ("past","请把过去的移位描摹设成右移12上移5，旋转15度，缩放1.2",#"[{"preset":"editor_desk","shape":"guide_shift","target":"past","x":12,"y":-5,"rotate":15,"size":1.2}]"#),
        ("future","请把将来的移位描摹设成左移12下移5，旋转-15度，缩放0.8",#"[{"preset":"editor_desk","shape":"guide_shift","target":"future","x":-12,"y":5,"rotate":-15,"size":0.8}]"#),
        ("hidden","请隐藏将来的描摹参考",#"[{"preset":"editor_desk","shape":"guide_side","target":"future","hint":"off"}]"#),
        ("off","请关闭描摹参考",#"[{"preset":"editor_desk","shape":"guide_power","hint":"off"}]"#)
    ]

    static let sequenceScripts:[PerformanceScript] = [
        ("pxr","导出 EXR ACEScg PXR24 32位",#"[{"preset":"export","shape":"exr","target":"acescg","switchTo":"pxr24","hint":"float32"}]"#),
        ("piz","导出 EXR P3 PIZ",#"[{"preset":"export","shape":"exr","target":"p3","switchTo":"piz"}]"#),
        ("b44","导出 EXR B44",#"[{"preset":"export","shape":"exr","switchTo":"b44"}]"#),
        ("none","导出 EXR 无压缩",#"[{"preset":"export","shape":"exr","switchTo":"none"}]"#),
        ("zips","导出 EXR ZIPS",#"[{"preset":"export","shape":"exr","switchTo":"zips"}]"#),
        ("png16","导出 PNG Display P3 16位",#"[{"preset":"export","shape":"png","target":"p3","hint":"png16"}]"#)
    ]
    static func performanceReply(_ request:URLRequest) -> String {
        guard let path = request.url?.path,
              let job = (performanceScripts + traceScripts + sequenceScripts).first(where:{ path.contains("/perform-" + $0.id + "/") }) else { return "[]" }
        var body = fixtureUploadBody(request) ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating:0,count:4096)
            while body.count < 700000 {
                let n = stream.read(&bytes,maxLength:bytes.count)
                if n <= 0 { break }
                body.append(contentsOf:bytes.prefix(n))
            }
        }
        // This is the only simulated component. Demand a genuine planner
        // request with the current protocol, not just a matching endpoint.
        let payload = String(decoding:body,as:UTF8.self)
        guard ["guide_sampling","shape_outline:","gait_bake:","lip_patch:","vector_magnet:","frame_rate:","project_frame_rate="].allSatisfy(payload.contains),
              !payload.contains("SECRET_STAGED") else { return "[]" }
        if job.id == "fill" {
            guard payload.contains("shape_fill:"),payload.contains("Preserve stroke, shared width") else { return "[]" }
        }
        if job.id == "inkMorph" || job.id == "inkWeld" {
            guard payload.contains("vector_morph:"), payload.contains("vector_weld:") else { return "[]" }
        }
        if job.id.hasPrefix("inkSelected") && !payload.contains("pushSelected|restoreSelected") { return "[]" }
        if job.id.hasPrefix("branch") {
            guard ["vector_junction:","vector_release:","vector_visibility:"].allSatisfy(payload.contains) else { return "[]" }
        }
        if job.id == "retake", !payload.contains("mouth_smile") { return "[]" }
        return job.wire
    }
    static func performancePlan(_ job:PerformanceScript,_ provider:CloudProvider,_ session:URLSession,_ p:Project) async throws -> PlanSpec {
        let planner = CloudPlanner(baseURL:"https://example.invalid/perform-\(job.id)/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
        return try await planner.plan(prompt:job.prompt,context:PlannerContext(project:p))
    }
}

extension StudioChatTests {
    static var performanceFolder:URL? {
        ProcessInfo.processInfo.environment["ANIMUSE_PERFORMANCE_EVIDENCE"].map { URL(fileURLWithPath:$0) }
    }
    static func performanceEvidence(_ body:String,_ file:String) throws {
        if let folder = performanceFolder { try Data(body.utf8).write(to:folder.appendingPathComponent(file)) }
    }
    static func performanceProof(session:URLSession) async throws -> Set<String> {
        let base = try editorialFixture()
        var blank = Project(name:"彩排")
        blank.fps = 24; blank.duration = 4; blank.canvasWidth = 320; blank.canvasHeight = 180
        let sheets:[(String,Project,[String])] = [
            ("D03-D06",blank,["inkRig","inkMotion","inkMorph","inkWeld","inkKnot"]),
            ("D06-Junction",blank,["branchDraw","branchLink","branchMove","branchHide","branchFree","branchSolo"]),
            ("D01-D02-D14",blank,["inkDraw","inkEdit","inkKey","inkRestore","outline","fill"]),
            ("D14-Selected",blank,["inkDraw","inkSelectedPush","inkSelectedRestore"]),
            ("S02-S03",try audioFixture(),["clock","voice","retake"]),
            ("R23-walk",try gaitFixture(),["walk"]),
            ("R23-run",try gaitFixture(),["run"]),
            ("C05",base,["depth"]),
            ("R14",blank,["skeleton","solve"])
        ]
        let byID = Dictionary(uniqueKeysWithValues:performanceScripts.map { ($0.id,$0) })
        let expectedIDs = Set(StudioPerformance.allCases.map(\.rawValue) + StudioInk.allCases.map(\.rawValue))
        var proven = expectedIDs
        if let folder = performanceFolder {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try performanceEvidence(StudioInventory.manifest(base),"Catalog.json")
        }
        try await strictPerformance(base)
        let squashProof = try await squashStretchRouting()
        for provider in [CloudProvider.openAI,.anthropic] {
            var actual = Set<String>()
            for (group,first,ids) in sheets {
                let epoch = UUID()
                var history = History(), commits = [first], p = first
                if let folder = performanceFolder, provider == .openAI {
                    try FileManager.default.createDirectory(at:folder.appendingPathComponent(group),withIntermediateDirectories:true)
                    try ProjectPack.save(p,audioURL:nil,to:folder.appendingPathComponent(group + "/00-base.animuse-pack"))
                }
                for (index,id) in ids.enumerated() {
                    let job = byID[id]!, label = "\(provider) \(id)"
                    let local = try await builtin(job.prompt,p)
                    let expected = try PlanParser.parse(job.wire)
                    let model = try await performancePlan(job,provider,session,p)
                    check(local.actions == expected.actions,label + " local differs: " + local.reply + " " + local.actions.map(\.preset).joined(separator:","))
                    check(model.actions == expected.actions,label + " model differs: " + model.reply + " " + model.actions.map(\.preset).joined(separator:","))
                    let tx = await PreparedPlan.prepareForEditor(model,project:p,at:0)
                    guard let review = StudioReview(tx,original:p,epoch:epoch,revision:index,request:job.prompt,at:0,inChat:true,wasPlaying:false) else {
                        check(false,label + " preview: \(tx.report.items.map(\.status)) \(tx.failure ?? "")"); break
                    }
                    check(tx.effects.isEmpty && StudioReview.required(model,explicit:false) && review.summary.count == expected.actions.count,label + " native review")
                    check(review.accept(current:p,time:0,epoch:epoch,revision:index+1,history:&history) == nil && history.undoStack.count == index,label + " stale review")
                    guard let accepted = review.accept(current:p,time:0,epoch:epoch,revision:index,history:&history),
                          let receipt = StudioReceipt(review,result:accepted,revision:index+1) else { check(false,label + " commit"); break }
                    let file = FileManager.default.temporaryDirectory.appendingPathComponent("perform-\(UUID().uuidString).animuse-pack")
                    defer { try? FileManager.default.removeItem(at:file) }
                    try ProjectPack.save(accepted,audioURL:nil,to:file)
                    let bytes = try Data(contentsOf:file), previous = p
                    p = try ProjectPack.load(bytes).0
                    check(p == review.proposed && p != previous,label + " real change survived reopening")
                    check(receipt.tools == expected.actions.map(\.preset),label + " receipt from accepted actions")
                    let details = try performanceCheck(id,p,previous,expected,review)
                    commits.append(p); actual.formUnion(receipt.tools)
                    if let folder = performanceFolder, provider == .openAI {
                        let stem = group + "/0\(index+1)-" + id
                        try bytes.write(to:folder.appendingPathComponent(stem + ".animuse-pack"))
                        try performanceEvidence(job.prompt,stem + ".txt")
                        try performanceEvidence(job.wire,stem + ".actions.json")
                        try performanceEvidence(receipt.json,stem + ".receipt.json")
                        try performanceEvidence(review.summary.joined(separator:"\n") + "\n\n" + details,stem + ".review.txt")
                    }
                }
                for prior in commits.dropLast().reversed() {
                    check(history.undo(current:p,time:0)?.0 == prior,"\(provider) undo \(group)"); p = prior
                }
                for next in commits.dropFirst() {
                    check(history.redo(current:p,time:0)?.0 == next,"\(provider) redo \(group)"); p = next
                }
            }
            proven.formIntersection(actual)
            check(expectedIDs.isSubset(of:actual),"\(provider) missing performance tools \(expectedIDs.subtracting(actual))")
            #if ANIMUSE_CONTROLLER_HOST
            try await traceProof(provider,session,base)
            try await colorProof(provider,session,base)
            #endif
        }
        #if ANIMUSE_CONTROLLER_HOST
        try await performanceController(sheets,byID)
        #endif
        // The dedicated native-controller fixture supplies its actual commit receipt.
        return proven.union(squashProof)
    }

    static func performanceCheck(_ id:String,_ p:Project,_ previous:Project,_ expected:PlanSpec,_ review:StudioReview) throws -> String {
        func read(_ text:String,_ time:Double = 0) throws -> String { try editorialInspection(text,in:p,at:time) }
        switch id {
        case "inkSelectedPush","inkSelectedRestore":
            guard let layer = StudioActions.exactLayer("墨迹",in:p), let zero = layer.vectorArt(at:0),
                  let art = layer.vectorArt(at:1), let prior = previous.layer(layer.id)?.vectorArt(at:1)
            else { check(false,"selected anchor geometry"); return "" }
            let restoring = id == "inkSelectedRestore"
            check(layer.pointAnimation?.keys.map(\.time) == [0,1] && layer.art == zero && review.initialTime == 1,
                  "selected preview time and unchanged frame zero")
            check(art.shapes[0].commands[0].endPoint == Vec2(61,112) && art.shapes[0].commands[4].endPoint == Vec2(61,112) &&
                  art.shapes[0].commands[2].endPoint == (restoring ? Vec2(184,98) : Vec2(192,106)),
                  "noncontiguous selection and half recovery of one knot only")
            for (a,b) in zip(PointEditing.points(in:prior),PointEditing.points(in:art)) {
                let owner = a.ref.command - (a.ref.role == .controlOut ? 1 : 0)
                let allowed = a.ref.shape == 0 && (restoring ? owner == 2 : [0,2,4].contains(owner))
                let delta = allowed ? (restoring ? Vec2(-8,-8) : Vec2(16,16)) : .zero
                check(b.position.distance(to:a.position+delta) < 1e-8,"only selected arm moves: \(id), \(a.ref)")
            }
            let summary = review.summary.joined(separator:"\n")
            let expectedRead = restoring ? "#2 锚 192,106 → 184,98" : "#2 锚 176,90 → 192,106"
            check(summary.contains(expectedRead) && summary.contains("出柄") && summary.contains("入柄") &&
                  summary.contains("#4 锚") == !restoring,"measured selection in review")
            // The outline listing carries no coordinates; the bounded local readback is what the Agent addresses.
            let readback = try read("检查轮廓",1) + "\n" + StudioInk.readback(layer,at:1)
            check(readback.contains(restoring ? "2C 184,98" : "2C 192,106"),"reopened coordinates in Agent inspector")
            return readback
        case "branchDraw","branchLink","branchMove","branchHide","branchFree","branchSolo":
            guard let layer = StudioActions.exactLayer("树冠",in:p), let art = layer.vectorArt(at:1),
                  art.pointTopology == ["MCC","MCC","MCC"] else { check(false,"no editable branch"); return "" }
            let afterMove = !["branchDraw","branchLink"].contains(id)
            let split = id == "branchFree" || id == "branchSolo"
            let main = afterMove ? Vec2(183,88) : Vec2(160,120)
            let top = id == "branchDraw" ? Vec2(160,104) : main
            let bottom = id == "branchDraw" ? Vec2(160,136) : (id == "branchSolo" ? Vec2(175,140) : main)
            check(art.shapes[0].commands[1].endPoint == main && art.shapes[1].commands[0].endPoint == top &&
                  art.shapes[2].commands[2].endPoint == bottom,"\(id) source-space positions")
            let inspect = try read("检查轮廓",1)
            let count = id == "branchDraw" ? 0 : (split ? 2 : 3)
            check(art.junctionMembers(1).count == count && inspect.contains("→J1") == (count > 0),"junction identity readback")
            check(inspect.contains("隐藏锚点 [1]") == (id == "branchHide"),"visibility readback \(id)")
            check(PointEditing.visiblePoints(in:art).count == (id == "branchHide" ? 18 : 21),"owner handles")
            if id == "branchHide" || id == "branchFree" {
                check(previous.layers[0].pointAnimation == layer.pointAnimation,"unchanged motion")
            }
            if id == "branchLink" {
                var altered = expected
                altered.actions[0].x = 2
                check(StudioActions.checkedModelPlan(altered,prompt:review.request).actions.isEmpty,"cannot redirect weld target")
                var invalid = expected; invalid.actions[1].value = 15.99
                let failed = PreparedPlan.baked(invalid, project: previous, at: 0)
                check(failed.report.items.first?.isOK == true && failed.failure != nil && failed.editedProject == nil,"all junctions or none")
            }
            return inspect + "\n" + StudioInk.readback(layer,at:1)
        case "inkRig","inkMotion","inkMorph","inkWeld","inkKnot":
            guard let l = StudioActions.exactLayer("绸带",in:p),
                  let ref = StudioActions.exactLayer("花瓣",in:p), let art = l.art,
                  let current = l.vectorArt(at:1) else { check(false,"topology layers missing"); return "" }
            let welded = id == "inkWeld" || id == "inkKnot"
            let morphed = id == "inkMorph" || welded
            let top = morphed ? "MCCCCCZ" : "MLLZ"
            check(art.pointTopology == (welded ? [top,"MCCC"] : [top,"ML","MCC"]),"real path topology \(id) \(art.pointTopology)")
            guard art.shapes.count == (welded ? 2 : 3) else { return "" }
            if id != "inkRig" { check(previous.layer(ref.id) == ref,"reference untouched \(id)") }
            if morphed {
                let anchors = Set(current.shapes[0].commands.compactMap(\.endPoint))
                check(anchors == Set(ref.art!.shapes[0].commands.compactMap(\.endPoint)) && art.shapes[0].fillHex == "#FAAC5C","reference geometry not paint")
                check(l.pointAnimation?.keys.map(\.time) == [0,1,2],"three native source frames \(id)")
                if id == "inkMorph" {
                    check(review.initialTime == 1,"show actual morph instant")
                    for t in [0.125,0.47,1.75] {
                        let x = previous.layer(l.id)?.vectorArt(at:t)?.shapes[1].commands[1].endPoint
                        let y = l.vectorArt(at:t)?.shapes[1].commands[1].endPoint
                        check((x?.distance(to:y ?? .zero) ?? 999) < 1e-8,"untouched motion maintained")
                    }
                }
            }
            if welded {
                for (t,q) in [(0.0,Vec2(105,130)),(1,id == "inkKnot" ? Vec2(95,100) : Vec2(105,142.5)),(2,Vec2(105,155))] {
                    check(l.vectorArt(at:t)?.shapes[1].commands[1].endPoint == q,"one animated seam \(id) \(t)")
                }
            }
            let proof = StudioInk.readback(l,at:1)
            if id == "inkKnot" { check(proof.contains("1C 95,100"),"reopened weld is directly editable") }
            return proof
        case "inkDraw","inkEdit","inkKey","inkRestore","outline","fill":
            guard let layer = StudioActions.exactLayer("墨迹",in:p), let art = layer.art, art.shapes.count == 2 else { check(false,"missing native ink"); return "" }
            check(art.pointTopology == ["MCCCCZ","MLL"],id + " preserves path topology after edits")
            if id == "inkEdit" { check(art != previous.layers.first?.art,"controls actually changed") }
            if id == "inkKey" || id == "inkRestore" || id == "outline" || id == "fill" {
                let times:[Double] = id == "inkKey" ? [0,1] : [0,1,2]
                check(layer.pointAnimation?.keys.map(\.time) == times,"point keys \(id)")
                for t in times {
                    let anchor = layer.vectorArt(at:t)?.shapes[0].commands[1].endPoint
                    check((anchor?.distance(to:Vec2(100,t == 1 ? 64 : 40)) ?? 999) < 1e-6,"\(id) keyed magnet at \(t) \(String(describing:anchor))")
                }
            }
            let text = try read("检查轮廓")
            if id == "outline" {
                check(art.shapes[0].strokeHex == "#2271AC" && art.shapes[0].strokeWidth == 2 && art.shapes[0].fillHex == "#9DDCCD","first contour stroke-only")
                check(art.shapes[1].strokeHex == "#E07218BA" && art.shapes[1].strokeWidth == 3 && text.contains("#E07218BA"),"independent stroke width and RGBA")
                check(layer.pointAnimation == previous.layers.first?.pointAnimation,"no topology or animation changes")
            }
            if id == "fill", let index = previous.layerIndex(layer.id) {
                var onlyFill = previous
                onlyFill.layers[index].art!.shapes[0].fillHex = "#DA7139E6"
                check(p == onlyFill && art.shapes[0].fillHex == "#DA7139E6"
                      && previous.layers[index].art?.shapes[0].fillHex == "#9DDCCD",
                      "shape_fill changes only the exact closed shape, preserving stroke/pressure, paths and keys")
                return text + "\n形状 0 纯色 #DA7139E6"
            }
            return text
        case "clock":
            let text = try read("检查帧率",1.001)
            check(p.frameClock.numerator == 24000 && p.frameClock.denominator == 1001 && p.duration == previous.duration &&
                  p.version == 2 && nearly(p.frameClock.seconds(24),1.001) && text.contains("24000/1001") && text.contains("24 / 71"),"rational clock and exact display")
            return text
        case "voice","retake":
            let track = p.layers[0].anim.switchIndex
            let values = (0..<72).map { Int(track.value(at:p.frameClock.seconds($0))) }
            let text = try read("检查口型轨",p.frameClock.seconds(25))
            check(Set(values[0..<12]).count >= 2 && Set(values[12..<24]).count >= 2,"two phonetic segments")
            let wanted = id == "voice" ? [4,4,4,4,0,3,1,2] : [0,4,4,4,0,3,0,0]
            check(Array(values[24..<32]) == wanted && values[32...].allSatisfy({ $0 == 0 }),"\(id) custom map / nearest restore: \(values)")
            check(text.contains("4=mouth_smile") && text.contains("当前槽 4"),"live readback of exact switch")
            return text + "\n\n" + values.map(String.init).joined(separator:",")
        case "walk","run":
            guard let root = StudioActions.exactBone("Walker",in:p), let near = StudioActions.exactBone("NearFoot",in:p),
                  let far = StudioActions.exactBone("FarFoot",in:p), let shin = StudioActions.exactBone("NearShin",in:p)
            else { check(false,"missing gait fixture"); return "" }
            let pose = Pose(project:p,time:0.25), location = pose.boneHead(near)
            check(nearly(root.anim.x.value(at:2),160) && shin.anim.rotation.keys.count == 49,"root and FK keys")
            check(location.distance(to:Vec2(120,169)) < 1e-5 && nearly(pose.boneWorldAngle(near),0) && pose.boneHead(far).y < 169,"\(id) locked ankle and raised far foot")
            let flight = (0...48).filter { i in
                let sample = Pose(project:p,time:Double(i)/24)
                return max(sample.boneHead(near).y,sample.boneHead(far).y) < 168.99999
            }
            check((id == "run") == !flight.isEmpty,"\(id) flight phase \(flight)")
            check(PreparedPlan.baked(expected, project: p, at: 0).editedProject == nil,"\(id) conflict refused")
            let text = try read("检查步态",0.25)
            check(text.contains("旋转键 49") && text.contains("NearFoot"),"native FK pose inspection")
            return text + "\n腾空帧 \(flight)"
        case "depth":
            let ids = p.renderOrder.map(\.name), planes = p.renderOrder.map { p.planeDistances()[$0.id] ?? -1 }
            let text = try read("检查层序")
            check(ids == ["右眼","笑眼","右影","左影"] && planes == [18,18,6,6],"C05 far to near, retained sibling order")
            check(text.contains("18.0m") && text.contains("6.0m"),"C05 live inspection")
            return text + "\n实际绘制次序 " + ids.joined(separator:" → ")
        case "skeleton": check(p.bones.count == 5,"five control bones"); return try read("检查步态")
        case "solve":
            guard let tip = StudioActions.exactBone("尾尖",in:p), let feather = StudioActions.exactBone("尾羽",in:p) else { check(false,"R14 tail"); return "" }
            var details = [String]()
            for t in [0.0,0.5,1.0] {
                let pose = Pose(project:p,time:t)
                let d = pose.boneWorldAngle(feather)-pose.boneWorldAngle(tip)
                let delta = atan2(sin(d),cos(d))*180/Double.pi
                check(pose.boneTail(tip).distance(to:pose.boneHead(feather)) < 1e-7,"R14 child remains attached")
                check(nearly(delta,t*25),"R14 smart channel after IK")
                if t == 1 { check(pose.boneTail(tip).distance(to:Vec2(170,140)) < 0.1,"R14 IK target solved") }
                details.append("\(t)s · IK \(pose.boneTail(tip)) · 子骨增量 \(delta)°")
            }
            return details.joined(separator:"\n")
        default: check(false,"unverified stage \(id)"); return ""
        }
    }
}

extension StudioChatTests {

    @MainActor static func squashStretchRouting() async throws -> Set<String> {
        let start = total
        var p = Project(name:"Squash controller")
        let root = Bone(name:"Root",head:Vec2(30,60))
        var forearm = Bone(name:"前臂",parentID:root.id,head:Vec2(42,0),restAngle:23)
        forearm.anim.scaleX.setKey(time:0.5,value:2)
        p.bones = [root,forearm]
        let intent = "自动挤压拉伸 前臂 强度50%"
        let id = "bone_squash_stretch"
        let exact = try await builtin(intent,p)
        let proposal = try StudioBridge.scopedPlan(#"{"actions":[{"preset":"bone_squash_stretch","target":"前臂","value":50}]}"#)
        let checked = StudioActions.checkedModelPlan(proposal,prompt:intent)
        check(StudioToolFinder.id("自动挤压拉伸") == id && StudioToolFinder.id(id) == id,"unique registered tool")
        check(StudioSuite.requiredNumbers(id,mode:"") == [.value],"registered required percentage")
        check(exact.actions.count == 1 && exact.actions == proposal.actions && checked.actions == proposal.actions,"local and strict wire share one command")
        if case let .selected(scope) = StudioToolScope.parse("仅用工具 自动挤压拉伸：" + intent) {
            check(scope.checked(proposal).actions == exact.actions,"selected tool and Agent edit path share same scope")
        } else { check(false,"missing explicit tool selection") }

        let m = AppModel(); m.project = p
        try m.applyChainEdit(.squashStretch(bone:forearm.id,strength:0.5))
        let expected = m.project
        let viaChat = await PreparedPlan.prepareForEditor(exact,project:p,at:0)
        let viaCloud = await PreparedPlan.prepareForEditor(checked,project:p,at:0)
        check(viaChat.failure == nil && viaChat.effects.isEmpty && viaChat.editedProject == expected,"chat equals native control")
        check(viaCloud.failure == nil && viaCloud.effects.isEmpty && viaCloud.editedProject == expected,"provider wire equals native control")
        let width = Pose(project:expected,time:0.5).boneWorld[forearm.id]!.applyVector(Vec2(0,1)).length
        check(nearly(width,sqrt(0.5)) && expected.bone(root.id)?.squashStretch == nil,"actual pose of the named bone")

        var committedTools = Set<String>()
        let vm = AppModel(); vm.project = p
        await vm.sendChat(intent)
        check(vm.project == p && vm.history.undoStack.isEmpty,"no mutation or undo record before preview confirmation")
        if let review = vm.pendingStudioReview {
            check(review.proposed == expected,"actual chat previews same native edit")
            vm.finishStudioReview(review,apply:true)
            if let receipt = vm.lastStudioReceipt, receipt.tools == [id],
               receipt.matches(vm.documentEpoch,vm.revision),
               vm.project == expected, vm.project != p, vm.history.undoStack.count == 1 {
                committedTools.formUnion(receipt.tools)
            }
            check(committedTools == [id],"actual chat commits once with a revision-bound native receipt")
            vm.finishStudioReview(review,apply:true)
            check(vm.history.undoStack.count == 1,"cannot replay confirmation")
        } else { check(false,"missing chat review") }

        let off = try await builtin("关闭自动挤压拉伸 前臂",expected)
        check(PreparedPlan.baked(off, project: expected, at: 0).editedProject == p,"explicit disable restores original")
        for raw in [
            #"{"actions":[{"preset":"bone_squash_stretch","target":"前臂"}]}"#,
            #"{"actions":[{"preset":"bone_squash_stretch","target":"前臂","value":"50"}]}"#,
            #"{"actions":[{"preset":"bone_squash_stretch","target":"前臂","value":50,"script":"ignored?"}]}"#
        ] {
            check((try? StudioBridge.scopedPlan(raw)) == nil,"strict wire requires number, rejects extra fields")
        }
        for bad in ["自动挤压拉伸 前臂", "自动挤压拉伸 前臂 强度101%", "自动挤压拉伸 前臂 强度-1%",
                    "自动挤压拉伸 前臂 强度1.5%", "自动挤压拉伸 前臂 强度50%；导出 MP4"] {
            let rejected = try await builtin(bad,p)
            check(rejected.actions.isEmpty && !rejected.reply.isEmpty,"malformed or mixed effect cannot fall through: " + bad)
        }
        var wrong = proposal; wrong.actions[0].value = 60
        check(StudioActions.checkedModelPlan(wrong,prompt:intent).actions.isEmpty,"model cannot change percentage")
        wrong = proposal; wrong.actions[0].target = "Root"
        check(StudioActions.checkedModelPlan(wrong,prompt:intent).actions.isEmpty,"model cannot change bone")
        wrong = proposal; wrong.clearFirst = true
        check(StudioActions.checkedModelPlan(wrong,prompt:intent).actions.isEmpty,"cannot clear document")
        check(StudioActions.checkedModelPlan(proposal,prompt:"让角色挥手").actions.isEmpty,"model cannot inject a rig setting")
        var ambiguous = p
        ambiguous.bones.append(Bone(name:forearm.name,parentID:root.id,head:Vec2(29,20)))
        let rejected = PreparedPlan.baked(exact, project: ambiguous, at: 0)
        check(rejected.failure != nil && rejected.editedProject == nil,"no best-effort match for duplicate names")
        print("Squash/stretch native + local/scoped chat: \(total-start) assertions; committed \(committedTools.sorted())")
        return committedTools
    }

    static func strictPerformance(_ p:Project) async throws {
        if let job = inkScripts.first(where:{ $0.id == "inkSelectedPush" }) {
            let exact = try PlanParser.parse(job.wire)
            for bad in ["","1,1","2,0","0,,1","0,8192","00","1,","-1","0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16"] {
                var copy = exact.actions[0]; copy.switchTo = bad
                check(!StudioInk.magnet.valid(copy),"invalid selected mask \(bad)")
                let parsed = try await builtin(job.prompt.replacingOccurrences(of:"锚点0,2",with:"锚点"+bad),p)
                check(parsed.actions.isEmpty,"invalid selected command cannot fall back to full shape")
            }
            for variant in 0...8 {
                var changed = exact
                switch variant {
                case 0: changed.actions[0].hint = "push"; changed.actions[0].switchTo = ""
                case 1: changed.actions[0].switchTo = "0,1,2"
                case 2: changed.actions[0].target = "别层"
                case 3: changed.actions[0].moveX = 1.5
                case 4: changed.actions[0].text = "45,96 61,113"
                case 5: changed.actions[0].value = 0.5
                case 6: changed.actions.append(exact.actions[0])
                case 7: changed.clearFirst = true
                default: changed.actions[0].from = -1
                }
                check(StudioActions.checkedModelPlan(changed,prompt:job.prompt).actions.isEmpty,
                      "selected magnet exact intent \(variant)")
                if variant == 6 || variant == 7 {
                    check(StudioActions.unsafeEffect(changed) != nil,"mixed selected magnet blocked before preparation")
                }
            }
            check(StudioActions.checkedModelPlan(exact,prompt:"改一下轮廓").actions.isEmpty,"model cannot invent selected scope")
        }
        for job in performanceScripts {
            let plan = try PlanParser.parse(job.wire)
            for action in plan.actions {
                guard StudioPerformance(rawValue:action.preset) != nil || StudioInk(rawValue:action.preset) != nil,
                      let op = StudioRegistry.byID[action.preset] else { continue }
                check(op.valid(action),"canonical \(action.preset)")
                let device = StudioDeviceBrief.make(prompt:job.prompt,context:PlannerContext(project:p))
                check(device?.instructions.contains(action.preset + ": " + op.spec) == true,"bounded on-device prompt \(action.preset)")
                var tampered = action; tampered.svg = "foreign"
                check(!op.valid(tampered),"reject unrelated payload \(action.preset)")
                let data = try JSONEncoder().encode(action)
                var wire = try JSONSerialization.jsonObject(with:data) as! [String:Any]
                for key in op.requiredNumbers {
                    var missing = wire; missing.removeValue(forKey:key.rawValue)
                    let bytes = try JSONSerialization.data(withJSONObject:missing)
                    check((try? JSONDecoder().decode(ActionSpec.self,from:bytes)) == nil,"strict \(action.preset).\(key)")
                }
                wire["path"] = "file:///not-requested"
                let bytes = try JSONSerialization.data(withJSONObject:wire)
                check((try? JSONDecoder().decode(ActionSpec.self,from:bytes)) == nil,"reject unknown field \(action.preset)")
            }
        }
        for job in traceScripts {
            let plan = try PlanParser.parse(job.wire), a = plan.actions.first!
            var extra = a; extra.svg = "unrequested"
            check(StudioDesk.decode(extra) == nil,"guide canonical projection \(job.id)")
            let wire = try JSONSerialization.jsonObject(with:JSONEncoder().encode(a)) as! [String:Any]
            for key in StudioTrace.required(a.shape) {
                var missing = wire; missing.removeValue(forKey:key.rawValue)
                let bytes = try JSONSerialization.data(withJSONObject:missing)
                check((try? JSONDecoder().decode(ActionSpec.self,from:bytes)) == nil,"guide strict \(a.shape).\(key)")
            }
            var mixed = plan; mixed.actions.append(a)
            check(PreparedPlan.baked(mixed, project: p, at: 0).failure != nil,"mixed viewer effect denied")
            mixed = plan; mixed.clearFirst = true
            check(PreparedPlan.baked(mixed, project: p, at: 0).effects.isEmpty,"cannot clear with guide")
        }
        for raw in ["联动锚点 树冠 形状0 命令1 接 形状0 命令2 容差1","联动锚点 树冠 形状0 命令1 接 形状1 命令2 容差513",
                    "解除锚点联动 树冠 形状0 命令-1","锚点显隐 树冠 形状0 命令1 删除",
                    "焊接笔画 绸带 形状0 尾接头 形状4 容差8","焊接笔画 绸带 形状0 尾接头 形状1 容差-1",
                    "轮廓补间 绸带 形状0 参考 花瓣 形状0 自动 起点7 1秒","轮廓补间 绸带 形状0 参考 绸带 形状0 自动 起点0 1秒",
                    "设定帧率 23.98","设定帧率 24/0","设定帧率 24/2","设定帧率 1000/1001","设定帧率 121",
                    "口型校正 口型组 0帧起 4帧 音量 3341","口型校正 口型组 0帧起 4帧 平移 -4",
                    "口型校正 口型组 0帧起 4帧 平移 -9223372036854775808","口型校正 口型组 0帧起 4帧 闭口 2",
                    "口型校正 口型组 0帧起 4帧 映射1,2,3 音量 3333","调整轮廓 墨迹 形状0 描边#399 宽2",
                    "调整轮廓 墨迹 形状0 描边保留 宽保留","描摹采样 相邻帧 每侧7张 不透明度0.5",
                    "移位描摹 过去 偏移0,0 旋转180 缩放0","描摹参考 将来 隐藏；导出 MP4"] {
            let plan = try await builtin(raw,p)
            check(plan.actions.isEmpty,"malformed request blocked: \(raw)")
        }
        for (input,wanted) in [("23.976","24000/1001"),("29.97","30000/1001"),("59.94","60000/1001"),("30","30/1"),("61","61/1"),("99","99/1"),("120 fps","120/1")] {
            let plan = try await builtin("设定帧率 " + input,p)
            check(plan.actions.first?.hint == wanted,"clock alias \(input)")
        }
        let highPrompt = "设定帧率 120 fps"
        let high = try await builtin(highPrompt,Project())
        let wire = try PlanParser.parse(#"[{"preset":"frame_rate","target":"timeline","hint":"120/1"}]"#)
        let approved = StudioActions.checkedModelPlan(wire,prompt:highPrompt)
        let source = Project()
        let a = PreparedPlan.baked(high, project: source, at: 0)
        let b = PreparedPlan.baked(approved, project: source, at: 0)
        check(a.failure == nil && a.editedProject?.fps == 120 && a.editedProject == b.editedProject,
              "120 Hz chat command and validated model JSON both commit the same project edit")
        check(a.editedProject?.duration == source.duration && a.editedProject?.layers == source.layers,
              "sampling is not a retiming operation")
        let rate = try PlanParser.parse(performanceScripts[0].wire)
        var wrong = rate; wrong.actions[0].hint = "30000/1001"
        check(StudioActions.checkedModelPlan(wrong,prompt:performanceScripts[0].prompt).actions.isEmpty,"cannot change exact clock")
        wrong = rate; wrong.actions.append(contentsOf:rate.actions)
        check(PreparedPlan.baked(wrong, project: p, at: 0).failure != nil,"sampling is standalone")
        let badPatch = try await builtin("口型校正 口型组 0帧起 8帧 指定 2；口型校正 口型组 71帧起 4帧 指定 3",p)
        let failed = PreparedPlan.baked(badPatch, project: try audioFixture(), at: 0)
        check(failed.report.items.first?.isOK == true && failed.failure != nil && failed.editedProject == nil,"atomic rollback on final out-of-range phoneme")
        let gait = try PlanParser.parse(performanceScripts[3].wire)
        for i in 0..<5 {
            var a = gait.actions[0]
            if i == 0 { a.switchTo = "NearShin,FarShin,NearFoot,-,NearArm,FarArm" }
            if i == 1 { a.rotate = 0 }
            if i == 2 { a.moveX = -0.4 }
            if i == 3 { a.x = 0 }
            if i == 4 { a.value = 20 }
            check(!StudioPerformance.gait.valid(a),"bad stride \(i)")
        }
        var missing = gait; missing.actions[0].switchTo = "NearShin,FarShin,NearFoot,Missing,NearArm,FarArm"
        check(PreparedPlan.baked(missing, project: try gaitFixture(), at: 0).failure != nil,"no silent omission of unknown foot")
    }
}

#if ANIMUSE_CONTROLLER_HOST
extension StudioChatTests {
    @MainActor static func performanceController(_ sheets:[(String,Project,[String])],_ jobs:[String:PerformanceScript]) async throws {
        for inChat in [true,false] {
            for (_,base,ids) in sheets {
                let vm = AppModel(); vm.project = base
                for id in ids {
                    let job = jobs[id]!
                    let before = vm.project, oldCount = vm.history.undoStack.count
                    func send() async {
                        if inChat { await vm.sendChat(job.prompt) }
                        else { await vm.generateAnimation(job.prompt,inChat:false) }
                    }
                    await send()
                    guard let cancelled = vm.pendingStudioReview else {
                        check(false,"no controller preview \(inChat) \(id) \(vm.notices.suffix(1))"); break
                    }
                    check(vm.project == before && vm.history.undoStack.count == oldCount,"controller review not committed: \(id)")
                    vm.finishStudioReview(cancelled,apply:false)
                    vm.finishStudioReview(cancelled,apply:true)
                    check(vm.project == before && vm.history.undoStack.count == oldCount,"cancelled review replay fails: \(id)")
                    await send()
                    guard let pending = vm.pendingStudioReview else { check(false,"no second review: \(id)"); break }
                    vm.finishStudioReview(pending,apply:true)
                    vm.finishStudioReview(pending,apply:true)
                    check(vm.project == pending.proposed && vm.history.undoStack.count == oldCount+1,"single controller commit \(id)")
                    check(vm.lastStudioReceipt?.tools == pending.report.items.map { $0.action.preset },"live receipt \(id)")
                    vm.pause(); vm.scrub(to:0)
                }
                while vm.history.canUndo { vm.undo() }
                check(vm.project == base,"controller undo restores base")
            }
        }
    }

    @MainActor static func traceProof(_ provider:CloudProvider,_ session:URLSession,_ base:Project) async throws {
        let vm = AppModel(); vm.project = base; vm.selection = .bone(base.bones[0].id); vm.currentTime = 0.5
        defer { vm.deskStore.defaults.removePersistentDomain(forName:vm.deskSuite) }
        let original = vm.traceView
        var details = [String]()
        let local = [
            "描摹采样 相邻帧 每侧3张 不透明度0.4","描摹采样 选中关键帧 每侧2张 不透明度0.5","描摹采样 场景关键帧 每侧2张 不透明度0.5",
            "移位描摹 过去 偏移12,-5 旋转15 缩放1.2","移位描摹 将来 偏移-12,5 旋转-15 缩放0.8","描摹参考 将来 隐藏","描摹参考 关闭"
        ]
        for (i,job) in traceScripts.enumerated() {
            let model = try await performancePlan(job,provider,session,base)
            let literal = try await builtin(local[i],base), expected = try PlanParser.parse(job.wire)
            check(model.actions == expected.actions && literal.actions == expected.actions,"\(provider) guide dual wire + local \(job.id) \(model.reply)")
            let tx = PreparedPlan.baked(model, project: base, at: 0.5)
            check(tx.editedProject == nil && tx.effects.count == 1,"editor-only proposal \(job.id)")
            let before = vm.traceView
            _ = vm.performChatEffects(tx.effects,inChat:true)
            guard let pending = vm.pendingStudioHandoff, case .trace(let proposal) = pending.kind else { check(false,"missing trace gate \(job.id)"); continue }
            check(proposal.before == before && vm.traceView == before && proposal.after != before,"no auto-apply")
            vm.finishStudioHandoff(pending,confirm:true); vm.finishStudioHandoff(pending,confirm:true)
            check(vm.traceView == proposal.after && vm.traceLog.undo.count == i+1,"approved once \(job.id)")
            let samples = vm.traceSettings.samples(in:base,at:0.5,count:vm.onionFrames,boneID:base.bones[0].id)
            if job.id == "onion" {
                check(samples.count == 6 && nearly(samples[0].time,0.5-1.0/24) && nearly(samples[5].time,0.625),"T17 exact neighboring time")
                let edge = vm.traceSettings.samples(in:base,at:0,count:vm.onionFrames)
                check(edge.count == 3 && edge.allSatisfy({ !$0.past }),"T17 viewport boundary")
            }
            if job.id == "magnet" || job.id == "scene" {
                check(samples.map(\.time) == [0,1],"T18 magnetic reference \(job.id)")
            }
            if job.id == "future" {
                let past = vm.traceSettings.past.applied(center:Vec2(30,40),scale:1,rotation:0)
                let future = vm.traceSettings.future.applied(center:Vec2(30,40),scale:1,rotation:0)
                check(nearly(past.scale,1.2) && nearly(future.scale,0.8) && nearly(past.rotation,-future.rotation) && past.center != future.center,"T19 independent transforms")
            }
            if job.id == "hidden" { check(samples.count == 1 && samples[0].past,"T19 hide one side") }
            details.append(local[i] + "\n" + job.wire + "\n" + proposal.explanation)
        }
        let off = vm.traceView
        vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
        func request(_ prompt:String,_ confirm:Bool = true) async {
            await vm.sendChat(prompt)
            guard let pending = vm.pendingStudioHandoff else { check(false,"missing literal guide: " + prompt); return }
            vm.finishStudioHandoff(pending,confirm:confirm)
        }
        await request("撤销描摹")
        check(vm.onionSkin && !vm.traceSettings.futureVisible,"guide undo distinct from document")
        await request("重做描摹")
        check(vm.traceView == off,"guide redo")
        await request("复位描摹 过去",false)
        check(vm.traceView == off,"cancel viewport change")
        await request("复位描摹 过去")
        check(vm.traceSettings.past == TracePlacement() && vm.traceSettings.future == off.settings.future,"one-side reset")
        await vm.sendChat("描摹参考 开启")
        if let stale = vm.pendingStudioHandoff {
            vm.currentTime = 0.7
            vm.finishStudioHandoff(stale,confirm:true)
            check(!vm.onionSkin,"stale frame cannot commit")
        } else { check(false,"missing stale guide") }
        await vm.sendChat("检查描摹参考")
        if let gate = vm.pendingStudioHandoff, case .inspection(let text) = gate.kind {
            check(text.contains("已关闭") && text.contains("-12.0"),"actual viewport readback")
            vm.finishStudioHandoff(gate,confirm:false)
        } else { check(false,"guide inspection") }
        for _ in 0..<(vm.traceLog.undo.count) { await request("撤销描摹") }
        check(vm.traceView == original && vm.project == base && !vm.history.canUndo && vm.lastStudioReceipt == nil && vm.lookupCount == 0,"complete viewport undo, no document receipt or network")
        vm.selection = .none
        await vm.sendChat(local[1])
        check(vm.pendingStudioHandoff == nil && vm.traceView == original,"no selected object")
        if provider == .openAI { try performanceEvidence(details.joined(separator:"\n\n"),"T17-T19-guides.txt") }
    }

    @MainActor static func colorProof(_ provider:CloudProvider,_ session:URLSession,_ base:Project) async throws {
        var details = [String]()
        for job in sequenceScripts {
            let model = try await performancePlan(job,provider,session,base)
            let literal = try await builtin(job.prompt,base), expected = try PlanParser.parse(job.wire)
            check(model.actions == expected.actions && literal.actions == expected.actions,"\(provider) codec \(job.id) \(model.reply)")
            let tx = PreparedPlan.baked(model, project: base, at: 0)
            let vm = AppModel(); vm.project = base
            _ = vm.performChatEffects(tx.effects,inChat:true)
            guard let gate = vm.pendingStudioHandoff, case .sequence(let recipe,let passes) = gate.kind else { check(false,"missing color approval " + job.id); continue }
            let a = expected.actions[0]
            check(vm.exportRequests.isEmpty && passes == 1 && !recipe.includeAudio,"not started on response")
            if job.id == "png16" {
                check(recipe.format == .pngSequence && recipe.png16 && recipe.sequenceColor == .linearP3,"PNG16 requested")
            } else {
                check(recipe.format == .exrSequence && recipe.exrCompression.rawValue == a.switchTo &&
                      recipe.exrFloat32 == (job.id == "pxr"),"EXR precision and codec " + job.id)
            }
            for key in [\ActionSpec.hint,\ActionSpec.switchTo,\ActionSpec.target] where !a[keyPath:key].isEmpty {
                var altered = expected; altered.actions[0][keyPath:key] = ""
                check(StudioActions.checkedModelPlan(altered,prompt:job.prompt).actions.isEmpty,"cannot omit requested EXR or PNG field \(job.id)")
            }
            vm.finishStudioHandoff(gate,confirm:true); vm.finishStudioHandoff(gate,confirm:true)
            check(vm.exportRequests == [recipe] && vm.project == base,"approved export request submitted once")
            details.append(job.prompt + "\n" + job.wire + "\ncontroller → " + recipe.format.title + " · " + recipe.sequenceColor.title)
        }
        if provider == .openAI { try performanceEvidence(details.joined(separator:"\n\n"),"O09-O10-handoffs.txt") }
    }
}
#endif
