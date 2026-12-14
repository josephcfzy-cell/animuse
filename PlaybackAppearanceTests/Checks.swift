import Foundation

func ck(_ yes:Bool,_ label:String) { guard yes else { fatalError(label) }; print("PASS",label) }
let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
func write(_ p:Project,_ name:String) throws {
    let data=JSONEncoder();data.outputFormatting=[.prettyPrinted,.sortedKeys]
    try data.encode(p).write(to:out.appendingPathComponent(name+".animuse"))
    try HTMExport.encode(project:p,audio:nil,options:.init(fps:p.fps))
        .write(to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
}
func ball(_ name:String,_ center:Vec2,_ hex:String,bone:UUID?=nil)->Layer {
    let art=VectorArt(shapes:[VectorShape(fillHex:hex,commands:Shapes.circle(center:center,r:13))])
    var layer=Layer(name:name,kind:.vector,art:art,bounds:art.bounds)
    if let bone {layer.boundBoneIDs=[bone];layer.bindingMode = .rigid}
    return layer
}
var p=Project(name:"Violet spring")
p.canvasWidth=320;p.canvasHeight=180;p.duration=3;p.fps=24;p.transparentBackground=true
let b=ball("Orbit",Vec2(60,90),"#8C55DF")
p.layers=[b]
var path=LayerAnimation()
path.x.setKey(time:0,value:0,easing:.linear)
path.x.setKey(time:1,value:160,easing:.linear)
let clip=ActionClip(name:"Across the stage",duration:1,bones:[:],layers:[b.id:path])
try p.storeAction(clip)
let placement=try p.linkAction(clipID:clip.id,name:"Clock",start:0.5,duration:2,weight:1,repeats:1)
let old=p
func center(_ pr:Project,_ t:Double)->Double {
    Pose(project:pr,time:t).layerTransform[b.id]!.apply(Vec2(60,90)).x
}
ck(center(p,1)==100,"legacy spacing stays tied to placement duration")
try ActionCycleEdit.apply(.set(id:placement, mode:.pingPong,rate:2,phase:0,reverse:false),in:&p)
ck(center(p,0.75)==140 && center(p,1)==220 && center(p,1.25)==140 && center(p,1.5)==60,
   "live source clock reverses ping-pong at exact mirrored boundaries")
ck(center(p,0.25)==60 && center(p,2.51)==60,"outside the placement, original remains active")
ck(p.layers==old.layers && p.actions==old.actions,"zero baked tracks on clip or renderable layer")
var hold=p
try ActionCycleEdit.apply(.set(id:placement,mode:.hold,rate:2,phase:0.25,reverse:true),in:&hold)
ck(center(hold,0.5)==180 && center(hold,1)==60 && center(hold,2.5)==60,"independent phase and reversed one-pass hold")
var repeatMode=p
try ActionCycleEdit.apply(.set(id:placement,mode:.loop,rate:2,phase:0,reverse:false),in:&repeatMode)
ck(center(repeatMode,1)==60 && center(repeatMode,2.5)==220,"internal loops restart but final sample stays on endpoint")
var reref=repeatMode
var c=clip;c.layers[b.id]?.x.setKey(time:1,value:100,easing:.linear)
try reref.replaceActionSource(c)
ck(center(reref,0.75)==110 && center(repeatMode,0.75)==140,"live edits to source propagate without copying")
let unchanged=p
do { try ActionCycleEdit.apply(.set(id:placement,mode:.loop,rate:.nan,phase:0,reverse:false),in:&p);fatalError("invalid cycle accepted") }
catch {ck(p==unchanged,"invalid cycle fails atomically")}
var scrubbed = try ProjectFile.decode(JSONEncoder().encode(p))
ck(scrubbed==p && center(scrubbed,1.25)==140,"reopen preserves clock timing")
let anchor:Double=0.75
var sliced=p
var edits=EditorialClock()
edits.steps=[.init(at:0.24,delta:0.5)]
sliced.actionInstances?[0].timing = .init(original:2,edited:2.5,clock:edits)
sliced.actionInstances?[0].duration=2.5
ck(abs(center(sliced,1)-center(sliced,anchor))<4,"editorial hold actively freezes playback clock")
try ActionCycleEdit.apply(.clear(id:placement),in:&scrubbed)
ck(scrubbed==old,"remove clock restores original behavior exactly")
try write(p,"Spring-Cycle")
try write(hold,"Reverse-Hold")

let baseTint=TraceAppearance.tint(nil,side:.past,defaultOpacity:0.3,distance:1)
ck(baseTint==SIMD4<Float>(1,0.55,0.55,0.3),"legacy trace exact")
var colors=p
try TraceTintEdit.apply(.set(side:.past,color:"#1af27c",opacity:0.66),in:&colors)
try TraceTintEdit.apply(.set(side:.future,color:"#C872ED",opacity:0.23),in:&colors)
let left=TraceAppearance.tint(colors.traceAppearance,side:.past,defaultOpacity:0.8,distance:1)
let right=TraceAppearance.tint(colors.traceAppearance,side:.future,defaultOpacity:0.8,distance:2)
ck(abs(left.x-26.0/255)<1e-6 && abs(left.w-0.66)<1e-6 &&
   abs(right.z-237.0/255)<1e-6 && abs(right.w-0.23*0.55)<1e-6,"distinct validated RGBA and per-distance attenuation feed real editor tint")
ck(HTMExport.encode(project:p,audio:nil)==HTMExport.encode(project:colors,audio:nil),"trace appearance must never change finished exports")
let loaded=try ProjectFile.decode(JSONEncoder().encode(colors))
ck(loaded.traceAppearance==colors.traceAppearance,"document retains both appearance overrides")
try TraceTintEdit.apply(.reset(side:.past),in:&colors)
ck(colors.traceAppearance?.past==nil && colors.traceAppearance?.future?.color=="#C872ED","reset neither touches other side nor changes final art")
try write(loaded,"Trace-Colors")
let note:[String:[Double]]=["past":(0..<4).map { Double(left[$0]) },"future-two":(0..<4).map { Double(right[$0]) }]
try JSONEncoder().encode(note).write(to:out.appendingPathComponent("Trace-Tint-Uniforms.json"))

var rig=Project(name:"Symmetry rehearsal")
rig.canvasWidth=320;rig.canvasHeight=180;rig.duration=2;rig.fps=24;rig.transparentBackground=true
var root=Bone(name:"Torso",head:Vec2(160,90),length:20)
root.anim.rotation.setKey(time:0,value:12)
root.anim.x.setKey(time:0,value:7)
var l=Bone(name:"Arm.l",parentID:root.id,head:Vec2(-35,0),length:32,restAngle:180)
var r=Bone(name:"Arm.r",parentID:root.id,head:Vec2(35,0),length:32,restAngle:0)
l.anim.rotation.setKey(time:0,value:-28)
r.anim.rotation.setKey(time:0,value:8)
let lg=Bone(name:"Wrist.l",parentID:l.id,head:Vec2(32,0),length:9)
let rg=Bone(name:"Wrist.r",parentID:r.id,head:Vec2(32,0),length:9)
rig.bones=[root,l,r,lg,rg]
rig.layers=[ball("Left mark",Vec2(93,90),"#FF7235",bone:lg.id),ball("Right mark",Vec2(227,90),"#34AEA1",bone:rg.id)]
let oldRig=rig
let before=Pose(project:rig,time:1)
let centerRoot=before.boneWorld[root.id]!
let reflect=AffineTransform.scale(-1,1)
let mirror=centerRoot * reflect * centerRoot.inverted
let exchanged=try PoseReflectEdit.apply(root:root.id,pairs:[.init(first:l.id,second:r.id),.init(first:lg.id,second:rg.id)],mode:.swap,at:1,in:&rig)
let after=Pose(project:rig,time:1)
ck(exchanged==4 && after.boneHead(r).distance(to:mirror.apply(before.boneHead(l)))<1e-5 &&
    after.boneTail(rg).distance(to:mirror.apply(before.boneTail(lg)))<1e-5 &&
    after.boneTail(lg).distance(to:mirror.apply(before.boneTail(rg)))<1e-5,"moved root plane reflects paired chain endpoints exactly")
ck(rig.bone(root.id)==oldRig.bone(root.id) && rig.layers==oldRig.layers,"preserves center root and all original art")
let unchangedPose=rig
do {
    try PoseReflectEdit.apply(root:root.id,pairs:[.init(first:lg.id,second:rg.id)],mode:.swap,at:1,in:&rig)
    fatalError("unmatched parents accepted")
} catch PoseReflectEdit.Problem.mapping {ck(rig==unchangedPose,"incomplete hierarchical pair does not write any keys")}
var constrained=oldRig
constrained.bones[2].constraints=AngleConstraint(minDeg:0,maxDeg:4)
let checkpoint=constrained
do {
    try PoseReflectEdit.apply(root:root.id,pairs:[.init(first:l.id,second:r.id)],mode:.firstToSecond,at:1,in:&constrained)
    fatalError("clamped expression treated as exact mirror")
} catch PoseReflectEdit.Problem.driven {ck(constrained==checkpoint,"conflicting target angle limit rolls back entire transaction")}
try write(rig,"Symmetry-Pairs")

try MirrorFixture.exercise(ck)
