import Foundation

func ck(_ yes:Bool,_ label:String) { guard yes else { fatalError(label) }; print("PASS",label) }
func card(_ name:String, _ rect:Rect,_ color:String,_ order:Int,parent:UUID?=nil)->Layer {
    let art=VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.rect(rect))])
    return Layer(name:name,kind:.vector,parentID:parent,order:order,art:art,bounds:art.bounds)
}
func circle(_ name:String,_ c:Vec2,_ radius:Double,_ color:String,_ order:Int)->Layer {
    let art=VectorArt(shapes:[VectorShape(fillHex:color,commands:Shapes.circle(center:c,r:radius))])
    return Layer(name:name,kind:.vector,order:order,art:art,bounds:art.bounds)
}
func write(_ p:Project,_ name:String,_ out:URL) throws {
    let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    try encoder.encode(p).write(to:out.appendingPathComponent(name+".animuse"))
    let markup=HTMExport.encode(project:p,audio:nil,options:HTMExport.Options(fps:p.fps))
    ck(markup.utf8.count>5000,"real pose → HTML for "+name)
    try markup.write(to:out.appendingPathComponent(name+".html"),atomically:true,encoding:.utf8)
}

let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var p=Project(name:"The Ember & the Comet")
p.canvasWidth=320;p.canvasHeight=180;p.duration=4;p.fps=24
p.transparentBackground=false;p.backgroundHex="#1A1731"
let garden=Layer(name:"Travelling lantern",kind:.group,order:8)
var route=garden
route.anim.x.setKey(time:0,value:0,easing:.linear)
route.anim.x.setKey(time:3,value:255,easing:.linear)
let fire=card("Amber focus",Rect(center:Vec2(43,68),size:Vec2(34,22)),"#FC932B",8,parent:garden.id)
var hide=card("Hidden layout guide",Rect(center:Vec2(-320,110),size:Vec2(80,30)),"#FF00FF",7,parent:garden.id);hide.visible=false
var comet=circle("Teal focus",Vec2(219,106),12,"#48DBC9",12)
comet.anim.x.setKey(time:0,value:0,easing:.linear);comet.anim.x.setKey(time:3,value:70,easing:.linear)
let fixed=card("Ground line",Rect(minX:-500,minY:125,maxX:700,maxY:128),"#A991C8",1)
p.layers=[route,fire,hide,comet,fixed]
let original=p, origPose=Pose(project:p,time:1)
ck(origPose.camera.center==Vec2(160,90) && origPose.camera.zoom==1,"legacy camera exact and untouched")
let id=try SubjectCameraEdit.apply(.set(id:nil,targets:[route.id,comet.id],start:0.45,end:3.0,mode:.frame,
                                        margin:0.16,lookAhead:0.15,smooth:0.15,blend:0.2),in:&p)
ck(p.camera.subjectCues?.first?.start==11.0/24 && p.camera.subjectCues?.first?.end==3,"requested time quantized to exact 24 fps")
ck(p.camera.zoom==original.camera.zoom && p.layers==original.layers,"new cue preserves original camera keys and artwork")
let cam=Pose(project:p,time:2.0).camera
ck(cam.center.x>205 && cam.zoom>1.25,"tracks active group and second subject; hidden setup layer does not count")
ck(Pose(project:p,time:11.0/24).camera==origPose.camera && Pose(project:p,time:3).camera==origPose.camera,"fade in and cut-out fall back precisely to authored camera")
let noLead=Pose(project:p,time:1.2).camera
let originalTarget=p.camera.subjectCues!.first!
var change=p
try SubjectCameraEdit.apply(.set(id:id,targets:originalTarget.targets,start:originalTarget.start,end:originalTarget.end,
                                 mode:.frame,margin:0.16,lookAhead:0,smooth:0,blend:0.2),in:&change)
ck(noLead != Pose(project:change,time:1.2).camera,"ahead and lag change actual optical result")
let at=[2.49,0.5,0.75,1.25,1.99,2.99,3.0,0.0,2.4]
let before=at.map { Pose(project:p,time:$0).camera }
let after=at.reversed().map { Pose(project:p,time:$0).camera }.reversed()
ck(before.elementsEqual(after),"seeking backwards reproduces exact camera values")
let round=try ProjectFile.decode(JSONEncoder().encode(p))
ck(round==p,"editable optical cue round trip")
let previous=p
do {
    _ = try SubjectCameraEdit.apply(.set(id:nil,targets:[comet.id],start:0.3,end:1.4,mode:.pan,margin:0.16,lookAhead:0,smooth:0,blend:0),in:&p)
    fatalError("overlap failed to reject")
} catch SubjectCameraEdit.Problem.overlap { ck(previous==p,"validation rejects timing overlap atomically") }
do {
    _ = try SubjectCameraEdit.apply(.set(id:nil,targets:[UUID()],start:3,end:4,mode:.pan,margin:0.16,lookAhead:0,smooth:0,blend:0),in:&p)
    fatalError("unknown ID failed to reject")
} catch SubjectCameraEdit.Problem.targets { ck(previous==p,"validation rejects missing target atomically") }
var cut=p;cut.removeLayer(route.id)
ck(cut.camera.subjectCues?.first?.targets==[comet.id],"target deletion preserves remaining frame target")
cut.removeLayer(comet.id)
ck(cut.camera.subjectCues==nil && Pose(project:cut,time:1.5).camera==origPose.camera,"last target deletion restores authored camera")
var pan=original
try SubjectCameraEdit.apply(.set(id:nil,targets:[comet.id],start:1,end:4,mode:.pan,margin:0.15,lookAhead:0,smooth:0,blend:0),in:&pan)
let panCam=Pose(project:pan,time:2.75).camera
ck(panCam.zoom==1 && panCam.center.x>origPose.camera.center.x,"pan respects authored focal length; minimal center move")
var depth=p
var lens=MultiplaneCamera();lens.enabled=true
depth.camera.multiplane=lens
ck(Pose(project:depth,time:2).camera != origPose.camera,"newly authored shots retain tracking under a depth lens")
depth.camera.subjectCues![0].tracksDepth=nil
let legacyDepth=try ProjectFile.decode(JSONEncoder().encode(depth))
ck(Pose(project:legacyDepth,time:2).camera==origPose.camera,"legacy mixed-lens cues remain paused until explicitly re-saved")
try SubjectCameraEdit.apply(.set(id:id,targets:originalTarget.targets,start:originalTarget.start,end:originalTarget.end,
                                 mode:.frame,margin:0.16,lookAhead:0,smooth:0,blend:0),in:&depth)
ck(depth.camera.subjectCues?.count==1 && Pose(project:depth,time:2).camera != origPose.camera,"saving legacy shot opts in without duplicating it")
// A pane with skinned vector art follows the deformed pose rather than its source bounds.
var bound=Project(name:"Skin witness")
bound.canvasWidth=320;bound.canvasHeight=180;bound.duration=3;bound.fps=24
var frame=Bone(name:"Traveling root",head:Vec2(40,70),length:20)
frame.anim.x.setKey(time:0,value:0,easing:.linear);frame.anim.x.setKey(time:1,value:90,easing:.linear)
var token=card("Bound card",Rect(center:Vec2(40,70),size:Vec2(40,22)),"#FC932B",1)
token.boundBoneIDs=[frame.id];token.bindingMode = .rigid
bound.bones=[frame];bound.layers=[token]
try SubjectCameraEdit.apply(.set(id:nil,targets:[token.id],start:0,end:2,mode:.frame,margin:0.1,lookAhead:0,smooth:0,blend:0),in:&bound)
ck(Pose(project:bound,time:1).camera.center.distance(to:Vec2(130,70))<0.001,"skin motion affects camera centre")
try write(original,"Locked-off",out)
try write(p,"Ember-Comet",out)
try write(bound,"Rig-camera",out)

// Verify physical widths and actual stage-space blur with known high frequencies.
var optics=Project(name:"Focus chart · optical calibration")
optics.canvasWidth=320;optics.canvasHeight=180;optics.duration=2;optics.fps=24;optics.transparentBackground=true
var lensConfig=MultiplaneCamera(enabled:true,aperture:0,perspective:0)
lensConfig.focus.setKey(time:0,value:2,easing:.linear)
lensConfig.focus.setKey(time:1,value:12,easing:.linear)
optics.camera.multiplane=lensConfig
func grating(_ name:String,x:Double,d:Double)->Layer {
    let a=VectorArt(shapes:(0..<10).map { i in
        VectorShape(fillHex:"#FFFFFF",commands:Shapes.rect(Rect(minX:x+Double(i)*9,minY:60,maxX:x+Double(i)*9+4,maxY:133)))
    })
    var layer=Layer(name:name,kind:.vector,art:a,bounds:a.bounds)
    layer.planeDistance=d;return layer
}
let near=grating("Near chart",x:34,d:2),far=grating("Far chart",x:198,d:12)
optics.layers=[near,far]
try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:1.4,sensorMM:36),in:&optics)
let model=optics.camera.multiplane!.photoDefocus!
let exact=120.0*120.0*10_000/(1.4*12_000*1880)
ck(abs(model.blurDiameterMM(objectMetres:12,focusMetres:2)-exact)<1e-9,"thin-lens circle of confusion in SI-converted sensor coordinates")
let first=Pose(project:optics,time:0).depthPlanes!
let last=Pose(project:optics,time:1).depthPlanes!
ck(first[near.id]?.sigma==0 && last[far.id]?.sigma==0 && first[far.id]!.sigma>8 && last[near.id]!.sigma>8,"focus plane stays sharp, refocus swaps two independent charts")
var closed=optics
try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:14,sensorMM:36),in:&closed)
ck(abs(Pose(project:closed,time:0).depthPlanes![far.id]!.sigma*10-first[far.id]!.sigma)<1e-8,"tenfold f-number changes optical blur linearly")
var traditional=optics
try PhotographicDepthEdit.apply(.legacy,in:&traditional)
ck(Pose(project:traditional,time:0).depthPlanes![far.id]!.sigma==0,"legacy mode does not accidentally retain physical defocus")
var physical=p
try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:1.4,sensorMM:36),in:&physical)
ck(physical.camera.multiplane?.enabled==true && Pose(project:physical,time:2).camera != origPose.camera,"upgraded camera can add physical lens without stopping subject framing")
var refuse=p
refuse.camera.subjectCues![0].tracksDepth=nil
let untouched=refuse
do { try PhotographicDepthEdit.apply(.lens(focalMM:120,fNumber:1.4,sensorMM:36),in:&refuse);fatalError("wrong camera mode") }
catch PhotographicDepthEdit.Problem.follow { ck(refuse==untouched,"switching a cue's mode requires a deliberate editor action") }
try write(optics,"Open-Lens",out)
try write(closed,"Stopped-Lens",out)

// Test the exact manual editor operation, not just a serialization round trip.
let untracked = ProjectedShot.fixture()
let vm = AppModel(); vm.project = untracked; vm.currentTime = 1
let followID = try vm.editSubjectCamera(ProjectedShot.edit(vm.project))
let tracked = vm.project
ck(vm.paused && vm.revisions == 1 && vm.history.undoStack.count == 1 &&
   tracked.camera.multiplane == untracked.camera.multiplane && tracked.layers == untracked.layers &&
   tracked.camera.x == untracked.camera.x && tracked.camera.zoom == untracked.camera.zoom,
   "C08 manual: one native edit preserves lens, authored camera and artwork")
ck(ProjectedShot.matches(tracked),"C08 closed-form: 48/48 frames, 5m inherited group and 20m drawing, exact phase-aware lead and lag")
let noChange = try vm.editSubjectCamera(ProjectedShot.edit(vm.project))
ck(noChange == followID && vm.history.undoStack.count == 1 && vm.revisions == 1,"identical save is a no-op")
ck(vm.history.undo(current:tracked,time:1)?.0 == untracked && vm.history.redo(current:untracked,time:1)?.0 == tracked,"C08 undo and redo retain stable cue ID")
_ = try ProjectedShot.save(untracked,out,"Before")
let reloaded = try ProjectedShot.save(tracked,out,"Follow")
ck(reloaded == tracked && ProjectedShot.matches(reloaded),"C08 reopen: editable pack restores exact composition on every covered frame")
for t in [0.0, 0.49999, 2.5, 2.75] {
    ck(Pose(project:tracked,time:t).camera == Pose(project:untracked,time:t).camera,"original optics outside cue at \(t)s")
}
var noLag = untracked, noLeadDepth = untracked, depthPan = untracked
try SubjectCameraEdit.apply(ProjectedShot.edit(noLag,smooth:0),in:&noLag)
try SubjectCameraEdit.apply(ProjectedShot.edit(noLeadDepth,look:0),in:&noLeadDepth)
let now = Pose(project:tracked,time:1).camera
ck(abs(Pose(project:noLag,time:1).camera.center.x-now.center.x-2.1)<1e-7 &&
   abs(now.center.x-Pose(project:noLeadDepth,time:1).camera.center.x-7)<1e-7,
   "phase check: a 0.125 s trailing sample moves the pivot −2.1 px; a 0.25 s lead moves it +7 px")
try SubjectCameraEdit.apply(ProjectedShot.edit(depthPan,mode:.pan),in:&depthPan)
ck(Pose(project:depthPan,time:1).camera.zoom==1.25,"impossible fixed-zoom fit honours authored zoom")
depthPan.camera.zoom.setKey(time:0,value:0.5)
depthPan.camera.x.setKey(time:0,value:-20,easing:.linear)
depthPan.camera.x.setKey(time:3,value:-20,easing:.linear)
let moved = Pose(project:depthPan,time:1).camera
// Right edge of the near layer at t+0.25 determines the minimum allowed pivot.
ck(abs(moved.center.x-(40+60*1.25+13-112/(0.5*2)))<1e-6 && moved.zoom == 0.5,
   "exact projected dead zone pans only the distance required")
depthPan.camera.x.setKey(time:0,value:150,easing:.linear)
depthPan.camera.x.setKey(time:3,value:150,easing:.linear)
ck(Pose(project:depthPan,time:1).camera.center == Vec2(150,90),"no pan when both subjects fit")
var invisible = tracked
invisible.layers[0].visible=false; invisible.layers[3].visible=false
ck(Pose(project:invisible,time:1).camera==Pose(project:untracked,time:1).camera,"no visible targets restores authored shot")
var fade = untracked
try SubjectCameraEdit.apply(ProjectedShot.edit(fade,blend:0.25),in:&fade)
let a = Pose(project:untracked,time:0.625).camera, b = Pose(project:tracked,time:0.625).camera
ck(Pose(project:fade,time:0.625).camera.center.distance(to:(a.center+b.center)*0.5)<1e-7,"blend respects authored moving camera")
var boundLens=bound; boundLens.camera.multiplane=lens; boundLens.layers[0].planeDistance=6
ck(Pose(project:boundLens,time:1).camera.center.distance(to:Vec2(130,70))<0.00001,"depth pose samples bone before projection exactly once")

// Reproject the padded, transformed source bounds through the actual final
// per-layer matrix and camera. Unlike the solver, evaluate the resulting
// affine/pinhole directly, without any reticle or half-space computation.
func inspect(_ p: Project, _ frame: Int) -> Int {
    let t = Double(frame)/24, pose = Pose(project:p,time:t)
    let cam = pose.camera
    var count = 0
    for layer in [p.layers[1],p.layers[3]] {
        let box = layer.bounds, xf = pose.layerTransform[layer.id]!
        for x in [box.minX,box.maxX] {
            for y in [box.minY,box.maxY] {
                var q = xf.apply(Vec2(x,y))
                if let pin = pose.depthPlanes?[layer.id]?.pinhole {
                    guard let scene = pin.screen(q) else { fatalError("missing ray \(frame)") }
                    q = scene
                }
                let screen = (q-cam.center)*cam.zoom + Vec2(160,90)
                guard (47.99999...272.00001).contains(screen.x), (26.99999...153.00001).contains(screen.y)
                else { fatalError("outside gate at \(frame): \(screen)") }
                count += 1
            }
        }
    }
    return count
}
var orbit = tracked
for (axis,first,last) in [(Camera3DEdit.Channel.orbitYaw,3.0,18.0),(.orbitPitch,1,-6),(.roll,0,12),
                          (.yaw,1,-4),(.pitch,-1,4),(.dolly,-1,0.8),(.fov,52,73)] {
    try Camera3DEdit.key(axis,first).apply(to:&orbit,at:0)
    try Camera3DEdit.key(axis,last).apply(to:&orbit,at:3)
    try Camera3DEdit.easing(axis,.linear).apply(to:&orbit,at:0)
}
let savedOrbit = try ProjectedShot.save(orbit,out,"Orbit")
var inspected = 0
for project in [tracked,savedOrbit] {
    var stereo = project
    try StereoEdit.set(baselineMM:160,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&stereo)
    let left = try stereo.stereoView(.left), right = try stereo.stereoView(.right)
    for frame in (12..<60).reversed() {
        let t = Double(frame)/24
        for view in [project,left,right] { inspected += inspect(view,frame) }
        guard Pose(project:left,time:t).camera == Pose(project:right,time:t).camera else { fatalError("eyes re-centered separately") }
    }
}
ck(inspected==2304,"C08 projection: 2,304/2,304 padded corners fit in 48 frames, parallel and 7-axis pinhole, mono and matched stereo")
var fromBehind=tracked
try Camera3DEdit.key(.orbitYaw,70).apply(to:&fromBehind,at:0)
ck(Pose(project:fromBehind,time:1).camera == Pose(project:untracked,time:1).camera,
   "a selected near sheet behind the lens does not explode into a false camera")

var shakenCorners = 0
for style in [SubjectCameraCue.Motion.handheld,.impact] {
    var take = tracked
    let same = try SubjectCameraEdit.apply(ProjectedShot.edit(take,motion:style),in:&take)
    ck(same == followID && take.camera.subjectCues?.count == 1 && take.camera.subjectCues?.first?.motion == style,
       "C08 non-destructive preset on same shot: \(style.rawValue)")
    let recovered = try ProjectedShot.save(take,out,style.rawValue)
    for f in 12..<60 { shakenCorners += inspect(recovered,f) }
    let probeTime = 0.625 + 1.0/96
    let moved = Pose(project:recovered,time:probeTime).camera
    let fixed = Pose(project:tracked,time:probeTime).camera
    ck(moved.center.distance(to:fixed.center)>0.05 && moved == Pose(project:take,time:probeTime).camera,
       "C08 fractional shutter phase remains stable after reopen: \(style.rawValue)")
    try SubjectCameraEdit.apply(ProjectedShot.edit(take),in:&take)
    ck(take == recovered,"omitted motion keeps existing preset")
    try SubjectCameraEdit.apply(ProjectedShot.edit(take,motion:.steady),in:&take)
    ck(take == tracked,"steady restores the prior shot exactly")
}
ck(shakenCorners == 768,"C08 handheld and impact keep 768/768 projected rectangle corners safe")

var cutShot = untracked
for i in 0..<2 {
    try SubjectCameraEdit.apply(.set(id:nil,targets:[cutShot.layers[i == 0 ? 0 : 3].id],
        start:Double(i),end:Double(i+1),mode:.frame,margin:0.15,lookAhead:0.25,smooth:0.1,blend:0),in:&cutShot)
}
let cutBefore = Pose(project:cutShot,time:23.0/24).camera
let cutAfter = Pose(project:cutShot,time:1).camera
ck(cutBefore.center.x<100 && cutAfter.center.x>400 && cutShot.camera.subjectCues?.count==2,
   "C08 adjacent windows hard cut on the exact frame without borrowing the next shot")
