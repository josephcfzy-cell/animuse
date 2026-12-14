import Foundation
let a=UUID(), b=UUID(), aid=UUID()
var layer=Layer(name: "test", kind: .text, bounds: Rect(minX:0,minY:0,maxX:200,maxY:140), boundBoneIDs:[a,b], text: TextSpec(text:"A"))
func inputs(_ l: Layer, _ image: String = "", _ m: AffineTransform = .identity, _ size: Double = 70) -> RenderInputs {
    RenderInputs(layer:l,images:[aid:image],rest:[a:.identity,b:m],lengths:[a:20,b:size])
}
let x=inputs(layer)
var edited=layer
edited.name="renamed"; edited.visible=false; edited.order+=1; edited.blendMode = .darken
precondition(inputs(edited)==x)
edited.text?.text="B"; let y=inputs(edited); precondition(y != x)
edited=layer; var effects=LayerEffects(); effects.glow=true; edited.effects=effects; precondition(inputs(edited) != x)
precondition(inputs(layer,"",.translation(Vec2(1,2))) != x)
precondition(inputs(layer,"",.identity,30) != x)
edited=layer; edited.kind = .image; edited.assetID = aid
precondition(inputs(edited,"A") != inputs(edited,"B"))
edited=layer; edited.weightOverrides=[0:[b:1]]
let spec=edited.meshSpec(), weighted=inputs(edited)
precondition(weighted != x && weighted.boundMesh == spec.bounds && weighted.columns == spec.columns && weighted.rows == spec.rows)
let mesh=MeshBuilder.build(bounds:weighted.boundMesh!,columns:weighted.columns,rows:weighted.rows,bones:weighted.boneIDs,mode:weighted.bindingMode,rest:weighted.rest,lengths:weighted.lengths,overrides: weighted.overrides)
precondition(mesh.vertices[0].boneIndex[0]==1 && mesh.vertices[0].boneWeight[0]==1)
edited.boundBoneIDs=(0..<70).map { _ in UUID() }; precondition(inputs(edited).boneIDs.count==60)
print("PASS cache inputs + painted grid + palette cap")
let store=RenderAssetStore<Int>()
let id=layer.id
let old=store.reserve(id:id,inputs:x,synchronous:false)!
precondition(store.reserve(id:id,inputs:x,synchronous:false)==nil)
let newest=store.reserve(id:id,inputs:y,synchronous:false)!
precondition(!store.finish(old,with:1) && store.isPending(id))
precondition(store.finish(newest,with:2) && store.asset(for:id)==2)
precondition(store.reserve(id:id,inputs:y,synchronous:false)==nil)
let removed=store.reserve(id:id,inputs:x,synchronous:false)!
precondition(store.asset(for:id)==nil)
store.retainOnly([]); precondition(!store.finish(removed,with:3) && store.cachedCount==0)
let asyncTicket=store.reserve(id:id,inputs:y,synchronous:false)!
let syncTicket=store.reserve(id:id,inputs:y,synchronous:true)!
precondition(store.finish(syncTicket,with:4) && !store.finish(asyncTicket,with:5) && store.asset(for:id)==4)
let failed=store.reserve(id:id,inputs:x,synchronous:false)!
precondition(!store.finish(failed,with:nil) && !store.isPending(id) && store.asset(for:id)==nil)
precondition(store.buildCount==2)
print("PASS supersession + deletion + sync replacement + failure handling")
let many = (0..<8).map { _ in UUID() }
DispatchQueue.concurrentPerform(iterations: 3000) { n in
    let id=many[n % many.count]
    if let token=store.reserve(id:id,inputs:n % 3 == 0 ? x : y,synchronous:n % 11 == 0) {
        store.finish(token,with:n)
    }
    _=store.asset(for:id); _=store.buildCount; _=store.isPending(id)
    if n % 37 == 0 { store.retainOnly(Set(many.dropFirst())) }
}
let done=store.reserve(id:id,inputs:weighted,synchronous:true)!
precondition(store.finish(done,with:123) && store.asset(for:id)==123 && many.allSatisfy { !store.isPending($0) })
print("PASS 3000 concurrent store operations")
var px:[UInt8]=[0,0,255,255, 128,0,0,128, 17,18,19,25, 0,0,0,0]
let orig=px; PixelChannels.bgraToRGBA(&px); precondition(px==[255,0,0,255,0,0,128,128,19,18,17,25,0,0,0,0]); PixelChannels.bgraToRGBA(&px); precondition(px==orig)
print("PASS BGRA/RGBA red blue alpha and roundtrip")
for size in [Vec2(16,32),Vec2(8192,8192),Vec2(64000,1),Vec2(1,900000),Vec2(1,0.1)] {
    let s=RasterSurface(designSize:size,requestedScale:2)!
    let w=s.size.width*s.scale,h=s.size.height*s.scale
    precondition(w>=0.999999 && w<=2048.00001 && h>=0.999999 && h<=2048.00001)
}
precondition(RasterSurface(designSize: Vec2(.nan,1),requestedScale:2)==nil)
precondition(RasterSurface(designSize: Vec2(1,0),requestedScale:2)==nil)
precondition(RasterSurface(designSize: Vec2(1,1),requestedScale:0)==nil)
precondition(RasterSurface(designSize: Vec2(1,.infinity),requestedScale:1)==nil)
print("PASS normal / large / thin / invalid raster limits")

// A hidden stencil still affects a visible light layer. Pin it across cuts,
// but render and cache only the current shot's full-width backdrop.
do {
    var reel = Project(name: "Offscreen shot cache")
    reel.canvasWidth = 1920; reel.canvasHeight = 1080; reel.fps = 24; reel.duration = 8
    func plate(_ shot: Int, visible: Bool) -> Layer {
        var p = Layer(name: "Plate \(shot)", kind: .vector, tags: ["backdrop", "shot-\(shot)"])
        var opacity = Track(defaultValue: visible ? 1 : 0, isDiscrete: true)
        opacity.setKey(time: 0, value: visible ? 1 : 0)
        opacity.setKey(time: 80.0 / 24, value: visible ? 0 : 1)
        p.anim.opacity = opacity
        return p
    }
    let first = plate(1, visible: true), second = plate(2, visible: false)
    var stencil = plate(1, visible: false)
    stencil.tags = ["shot-1"]; stencil.visible = false
    var light = plate(2, visible: false)
    light.tags = ["shot-2"]; light.maskLayerID = stencil.id
    let character = Layer(name: "Hero", kind: .vector)
    reel.layers = [first, second, stencil, light, character]
    guard let win = ShotTextureWindow(project: reel) else { preconditionFailure("Expected shot texture window.") }
    let cut = 80.0 / 24
    precondition(win.pinned == [stencil.id, character.id])
    precondition(win.active(in: Pose(project: reel, time: cut.nextDown)).map(\.id) == [first.id])
    precondition(win.active(in: Pose(project: reel, time: cut)).map(\.id) == [second.id, light.id])
    precondition(win.active(in: Pose(project: reel, time: 0)).map(\.id) == [first.id])
    reel.fps = 30
    precondition(ShotTextureWindow(project: reel)?.pinned == [stencil.id,character.id])
    print("PASS hard-cut offscreen texture window, pinned mask and backward seek at 24/30")
}

// An authored portrait switch with no production tags must not preload every
// indexed image. Includes out-of-order scrubs and an isolated half-promoted
// group. Compare every sample against the unpruned image requirement.
do {
    var p = Project(name:"Exposure residency")
    p.canvasWidth = 720; p.canvasHeight = 1280; p.duration = 1800
    try p.setFrameRate(numerator:30000,denominator:1001)
    let n = 180
    var hold = Layer(name:"Lips",kind:.switchLayer)
    var children = [Layer]()
    for i in 0..<n {
        let child = Layer(name:"Cel \(i)",kind:.image,parentID:hold.id,order:i+1)
        children.append(child)
        hold.anim.switchIndex.setKey(time:p.frameClock.seconds(i * 3),value:Double(i))
    }
    hold.childIDs = children.map(\.id)
    var mask = Layer(name:"Mask",kind:.vector,visible:false)
    mask.anim.opacity = Track(defaultValue:1,isDiscrete:true)
    var fill = Layer(name:"Fill",kind:.vector)
    fill.maskLayerID = mask.id
    var isolated = Layer(name:"Subpixel contribution",kind:.group)
    isolated.isolatedGroup = true
    isolated.anim.opacity = Track(defaultValue:1,isDiscrete:true)
    isolated.anim.opacity.setKey(time:0,value:0.0005)
    isolated.anim.opacity.setKey(time:1,value:0)
    let light = Layer(name:"Light",kind:.vector,parentID:isolated.id)
    isolated.childIDs = [light.id]
    var lane = Layer(name:"Lane",kind:.group)
    lane.stageLane = .note(span:.init(start:1,end:2),text:"Test")
    let note = Layer(name:"Lettering",kind:.text,parentID:lane.id)
    lane.childIDs = [note.id]
    p.layers = [hold] + children + [mask,fill,isolated,light,lane,note]
    let window = ShotTextureWindow(project:p)!
    precondition(window.pinned == [mask.id,fill.id])
    let store = RenderAssetStore<Int>()
    var peak = 0
    let frames = Array(0..<(3*n)) + [0,90,42,51,0,538,0,35000,1]
    let start = Date()
    for i in frames {
        let t = p.frameClock.seconds(i)
        let pose = Pose(project:p,time:t)
        let wanted = window.resident(in:pose)
        let cel = children[min(i/3,n-1)]
        var expected:Set<UUID> = [mask.id,fill.id,cel.id]
        if t < 1 { expected.insert(light.id) }
        if t >= 1 && t < 2 { expected.insert(note.id) }
        precondition(wanted == expected)
        precondition(Set(p.layers.filter(pose.isVisible).map(\.id)).isSubset(of:wanted))
        store.retainOnly(wanted)
        for id in wanted where store.asset(for:id) == nil {
            let ticket = store.reserve(id:id,inputs:inputs(p.layer(id)!),synchronous:true)!
            precondition(store.finish(ticket,with:i))
        }
        precondition(store.cachedCount == wanted.count)
        peak = max(peak,wanted.count)
    }
    precondition(peak == 4 && store.buildCount < frames.count / 2)
    print("PASS \(p.layers.count) layers · \(n) untagged cels · 30000/1001 · \(frames.count) evaluated poses · \(window.deferred.count + window.pinned.count) drawable slots → \(peak) peak resident slots · \(store.buildCount) abstract builds · \(String(format:"%.3f",Date().timeIntervalSince(start))) s host CPU (no GPU claim)")
    var plain = Project(name:"No timeline")
    plain.layers = [fill]
    precondition(ShotTextureWindow(project:plain) == nil)
}
