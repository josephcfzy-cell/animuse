var checks = 0
func expect(_ result: Bool, _ label: String = "", line: Int = #line) {
    if !result { fatalError("Lua \(line): " + label) }
    checks += 1
}
func near(_ result: Double, _ expected: Double, line: Int = #line) {
    expect(abs(result-expected)<1e-6, "\(result) != \(expected)", line:line)
}
func reject(_ reason: String? = nil, line:Int = #line, _ block: () throws -> Void) {
    do { try block(); fatalError("expected rejection at \(line)") }
    catch {
        if let reason { expect(error.localizedDescription.contains(reason), "\(error)", line:line) }
        checks += 1
    }
}
let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory:true)
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory:true)
try FileManager.default.createDirectory(at:output, withIntermediateDirectories:true)
expect(LuaProgram.engine=="Lua 5.4.9")
expect(LuaProgram.license.contains("Copyright (C) 1994-2026") && LuaProgram.license.contains("Permission is hereby granted"))
var base=Project(name:"Lua · 轨迹实验")
base.fps=24; base.duration=4; base.canvasWidth=640; base.canvasHeight=360
base.transparentBackground=false; base.backgroundHex="#0B182C"
let arm=Bone(name:"云帆",head:Vec2(320,180), length:90)
let ball=VectorArt(shapes:[
    VectorShape(fillHex:"#ED9765",commands:Shapes.circle(center:Vec2(400,180),r:17)),
    VectorShape(fillHex:"#FFDB96",commands:Shapes.circle(center:Vec2(400,180),r:9))
])
let orb=Layer(name:"行星",kind:.vector, order:2,art:ball,pivot:Vec2(400,180),bounds:ball.bounds)
var graphics=[VectorShape]()
for step in 0..<36 {
    let theta=2*Double.pi*Double(step)/36
    let at=Vec2(320+80*cos(theta),180+80*sin(theta))
    graphics.append(VectorShape(fillHex:"#42718B",commands:Shapes.circle(center:at,r:step%3==0 ? 2.6 : 1)))
}
graphics.append(VectorShape(fillHex:"#38777A",commands:Shapes.circle(center:Vec2(320,180),r:27)))
graphics.append(VectorShape(fillHex:"#89E9CF",commands:Shapes.circle(center:Vec2(320,180),r:19)))
let stars=VectorArt(shapes:graphics)
let scene=Layer(name:"星环",kind:.vector,order:1,art:stars,pivot:Vec2(320,180),bounds:stars.bounds)
base.bones=[arm]; base.layers=[orb,scene]
let vm=AppModel()
vm.project=base
func run(_ source:String, in p:Project?=nil, time:Double=0) throws -> LuaProgram.Preview {
    try LuaProgram.prepare(source:source,project:p ?? vm.project, playhead:time, epoch:vm.documentEpoch, revision:vm.revision)
}
for template in LuaTemplate.allCases {
    for fps in [1,2,24,30,60,120,240] {
        var p=base
        p.fps=fps
        let draft=try run(template.source,in:p)
        let n=2*fps
        expect(draft.edits.count==(n+1)*(template == .orbit ? 2 : 1))
        let next=try LuaProgram.reviewed(draft,source:template.source,project:p,epoch:vm.documentEpoch,revision:0)
        let restored=try ProjectFile.decode(JSONEncoder().encode(next))
        expect(restored==next)
        for frame in 0...n {
            let time=Double(frame)/Double(fps), t=Double(frame)/Double(n)
            let pose=Pose(project:next,time:time)
            switch template {
            case .bounce:
                let y=next.layers[0].anim.y
                expect(y.keys[frame].time==time)
                near(pose.layerTransform[orb.id]!.ty,-120*abs(sin(3*Double.pi*t))*(1-t))
            case .shake:
                let r=next.bones[0].anim.rotation
                expect(r.keys[frame].time==time)
                near(pose.boneWorldAngle(arm)*Angle.rad2deg,25*sin(4*Double.pi*t)*(1-t))
            case .orbit:
                let x=next.layers[0].anim.x
                expect(x.keys[frame].time==time)
                near(pose.layerTransform[orb.id]!.tx,80*(cos(2*Double.pi*t)-1))
                near(pose.layerTransform[orb.id]!.ty,80*sin(2*Double.pi*t))
            }
        }
    }
}
let text="""
local a=animuse
assert(_VERSION == "Lua 5.4")
assert(load==nil and dofile==nil and loadfile==nil and require==nil)
assert(io==nil and os==nil and package==nil and debug==nil)
assert(collectgarbage==nil and coroutine==nil and string==nil)
assert(setmetatable==nil and getmetatable==nil and pcall==nil and xpcall==nil)
assert(print==nil and warn==nil and _G==nil and next==nil)
assert(a.frame==6 and a.last==95 and a.fps==24 and #a.bones==1)
assert(a.layers[1].name=="行星" and a.layers[1].visible)
assert(a.layers[1].topLevel and type(a.bones[1])=="table")
assert(a.get(a.camera.id,"x",0)==320 and a.get(a.camera.id,"y",0)==180)
local item = a.layers[1].id
local bone = a.bones[1].id
a.key(item,"x",6,20,"easeInOut")
a.label(item,"x",6,"blue")
a.key(item,"x",15,29)
a.remove(item,"x",15)
assert(not a.hasKey(item,"x",6) and a.get(item,"x",6)==0)
a.key(bone,"rotation",7,-40,"easeIn")
a.key(bone,"rotation",13,40)
a.mute(bone,"rotation",true)
a.visible(a.layers[2].id,false)
a.key(a.camera.id,"zoom",4,1.15)
a.key(a.camera.id,"x",6,314)
a.key(a.camera.id,"y",6,193)
a.marker(6,"起拍")
"""
let preview=try run(text,time:0.25)
expect(preview.edits.count==12 && preview.changed)
expect(vm.project==base && vm.history.undoStack.isEmpty && vm.pauses==0)
reject { try vm.commitLuaPreview(preview,source:text+" ") }
vm.revision+=1
reject { try vm.commitLuaPreview(preview,source:text) }
vm.revision-=1
let priorEpoch=vm.documentEpoch
vm.documentEpoch=UUID()
reject { try vm.commitLuaPreview(preview,source:text) }
vm.documentEpoch=priorEpoch
vm.project.name="其他"
reject { try vm.commitLuaPreview(preview,source:text) }
vm.project=base
expect(vm.pauses==0)
try vm.commitLuaPreview(preview,source:text)
let approved=vm.project
expect(vm.pauses==1 && vm.revision==1 && vm.history.undoStack.count==1)
expect(approved.layers[0].anim.x.keys.count==1)
expect(approved.layers[0].anim.x.keys.first?.editorialLabel == .blue)
expect(approved.layers[0].anim.x.keys.first?.easing == .easeInOut)
expect(approved.bones[0].anim.rotation.isMuted && !approved.layers[1].visible)
expect(approved.markersList.first?.name=="起拍")
expect(approved.camera.x.value(at:0.25)==314)
near(Pose(project:approved,time:0.25).camera.zoom,1.15)
reject { try vm.commitLuaPreview(preview,source:text) }
expect(vm.history.undoStack.count==1)
let undo=vm.history.undo(current:approved,time:0)!
expect(undo.0==base)
let redo=vm.history.redo(current:undo.0,time:0)!
expect(redo.0==approved)
let partial="animuse.marker(0,'不要保留'); "
for (command,reason) in [
    ("while true do end","instruction limit"),
    ("local s='x'; for i=1,30 do s=s..s end","memory limit"),
    ("for i=1,4097 do animuse.marker(0,'marker') end","edit limit"),
    ("for i=1,8200 do animuse.get(1,'x',0) end","sample limit"),
    ("animuse.key(1,'x',-1,1)","integer outside"),
    ("animuse.key(1,'rotation',1.5,2)","integer outside"),
    ("animuse.key(1,'rotation',4,0/0)","finite number"),
    ("animuse.key(1,'rotation',4,1/0)","finite number"),
    ("animuse.key(1,'rotation',4,'0')","finite number"),
    ("animuse.key(1,'opacity',4,1)","unsupported channel"),
    ("animuse.visible(1,true)","requires a layer"),
    ("animuse.visible(2,1)","expected true"),
    ("animuse.key(1,'x',96,0)","integer outside"),
    ("animuse.key(999,'x',0,0)","integer outside"),
    ("animuse.marker(1,'A\\0B')","invalid or oversized"),
    ("animuse.key(1,'x',0,0,'unknown')","关键帧"),
    ("animuse.key(2,'opacity',0,1.5)","关键帧"),
    ("animuse.marker(1,'   ')","标记"),
    ("animuse.remove(1,'rotation',0)","找不到"),
    ("animuse.mute(1,'x',true)","空轨道"),
    ("animuse.label(1,'rotation',0,'red')","找不到"),
    ("animuse.key(4,'x',1,2)","相机位置"),
    ("unknown_import('local')","nil value"),
    ("error('script')","nil value"),
    ("if true then end end","Lua")
] {
    reject(reason) { _ = try run(partial+command, in:base) }
    expect(vm.project==approved && vm.pauses==1)
}
var linked=base
var link=LinkedScene(sourceID:"origin", sourceName:"源", sourceLayerID:nil)
link.layers[UUID()]=orb.id
linked.linkedScenes=[link]
reject("read-only") { _=try run("animuse.key(2,'x',0,1)",in:linked) }
var driven=base
driven.smartBones=[SmartBone(name:"旋钮",boneID:arm.id,targets:[SmartBoneTarget(kind:.layerX,targetID:orb.id,from:0,to:80)])]
reject("约束") { _=try run("animuse.key(2,'x',0,1)",in:driven) }
var blocked=base
blocked.layers[0].anim.x.modifier = .oscillate
reject("约束") { _=try run("animuse.key(2,'x',0,1)",in:blocked) }
let badData=[Data(),Data([0xff]),Data([0,1,2]),Data([0x1b,0x4c,0x75,0x61]),Data(repeating:0x61,count:65537)]
for data in badData {
    reject { _=try LuaProgram.decodeScript(data) }
}
let local=scratch.appendingPathComponent("user.lua")
let alias=scratch.appendingPathComponent("alias.lua")
let rogue=scratch.appendingPathComponent("oversize.txt")
let other=scratch.appendingPathComponent("text.md")
try Data(("\u{feff}"+text).utf8).write(to:local)
expect(try LuaSourceReader.read(local)==text)
try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:local)
reject { _=try LuaSourceReader.read(alias) }
try Data(repeating:65,count:65537).write(to:rogue)
reject { _=try LuaSourceReader.read(rogue) }
try Data(text.utf8).write(to:other)
reject { _=try LuaSourceReader.read(other) }
reject { _=try LuaSourceReader.read(URL(string:"https://example.invalid/test.lua")!) }
func authored(_ script:String, in p:Project) throws -> Project {
    let d=try run(script,in:p)
    return try LuaProgram.reviewed(d,source:script,project:p,epoch:vm.documentEpoch,revision:vm.revision)
}
let curve = try authored("""
local a = animuse
local id = a.layers[1].id
assert(a.canKey(id,"rotation") and not a.canKey(id,"switchIndex"))
assert(not a.camera.hasDepth and not a.camera.has3D and not a.canKey(a.camera.id,"yaw"))
a.bezier(id,"rotation",0,1,0.22,0.1,0.75,1.4)
a.key(id,"rotation",24,39)
""",in:base)
let k = curve.layers[0].anim.rotation.keys[0]
expect(k.easing == .bezier && k.cp1 == Vec2(0.22,0.1) && k.cp2 == Vec2(0.75,1.4))
near(curve.layers[0].anim.rotation.value(at:0.5),1+38*k.curveValue(0.5))
reject("贝塞尔") { _=try run("animuse.bezier(2,'x',4,17,1.2,0,1,1)",in:base) }
reject("启用") { _=try run("animuse.key(animuse.camera.id,'yaw',0,12)",in:base) }
var optics=base
try Camera3DEdit.enable(true).apply(to:&optics,at:0)
let lens=try authored("""
local a = animuse
local c = a.camera.id
assert(a.camera.hasDepth and a.camera.has3D and a.canKey(c,'yaw'))
assert(a.get(c,'fov',0)==60)
a.key(c,'fov',1,45)
a.key(c,'yaw',1,-25)
a.key(c,'pitch',1,18)
a.key(c,'roll',1,-12)
a.key(c,'orbitYaw',1,8)
a.key(c,'orbitPitch',1,6)
a.key(c,'dolly',1,0.1)
a.key(c,'focus',1,8)
""",in:optics)
for (ch,value) in [(CameraProperty.fov,45.0),(.yaw,-25),(.pitch,18),(.roll,-12),(.orbitYaw,8),(.orbitPitch,6),(.dolly,0.1),(.focus,8)] {
    near(ch.track(in:lens)!.value(at:1.0/24.0),value)
    for beyond in [TimelineChannel.camera(ch).valueRange.lowerBound-1, TimelineChannel.camera(ch).valueRange.upperBound+1] {
        reject("关键帧") { _=try run("animuse.key(animuse.camera.id,'\(ch.rawValue)',12,\(beyond))",in:optics) }
    }
}
var cels=base
let root=try CelExposure.create(name:"拓印",in:&cels)
let second=try CelExposure.stamp(rootID:root,at:0.25,mode:.blank,in:&cels)
let expose=try authored("""
local a = animuse
local row = a.layers[3]
assert(row.choices==2 and row.cel and a.canKey(row.id,'switchIndex'))
assert(a.get(row.id,'switchIndex',7)==1)
a.key(row.id,'switchIndex',0,1)
a.key(row.id,'switchIndex',12,0)
a.remove(row.id,'switchIndex',6)
a.label(row.id,'switchIndex',12,'red')
""",in:cels)
expect(try CelExposure.drawingLibrary(rootID:root,in:expose).count==2)
expect(CelExposure.active(rootID:root,at:0,in:expose)?.id==second)
expect(CelExposure.active(rootID:root,at:0.5,in:expose)?.id != second)
expect(expose.layer(root)?.anim.switchIndex.keys.last?.editorialLabel == .red)
reject("第 0 帧") { _=try run("animuse.remove(4,'switchIndex',0)",in:cels) }
reject("离散") { _=try run("animuse.mute(4,'switchIndex',true)",in:cels) }
for cmd in ["4,'switchIndex',3,2", "4,'switchIndex',3,0.5", "4,'switchIndex',3,1,'easeIn'"] {
    reject("切换") { _=try run("animuse.key("+cmd+")",in:cels) }
}
let skipped=try authored(LuaTemplate.orbit.source,in:driven)
expect(skipped.layers[0].anim.x.isEmpty && skipped.layers[1].anim.x.keys.count==49)
let recipe=LuaTemplate.orbit.source
let draft=try run(recipe,in:base)
var stage=try LuaProgram.reviewed(draft,source:recipe,project:base,epoch:vm.documentEpoch,revision:vm.revision)
let pack=output.appendingPathComponent("Lua-Orbit.animuse-pack")
try ProjectPack.save(base,audioURL:nil,to:output.appendingPathComponent("Lua-Before.animuse-pack"))
try ProjectPack.save(stage,audioURL:nil,to:pack)
let restored=try ProjectPack.load(Data(contentsOf:pack)).0
expect(restored==stage)
expect(!String(decoding:try JSONEncoder().encode(stage),as:UTF8.self).contains("a.key("))
try recipe.write(to:output.appendingPathComponent("Orbit.lua"),atomically:true,encoding:.utf8)
try HTMExport.encode(project:stage,audio:nil,options:.init(fps:24)).write(to:output.appendingPathComponent("Orbit.html"),atomically:true,encoding:.utf8)
print("PASS Lua 5.4.9: \(checks) checks, VM limits, disabled libraries, snapshots, real authoring/history roundtrip, native pose evaluation at 7 frame rates.")

for rate in [24000,30000,60000] {
    var shot = base
    try shot.setFrameRate(numerator:rate,denominator:1001)
    let src = """
        local a=animuse
        assert(a.fpsNumerator == \(rate) and a.fpsDenominator == 1001)
        assert(a.fps == \(rate)/1001 and a.frame == \(rate/1000))
        a.marker(a.frame, "rational")
        """
    let ticket = try run(src,in:shot,time:1.001)
    let result = try LuaProgram.reviewed(ticket,source:src,project:shot,epoch:vm.documentEpoch,revision:vm.revision)
    expect(result.markersList.last?.time == 1.001)
}
print("PASS Lua exact clocks and frame-authored markers: 24000/1001, 30000/1001, 60000/1001")
