import Foundation

var p = Project(name: "Motion precision")
p.canvasWidth = 1920; p.canvasHeight = 1080
p.fps = 24; p.duration = 2
let t = 7.0 / 24
var joint = Bone(name: "ankle", head: Vec2(1510, 953), length: 40)
joint.anim.rotation.setKey(time: 0, value: 0)
joint.anim.rotation.setKey(time: t, value: 0.025791)
joint.anim.x.setKey(time: t, value: 0.104825)
p.bones = [joint]
let extent = Rect(minX: 1498, minY: 946, maxX: 1542, maxY: 961)
let art = VectorArt(shapes: [VectorShape(fillHex: "#334759", commands: Shapes.rect(extent))])
var shoe = Layer(name: "shoe", kind: .vector, art: art, pivot: extent.center, bounds: extent,
                 boundBoneIDs: [joint.id], bindingMode: .rigid)
shoe.anim.rotation.setKey(time: 0, value: 0)
shoe.anim.rotation.setKey(time: t, value: 0.03862)
p.layers = [shoe]
p.camera.useTrackCenter = true
p.camera.x.setKey(time: t, value: 944.78362)
p.camera.y.setKey(time: t, value: 526.29419)
p.camera.zoom.setKey(time: t, value: 1.00046339)
let pose = Pose(project: p, time: t)
let html = HTMExport.encode(project: p, audio: nil, options: .init(fps: 24))
let open = "<script type=\"application/json\" id=\"animuse-data\">"
let start = html.range(of: open)!.upperBound
let end = html[start...].range(of: "</script>")!.lowerBound
let data = try JSONSerialization.jsonObject(with: Data(html[start..<end].utf8)) as! [String: Any]
let layers = data["layers"] as! [[String: Any]]
let boneBlock = data["bones"] as! [String: Any]
let m = layers[0]["m"] as! [Double]
let f = boneBlock["f"] as! [Double]
let c = data["cam"] as! [Double]
func check(_ encoded: ArraySlice<Double>, _ expected: [Double]) {
    precondition(encoded.count == expected.count)
    precondition(zip(encoded,expected).allSatisfy { abs($0.0 - $0.1) < 0.000000501 })
}
check(f[42..<48], pose.skinMatrix(forBone: joint.id).array)
check(m[42..<48], pose.layerTransform[shoe.id]!.array)
let z = pose.camera.zoom
check(c[21..<24], [z, p.canvasWidth/2 - z*pose.camera.center.x, p.canvasHeight/2 - z*pose.camera.center.y])
print("PASS actual HTML bone, layer and camera matrices retain movement below .001; old 3-decimal data would fail.")

/// Blue -> red for one source picture -> blue. Select a picture that the
/// published lightweight scheduler cannot possibly sample with 1,200 slots.
var reel = Project(name: "单帧信号")
try reel.setFrameRate(numerator:24_000,denominator:1001)
let sourceCount = 1_800
reel.duration = reel.frameClock.seconds(sourceCount)
reel.canvasWidth = 192; reel.canvasHeight = 96; reel.loop = false
let budget = HTMExport.Options().maxFrames
let seen = Set((0..<budget).map { slot in
    Int((Double(slot)*reel.duration/Double(budget-1)*reel.frameRate + 1e-8).rounded(.down))
})
let missed = (1250..<1400).first { !seen.contains($0) }!
let flag = Rect(minX:48,minY:22,maxX:144,maxY:74)
func ink(_ name:String,_ fill:String,_ order:Int) -> Layer {
    let art = VectorArt(shapes:[VectorShape(fillHex:fill,commands:Shapes.rect(flag))])
    return Layer(name:name,kind:.vector,order:order,art:art,bounds:flag)
}
var blue = ink("待命","#1E53BC",1), red = ink("信号","#CD321E",2)
var switcher = Layer(name:"信号灯",kind:.switchLayer,order:0,childIDs:[blue.id,red.id],bounds:flag)
switcher.anim.switchIndex.setKey(time:0,value:0,easing:.linear)
switcher.anim.switchIndex.setKey(time:reel.frameClock.seconds(missed),value:1,easing:.linear)
switcher.anim.switchIndex.setKey(time:reel.frameClock.seconds(missed+1),value:0,easing:.linear)
blue.parentID=switcher.id; red.parentID=switcher.id
reel.layers=[switcher,blue,red]
let reopened = try ProjectFile.decode(JSONEncoder().encode(reel))
precondition(reopened == reel)
let exactOptions = HTMExport.Options(fps:15,everySourceFrame:true)
let exactHTML = HTMExport.encode(project:reopened,audio:nil,options:exactOptions)
let compactHTML = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:reel.fps))
func payload(_ s:String) throws -> [String:Any] {
    let a = s.range(of:open)!.upperBound
    let b = s[a...].range(of:"</script>")!.lowerBound
    return try JSONSerialization.jsonObject(with:Data(s[a..<b].utf8)) as! [String:Any]
}
let x = try payload(exactHTML), y = try payload(compactHTML)
let preflight = try HTMExport.exactFrameCount(for:reopened)
precondition(preflight == sourceCount)
precondition(x["n"] as? Int == sourceCount+1 && x["spread"] == nil && x["fpsNumerator"] as? Int == 24_000 &&
             x["fpsDenominator"] as? Int == 1001 && x["d"] as? Double == reopened.duration)
precondition(y["n"] as? Int == 1200 && y["spread"] as? Bool == true)
var pcm = Data()
func tag(_ value:String) { pcm.append(contentsOf:value.utf8) }
func u16(_ value:UInt16) { var x=value.littleEndian; withUnsafeBytes(of:&x) { pcm.append(contentsOf:$0) } }
func u32(_ value:UInt32) { var x=value.littleEndian; withUnsafeBytes(of:&x) { pcm.append(contentsOf:$0) } }
tag("RIFF"); u32(16_036); tag("WAVEfmt "); u32(16); u16(1); u16(1); u32(8_000); u32(16_000); u16(2); u16(16)
tag("data"); u32(16_000)
for i in 0..<8_000 { u16(UInt16(bitPattern:Int16(sin(Double(i) * .pi / 20)*5_000))) }
let voiced=HTMExport.encode(project:reopened,audio:pcm,audioMime:"audio/wav",options:exactOptions)
let voiceParsed=try payload(voiced)
precondition(voiceParsed["n"] as? Int == sourceCount+1 &&
             voiced.contains("data:audio/wav;base64,"+pcm.base64EncodedString()) && !exactHTML.contains("data:audio/"))
var tooLong=reopened; tooLong.duration=tooLong.frameClock.seconds(3_601)
precondition((try? HTMExport.exactFrameCount(for:tooLong)) == nil &&
             HTMExport.encode(project:tooLong,audio:nil,options:exactOptions).isEmpty)
var tooHeavy=reopened
tooHeavy.layers += (0..<900).map { _ in ink("过重","#172F39",3) }
precondition((try? HTMExport.exactFrameCount(for:tooHeavy)) == nil)
if let dir=ProcessInfo.processInfo.environment["ANIMUSE_WEB_EVIDENCE"] {
    let root=URL(fileURLWithPath:dir)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    try ProjectPack.save(reopened,audioURL:nil,to:root.appendingPathComponent("One-Frame.animuse-pack"))
    try Data(exactHTML.utf8).write(to:root.appendingPathComponent("Exact.html"))
    try Data(compactHTML.utf8).write(to:root.appendingPathComponent("Compact.html"))
    try Data(voiced.utf8).write(to:root.appendingPathComponent("Exact-audio.html"))
    try pcm.write(to:root.appendingPathComponent("Cue.wav"))
    try JSONSerialization.data(withJSONObject:["cut":missed,"total":sourceCount,"numerator":24_000,"denominator":1001,"s":reopened.duration]).write(to:root.appendingPathComponent("clock.json"))
}
print("PASS O06 exact: reopened 1,800-frame project at 24000/1001, 1-frame cut F\(missed), original clock despite requested preview fps, 1,200-sample compact kept, oversized exact refused")
