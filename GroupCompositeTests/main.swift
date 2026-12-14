import Foundation

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func save(_ p: Project, _ name: String, frames: [Int] = [0]) throws {
    let data = try JSONEncoder().encode(p)
    let restored = try ProjectFile.decode(data)
    precondition(restored == p)
    try data.write(to:dir.appendingPathComponent(name + ".animuse"))
    let page = HTMExport.encode(project:restored,audio:nil,options:.init(fps:p.fps))
    precondition(!page.isEmpty)
    try Data(page.utf8).write(to:dir.appendingPathComponent(name + ".html"))
    for frame in frames where !p.isPerspectiveCamera {
        let svg = try StandaloneSVG.encode(restored,time:Double(frame)/Double(p.fps))
        try svg.write(to:dir.appendingPathComponent(name + "-\(frame).svg"))
    }
}
func rect(_ name:String, _ x:Double, _ right:Double, _ order:Int, _ color:String="#000000", visible:Bool=false,
          top: Double=0, bottom:Double=96) -> Layer {
    let bounds = Rect(minX:x,minY:top,maxX:right,maxY:bottom)
    let art = VectorArt(shapes:[VectorShape(fillHex:color, commands:Shapes.rect(bounds))])
    return Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
}
func expectFailure(_ block: () throws -> Void) {
    do { try block(); fatalError("Accepted an invalid mask") } catch {}
}

func put(_ id:UUID, _ p:inout Project, _ alpha:Double?, _ mode:BlendMode = .normal, _ time:Double=0) throws {
    try GroupCompositeEdit.apply(target:id,isolate:true,blend:mode,opacity:alpha,at:time,in:&p)
}
func release(_ id:UUID,_ p:inout Project) throws {
    try GroupCompositeEdit.apply(target:id,isolate:false,blend:.normal,opacity:nil,at:0,in:&p)
}
var p = Project(name:"隔离组")
p.canvasWidth=160; p.canvasHeight=96; p.duration=1; p.fps=24; p.transparentBackground=true
var g = Layer(name:"外组",kind:.group,order:1)
var a = rect("红",0,112,3,"#FF0000",visible:true)
var b = rect("蓝",48,160,5,"#0000FF",visible:true)
a.parentID=g.id;b.parentID=g.id;g.childIDs=[a.id,b.id]
p.layers=[g,a,b]
let plain = p
var history = History()
history.record(current:p,time:0,label:"隔离")
try put(g.id,&p,0.5)
precondition(history.undo(current:p,time:0)?.0 == plain && history.redo(current:plain,time:0)?.0 == p)
let live=Pose(project:p,time:0)
precondition(live.effectiveOpacity(a)==0.5 && live.compositeOpacity(a)==1)
precondition(live.compositeOpacity(p.layers[0])==0.5)
try save(p,"isolated")
var passthrough=p;try release(g.id,&passthrough)
precondition(passthrough.layers[0].anim == p.layers[0].anim)
try save(passthrough,"pass")
var q=p
for t in [1.0/120,2.0/120,3.0/120] { try put(g.id,&q,0.5+t,.normal,t) }
precondition(q.layers[0].anim.opacity.keys.count == 4)
for v in [-0.1,1.1,Double.nan] {
    let prior=q
    expectFailure { try put(g.id,&q,v) }
    precondition(q==prior)
}
expectFailure { try put(a.id,&q,1) }
expectFailure { try put(g.id,&q,1,.normal,1.1) }
var clip=Clipboard(); clip.layers=p.layers
var other=Project(); let copied=Clipboard.paste(clip,into:&other,layerOffset:.zero,boneOffset:.zero)
precondition(copied.count==3 && other.layers[0].isolatedGroup==true)
precondition(other.layers[1].parentID==other.layers[0].id)
try ProjectFile.validate(other)
var nested = p
var inner = Layer(name:"内组",kind:.group,parentID:g.id,order:4)
inner.childIDs=[b.id]
nested.layers[0].childIDs=[a.id,inner.id]
nested.layers[2].parentID=inner.id
nested.layers.append(inner)
try put(inner.id,&nested,0.5)
let spans=try GroupCompositeEdit.spans(nested,order:nested.renderOrder)
precondition(spans.count==2 && spans[0].range==0..<2 && spans[1].range==1..<2)
let nestedPose=Pose(project:nested,time:0)
precondition(nestedPose.effectiveOpacity(nested.layers[2])==0.25)
precondition(nestedPose.compositeOpacity(nested.layers[2])==1)
try save(nested,"nested")
var timed=p
timed.layers[0].anim.opacity.setKey(time:0,value:0.25,easing:.linear)
timed.layers[0].anim.opacity.setKey(time:0.5,value:0.75)
timed.layers[0].anim.x.setKey(time:0,value:0,easing:.linear)
timed.layers[0].anim.x.setKey(time:0.5,value:8)
var matte=rect("遮片",8,144,8)
matte.anim.x.setKey(time:0,value:0,easing:.linear)
matte.anim.x.setKey(time:0.5,value:8)
let notch=rect("缺口",64,88,10)
timed.layers += [matte,notch]
try MaskStackEdit.apply(.set(target:g.id,entries:[MaskStencil(source:matte.id),
       MaskStencil(source:notch.id,operation:.subtract,opacity:0.5)]),in:&timed)
let prior=timed
expectFailure { try release(g.id,&timed) }
precondition(timed==prior)
try save(timed,"stencil",frames:[0,6,12])
try MaskStackEdit.apply(.clear(target:g.id),in:&timed); try release(g.id,&timed)
precondition(timed.layers[0].isolatedGroup==nil)
var planes=nested;planes.camera.multiplane=MultiplaneCamera(aperture:0)
let old=planes
MultiplaneEdit.place(a.id,18).apply(to:&planes,at:0)
precondition(old != planes && planes.layer(a.id)?.planeDistance == 18)
MultiplaneEdit.place(g.id,18).apply(to:&planes,at:0)
precondition(planes.layers[0].planeDistance==18)
try ProjectFile.validate(planes)
planes.layers[1].planeDistance=19
try ProjectFile.validate(planes)
try save(planes,"distinct-planes")
var cyclic=nested;cyclic.layers[0].parentID=inner.id
expectFailure { try ProjectFile.validate(cyclic) }
var foldered=Project(); var parent:UUID?
for i in 0...8 {
    let l=Layer(name:"层级",kind:.group,parentID:parent,order:i)
    foldered.layers.append(l);parent=l.id
    if i<8 { try put(l.id,&foldered,nil) } else { expectFailure { try put(l.id,&foldered,nil) } }
}
var childBlend=p
childBlend.layers[0].anim.opacity=Track(defaultValue:1)
childBlend.layers[1].blendMode = .multiply
let under=rect("背景",0,160,0,"#3679AE",visible:true)
childBlend.layers.append(under)
try save(childBlend,"child")
var rows=p
rows.canvasWidth=340; rows.canvasHeight=60
rows.layers=[rect("背景",0,340,0,"#368DC2",visible:true,top:0,bottom:40)]
let stripe=rect("半透明",0,340,1,"#000000",top:0,bottom:20)
rows.layers.append(stripe)
for (index,mode) in BlendMode.allCases.enumerated() {
    let x=Double(index*20)
    var folder=Layer(name:mode.rawValue,kind:.group,order:2+index)
    var low=rect("底层",x,x+18,100+index,"#F0FF10",visible:true)
    var high=rect("顶层",x+2,x+20,200+index,"#C45284",visible:true)
    low.parentID=folder.id; high.parentID=folder.id;folder.childIDs=[low.id,high.id]
    rows.layers += [folder,low,high]
    try put(folder.id,&rows,nil,mode)
    try MaskStackEdit.apply(.set(target:folder.id,entries:[MaskStencil(source:stripe.id,operation:.subtract,opacity:0.5)]),in:&rows)
}
try save(rows,"modes")
print("PASS: pass-through, group opacity, nested isolation, animated group and masks, blend modes, undo/redo, archive, clipboard, 120 fps, per-child depth, rejected cycle and time")

var wrap=plain
wrap.layers.removeFirst()
for i in wrap.layers.indices { wrap.layers[i].parentID=nil }
var raw=wrap
let groupID=try GroupCompositeEdit.create(name:"新组",members:[b.id,a.id],in:&wrap)
precondition(wrap.layer(groupID)?.childIDs==[a.id,b.id])
precondition(wrap.renderOrder.map(\.id)==raw.renderOrder.map(\.id))
let pre=Pose(project:raw,time:0), post=Pose(project:wrap,time:0)
for id in [a.id,b.id] { precondition(pre.layerTransform[id]==post.layerTransform[id]) }
let before=wrap
expectFailure { _=try GroupCompositeEdit.create(name:"新组",members:[b.id,a.id],in:&wrap) }
expectFailure { _=try GroupCompositeEdit.create(name:"循环",members:[groupID,a.id],in:&wrap) }
precondition(before==wrap)
print("PASS: identity group from multi-pick preserving sibling order, non-destructive uniqueness and parent guards")

let harbor = try Beacon.project()
try save(harbor,"Beacon",frames:[0,24,48,72])
print("PASS: editable Beacon nested sweep, masks, opacity keys and clip range")


// The near member must stay in front of its own far member even though
// their authored order is reversed. Group opacity, mask and blending resolve
// once against green. Yellow is outside the group: its 8 m slot wins over
// the group's 10 m slot even where the red drawing is physically closer.
func crossDepth(_ nested:Bool = false, perspective:Bool = false, mode:BlendMode = .normal) throws -> Project {
    var doc=Project(name:"穿过光幕 · 跨景深合成")
    doc.canvasWidth=160;doc.canvasHeight=96;doc.fps=24;doc.duration=1;doc.transparentBackground=true
    doc.camera.multiplane=MultiplaneCamera(aperture:0,perspective:0)
    func panel(_ name:String,_ x:Double,_ edge:Double,_ order:Int,_ hue:String,_ z:Double,_ show:Bool=true)->Layer {
        let k = perspective ? z / 10 : 1
        var layer = rect(name,80+(x-80)*k,80+(edge-80)*k,order,hue,visible:show,top:48-48*k,bottom:48+48*k)
        layer.planeDistance=z
        return layer
    }
    let backdrop=panel("绿底",0,160,8,"#00FF00",12)
    let left=panel("近红",0,112,1,"#FF0000",5)
    let right=panel("远蓝",48,160,2,"#0000FF",20)
    let bar=panel("前挡",16,44,0,"#FFFF00",8)
    var mask=panel("游动遮片",24,136,12,"#FFFFFF",6,false)
    mask.anim.x.setKey(time:0,value:0,easing:.linear)
    mask.anim.x.setKey(time:0.5,value:perspective ? 7.2 : 12)
    doc.layers=[backdrop,left,right,bar,mask]
    var rightID=right.id
    if nested {
        let hidden=panel("隐藏",12,48,5,"#FFA500",15,false)
        doc.layers.append(hidden)
        rightID=try GroupCompositeEdit.create(name:"内窗",members:[hidden.id,right.id],in:&doc)
        try put(rightID,&doc,0.5)
        MultiplaneEdit.place(rightID,14).apply(to:&doc,at:0)
    }
    let host = try GroupCompositeEdit.create(name:"光幕",members:[left.id,rightID],in:&doc)
    try put(host,&doc,0.5,mode)
    try MaskStackEdit.apply(.set(target:host,entries:[.init(source:mask.id)]),in:&doc)
    if perspective { try Camera3DEdit.enable(true).apply(to:&doc,at:0) }
    let order = doc.renderOrder
    let spans = try GroupCompositeEdit.spans(doc,order:order)
    let pose = Pose(project:doc,time:0)
    let depth = pose.depthPlanes!
    let stack = DepthPlanes.Stack(depth:depth,order:order,spans:spans)
    precondition(stack.mixed.count == (nested ? 2 : 1))
    precondition(stack.sheets.flatMap { Array($0.range) } == Array(order.indices))
    precondition(order.filter(pose.isVisible).map(\.name)==["绿底","远蓝","近红","前挡"])
    precondition(doc.planeDistance(for:host) == 10 && doc.planeDistance(for:left.id) == 5 && doc.planeDistance(for:right.id) == 20)
    if perspective {
        for (x,id) in [(8.0,backdrop.id),(30,bar.id),(80,left.id),(121,right.id),(155,backdrop.id)] {
            let visible=pose.perspectiveLayer(at:Vec2(x,48),in:doc)
            precondition(visible == id,"bad selection at \(x): \(String(describing:visible))")
        }
    }
    return doc
}
let depthScene=try crossDepth()
try save(depthScene,"depth",frames:[0,6,12])
try save(try crossDepth(true),"depth-nested",frames:[0,6,12])
try save(try crossDepth(false,mode:.multiply),"depth-blend",frames:[0,6,12])
let projectedScene=try crossDepth(true,perspective:true)
try save(projectedScene,"depth-optical")
var tilted=projectedScene
try Camera3DEdit.key(.orbitYaw,0).apply(to:&tilted,at:0)
try Camera3DEdit.key(.orbitYaw,18).apply(to:&tilted,at:0.5)
try Camera3DEdit.key(.roll,9).apply(to:&tilted,at:0.5)
try save(tilted,"depth-tilted")
var focusPull=depthScene
MultiplaneEdit.aperture(5).apply(to:&focusPull,at:0)
focusPull.camera.multiplane!.focus.setKey(time:0,value:5,easing:.linear)
focusPull.camera.multiplane!.focus.setKey(time:0.5,value:20)
try save(focusPull,"depth-focus",frames:[0,6,12])
print("PASS mixed sheet order, group anchor occlusion, camera picking including masked-out areas, nested placement, optical and focus fixtures")

// Re-use the original vector lighthouse artwork, now with a second
// animated depth context and a rack between the sky and the foreground.
var tides = harbor
tides.name = "归灯 · 双层光场"
tides.camera.multiplane = MultiplaneCamera(aperture:3,perspective:0.04)
for (name,z) in [("星穹",22.0),("月蚀",18),("月前流云",16),("远岸",14),("灯窗",12),
                 ("长束",11.5),("内透镜",9.5),("内束",10.6),("灯芯",9.4),("光场开口",10),("遮光叶片",9),
                 ("归帆",7.5),("暗岸",5.5)] {
    let index = tides.layers.firstIndex { $0.name == name }!
    tides.layers[index].planeDistance=z
}
for (time,focus) in [(0.0,18.0),(1.5,10),(2.8,7.5),(4.0,18)] {
    tides.camera.multiplane!.focus.setKey(time:time,value:focus,easing:.easeInOut)
}
try save(tides,"Tidal-Beacon",frames:[0,24,48,72])
print("PASS editable Tidal-Beacon nested depth groups with masked moving light and rack focus")

// Mask-exempt siblings use the same live references, not frozen silhouettes.
var split=depthScene
let owner=split.layers.first { $0.name=="光幕" }!.id
let near=split.layers.first { $0.name=="近红" }!.id
let far=split.layers.first { $0.name=="远蓝" }!.id
let source=split.layers.first { $0.name=="游动遮片" }!.id
let originalMask=split.layer(owner)!.maskStencils
var splitHistory=History()
splitHistory.record(current:split,time:0,label:"分发组蒙版")
for invalid in [[],[near,far],[far,far],[source],[owner]] {
    expectFailure { try GroupCompositeEdit.distributeMask(target:owner,exempt:invalid,in:&split) }
    precondition(split==depthScene)
}
var conflict=depthScene
try MaskStackEdit.apply(.set(target:near,entries:originalMask),in:&conflict)
let baseline=conflict
expectFailure { try GroupCompositeEdit.distributeMask(target:owner,exempt:[far],in:&conflict) }
precondition(conflict==baseline)
let copiedCount=try GroupCompositeEdit.distributeMask(target:owner,exempt:[far],in:&split)
precondition(copiedCount==1 && split.layer(owner)?.maskLayerID==nil && split.layer(owner)?.isolatedGroup==true)
precondition(split.layer(near)?.maskStencils==originalMask && split.layer(far)==depthScene.layer(far))
precondition(splitHistory.undo(current:split,time:0)?.0==depthScene)
precondition(splitHistory.redo(current:depthScene,time:0)?.0==split)
try save(split,"depth-exempt",frames:[0,6,12])
print("PASS distribute mask: membership, rollback, non-overwrite, live source, exempt sibling, persistence, undo/redo")

try memberMaskProof()
try fillMaskProof()
try silhouetteSourceProof()
