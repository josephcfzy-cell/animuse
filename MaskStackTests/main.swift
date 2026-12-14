import Foundation

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func save(_ p: Project, _ name: String, frames: [Int] = [0]) throws {
    let data = try JSONEncoder().encode(p)
    let restored = try ProjectFile.decode(data)
    precondition(restored == p)
    try data.write(to:dir.appendingPathComponent(name + ".animuse"))
    let page = HTMExport.encode(project:restored,audio:nil,options:.init(fps:p.fps))
    precondition(!page.isEmpty)
    precondition(page.contains("if (step.expandPixel && !optics)") == name.hasPrefix("expanded"))
    try Data(page.utf8).write(to:dir.appendingPathComponent(name + ".html"))
    for frame in frames {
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

var p = Project(name:"涂层 · Matte")
p.canvasWidth = 160; p.canvasHeight = 96; p.duration = 1; p.fps = 24; p.transparentBackground = true
// 120×96 black image: left 40 full alpha, next 40 half, rest zero.
// The bottom third is transparent, so a vertically flipped texture fails.
let asset = Asset(name:"黑色透明渐阶",pngBase64:"iVBORw0KGgoAAAANSUhEUgAAAHgAAABgCAYAAADW4bYkAAAAyUlEQVR4nO3RwQmAQBDAwNXKtXLtQF9yEmYqCGSbmWv+7Vwd8OJYHfBkXx3AtwyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMzjO4DiD4wyOMxgAAAAAAAAAAAAAAAAAAOAnbng8AoBRexx9AAAAAElFTkSuQmCC")
p.assets = [asset]
var bone = Bone(name:"位图滑轨",head:Vec2(0,0),length:20)
bone.anim.x.setKey(time:0,value:0,easing:.linear)
bone.anim.x.setKey(time:0.5,value:16)
p.bones = [bone]
var png = Layer(name:"黑色位图",kind:.image,order:0,visible:false,assetID:asset.id,
                bounds:Rect(minX:0,minY:0,maxX:120,maxY:96),boundBoneIDs:[bone.id],bindingMode:.rigid)
png.anim.opacity.setKey(time:0,value:1,easing:.linear)
png.anim.opacity.setKey(time:0.5,value:0.5)
let extra = rect("添加",72,144,1,"#141920")
var cutter = rect("减去",24,56,2,"#110500")
cutter.anim.x.setKey(time:0,value:0,easing:.linear); cutter.anim.x.setKey(time:0.5,value:24)
let notch = rect("反相相交",110,130,3)
let plate = rect("内容",0,160,4,"#ff0000",visible:true)
p.layers = [png,extra,cutter,notch,plate]
let entries = [MaskStencil(source:png.id), MaskStencil(source:extra.id,operation:.add,opacity:0.75),
               MaskStencil(source:cutter.id,operation:.subtract), MaskStencil(source:notch.id,operation:.intersect,inverted:true,opacity:0.8)]
var history = History()
let original = p
history.record(current:p,time:0,label:"组合蒙版")
try MaskStackEdit.apply(.set(target:plate.id, entries:entries),in:&p)
precondition(p.layer(plate.id)?.maskStencils == entries && p.layer(plate.id)?.maskLayerID == png.id)
precondition(p.layer(png.id)?.visible == false)
precondition(history.undo(current:p,time:0)?.0 == original && history.redo(current:original,time:0)?.0 == p)
precondition(abs(MaskStencil.coverage(entries) { id in id == png.id ? 0.5 : (id == extra.id ? 1 : 0) } - 0.7) < 1e-8)
try save(p,"stack",frames:[0,6,12])
let stable = p
for bad in [[], [entries[0],entries[0]], Array(repeating:entries[0],count:9), [MaskStencil(source:plate.id)],
            [MaskStencil(source:extra.id,opacity:1.001)], [MaskStencil(source:extra.id,opacity:.nan)],
            [MaskStencil(source:UUID())]] {
    expectFailure { try MaskStackEdit.apply(.set(target:plate.id,entries:bad),in:&p) }
    precondition(p == stable)
}
expectFailure { try MaskStackEdit.apply(.set(target:extra.id,entries:[MaskStencil(source:plate.id)]),in:&p) }
precondition(p == stable)
var invalid = p
invalid.layers[4].installMaskStack([MaskStencil(source:UUID())])
expectFailure { _ = try ProjectFile.decode(JSONEncoder().encode(invalid)) }
invalid = p; invalid.assets[0].pngBase64 = "eA=="
expectFailure { try MaskStackEdit.apply(.set(target:plate.id,entries:entries),in:&invalid) }
precondition(HTMExport.encode(project:invalid,audio:nil).isEmpty)
expectFailure { _ = try StandaloneSVG.encode(invalid,time:0) }
var copied = Project()
var clip = Clipboard(); clip.layers = p.layers; clip.assets = p.assets; clip.bones = p.bones
let pasted = Clipboard.paste(clip,into:&copied,layerOffset:.zero,boneOffset:.zero)
precondition(pasted.count == 5 && copied.layers[4].maskStencils.map(\.source) == copied.layers.prefix(4).map(\.id))
precondition(copied.layers[4].maskStencils.map(\.operation) == entries.map(\.operation))
try ProjectFile.validate(copied)
var deleted = p
deleted.removeLayer(extra.id); deleted.removeLayer(png.id)
precondition(deleted.layer(plate.id)?.maskStencils == Array(entries.suffix(2)))
precondition(deleted.layer(plate.id)?.maskLayerID == cutter.id)
try ProjectFile.validate(deleted)
try MaskStackEdit.apply(.clear(target:plate.id),in:&p)
precondition(original == p)
p.layers[4].maskLayerID = png.id
try save(p,"legacy",frames:[0,12])
try MaskStackEdit.apply(.set(target:plate.id,entries:[MaskStencil(source:png.id,inverted:true,opacity:0.6)]),in:&p)
try save(p,"inverted",frames:[0,12])
try MaskStackEdit.apply(.set(target:plate.id,entries:[MaskStencil(source:png.id,operation:.subtract,opacity:0.5)]),in:&p)
try save(p,"subtract",frames:[0,12])
try MaskStackEdit.apply(.set(target:plate.id,entries:[MaskStencil(source:extra.id,operation:.intersect),MaskStencil(source:png.id,operation:.subtract,inverted:true)]),in:&p)
try save(p,"nested",frames:[0,12])
p.layers[4].maskLayerID = cutter.id
precondition(p.layers[4].maskStack == nil && p.layers[4].maskStencils == [MaskStencil(source:cutter.id)])
var many = p
many.layers = (0..<8).map { rect("条 \($0)",Double($0*20),Double($0*20+16),$0) }
var top = plate; top.order = 8; many.layers.append(top)
let stripes = many.layers.prefix(8).map { MaskStencil(source:$0.id) }
try MaskStackEdit.apply(.set(target:plate.id,entries:stripes),in:&many)
try save(many,"eight")
print("PASS MaskStack: edit/clear, legacy, JSON, remap, deletion, undo/redo, self/nested/missing/NaN/invalid PNG rejected, eight sources")

// A one-pixel expansion is per source, in the canvas, before inversion or
// weighting. Keep the original geometry and group source fully editable.
do {
    var m = original
    var seed = rect("扩边",60,100,0,top:30,bottom:66)
    seed.anim.x.setKey(time:0,value:0,easing:.linear)
    seed.anim.x.setKey(time:0.5,value:8)
    m.layers = [seed,plate]
    let oldBytes = try JSONEncoder().encode(stable)
    precondition(!String(decoding:oldBytes,as:UTF8.self).contains("expandPixel"))
    let edge = MaskStencil(source:seed.id,expandPixel:true)
    try MaskStackEdit.apply(.set(target:plate.id,entries:[edge]),in:&m)
    precondition(m.layer(plate.id)?.maskStencils == [edge] && m.layer(seed.id) == seed)
    // VectorArt bounds include editor padding outside the filled path.
    let edgePoint = Vec2(seed.bounds.minX - 0.25,seed.bounds.minY - 0.25)
    let sample: (UUID,Vec2) -> Double = { id,pt in id == seed.id && seed.bounds.contains(pt) ? 0.6 : 0 }
    precondition(MaskStencil.coverage([edge],at:edgePoint,pixelStep:0.5,sample:sample) == 0.6)
    precondition(MaskStencil.coverage([edge],at:edgePoint,pixelStep:0.2,sample:sample) == 0)
    let inverted = MaskStencil(source:seed.id,inverted:true,opacity:0.5,expandPixel:true)
    precondition(abs(MaskStencil.coverage([inverted],at:edgePoint,pixelStep:0.5,sample:sample) - 0.2) < 1e-8)
    try save(m,"expanded",frames:[0,6,12])
    var zoom = m
    zoom.camera.zoom.setKey(time:0,value:2)
    try save(zoom,"expandedZoom",frames:[0,6,12])
    zoom.camera.zoom.setKey(time:0,value:1.5)
    try save(zoom,"expandedFraction",frames:[0,6,12])
    zoom.camera.zoom.setKey(time:0,value:3)
    try save(zoom,"expandedTriple",frames:[0,6,12])
    try MaskStackEdit.apply(.set(target:plate.id,entries:[.init(source:seed.id,inverted:true,opacity:0.5,expandPixel:true)]),in:&m)
    try save(m,"expandedInvert",frames:[0,6,12])
    m = original
    try MaskStackEdit.apply(.set(target:plate.id,entries:[.init(source:png.id,expandPixel:true)]),in:&m)
    try save(m,"expandedPNG",frames:[0,6,12])
    var folder = Layer(name:"联动",kind:.group,order:0)
    folder.isolatedGroup = true
    folder.childIDs = [seed.id,plate.id]
    seed.parentID = folder.id; seed.order = 1; seed.visible = true
    var red = plate; red.parentID = folder.id
    m.layers = [folder,seed,red]
    let bad = MemberMask(seed:.hide,rules:[.init(child:seed.id,role:.skip,expandPixel:true)])
    expectFailure { try GroupCompositeEdit.routeMask(target:folder.id,policy:bad,in:&m) }
    let policy = MemberMask(seed:.hide,rules:[.init(child:seed.id,role:.addHidden,excludeStrokes:true,expandPixel:true)])
    try GroupCompositeEdit.routeMask(target:folder.id,policy:policy,in:&m)
    let screen = m.renderOrder.first(where:{ $0.id == red.id })
    precondition(screen?.maskStencils == [.init(source:seed.id,excludeStrokes:true,expandPixel:true)])
    try save(m,"expandedGroup",frames:[0,6,12])
    var copy = Project()
    var board = Clipboard(); board.layers = m.layers
    let ids = Clipboard.paste(board,into:&copy,layerOffset:.zero,boneOffset:.zero)
    precondition(ids.count == 3 && copy.layers[0].memberMask?.rules.first?.child == copy.layers[1].id)
    precondition(copy.layers[0].memberMask?.rules.first?.expandPixel == true)
    try ProjectFile.validate(copy)
}
print("PASS per-source expansion: vector/PNG/animated/zoom/inversion, linked group + stroke exclusion, clipboard and round-trip")

var blend = Project(name:"混合色板")
blend.canvasWidth = 340; blend.canvasHeight = 60; blend.duration = 1; blend.fps = 24; blend.transparentBackground = true
blend.layers = [rect("幕布",0,340,0,"#368DC2",visible:true,top:0,bottom:40)]
let stripe = rect("透明边",0,340,1,"#000000",top:0,bottom:20)
blend.layers.append(stripe)
for (i, mode) in BlendMode.allCases.enumerated() {
    let left = Double(i*20)
    var front = rect(mode.rawValue,left,left+20,i+2,"#C45284",visible:true,top:0,bottom:60)
    front.blendMode = mode
    blend.layers.append(front)
    try MaskStackEdit.apply(.set(target:front.id,entries:[MaskStencil(source:stripe.id,operation:.subtract,opacity:0.5)]),in:&blend)
}
try save(blend,"blend")
print("PASS \(BlendMode.allCases.count) blend modes × opaque, half-mask and transparent areas written to HTML and SVG")

// A small editable production scene as well as the deliberately blunt charts.
// The masked sun uses an animated cut-out, a bitmap light falloff and vector bands.
var evening = Project(name:"潮汐 · Eclipse")
evening.canvasWidth = 640; evening.canvasHeight = 360; evening.fps = 24; evening.duration = 3
evening.backgroundHex = "#12213D"
evening.backgroundGradient = Gradient(fromHex:"#08142D",toHex:"#B85672",angleDeg:90)
func plane(_ name:String, _ shapes:[VectorShape], _ visible:Bool = true) -> Layer {
    let art = VectorArt(shapes:shapes)
    let layer = Layer(name:name,kind:.vector,order:evening.layers.count,visible:visible,art:art,bounds:art.bounds)
    evening.layers.append(layer)
    return layer
}
func block(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ color:String) -> VectorShape {
    VectorShape(fillHex:color,commands:Shapes.rect(Rect(minX:x,minY:y,maxX:x+w,maxY:y+h)))
}
var stars = [VectorShape]()
var rng = SeededRandom(seed:249)
for _ in 0..<84 {
    let center = Vec2(rng.range(0,640),rng.range(0,196))
    stars.append(VectorShape(fillHex:"#FFE8CF",commands:Shapes.circle(center:center,r:rng.range(0.4,1.2)),opacity:rng.range(0.2,0.8)))
}
_ = plane("星尘",stars)
let disk = plane("日轮",[VectorShape(fillHex:"#000000",commands:Shapes.circle(center:Vec2(320,162),r:113))],false)
let lunar = plane("蚀影",[VectorShape(fillHex:"#000000",commands:Shapes.circle(center:Vec2(245,130),r:94))],false)
let orbit = evening.layers.count-1
evening.layers[orbit].anim.x.setKey(time:0,value:0,easing:.easeInOut)
evening.layers[orbit].anim.x.setKey(time:1.5,value:150,easing:.easeInOut)
evening.layers[orbit].anim.x.setKey(time:3,value:0)
let slits = plane("水平光栅",(0..<11).map { i in block(140,164+Double(i)*8,360,1+Double(i)*0.3,"#000000") },false)
let fade = Asset(name:"细纹 Alpha",pngBase64:"iVBORw0KGgoAAAANSUhEUgAAACIAAAAeCAYAAABJ/8wUAAAAr0lEQVR4nO3WMQ7DMAxD0e+g9z8re4Jm6FI4SCqbspPBAjLSeKAyqAAf4A0U47PzGyC8Scm/+DbiPFIy8g4kDQGwGY84c8j3NCISm+iFDEFA22pkAP7mo42IQU20QIYjIpApCLj+R2QAmvNnjYhJTVxBpiPguBoZACv/24i4oYkacisC0LpH6vxj7pFeSCoC+g4jGYDT/GPukRbIMATEVyMDEMqve6SedY9EINMRADtIuVGYHBTfkwAAAABJRU5ErkJggg==")
evening.assets = [fade]
let film = Layer(name:"位图颗粒",kind:.image,order:evening.layers.count,visible:false,assetID:fade.id,
                 bounds:Rect(minX:150,minY:0,maxX:490,maxY:300))
evening.layers.append(film)
var light = block(160,20,320,260,"#FBC476")
light.gradient = Gradient(fromHex:"#FFEEAD",toHex:"#FF6256",angleDeg:90)
let lamp = plane("日光",[light])
evening.layers[evening.layers.count-1].blendMode = .screen
try MaskStackEdit.apply(.set(target:lamp.id,entries:[
    .init(source:disk.id),.init(source:lunar.id,operation:.subtract),
    .init(source:slits.id,operation:.intersect,inverted:true),.init(source:film.id,operation:.intersect)
]),in:&evening)
func ridge(_ name:String, _ points:[Vec2], _ color:String) {
    let commands:[PathCommand] = [.move(Vec2(0,360))] + points.map { PathCommand.line($0) } + [.line(Vec2(640,360)),.close]
    _ = plane(name,[VectorShape(fillHex:color,commands:commands)])
}
ridge("远岫",[Vec2(0,214),Vec2(132,160),Vec2(178,204),Vec2(219,187),Vec2(334,255),Vec2(500,181),Vec2(559,209),Vec2(640,161)],"#512E53")
ridge("近山",[Vec2(0,169),Vec2(87,206),Vec2(141,201),Vec2(278,257),Vec2(354,269),Vec2(533,207),Vec2(603,185),Vec2(640,198)],"#201F42")
var water = block(0,244,640,116,"#121B3B")
water.gradient = Gradient(fromHex:"#643453",toHex:"#0A1631",angleDeg:90)
_ = plane("暮海",[water])
var waves = [VectorShape]()
for i in 0..<56 {
    let y = rng.range(246,351), spread = (y-244)*0.65+20
    let x = 320 + rng.range(-spread,spread)
    let length = rng.range(3,33)
    waves.append(block(x-length/2,y,length,i%6 == 0 ? 1.8 : 0.7,i%4 == 0 ? "#FF9C75" : "#D46C6A92"))
}
_ = plane("波光",waves)
let surf = evening.layers.count-1
evening.layers[surf].blendMode = .screen
evening.layers[surf].anim.x.setKey(time:0,value:-14,easing:.easeInOut)
evening.layers[surf].anim.x.setKey(time:1.5,value:14,easing:.easeInOut)
evening.layers[surf].anim.x.setKey(time:3,value:-14)
ridge("海岸",[Vec2(0,258),Vec2(93,284),Vec2(115,279),Vec2(250,334),Vec2(415,351),Vec2(523,310),Vec2(640,286)],"#08142C")
try save(evening,"Eclipse",frames:[0,18,36])
