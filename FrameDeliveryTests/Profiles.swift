import Foundation

// The full two-entry-point controller is exercised in StudioChatTests/Suite.
// Here unrelated navigation routes decline the request, so the actual local
// StudioTool, StudioFrames and native file worker can run together on Linux.
enum StudioDesk { static func localPlan(_ s: String) -> PlanSpec? { nil } }
enum StudioWeb { static func localPlan(_ s: String) -> PlanSpec? { nil } }
// The real Animuse/AI/StudioToolScope.swift drags in the whole StudioChat
// tool catalog; StudioTool.swift only needs the same reply(_:) signature.
enum StudioToolScope { static func reply(_ s: String) -> PlanSpec { var p = PlanSpec(); p.reply = s; return p } }

extension Check {
    @MainActor static func profiles(_ p: Project) async throws {
        let vm = AppModel()
        vm.project = p; vm.currentTime = 0.5
        func request(_ command: String) -> StudioFrames {
            guard let plan = StudioTool.localPlan(command), plan.actions.count == 1,
                  let a = plan.actions.first, StudioTool.resolve(a) == .frames,
                  let decoded = StudioFrames.decode(a), decoded.action == a else {
                fatalError("Missing request: \(command)")
            }
            return decoded
        }
        // A test-only replay adapter: the operator selects local sources.
        // The actual proposal supplies the profile, clock range and flags.
        let cue = request("导出透明 TIFF 16位 PackBits 序列 11 到 13 帧")
        guard let intent = cue.recipe else { fatalError("Missing replay recipe") }
        var edit = p
        edit.bones[0].anim.x.setKey(time:1,value:112)
        let saved = file("Edited.animuse")
        try JSONEncoder().encode(edit).write(to:saved,options:.withoutOverwriting)
        let reopened = try ProjectFile.decode(Data(contentsOf:saved))
        precondition(reopened == edit && reopened.bones[0].id == p.bones[0].id && reopened != p)
        let range = try intent.plan(project:reopened,playhead:0).range
        let jobs: [[String:Any]] = ["Transfer.animuse","Edited.animuse","Edited.animuse-pack"].map { source in
            ["source":source, "format":intent.format.rawValue, "first":range.lowerBound,
             "last":range.upperBound - 1, "scale":intent.scale, "profile":intent.profile.rawValue,
             "transparent":intent.transparent, "split":intent.split, "expectClock":reopened.frameClock.label]
        }
        let json = try JSONSerialization.data(withJSONObject:["version":1,"jobs":jobs],options:[.prettyPrinted,.sortedKeys])
        try json.write(to:file("AIReplay.json"),options:.withoutOverwriting)
        let cases: [(String, FrameFormat, FrameProfile)] = [
            ("BMP 32位", .bmp, .bmp32), ("TGA RLE", .tga, .tgaRLE),
            ("TIFF PackBits", .tiff, .tiffPackBits), ("TIFF 16位", .tiff, .tiff16),
            ("TIFF 16位 PackBits", .tiff, .tiff16PackBits)
        ]
        for (words, kind, profile) in cases {
            for seq in [false, true] {
                let command = seq ? "导出透明 \(words) 序列 11 到 13 帧" : "导出透明当前帧 \(words)"
                let decoded = request(command)
                guard let recipe = decoded.recipe else { fatalError("No recipe: \(command)") }
                precondition(recipe.profile == profile && recipe.format == kind && recipe.transparent && recipe.sequence == seq)
                let plan = try recipe.plan(project:p, playhead:vm.currentTime)
                precondition(plan.range == (seq ? 11..<14 : 12..<13))
                precondition(vm.project == p && vm.exportTask == nil)
                try vm.startFrameDelivery(recipe)
                guard let job = vm.exportTask else { fatalError("No \(profile) worker") }
                await job.value
                guard let url = vm.exportResult else { fatalError(vm.exportMessage ?? "No \(profile) result") }
                let name = profile.rawValue + "." + plan.fileExtension
                try FileManager.default.moveItem(at:url,to:file(name))
                precondition(vm.project == p && vm.exportTask == nil)
                for bad in FrameFormat.allCases where bad != kind {
                    var invalid = recipe
                    invalid.format = bad
                    fails { _ = try invalid.plan(project:p,playhead:0) }
                    fails { _ = try FrameBitmap.encode(bgra:[1,2,3,4],width:1,height:1,format:bad,profile:profile) }
                    var altered = decoded.action; altered.target = bad.rawValue
                    precondition(StudioFrames.decode(altered) == nil)
                }
            }
        }
        let suffix = request("导出第12帧透明背景的 TIFF 16位 PackBits")
        precondition(suffix.transparent && suffix.from == 12 && suffix.through == 12 && suffix.profile == .tiff16PackBits)
        let quality = request("导出第12帧 JPEG 质量85")
        precondition(quality.jpegQuality == 85 && quality.recipe?.quality == 85)
        _ = try execute(quality.recipe!,p,file("quality85.jpg"))
        let split = request("导出全部组合 TIFF 16位 PackBits 序列 11 到 13 帧 50%")
        precondition(split.split && split.scale == 0.5)
        let count = try execute(split.recipe!,p,file("split16.zip"))
        precondition(count == 6)
        let english = request("Export Transparent TGA RLE Sequence 11 to 13 scale75%")
        precondition(english.recipe?.scale == 0.75 && english.profile == .tgaRLE && english.from == 11 && english.through == 13)
        for command in ["导出透明当前帧透明 BMP 32位","导出 TIFF 32位","导出 TGA 16位","导出 JPEG 质量0","导出 JPEG 质量101",
                        "导出 TIFF RLE","导出透明 BMP","导出透明 JPG","导出 BMP 32位 质量85",
                        "导出第2帧 TIFF 16位 序列 11 到 13 帧","导出 BMP 32位序列 13 到 11 帧",
                        "导出 TGA RLE 45%","导出 SVG 50%","导出 TIFF 16位 PackBits 到 /tmp/demo",
                        "导出 TIFF 16位 并分享","不要导出 TGA RLE","导出 BMP 32位序列 0 到 65535 帧"] {
            guard let plan = StudioTool.localPlan(command), plan.actions.isEmpty, !plan.reply.isEmpty else {
                fatalError("Should refuse: \(command)")
            }
        }
        for v in [Double.nan, .infinity, -1, 53.6, 101] {
            var malformed = quality.action; malformed.value = v
            precondition(StudioFrames.decode(malformed) == nil)
        }
        var malformed = split.action; malformed.text = "/tmp/test"
        precondition(StudioFrames.decode(malformed) == nil)
        malformed = split.action; malformed.scaleY = 0.75
        precondition(StudioFrames.decode(malformed) == nil)
        malformed = split.action; malformed.svg = "unexpected"
        precondition(StudioFrames.decode(malformed) == nil)
        var budget = p; budget.canvasWidth = 3840; budget.canvasHeight = 2160; budget.duration = 3
        _ = try FrameDeliveryRecipe(format:.tiff,sequence:true).plan(project:budget,playhead:0)
        fails { _ = try FrameDeliveryRecipe(format:.tiff,sequence:true,profile:.tiff16).plan(project:budget,playhead:0) }
        _ = try FrameDeliveryRecipe(format:.tiff,sequence:true,directory:true,profile:.tiff16).plan(project:budget,playhead:0)
        // Force literal/run transitions at both packet limits, very narrow
        // scanlines, non-opaque odd alpha and nonzero color in alpha-zero rows.
        for width in [1,2,3,31,32,33,127,128,129,255,256,257,513] {
            var bgra = [UInt8]()
            for y in 0..<5 {
                for x in 0..<width {
                    let u = y == 1 ? 7 : y == 2 ? x / 3 : x
                    let a = y == 0 ? 0 : y == 3 ? 255 : (u * 23 + 17) % 256
                    for c in [3,5,7] { bgra.append(UInt8(a == 0 ? 99 : (u * c + 1) % (a+1))) }
                    bgra.append(UInt8(a))
                }
            }
            for (_,kind,profile) in cases {
                let data = try FrameBitmap.encode(bgra:bgra,width:width,height:5,format:kind,profile:profile)
                precondition(data.count <= FrameBitmap.maximumSize(format:kind,profile:profile,width:width,height:5))
                try data.write(to:file("edge-\(width)-\(profile.rawValue).\(kind.rawValue)"))
            }
        }
        print("PASS O08 edit: original x key=48, edited x key=112, project roundtrip and bone identity preserved; five reviewed profile stills and sequences committed by AppModel.startFrameDelivery, incompatible profiles refused pre-write.")
        print("PASS bitmap profiles: 5 local StudioTool → typed recipes → confirmed worker stills and ranges, JPEG quality, scaled split, mismatches, bounds, ZIP budget and 65 packet stress files.")
    }
}

extension Check {
    @MainActor private static func projectedCuts(_ blank:Project, _ recipe:FrameDeliveryRecipe) async throws {
        // The editor button and grouped slider write the same ordered stop
        // arrays as the AI. Exercise them before testing the delivery worker.
        let endpoints = [GradientStop(offset:0,hex:"#10203040"),GradientStop(offset:1,hex:"#ABCDEFAA")]
        guard let inserted = PaintEdgeEdit.inserting(in:endpoints,after:1) else { fatalError("Missing edge") }
        var group = inserted.stops
        precondition(inserted.index == 2 && group.map(\.hex) == ["#10203040","#10203040","#ABCDEFAA","#ABCDEFAA"])
        precondition(group.map(\.offset) == [0,0.5,0.5,1] && PaintEdgeEdit.inserting(in:group,after:1) == nil)
        PaintEdgeEdit.move(in:&group,at:1,to:0.25)
        precondition(group.map(\.offset) == [0,0.25,0.25,1] && PaintEdgeEdit.group(in:group,at:2) == 1...2)
        group.insert(.init(offset:0.25,hex:"#00FF00"),at:2)
        PaintEdgeEdit.move(in:&group,at:3,to:2)
        precondition(group.map(\.offset) == [0,0.999,0.999,0.999,1])
        PaintEdgeEdit.move(in:&group,at:1,to:0)
        PaintEdgeEdit.move(in:&group,at:1,to:.nan)
        precondition(group.map(\.offset) == [0,0.001,0.001,0.001,1])
        precondition(PaintEdgeEdit.inserting(in:Array(repeating:endpoints[0],count:30)+[endpoints[1]],after:29) == nil)
        precondition(PaintEdgeEdit.inserting(in:endpoints,after:-1) == nil)
        print("PASS O07 editor: midpoint hard-edge insertion preserves alpha, pair/triple drag keeps topology, adjacency and 32-stop limit.")
        try JSONEncoder().encode(blank).write(to:file("Halo-before.animuse"))
        var p = blank
        func ribbon(_ t:Double) -> Gradient {
            Gradient(stops:[.init(offset:0,hex:"#182858"),.init(offset:t,hex:"#48B0F0"),
                            .init(offset:t,hex:"#FF9830"),.init(offset:1,hex:"#EC3048")],
                     start:Vec2(0.1,0.2),end:Vec2(0.9,0.8))
        }
        let halo = Gradient(stops:[.init(offset:0,hex:"#FFFAD4"),.init(offset:0.34,hex:"#FFC060"),
                         .init(offset:0.34,hex:"#00FF00"),.init(offset:0.34,hex:"#982068"),
                         .init(offset:0.72,hex:"#E04888"),.init(offset:0.72,hex:"#243860"),
                         .init(offset:1,hex:"#102038")],
                    start:Vec2(0.5,0.5),end:Vec2(0.38,0.52),radial:true,radius:0.48)
        let alpha = Gradient(stops:[.init(offset:0.5,hex:"#11223340"),.init(offset:0.5,hex:"#EE3322BF")],
                             start:.zero,end:.unitX)
        try p.setPaintStyle(layerID:blank.layers[0].id,shape:0,name:"晨线",gradient:ribbon(0.35))
        guard let master = p.layers[0].art?.shapes.first?.paintStyle else { fatalError("O07 missing style") }
        let shifted = try PaintEdgeEdit.proposal(.key,style:master,index:1,value:0.65,time:0.5)
        precondition(shifted == ribbon(0.65))
        try p.setPaintStyle(layerID:blank.layers[0].id,shape:0,name:"晨线",gradient:shifted,time:0.5)
        guard let live = p.layers[0].art?.shapes.first?.paintStyle else { fatalError("O07 missing track") }
        fails { _ = try PaintEdgeEdit.proposal(.insert,style:live,index:0,value:0.3,time:0) }
        fails { _ = try PaintEdgeEdit.proposal(.move,style:live,index:1,value:0.3,time:0) }
        fails { _ = try PaintEdgeEdit.proposal(.key,style:live,index:1,value:1,time:0.25) }
        fails { _ = try PaintEdgeEdit.proposal(.key,style:live,index:0,value:0.4,time:0.5) }
        let plain = PaintStyle(name:"样式",base:Gradient(stops:endpoints,start:.zero,end:.unitX))
        let added = try PaintEdgeEdit.proposal(.insert,style:plain,index:0,value:0.4,time:0)
        precondition(added.stops?.map(\.offset) == [0,0.4,0.4,1])
        let changed = try PaintEdgeEdit.proposal(.move,style:PaintStyle(name:"样式",base:added),index:2,value:0.25,time:0)
        precondition(changed.stops?.map(\.offset) == [0,0.25,0.25,1])
        try p.setPaintStyle(layerID:blank.layers[1].id,shape:0,name:"日环",gradient:halo)
        try p.setPaintStyle(layerID:blank.layers[3].id,shape:0,name:"半影",gradient:alpha)
        let data = try JSONEncoder().encode(p)
        try data.write(to:file("Halo.animuse"))
        let reopened = try ProjectFile.decode(data)
        precondition(reopened == p && reopened != blank)
        let mid = reopened.layers[0].art?.shapes.first?.paintStyle?.sample(at:0.25)
        precondition(mid == ribbon(0.5))
        precondition(reopened.layers[3].visible == false && reopened.layers[3].art?.shapes.first?.gradient == alpha)
        guard let wire = StudioTool.localPlan(ObliqueDrawing.edgeCommand)?.actions.first,
              let request = StudioFrames.decode(wire), let plan = request.recipe else { fatalError("O07 edge handoff") }
        precondition(plan == recipe && request.explanation.contains("保留同位置硬切色标"))
        for phrase in ["不要导出透视硬切渐变 SVG","导出透视硬切渐变 SVG 序列 5 到 2 帧",
                       "导出透视硬切渐变 SVG /tmp/x","导出透视硬切渐变 SVG 并分享"] {
            precondition(StudioTool.localPlan(phrase)?.actions.isEmpty == true)
        }
        let vm = AppModel(); vm.project = reopened
        try vm.startFrameDelivery(plan)
        guard let task = vm.exportTask else { fatalError("O07 hard stops did not start") }
        await task.value
        guard let url = vm.exportResult else { fatalError(vm.exportMessage ?? "O07 missing hard-stop SVG") }
        try FileManager.default.moveItem(at:url,to:file("Halo.zip"))
        precondition(vm.project == reopened && vm.exportTask == nil)
        var still = recipe
        still.sequence = false; still.from = 6; still.through = 6
        _ = try ObliqueDrawing.write(still,reopened,to:file("Halo-6.svg"))
        print("PASS O07 hard stops: editable moving diagonal, two eccentric radial rings, hidden two-stop alpha mask; project reopen, reviewed native worker now publishes 13 SVGs and a still.")
    }

    @MainActor static func perspective() async throws {
        let p = try ObliqueDrawing.project()
        guard let wire = StudioTool.localPlan(ObliqueDrawing.command)?.actions.first,
              let request = StudioFrames.decode(wire), let recipe = request.recipe else { fatalError("O07 missing review") }
        precondition(request.requirePerspective && request.explanation.contains("近裁面") && recipe.requirePerspective)
        precondition(request.sequence && request.from == 0 && request.through == 12 && request.transparent)
        let bytes = try JSONEncoder().encode(p)
        try bytes.write(to:file("Moon.animuse"))
        let opened = try ProjectFile.decode(bytes)
        precondition(opened == p)
        let vm = AppModel()
        vm.project = opened
        try vm.startFrameDelivery(recipe)
        guard let job = vm.exportTask else { fatalError("O07 did not start") }
        await job.value
        guard let url = vm.exportResult else { fatalError(vm.exportMessage ?? "O07 no archive") }
        try FileManager.default.moveItem(at:url,to:file("Moon.zip"))
        precondition(vm.project == p && vm.exportTask == nil)
        var still = recipe
        still.sequence = false; still.from = 6; still.through = 6
        _ = try ObliqueDrawing.write(still,opened,to:file("Moon-6.svg"))
        let blank = try ObliqueDrawing.paintBase()
        try JSONEncoder().encode(blank).write(to:file("Prism-before.animuse"))
        var painted = blank
        let linear = Gradient(stops:[.init(offset:0,hex:"#F05030"),.init(offset:0.35,hex:"#40D090"),
                                     .init(offset:1,hex:"#4060F0")], start:.zero,end:.unitX)
        var end = linear; end.stops?[1].offset = 0.65
        let radial = Gradient(stops:[.init(offset:0,hex:"#FFFFFF"),.init(offset:1,hex:"#F08020")],
                              start:Vec2(0.5,0.5),end:Vec2(0.38,0.52),radial:true,radius:0.48)
        try painted.setPaintStyle(layerID:blank.layers[0].id,shape:0,name:"晨光",gradient:linear)
        try painted.setPaintStyle(layerID:blank.layers[0].id,shape:0,name:"晨光",gradient:end,time:0.5)
        try painted.setPaintStyle(layerID:blank.layers[1].id,shape:0,name:"琥珀",gradient:radial)
        precondition(painted != blank && blank.layers[0].art?.shapes[0].gradient == nil)

        guard let paintWire = StudioTool.localPlan(ObliqueDrawing.paintCommand)?.actions.first,
              let paintReview = StudioFrames.decode(paintWire), let paintRecipe = paintReview.recipe
        else { fatalError("O07 no gradient handoff") }
        precondition(paintRecipe == recipe && paintReview.explanation.contains("渐变"))
        let paintedBytes = try JSONEncoder().encode(painted)
        try paintedBytes.write(to:file("Prism.animuse"))
        let prism = try ProjectFile.decode(paintedBytes)
        precondition(prism == painted)
        let style = prism.layers[0].art?.shapes.first?.paintStyle
        precondition(style?.sample(at:0).stops?[1].offset == 0.35 && style?.sample(at:0.5).stops?[1].offset == 0.65)
        print("PASS O07 paint EDIT: editable local gradient, keyed stop 0.35 → 0.65, hidden alpha matte.")
        print("PASS O07 paint REOPEN: JSON project saved and decoded with identical shapes, links, camera and keys.")
        vm.project = prism
        try vm.startFrameDelivery(paintRecipe)
        guard let work = vm.exportTask else { fatalError("O07 painted worker did not start") }
        await work.value
        guard let paintedURL = vm.exportResult else { fatalError(vm.exportMessage ?? "O07 no painted archive") }
        try FileManager.default.moveItem(at:paintedURL,to:file("Prism.zip"))
        precondition(vm.project == prism && vm.exportTask == nil)
        _ = try ObliqueDrawing.write(still,prism,to:file("Prism-6.svg"))
        print("PASS O07 paint OUTPUT: reviewed gradient recipe → actual AppModel worker, still and 13-frame SVG archive, no GPU.")
        try await projectedCuts(blank,recipe)
        var flat = opened
        flat.camera.multiplane = nil
        fails { _ = try recipe.plan(project:flat,playhead:0) }
        var bad = opened
        bad.layers[0].art?.shapes[0].gradient = Gradient(stops:[.init(offset:0.6,hex:"#FF0000"),.init(offset:0.5,hex:"#0000FF")],start:.zero,end:.unitX)
        fails { _ = try ObliqueDrawing.write(recipe,bad,to:file("NoGradient.zip")) }
        // Reject malformed or unrepresentable gradients at the writer,
        // rather than silently rendering the fallback fill.
        let unsafe:[Gradient] = [
            Gradient(stops:[.init(offset:0,hex:"#123456"),.init(offset:1,hex:"#000000")],start:.zero,end:.zero),
            Gradient(stops:[.init(offset:0,hex:"#123456"),.init(offset:1,hex:"#zzzzzz")],start:.zero,end:.unitX),
            Gradient(stops:[.init(offset:0,hex:"#123456"),.init(offset:1,hex:"#000000")],
                     start:Vec2(0.5,0.5),end:Vec2(1,1),radial:true,radius:0.1),
            Gradient(stops:[.init(offset:0,hex:"#123456"),.init(offset:0.00000001,hex:"#FFFFFF")],
                     start:.zero,end:.unitX)
        ]
        for gradient in unsafe {
            bad = opened
            bad.layers[0].art?.shapes[0].gradient = gradient
            do {
                _ = try StandaloneSVG.encode(bad,time:0)
                fatalError("O07 invalid projected paint accepted")
            } catch FrameDeliveryProblem.unsupported(let reason) {
                precondition(reason.contains("透视填色"))
            }
        }
        bad = opened; bad.layers[5].visible = true
        fails { _ = try ObliqueDrawing.write(recipe,bad,to:file("NoText.zip")) }
        bad = opened
        bad.layers[0].anim.x.setKey(time:1.0/24,value:3000)
        var delivered = 0
        do {
            try recipe.write(project:bad,playhead:0,to:file("NoNear.zip"),prepare:{_ in},render:{_,_,_,_ in []},progress:{_ in delivered += 1})
            fatalError("Crossing the near plane must fail")
        } catch FrameDeliveryProblem.unsupported(let description) {
            precondition(description.contains("近裁面") && delivered == 1)
        }
        precondition(!["NoGradient.zip","NoText.zip","NoNear.zip"].contains { FileManager.default.fileExists(atPath:file($0).path) })
        var malformed = wire; malformed.target = "tiff"; precondition(StudioFrames.decode(malformed) == nil)
        malformed = wire; malformed.svg = "<script/>"; precondition(StudioFrames.decode(malformed) == nil)
        for phrase in ["不要导出透视 SVG","导出透视 SVG 并分享","导出透视 SVG /tmp/x","导出透视 SVG 序列 5 到 3 帧"] {
            precondition(StudioTool.localPlan(phrase)?.actions.isEmpty == true)
        }
        print("PASS O07 host: real typed proposal, reopened source, confirmed AppModel worker, still + 13 projected SVGs, disabled lens, descending stops/text and mid-sequence near-plane refusals.")
    }
}
