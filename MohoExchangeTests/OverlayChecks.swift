import Foundation

func physicsExchangeChecks() throws {
    let example = work.appendingPathComponent("Helio.moho")
    let baseline = try MohoExchange.prepared(Data(contentsOf:example)).1
    func checkWorld(_ enabled: Bool) throws {
        var document = baseline
        let layers = document["layers"] as! [[String:Any]]
        // The nested child has an ordinary editable transform; the world
        // is configured on its enclosing group just like a native project.
        let group: [String:Any] = [
            "type":"GroupLayer", "uuid":"631E3921-1BB7-4FF3-8B67-50D7FD8498CF", "name":"Physics test",
            "enable_physics":["type":"Bool","when":[0,9],"val":[false,enabled]],
            "layers":[layers[0]]
        ]
        document["layers"] = [group] + Array(layers.dropFirst())
        let bytes = try JSONSerialization.data(withJSONObject:document)
        let url = work.appendingPathComponent("World-\(enabled).moho")
        try MohoExchange.archive(bytes).write(to:url)
        let original = try MohoExchange.load(url)
        check(original.notes.contains { $0.contains("刚体、重力和碰撞") } == enabled)
        let unchanged = try MohoOverlay.preview(original.project,original:url)
        let retained = try MohoExchange.prepared(unchanged.output.bytes).0
        check(retained == bytes)
        var draft = original.project
        draft.layers[1].anim.x = track([(0,20),(17,54)])
        if enabled {
            do {
                _ = try MohoOverlay.preview(draft,original:url)
                check(false,"unexpected physics-dependent patch")
            } catch MohoOverlay.Failure.dependency { check(true) }
        } else {
            let written = try MohoOverlay.preview(draft,original:url)
            check(written.receipt.changedValues > 0)
        }
        let untouched = try MohoExchange.prepared(Data(contentsOf:url)).0
        check(untouched == bytes)
    }
    try checkWorld(true)
    try checkWorld(false)
    print("PASS source physics: flags on animated group distinguished; no-change JSON retained; dependent track refused; inactive track still editable")
}

func officialCourseChecks(_ root: URL) throws {
    try courseOrderEndChecks(root)
    let cases: [(String,Int,Int,Int,Bool)] = [
        ("Cans.moho",7,0,82,false), ("Cans_physics.moho",10,0,85,true),
        ("combi.moho",2,6,44,false), ("Kusi.moho",14,39,58,false)
    ]
    for (name,layers,bones,shapes,physics) in cases {
        let url = root.appendingPathComponent(name)
        let original = try MohoExchange.load(url)
        check(original.version == 1041 && original.project.fps == 24)
        check(original.project.layers.count == layers && original.project.bones.count == bones)
        check(original.shapeCount == shapes)
        check(original.notes.contains { $0.contains("刚体、重力和碰撞") } == physics)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(original.project))
        check(reopened == original.project)
        let clean = try MohoExchange.encode(reopened)
        check(clean.preview.shapeCount == shapes && clean.preview.project.bones.count == bones)
        let overlay = try MohoOverlay.preview(reopened,original:url)
        check(overlay.receipt.changes.isEmpty)
        if name == "combi.moho" {
            let recorded = reopened.mohoSourceCounts
            let rebuilt = clean.preview.receipt?.sourceReview?.output
            check(recorded?.styles == 12 && recorded?.particles == 1 && recorded?.meshes == 2 && recorded?.skippedMeshes == 1)
            check(rebuilt?.styles == 0 && rebuilt?.particles == 0 && rebuilt?.meshes == 1)
            check(clean.preview.receipt?.findings.contains { $0.code == "source.styles" && $0.count == 12 } == true)
            check(overlay.output.preview.structure == recorded)
            print("PASS combi: measured raw styles/particles/meshes 12/1/2 -> 0/0/1 clean, 12/1/2 preserving")
        }
        let originalJSON = try MohoExchange.prepared(MohoExchange.readSource(url)).0
        let overlayJSON = try MohoExchange.prepared(overlay.output.bytes).0
        check(originalJSON == overlayJSON)
        print("PASS public course \(name): \(layers) layers, \(bones) bones, \(shapes) shapes; physics warning \(physics); original JSON Identical (not desktop app)")
    }
}

private func patched(_ name: String, _ dest: String, _ edit: (inout Project) throws -> Void) throws {
    let url = work.appendingPathComponent(name+".moho")
    let before = try Data(contentsOf:url)
    let source = try MohoExchange.load(url)
    let noChange = try MohoOverlay.preview(source.project,original:url)
    check(noChange.receipt.changes.isEmpty)
    let left = try MohoExchange.prepared(before).0
    let right = try MohoExchange.prepared(noChange.output.bytes).0
    check(left == right && left.count == noChange.receipt.preservedJSONBytes)
    var p = source.project
    try edit(&p)
    let pack = work.appendingPathComponent(dest+".animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:pack)
    let reopened = try ProjectPack.load(Data(contentsOf:pack)).0
    check(p == reopened && p.mohoOrigin != nil)
    let result = try MohoOverlay.preview(reopened,original:url)
    let receipt = result.receipt
    check(receipt.changedValues > 0 && !receipt.verifiedInDesktopMoho && !receipt.changes.isEmpty)
    check(receipt.originalJSONBytes > receipt.preservedJSONBytes)
    let saved = work.appendingPathComponent(dest+".moho")
    try result.output.bytes.write(to:saved)
    let after = try MohoExchange.load(saved).project
    let unmodified = try Data(contentsOf:url)
    check(unmodified == before)
    let receiptFile = work.appendingPathComponent(dest+".receipt.json")
    try JSONEncoder().encode(receipt).write(to:receiptFile)
    try saveHTML(p,dest+"-Target")
    try saveHTML(after,dest)
    let second = try MohoOverlay.preview(after,original:saved)
    check(second.receipt.changedValues == 0 && second.receipt.originalJSONBytes == second.receipt.preservedJSONBytes)
    print("PASS overlay \(dest): source hash → edit → pack → reopen → original matched → patched copy → reload → second untouched handoff: \(receipt.changes.count) edits / \(receipt.sampledFrames) channel-frames / \(receipt.preservedJSONBytes) original bytes")
}

private func sourceStructureChecks() throws {
    typealias O = MohoExchange.Object
    let original = try MohoExchange.encode(paperFlight())
    var doc = try MohoExchange.prepared(original.bytes).1
    let published = doc["layers"] as! [O]
    let child: O = ["uuid":UUID().uuidString, "type":"MeshLayer", "name":"PRIVATE_CHILD"]
    let particles: O = ["uuid":UUID().uuidString, "type":"ParticleLayer", "name":"PRIVATE_PARTICLE","layers":[child]]
    let other: O = ["uuid":UUID().uuidString, "type":"PRIVATE_UNSUPPORTED", "name":"PRIVATE_OTHER"]
    doc["layers"] = published + [particles,other]
    let styles = doc["styles"] as? [O] ?? []
    doc["styles"] = styles + [["name":"PRIVATE_STYLE_A"], ["name":"PRIVATE_STYLE_B"]]
    let bytes = try MohoExchange.archive(JSONSerialization.data(withJSONObject:doc))
    let source = work.appendingPathComponent("Sources.moho")
    try bytes.write(to:source)
    let loaded = try MohoExchange.load(source)
    let attached = try MohoExchange.sourceDraft(bytes,name:"副本")
    let p = try ProjectFile.decode(JSONEncoder().encode(loaded.project))
    let counts = p.mohoSourceCounts!
    check(loaded.project == p && attached.project.mohoSourceCounts == counts && attached.project.mohoOrigin == p.mohoOrigin)
    check(counts.styles == styles.count + 2 && counts.particles == 1 && counts.meshes > 1)
    check(counts.other == 1 && counts.skippedMeshes == 1 && !counts.incomplete)
    let preflight = MohoPreflight.inspect(p)
    check(preflight.findings.contains { $0.code == "source.styleIdentity" && $0.level == .approximation })
    check(!preflight.findings.contains { $0.code == "source.styles" })
    for text in [preflight.summary, MohoPreflight.overlaySummary(p,layerID:p.layers.first?.id)] {
        check(text.contains("全工程") && text.contains("未读取子树中的网格层 ×1") && !text.contains("重建副本回读"))
        check(!text.contains(p.mohoOrigin!.sha256) && !text.contains("PRIVATE") && !text.contains("Sources"))
    }
    let clean = try MohoExchange.encode(p)
    let receipt = clean.preview.receipt!
    check(receipt.sourceReview?.recorded == counts && receipt.sourceReview?.output == clean.preview.structure)
    check(receipt.sourceReview?.output?.particles == 0 && receipt.sourceReview?.output?.meshes == counts.meshes - 1)
    check(receipt.findings.contains { $0.code == "source.styles" && $0.count == 2 && $0.level == .omitted })
    check(receipt.summary.contains("重建副本回读") && !receipt.summary.contains("PRIVATE") && !receipt.verifiedInDesktopMoho)
    let ticket = UUID()
    check(!receipt.allowsSave(preview:ticket,reviewed:nil) && !receipt.allowsSave(preview:ticket,reviewed:UUID()))
    check(receipt.allowsSave(preview:ticket,reviewed:ticket) && original.preview.receipt!.allowsSave(preview:ticket,reviewed:nil))
    let preserved = try MohoOverlay.preview(p,original:source)
    check(preserved.output.preview.structure == counts && preserved.output.preview.receipt == nil)
    let after = try Data(contentsOf:source)
    check(after == bytes && p == loaded.project)
    try clean.bytes.write(to:work.appendingPathComponent("Rebuilt.moho"))
    try preserved.output.bytes.write(to:work.appendingPathComponent("Sources-Copy.moho"))
    try JSONEncoder().encode(receipt).write(to:work.appendingPathComponent("Sources-Receipt.json"))
    var legacy = p
    legacy.mohoSourceCounts = nil
    let old = try ProjectFile.decode(JSONEncoder().encode(legacy))
    let unknown = MohoPreflight.inspect(old)
    check(unknown.summary.contains("未记录原始结构") && !unknown.allowsSave(preview:ticket,reviewed:nil))
    legacy.mohoSourceCounts = counts
    legacy.mohoOrigin = nil
    check(legacy.mohoSourceCounts == nil)
    legacy.mohoSourceCounts = counts
    rejected { try ProjectFile.validate(legacy) }
    legacy = p
    legacy.mohoSourceCounts = MohoSourceCounts(styles:-1,particles:0,meshes:0,skippedMeshes:0,other:0,incomplete:false)
    rejected { try ProjectFile.validate(legacy) }
    legacy.mohoSourceCounts = MohoSourceCounts(styles:0,particles:0,meshes:1,skippedMeshes:2,other:0,incomplete:false)
    rejected { try ProjectFile.validate(legacy) }
    let capped = MohoExchange.structure(["layers":[O](repeating:child,count:16_385)])
    check(capped.incomplete && capped.meshes == 16_384 && capped.styles == nil)
    let same = MohoPreflight.SourceReview(recorded:counts,output:counts)
    check(!same.findings.contains { $0.code == "source.styles" })
    print("PASS Moho source disclosure: saved inventory, clean preview, consent reset, legacy unknown, overlay, private names excluded")
}

func overlayChecks() throws {
    try sourceStructureChecks()
    try nativePackageResources()
    try overlayOrderEndChecks()
    try fractionalOverlayChecks()
    try pointDeformationChecks()
    try patched("Koi","Reef") { p in
        let fish = p.layers.firstIndex { $0.name == "锦鲤" }!
        let eye = p.layers.firstIndex { $0.name == "眨眼" }!
        let body = p.layers.firstIndex { $0.name == "鱼身" }!
        p.layers[fish].anim.x = track([(0,10),(25,135),(50,240)])
        p.layers[fish].anim.y = track([(0,22),(25,-29),(50,10)])
        p.layers[fish].anim.y.keys[0].easing = .easeInOut
        p.layers[fish].anim.rotation = track([(0,-8),(25,-2),(50,14)])
        p.layers[fish].anim.scaleX = Track(defaultValue:1,keys:track([(0,1),(25,1.3),(50,1)]).keys)
        p.layers[fish].anim.opacity = Track(defaultValue:1,keys:track([(0,1),(25,0.75),(50,1)]).keys)
        p.layers[body].art!.shapes[2].fillHex = "#52D6C2"
        // The chosen original shape had no visible stroke. The same core
        // operation is used by the shape outline sheet and structured AI.
        let old = p.layers[body].art!.shapes[2]
        try VectorOutlineEdit.apply(layer:p.layers[body].id,shape:2,colorHex:"#2236B2E0",strokeWidth:6,in:&p)
        let styled = p.layers[body].art!.shapes[2]
        check(styled.commands == old.commands && styled.fillHex == old.fillHex)
        check(styled.strokeHex == "#2236B2E0" && styled.strokeWidth == 6)
        let oldSibling = p.layers[body].art!.shapes[3]
        try VectorOutlineEdit.apply(layer:p.layers[body].id,shape:3,colorHex:"#FF9222",strokeWidth:3,in:&p)
        check(p.layers[body].art!.shapes[3].commands == oldSibling.commands)

        p.layers[body].name = "鱼身 / 重着色"
        p.layers[eye].anim.switchIndex = Track(defaultValue:0,isDiscrete:true,keys:track([(0,0),(13,1),(19,0),(44,1)]).keys)
        p.bones[0].anim.rotation = track([(0,0),(10,38),(25,-47),(34,32),(50,-26)])
        p.bones[1].anim.x = track([(0,0),(25,12),(50,0)])
        p.bones[1].anim.scaleX = Track(defaultValue:1,keys:track([(0,1),(25,1.2),(50,1)]).keys)
        p.camera.x = Track(defaultValue:240,keys:track([(0,241),(25,230),(50,243)]).keys)
        p.camera.y = Track(defaultValue:135,keys:track([(0,133),(25,130),(50,139)]).keys)
        p.camera.useTrackCenter = true
        p.camera.zoom = Track(defaultValue:1,keys:track([(0,1),(25,1.2),(50,1)]).keys)
        p.markers = [.init(time:0,name:"初见"),.init(time:25/24.0,name:"拐点"),.init(time:50/24.0,name:"入海")]
    }
    // Removing a positive source stroke must not erase its stored color in a
    // way the native archive would not reimport. Keep the original untouched.
    let styledSource = work.appendingPathComponent("Reef.moho")
    var invalid = try MohoExchange.load(styledSource).project
    let target = invalid.layers.first { $0.name.contains("重着色") }!
    try VectorOutlineEdit.apply(layer:target.id,shape:2,colorHex:nil,strokeWidth:0,in:&invalid)
    rejected { _ = try MohoOverlay.preview(invalid,original:styledSource) }
    try patched("Helio","Orbit") { p in
        try p.keyPathProgress(target:p.layers[3].id,time:1,value:0.8,ease:.easeOut)
        p.layers[2].visible = false
    }
    let source = work.appendingPathComponent("Helio.moho")
    let p = try MohoExchange.load(source).project
    let summary = MohoPreflight.overlaySummary(p)
    check(summary.contains("未读取原件") && summary.contains("已记录原件指纹"))
    check(!summary.contains(p.mohoOrigin!.sha256) && !summary.contains("Helio"))
    check(MohoPreflight.overlaySummary(Project()).contains("缺少原件指纹"))
    func refuse(_ change:(inout Project)->Void) {
        var q=p; change(&q)
        rejected { _ = try MohoOverlay.preview(q,original:source) }
    }
    refuse { $0.mohoOrigin = nil }
    refuse { $0.mohoOrigin = MediaIdentity(sha256:String(repeating:"0",count:64),bytes:p.mohoOrigin!.bytes) }
    refuse { $0.duration += 0.001 }
    refuse { $0.fps += 1 }
    refuse { $0.layers.swapAt(0,1) }
    refuse { $0.layers[0].art!.shapes[0].commands[0] = .move(.zero) }
    refuse { $0.layers[0].anim.opacity = Track(keys:[Keyframe(time:0.001,value:0.5)]) }
    refuse { $0.layers[0].anim.opacity = Track(keys:[Keyframe(time:2,value:0.5)]) }
    refuse { $0.layers[0].anim.opacity = Track(keys:[Keyframe(time:1,value:2)]) }
    refuse { $0.layers[0].anim.x.modifier = .oscillate }
    refuse { $0.layers[0].anim.rotation.muted = true }
    refuse { $0.layers[2].visible = false; $0.layers[0].pivot = .zero }
    refuse { $0.layers[0].production = .init(tags:[],note:"not in original",color:.red) }
    refuse { $0.camera.exposure = FilmExposure() }
    refuse { $0.layers[3].pathFollow?.normal = 8 }
    rejected { _ = try MohoOverlay.preview(p,original:work.appendingPathComponent("Koi.moho")) }
    let mock = work.appendingPathComponent("fixture.moho")
    let unsafe = try MohoExchange.load(mock).project
    rejected { _ = try MohoOverlay.preview(unsafe,original:mock) }
    let script = work.appendingPathComponent("fixture.mohoproj")
    let unsafeDoc = try MohoExchange.load(script).project
    rejected { _ = try MohoOverlay.preview(unsafeDoc,original:script) }
    let duplicate = MohoSplice(Data(#"{"a":1,"\u0061":2}"#.utf8))
    rejected { _ = try duplicate.finish() }
    let unknown = MohoSplice(Data(#"{"n":1.12345678901234567890123456789,"li\not":"unchanged","a":[{"x":0}]}"#.utf8))
    try unknown.replace(["a","0","x"],2.5)
    let text = String(decoding:try unknown.finish(),as:UTF8.self)
    check(text == #"{"n":1.12345678901234567890123456789,"li\not":"unchanged","a":[{"x":2.5}]}"#)
    print("PASS overlay: preserves unknown lexical precision and escaped keys, rejects 20 changed / invalid / ambiguous / unsupported inputs, read-only AI inspection")
}

func overlayPublic(_ root: URL, names: [String]) throws {
    if names.contains("virus.moho") { try sparsePositionChecks(root) }
    for name in names {
        let url = root.appendingPathComponent(name)
        var p = try MohoExchange.load(url).project
        let layer = p.layers[0]
        p.layers[0].visible.toggle()
        let last = Int((p.duration*Double(p.fps)).rounded())-1
        let keys = [(0,12.0),(last,48.0)].map { Keyframe(time:Double($0.0)/Double(p.fps),value:$0.1,easing:.linear) }
        p.layers[0].anim.x = Track(keys:keys)
        p.layers[0].anim.y = Track(keys:[Keyframe(time:0,value:-7,easing:.linear)])
        do {
            let patch = try MohoOverlay.preview(p,original:url)
            check(patch.receipt.changedValues == 4 && patch.receipt.sampledFrames == last+1)
            let output = work.appendingPathComponent("SourcePatch-"+name+".moho")
            try patch.output.bytes.write(to:output)
            let data:[String:String] = ["id":layer.id.uuidString.lowercased(),"sha256":p.mohoOrigin!.sha256,
                                      "retained":String(patch.receipt.preservedJSONBytes)]
            try JSONEncoder().encode(data).write(to:work.appendingPathComponent("SourcePatch-"+name+".json"))
            print("PASS overlay \(name): same version + original structure; \(patch.receipt.preservedJSONBytes) source bytes retained")
        } catch { print("FAIL PUBLIC PATCH", name, error); throw error }
    }
}

private func swapSlots(_ p: inout Project, _ i: Int, _ j: Int) {
    let slot = p.layers[i].order
    p.layers[i].order = p.layers[j].order
    p.layers[j].order = slot
}

private func courseOrderEndChecks(_ root: URL) throws {
    for (name, left, right) in [("Cans","can6","can1"), ("Kusi","eyes","nose")] {
        let url = root.appendingPathComponent(name+".moho")
        let bytes = try Data(contentsOf:url)
        var p = try MohoExchange.load(url).project
        let a = p.layers.firstIndex { $0.name == left }!
        let b = p.layers.firstIndex { $0.name == right }!
        swapSlots(&p,a,b)
        try p.extendProduction(frames:264)
        let patch = try MohoOverlay.preview(p,original:url)
        check(patch.receipt.changedValues == 2 && patch.receipt.changes.count == 2)
        check(patch.receipt.preservedJSONBytes == patch.receipt.originalJSONBytes-3)
        let output = work.appendingPathComponent("Private-"+name+"-order.moho")
        try patch.output.bytes.write(to:output)
        let copy = try MohoExchange.load(output).project
        check(copy.layers[a].id == p.layers[b].id && copy.layers[b].id == p.layers[a].id)
        check(copy.duration == 11 && copy.layers.count == p.layers.count)
        let original = try Data(contentsOf:url)
        check(bytes == original)
        let second = try MohoOverlay.preview(copy,original:output)
        check(second.receipt.changedValues == 0)
        print("PASS W06 \(name) source slot swap + 240→264 frames, \(patch.receipt.preservedJSONBytes)/\(patch.receipt.originalJSONBytes) JSON bytes retained")
    }
    // A live physics world is not just a static group of shapes.
    let physics = root.appendingPathComponent("Cans_physics.moho")
    let base = try MohoExchange.load(physics).project
    var changed = base
    try changed.extendProduction(frames:300)
    rejected { _ = try MohoOverlay.preview(changed,original:physics) }
    changed = base
    let children = changed.layers.indices.filter { changed.layers[$0].parentID == changed.layers[0].id }
    check(children.count >= 2)
    swapSlots(&changed,children[0],children[1])
    rejected { _ = try MohoOverlay.preview(changed,original:physics) }
}

private func overlayOrderEndChecks() throws {
    typealias Obj = MohoExchange.Object
    let original = work.appendingPathComponent("PaperFlight.moho")
    let source = try MohoExchange.prepared(Data(contentsOf:original)).1
    let base = try MohoExchange.load(original).project
    var p = base
    swapSlots(&p,0,1)
    swapSlots(&p,3,4)
    let ordered = try MohoOverlay.preview(p,original:original)
    check(ordered.receipt.changedValues == 2)
    check(ordered.receipt.originalJSONBytes == ordered.receipt.preservedJSONBytes)
    let copy = ordered.output.preview.project
    check(copy.layers.map(\.id) == [1,0,2,4,3,5].map { p.layers[$0].id })
    check(copy.layers[2].childIDs == [p.layers[4].id,p.layers[3].id])
    try ordered.output.bytes.write(to:work.appendingPathComponent("SlotSwap.moho"))
    try saveHTML(p,"SlotSwapTarget")
    try saveHTML(copy,"SlotSwap")

    // Non-1 start; the command names the new total, not a source frame.
    // Mix nested and top-level reorders with a longer Unicode patch, a
    // sampled channel in the extended tail and an unrecognised decimal.
    var doc = source
    var settings = doc["project_data"] as! Obj
    settings["start_frame"] = 7
    doc["project_data"] = settings
    var rows = doc["layers"] as! [Obj]
    rows[0]["unknown"] = "KEEPDECIMAL"
    doc["layers"] = rows
    let raw = String(decoding:try JSONSerialization.data(withJSONObject:doc,options:.prettyPrinted), as:UTF8.self)
        .replacingOccurrences(of:"\"KEEPDECIMAL\"",with:"0.12345678901234567890123456789")
    let url = work.appendingPathComponent("LongTail.mohoproj")
    try Data(raw.utf8).write(to:url)
    var mixed = try MohoExchange.load(url).project
    check(mixed.duration == 90.0/24)
    swapSlots(&mixed,0,1)
    swapSlots(&mixed,3,4)
    mixed.layers[0].name = "🌅 · 落日（收尾）"
    mixed.layers[4].anim.x = track([(0,0),(89,10),(113,32)])
    try mixed.extendProduction(frames:114)
    let pack = work.appendingPathComponent("LongTail.animuse-pack")
    try ProjectPack.save(mixed,audioURL:nil,to:pack)
    let restored = try ProjectPack.load(Data(contentsOf:pack)).0
    check(restored == mixed)
    let patch = try MohoOverlay.preview(restored,original:url)
    check(patch.receipt.changedValues == 7 && patch.receipt.sampledFrames == 114)
    let result = patch.output.preview.project
    check(result.duration == 114.0/24 && result.layers[1].name == mixed.layers[0].name)
    near(result.layers[3].anim.x.value(at:113.0/24),32)
    try patch.output.bytes.write(to:work.appendingPathComponent("LongTail.moho"))
    let untouched = try String(contentsOf:url,encoding:.utf8)
    check(untouched == raw)
    try saveHTML(mixed,"LongTailTarget")
    try saveHTML(result,"LongTail")

    func rejectProject(_ edit:(inout Project)->Void) {
        var q = base; edit(&q)
        rejected { _ = try MohoOverlay.preview(q,original:original) }
    }
    rejectProject { $0.layers[0].order = 1 }
    rejectProject { $0.layers[0].order = 100 }
    rejectProject { swapSlots(&$0,0,3) }
    rejectProject { swapSlots(&$0,0,5) } // spans a group
    rejectProject { swapSlots(&$0,3,4); $0.layers[4].parentID = nil }
    rejectProject { $0.duration = 3.5 }
    var longTail = base
    try longTail.extendProduction(frames:600*24)
    let extended = try MohoOverlay.preview(longTail,original:original)
    near(extended.output.preview.project.duration,600)
    rejectProject { $0.duration = 600.0+1/24.0 }
    rejectProject { $0.duration = 4.0001 }
    rejectProject { swapSlots(&$0,3,4); $0.layers[3].pivot = .zero }
    let alternate = work.appendingPathComponent("Dependency.mohoproj")
    func rejectDocument(_ change:(inout Obj)->Void, extending:Bool=false) throws {
        var altered = source
        change(&altered)
        let bytes = try JSONSerialization.data(withJSONObject:altered)
        try bytes.write(to:alternate)
        var local = try MohoExchange.load(alternate).project
        if extending { try local.extendProduction(frames:120) }
        else { swapSlots(&local,3,4) }
        rejected { _ = try MohoOverlay.preview(local,original:alternate) }
        let unchanged = try Data(contentsOf:alternate)
        check(bytes == unchanged)
    }
    for (key,value) in [("group_mask",1 as Any), ("depth_sort",true), ("distance_sort",true),
                        ("layer_ordering",["type":"String","when":[0,10],"val":["","A|B"]] as Obj),
                        ("layer_ref_fileref",["path":"ref.moho"]), ("timing_offset",1)] {
        try rejectDocument({ doc in
            var r = doc["layers"] as! [Obj]
            r[2][key] = value
            doc["layers"] = r
        })
    }
    try rejectDocument({ doc in
        var r = doc["layers"] as! [Obj]
        var nested = r[2]["layers"] as! [Obj]
        nested[0]["masking"] = 1
        r[2]["layers"] = nested
        doc["layers"] = r
    })
    try rejectDocument({ $0["opaque_channel"] = ["when":[0,97],"val":[0,1]] },extending:true)
    try rejectDocument({ $0["opaque_channel"] = ["when":[false],"val":[0]] },extending:true)
    try rejectDocument({ $0["documentviewstate"] = ["DocState_playEnd":95] },extending:true)
    try rejectDocument({ doc in
        var data = doc["project_data"] as! Obj
        data["soundtrack"] = "ignored.aiff"
        doc["project_data"] = data
    },extending:true)
    let sw = work.appendingPathComponent("SwitchStudy.moho")
    var switched = try MohoExchange.load(sw).project
    let switchGroup = switched.layers.first { $0.kind == .switchLayer && $0.childIDs.count > 1 }!
    let ids = switchGroup.childIDs.compactMap { switched.layerIndex($0) }
    swapSlots(&switched,ids[0],ids[1])
    rejected { _ = try MohoOverlay.preview(switched,original:sw) }

    let json = Data(#"{"a":[{"n":1.200000000000000000003},  {"n":2}],"b":42}"#.utf8)
    let lexical = MohoSplice(json)
    try lexical.reorder(["a"],sourceIndices:[1,0])
    try lexical.replace(["a","1","n"],222)
    let reordered = String(decoding:try lexical.finish(),as:UTF8.self)
    check(reordered == #"{"a":[{"n":222},  {"n":1.200000000000000000003}],"b":42}"#)
    for order in [[0,0],[0,1],[1,2],[1,0,2],[-1,0],[1]] {
        rejected {
            let bad = MohoSplice(json)
            try bad.reorder(["a"],sourceIndices:order)
            _ = try bad.finish()
        }
    }
    for input in [#"{"a":[{},{"script":"unsafe"}]}"#, #"{"a":[{"x":1,"\u0078":2},{}]}"#] {
        rejected {
            let bad = MohoSplice(Data(input.utf8))
            try bad.reorder(["a"],sourceIndices:[1,0])
            _ = try bad.finish()
        }
    }
    print("PASS W06 two nested permutations, new name + 114 sampled frames (source 7…120); strict invalid slots/dependencies/hidden keys refused")
}

/// A one-frame drift becomes visible after 1000 samples if the editor
/// accidentally divides times by the nominal rate. Test both decimal and
/// canonical spellings, preserving the original token in each document.
private func fractionalOverlayChecks() throws {
    typealias Obj = MohoExchange.Object
    let source = work.appendingPathComponent("Koi.moho")
    var doc = try MohoExchange.prepared(Data(contentsOf:source)).1
    var settings = doc["project_data"] as! Obj
    let count = 1002
    for nominal in [24,30,60] {
        let clock = try FrameClock(numerator:nominal*1000,denominator:1001)
        for (suffix,value) in [("decimal",Double(clock.display)!),("exact",clock.rate)] {
            let key = "Clock-\(nominal)-\(suffix)"
            let url = work.appendingPathComponent(key+".mohoproj")
            settings["fps"] = value
            doc["project_data"] = settings
            let bytes = try JSONSerialization.data(withJSONObject:doc)
            try bytes.write(to:url)
            let original = try MohoExchange.load(url).project
            check(original.frameClock == clock && original.duration == clock.seconds(51))
            let unchanged = try MohoOverlay.preview(original,original:url)
            let originalCopy = try MohoExchange.prepared(unchanged.output.bytes).0
            check(unchanged.receipt.changedValues == 0 && bytes == originalCopy)
            var p = original
            try p.extendProduction(frames:count)
            let fish = p.layers.firstIndex { $0.name == "锦鲤" }!
            let eye = p.layers.firstIndex { $0.name == "眨眼" }!
            let body = p.layers.firstIndex { $0.name == "鱼身" }!
            func keyframe(_ slot:Int, _ v: Double) -> Keyframe {
                Keyframe(time:clock.seconds(slot),value:v,easing:.linear)
            }
            p.layers[fish].anim.x = Track(keys:[keyframe(0,10),keyframe(1001,145)])
            p.layers[fish].anim.y = Track(keys:[keyframe(0,0),keyframe(1001,-27)])
            p.layers[eye].anim.switchIndex = Track(defaultValue:0,isDiscrete:true,keys:[
                keyframe(0,0),keyframe(299,1),keyframe(999,0),keyframe(1001,1)])
            let start = MohoReader.uniformPaint(p.layers[body].art!.shapes[2].fillHex)
            let end = MohoReader.uniformPaint("#037D97")
            p.layers[body].art!.shapes[2].gradient = start
            p.layers[body].art!.shapes[2].paintStyle = PaintStyle(name:"",base:start,keys:[
                PaintKey(time:0,gradient:start),PaintKey(time:clock.seconds(1001),gradient:end)])
            p.markers = [.init(time:clock.seconds(299),name:"转场"),.init(time:clock.seconds(1001),name:"片尾")]
            let pack = work.appendingPathComponent(key+".animuse-pack")
            try ProjectPack.save(p,audioURL:nil,to:pack)
            let saved = try ProjectPack.load(Data(contentsOf:pack)).0
            check(saved == p)
            let patch = try MohoOverlay.preview(saved,original:url)
            check(patch.receipt.sampledFrames == 3*count)
            let out = work.appendingPathComponent(key+".moho")
            try patch.output.bytes.write(to:out)
            let copy = try MohoExchange.load(out).project
            check(copy.frameClock == clock && copy.duration == clock.seconds(count))
            check(copy.markersList.map(\.time) == [clock.seconds(299),clock.seconds(1001)])
            check(copy.layers[eye].anim.switchIndex.keys.map(\.time) == [0,299,999,1001].map(clock.seconds))
            check(copy.layers[body].art?.shapes[2].paintStyle?.keys.last?.time == clock.seconds(1001))
            for i in 0..<count {
                let t = Double(i)*1001/Double(nominal*1000)
                near(copy.layers[fish].anim.x.value(at:t),10+135*Double(i)/1001)
                near(copy.layers[fish].anim.y.value(at:t),-27*Double(i)/1001)
                check(copy.layers[eye].anim.switchIndex.value(at:t) == ((299..<999).contains(i) || i == 1001 ? 1.0 : 0.0))
            }
            let untouched = try Data(contentsOf:url)
            check(untouched == bytes)
            var offClock = original
            try offClock.setFrameRate(numerator:nominal,denominator:1)
            offClock.duration = offClock.frameClock.seconds(51)
            rejected { _ = try MohoOverlay.preview(offClock,original:url) }
            var offGrid = original
            offGrid.markers = [.init(time:1.0/Double(nominal),name:"不是原帧")]
            rejected { _ = try MohoOverlay.preview(offGrid,original:url) }
            print("PASS W06 \(key): source clock retained, 1002 XY + switch + paint frames, two marker offsets, pack + reread; nominal substitutions refused")
        }
    }
    settings["fps"] = 29.98 // The display fallback must not authorize a source edit.
    doc["project_data"] = settings
    let unusual = work.appendingPathComponent("Clock-nonstandard.mohoproj")
    try JSONSerialization.data(withJSONObject:doc).write(to:unusual)
    let approximate = try MohoExchange.load(unusual).project
    check(approximate.isIntegerFrameRate && approximate.fps == 30)
    rejected { _ = try MohoOverlay.preview(approximate,original:unusual) }
}


func pointDeformationChecks() throws {
    let guide = work.appendingPathComponent("Helio.moho")
    func source(_ name: String, from:URL, draw:[(PointRef,Vec2,Double)], label:String) throws {
        let bytes = try Data(contentsOf:from)
        let original = try MohoExchange.load(from).project
        let i = original.layers.firstIndex { $0.name == name }!
        var p = original
        for (ref, delta, t) in draw {
            let frame = p.layers[i].vectorArt(at:t)!
            let origin = PointEditing.points(in:frame).first { $0.ref == ref }!.position
            try p.layers[i].keyPoint(ref,to:origin+delta,at:t,easing:.linear)
        }
        let pack = work.appendingPathComponent(label+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let saved = try ProjectPack.load(Data(contentsOf:pack)).0
        check(saved == p)
        let patch = try MohoOverlay.preview(saved,original:from)
        let path = work.appendingPathComponent(label+".moho")
        try patch.output.bytes.write(to:path)
        let copy = try MohoExchange.load(path).project
        check(patch.receipt.changes.count == 1 && patch.receipt.sampledFrames > 0)
        check(copy.layers[i].id == p.layers[i].id)
        check(copy.layers[i].art?.pointTopology == p.layers[i].art?.pointTopology)
        let n = p.frameClock.count(seconds:p.duration)!
        for f in 0..<n {
            let t = p.frameClock.seconds(f)
            let a = PointEditing.points(in:p.layers[i].vectorArt(at:t)!)
            let b = PointEditing.points(in:copy.layers[i].vectorArt(at:t)!)
            check(a.map(\.ref) == b.map(\.ref))
            near(zip(a,b).map { $0.position.distance(to:$1.position) }.max() ?? 1,0)
        }
        try saveHTML(p,label+"Target")
        try saveHTML(copy,label)
        let unchanged = try Data(contentsOf:from)
        check(unchanged == bytes)
        print("PASS W06 \(label): save, reopen, exact source geometry/audio-independent, \(n) editable poses verified")
    }
    try source("导线",from:guide,draw:[(.init(shape:0,command:1,role:.controlIn),Vec2(0,26),1)],
               label:"CurveDeform")
    let paper = work.appendingPathComponent("PaperFlight.moho")
    try source("纸翼 · 折痕",from:paper,draw:[(.init(shape:0,command:1,role:.anchor),Vec2(11,-24),1.5)],
               label:"AnchorDeform")

    // One curve traversed by two shapes in opposite directions. Both
    // anchors and reversed handles are shared in the original geometry.
    var doc = try MohoExchange.prepared(Data(contentsOf:guide)).1
    var layers = doc["layers"] as! [MohoExchange.Object]
    var m = layers[2]["mesh"] as! MohoExchange.Object
    var shapes = m["shapes"] as! [MohoExchange.Object]
    var copy = shapes[0]
    copy["id"] = 1
    var edges = copy["edges"] as! MohoExchange.Object
    for key in ["curve","segment","flag"] { edges[key] = (edges[key] as! [Int]).reversed().map { $0 } }
    copy["edges"] = edges
    shapes.append(copy); m["shapes"] = shapes; layers[2]["mesh"] = m; doc["layers"] = layers
    let shared = work.appendingPathComponent("SharedCurve.mohoproj")
    try JSONSerialization.data(withJSONObject:doc).write(to:shared)
    let old = try MohoExchange.load(shared).project
    try saveHTML(old,"SharedOriginal")
    var d = old
    let handle = PointRef(shape:0,command:1,role:.controlIn)
    let art = old.layers[2].art!
    let value = PointEditing.points(in:art).first { $0.ref == handle }!.position+Vec2(14,9)
    let inverse = PointEditing.points(in:art).first {
        $0.ref.shape == 1 && $0.ref.role == .controlOut && $0.position.distance(to:value-Vec2(14,9)) < 1e-7
    }
    check(inverse != nil,"corresponding reversed handle")
    try d.layers[2].keyPoint(handle,to:value,at:1)
    do { _ = try MohoOverlay.preview(d,original:shared); check(false,"diverging raw handle aliased") }
    catch MohoOverlay.Failure.sharedPoint {}
    try source("光绘",from:shared,draw:[(handle,Vec2(14,9),1),(inverse!.ref,Vec2(14,9),1)],label:"SharedHandles")

    for t in [0.0,0.043] {
        var d = old
        try d.layers[2].keyPoint(handle,to:value,at:t)
        try d.layers[2].keyPoint(inverse!.ref,to:value,at:t)
        rejected { _ = try MohoOverlay.preview(d,original:shared) }
    }
    var modified = doc
    var rows = layers
    var mesh = m
    var pts = mesh["points"] as! [MohoExchange.Object]
    var pos = pts[0]["position"] as! MohoExchange.Object
    var vals = pos["val"] as! [MohoExchange.Object]
    vals[0]["foreignComponent"] = 0.33
    pos["val"] = vals; pts[0]["position"] = pos
    mesh["points"] = pts; rows[2]["mesh"] = mesh; modified["layers"] = rows
    let foreign = work.appendingPathComponent("ForeignPoint.mohoproj")
    try JSONSerialization.data(withJSONObject:modified).write(to:foreign)
    var f = try MohoExchange.load(foreign).project
    let a = PointRef(shape:0,command:0,role:.anchor)
    let origin = PointEditing.points(in:f.layers[2].art!).first { $0.ref == a }!.position
    let alias = PointEditing.points(in:f.layers[2].art!).first {
        $0.ref.shape == 1 && $0.ref.role == .anchor && $0.position == origin
    }!
    try f.layers[2].keyPoint(a,to:origin+Vec2(5,7),at:1)
    try f.layers[2].keyPoint(alias.ref,to:origin+Vec2(5,7),at:1)
    do { _ = try MohoOverlay.preview(f,original:foreign); check(false,"erased foreign position component") }
    catch MohoOverlay.Failure.dependency {}
}

// Pinned public v1040 projects, not the freshly generated clean writer.
// Both have an authored F24 and start at F1. The bone also has a cycle at F48.
private func sparsePositionChecks(_ root:URL) throws {
    try singletonPositionGuardChecks(root)
    for name in ["hand puppet.moho","virus.moho"] {
        let url = root.appendingPathComponent(name), isBone = name == "virus.moho"
        let base = try MohoExchange.load(url).project
        let time = base.frameClock.seconds(23)
        let slot = isBone ? base.bones.firstIndex(where:{ $0.name == "prawa reka" })!
                          : base.layers.firstIndex(where:{ $0.name == "kości" })!
        func trackPair(_ p:Project) -> (Track,Track) {
            if isBone { return (p.bones[slot].anim.x,p.bones[slot].anim.y) }
            return (p.layers[slot].anim.x,p.layers[slot].anim.y)
        }
        let (x,y) = trackPair(base)
        let index = x.keys.firstIndex(where:{ $0.time == time })!
        let count = isBone ? 144 : 168
        var draft = base
        if isBone {
            let change = PoseKeys.Change(base.bones[slot].id,.x,116.39844)
            let report = try PoseKeys.write([change],at:time,in:&draft)
            check(report.replaced == 1 && report.inserted == 0)
        } else {
            draft.layers[slot].anim.x.keys[index].value += 18
        }
        let reopened = try ProjectFile.decode(JSONEncoder().encode(draft))
        let patch = try MohoOverlay.preview(reopened,original:url)
        let copy = patch.output.preview.project
        check(patch.receipt.changedValues == 1 && patch.receipt.sampledFrames == count)
        check(patch.receipt.originalJSONBytes-patch.receipt.preservedJSONBytes == 9)
        check(patch.receipt.changes.first?.contains("原轴位置") == true)
        let out = work.appendingPathComponent("SparseXY-"+name)
        try patch.output.bytes.write(to:out)
        let (xx,yy) = trackPair(copy)
        check(xx.keys.map(\.time) == x.keys.map(\.time) && yy.keys.map(\.time) == y.keys.map(\.time))
        for frame in 0..<count {
            let t = base.frameClock.seconds(frame)
            near(xx.value(at:t),trackPair(draft).0.value(at:t))
            near(yy.value(at:t),y.value(at:t))
        }
        var inverse = try MohoExchange.load(out).project
        if isBone { inverse.bones[slot].anim.x.keys[index].value = x.keys[index].value }
        else { inverse.layers[slot].anim.x.keys[index].value = x.keys[index].value }
        let recovered = try MohoOverlay.preview(inverse,original:out)
        let originalBytes = try MohoExchange.prepared(Data(contentsOf:url)).0
        let recoveredBytes = try MohoExchange.prepared(recovered.output.bytes).0
        check(originalBytes == recoveredBytes)
        if isBone {
            var altered = draft
            altered.bones[slot].anim.y.keys[index].value -= 9
            let dual = try MohoOverlay.preview(altered,original:url)
            check(dual.receipt.changedValues == 2)
            near(trackPair(dual.output.preview.project).1.keys[index].value,y.keys[index].value-9)
            altered = draft
            altered.bones[slot].anim.x.keys[x.keys.count-1].value += 1
            rejected { _ = try MohoOverlay.preview(altered,original:url) }
            altered = draft
            altered.bones[slot].anim.x.keys.remove(at:index)
            rejected { _ = try MohoOverlay.preview(altered,original:url) }
            altered = draft
            altered.bones[slot].anim.y.keys[index].easing = .easeOut
            rejected { _ = try MohoOverlay.preview(altered,original:url) }
        }
    }
}

private func singletonPositionGuardChecks(_ root:URL) throws {
    let source = root.appendingPathComponent("hand puppet.moho")
    let base = try MohoExchange.prepared(Data(contentsOf:source)).1
    func fixture(_ y:Double, foreign:Bool) throws -> URL {
        var raw = base
        var layers = raw["layers"] as! [[String:Any]]
        var pose = layers[0]["transforms"] as! [String:Any]
        var pos = pose["translation"] as! [String:Any]
        var values = pos["val"] as! [[String:Any]]
        var shapes = Array((pos["interp"] as! [[String:Any]]).prefix(2))
        values = Array(values.prefix(2))
        values[1]["x"] = 0.25; values[1]["y"] = y
        if foreign { shapes[1]["im"] = 2; shapes[1]["foreign_curve_data"] = true }
        pos["when"] = [0,1]; pos["val"] = values; pos["interp"] = shapes
        pose["translation"] = pos; layers[0]["transforms"] = pose; raw["layers"] = layers
        let bytes = try MohoExchange.archive(JSONSerialization.data(withJSONObject:raw))
        let url = work.appendingPathComponent("singleton-pos-\(y)-\(foreign).moho")
        try bytes.write(to:url)
        return url
    }
    for y in [0.0,0.125] {
        let url = try fixture(y,foreign:false)
        var p = try MohoExchange.load(url).project
        let i = p.layers.firstIndex(where:{ $0.name == "kości" })!
        let oldY = p.layers[i].anim.y
        check(p.layers[i].anim.x.keys.count == 1 && p.layers[i].anim.x.keys[0].time == 0)
        p.layers[i].anim.x.keys[0].value = 0
        let output = try MohoOverlay.preview(p,original:url)
        let accepted = output.output.preview.project
        check(output.receipt.changedValues == 1 && accepted.layers[i].anim.x.isEmpty)
        check(accepted.layers[i].anim.y.keys.map(\.value) == oldY.keys.map(\.value))
        let reopened = try MohoExchange.prepared(output.output.bytes).1
        let layers = reopened["layers"] as! [[String:Any]]
        let position = (layers[0]["transforms"] as! [String:Any])["translation"] as! [String:Any]
        check(position["when"] as? [Int] == [0,1])
    }
    let foreign = try fixture(0,foreign:true)
    var draft = try MohoExchange.load(foreign).project
    let i = draft.layers.firstIndex(where:{ $0.name == "kości" })!
    draft.layers[i].anim.x.setKey(time:draft.frameClock.seconds(24),value:3)
    rejected { _ = try MohoOverlay.preview(draft,original:foreign) }
}


private func nativePackageResources() throws {
    let fixture = work.appendingPathComponent("Helio.moho")
    let data = try Data(contentsOf:fixture)
    let (raw,_,_) = try MohoExchange.prepared(data)
    let resource = Data([0,32,64,128,255])
    let original = work.appendingPathComponent("HelioResources.moho")
    let zip = try ZipWriter(url:original)
    try zip.add(name:MohoExchange.member,data:raw)
    try zip.add(name:"Assets/nested/image.png",data:resource)
    try zip.add(name:"preview.jpg",data:Data([1,2,3]))
    try zip.finish()

    let base = try MohoExchange.load(original).project
    let unchanged = try MohoOverlay.preview(base,original:original)
    let originalBytes = try Data(contentsOf:original)
    check(unchanged.output.bytes == originalBytes)
    var edited = base
    edited.layers[2].visible = !edited.layers[2].visible
    let readback = try MohoOverlay.preview(edited,original:original)
    let members = try ZipReader.read(readback.output.bytes)
    check(members.first(where:{ $0.name == "Assets/nested/image.png" })?.data == resource)
    check(!members.contains(where:{ $0.name == "preview.jpg" }))
    check(readback.output.preview.project.layers[2].visible == edited.layers[2].visible)
    try readback.output.bytes.write(to:work.appendingPathComponent("HelioResourcesEdited.moho"))

    for name in ["../image.png","Assets/behaviour.lua","Assets\\bad.png"] {
        let url = work.appendingPathComponent("moho-resource-invalid-"+UUID().uuidString+".moho")
        let zip = try ZipWriter(url:url)
        try zip.add(name:MohoExchange.member,data:raw)
        try zip.add(name:name,data:resource)
        try zip.finish()
        let opened = try MohoExchange.load(url)
        rejected { _ = try MohoOverlay.preview(opened.project,original:url) }
    }
}


/// Optional real-source entry-point fixtures, prepared by switch_rename_proof.py.
/// No fixture is checked in and no desktop application needs to open it.
func sourceSwitchDrawingRenameChecks(_ root:URL) throws {
    func locate(_ p:Project,group:String,child:String) throws -> (Int,Layer) {
        let matches=p.layers.filter { $0.kind == .switchLayer && $0.name==group }
        guard matches.count==1,let parent=matches.first,
              let id=parent.childIDs.first(where:{ p.layer($0)?.name==child }),let i=p.layerIndex(id)
        else { throw MohoOverlay.Failure.structure }
        return (i,parent)
    }
    func edited(_ file:String,_ group:String,_ old:String,_ name:String,_ leaves:Int) throws -> MohoOverlay.Preview {
        let url=root.appendingPathComponent(file)
        let bytes=try Data(contentsOf:url)
        let base=try MohoExchange.load(url).project
        let (i,parent)=try locate(base,group:group,child:old)
        let originalPass=try MohoOverlay.preview(base,original:url)
        check(originalPass.output.bytes==bytes && originalPass.receipt.changedValues==0)
        var draft=base
        draft.layers[i].name=name
        let result=try MohoOverlay.preview(draft,original:url)
        check(result.receipt.changedValues==leaves && result.receipt.changes.count==1)
        check(result.receipt.originalJSONBytes-result.receipt.preservedJSONBytes>0)
        let returned=result.output.preview.project
        let child=base.layers[i].id
        guard let current=returned.layer(parent.id),let renamed=returned.layer(child) else { throw MohoOverlay.Failure.verification }
        check(renamed.name==name && renamed.art==base.layers[i].art && renamed.parentID==parent.id)
        check(current.childIDs==parent.childIDs)
        check(current.anim.switchIndex.keys.map(\.time)==parent.anim.switchIndex.keys.map(\.time) &&
              current.anim.switchIndex.keys.map(\.value)==parent.anim.switchIndex.keys.map(\.value))
        let frames=base.frameClock.count(seconds:base.duration)!
        for f in 0..<frames {
            for ray in [0.0,0.5] {
                let t=base.frameClock.seconds(f)+ray/base.frameRate
                check(parent.anim.switchIndex.value(at:t)==current.anim.switchIndex.value(at:t))
            }
        }
        let remains=try Data(contentsOf:url)
        check(remains==bytes)
        let patched=work.appendingPathComponent("SwitchChild-"+file)
        try result.output.bytes.write(to:patched)
        let reopened=try MohoExchange.load(patched).project
        let second=try MohoOverlay.preview(reopened,original:patched)
        check(second.receipt.changedValues==0 && second.output.bytes==result.output.bytes)
        return result
    }
    func reject(_ file:String,_ group:String,_ name:String,_ proposed:String="Open_Night",
                and other:((inout Project,Layer) -> Void)?=nil) throws {
        let url=root.appendingPathComponent(file)
        let before=try Data(contentsOf:url)
        var p=try MohoExchange.load(url).project
        let (i,parent)=try locate(p,group:group,child:name)
        p.layers[i].name=proposed
        other?(&p,parent)
        do {
            _ = try MohoOverlay.preview(p,original:url)
            check(false,"unsafe Switch rename unexpectedly wrote a copy")
        } catch { check(true) }
        let remains=try Data(contentsOf:url)
        check(remains==before)
    }

    let ayman=try edited("ayman.moho","mouth","close","Quiet_Close",2)
    let aymanReference=try Data(contentsOf:root.appendingPathComponent("AymanRenameReference.moho"))
    let nativeAyman=try MohoExchange.prepared(ayman.output.bytes).0
    let oracleAyman=try MohoExchange.prepared(aymanReference).0
    check(nativeAyman==oracleAyman)
    let eyes=try edited("CircleEyesExcerpt.moho","Eyes_Switch","open","Open_Night",5)
    let reference=try Data(contentsOf:root.appendingPathComponent("CircleEyesReference.moho"))
    let nativeEyes=try MohoExchange.prepared(eyes.output.bytes).0
    let oracleEyes=try MohoExchange.prepared(reference).0
    check(nativeEyes==oracleEyes)
    let members=try ZipReader.read(eyes.output.bytes)
    check(members.map(\.name)==[MohoExchange.member,"UnmodifiedNote.txt"])
    check(members.last?.data==Data("Opaque preserved resource\n".utf8))
    let comment=Data("Animuse fixture - preserved comment".utf8)
    check(eyes.output.bytes.suffix(comment.count)==comment)

    try reject("ep02_sc01_open_loop_hook.moho","Mouth_Switch","closed_neutral")
    try reject("CircleEyesUnknownConsumer.moho","Eyes_Switch","open")
    try reject("CircleEyesExternal.moho","Eyes_Switch","open")
    try reject("CircleEyesExcerpt.moho","Eyes_Switch","open","open_smile")
    try reject("CircleEyesExcerpt.moho","Eyes_Switch","open",and:{ p,parent in
        let pi=p.layerIndex(parent.id)!
        p.layers[pi].anim.switchIndex.setKey(time:p.frameClock.seconds(7),value:1,easing:.linear)
    })
    print("PASS Switch child rename: original Ayman plus exact source Eyes_Switch excerpt, native roundtrip/reopen, unchanged ZIP resource, five negative cases")
}
