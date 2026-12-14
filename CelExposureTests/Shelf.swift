import Foundation
typealias Transfer = CelExposure.Transfer
let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var checks = 0
func check(_ value:Bool,_ msg:String) {
    checks += 1
    precondition(value,msg)
}
func denied<T>(_ why:String,_ body:() throws -> T) {
    do { _ = try body(); preconditionFailure("Expected rejection: " + why) } catch { checks += 1 }
}
func dot(_ x:Double, _ hex:String, _ y:Double = 108) -> VectorShape {
    .init(fillHex:hex,commands:Shapes.circle(center:.init(x,y),r:16))
}
func sample(_ name:String) -> Project {
    var p = Project(name:name)
    p.canvasWidth = 384; p.canvasHeight = 216; p.fps = 24; p.duration = 2
    return p
}
func save(_ p:Project,_ key:String, render:Bool = true) throws -> Project {
    let archive = out.appendingPathComponent(key+".animuse-pack")
    try ProjectPack.save(p,audioURL:nil,to:archive)
    let saved = try FileDeskStorage.celSource(archive)
    check(saved == p, "full editable round trip " + key)
    if render {
        let html = HTMExport.encode(project:saved,audio:nil,options:.init(fps:24,loops:true))
        try html.write(to:out.appendingPathComponent(key+".html"),atomically:true,encoding:.utf8)
    }
    return saved
}
func paint(_ p:inout Project, _ track:UUID, _ frame:Int, _ x:Double, _ hex:String) throws {
    try CelExposure.append(dot(x,hex),rootID:track,at:p.frameClock.seconds(frame),in:&p)
}
func visible(_ p:Project,_ root:UUID,_ frame:Int) -> Layer {
    let t = p.frameClock.seconds(frame)
    let pose = Pose(project:p,time:t)
    let wanted = CelExposure.active(rootID:root,at:t,in:p)!
    let shown = p.layer(root)!.childIDs.compactMap { p.layer($0) }.filter { pose.isVisible($0) }
    check(shown.map(\.id) == [wanted.id],"native pose disagrees with grid at \(frame)")
    return wanted
}

var source = sample("源 · 四张画稿")
let sourceID = try CelExposure.create(name:"色卡",in:&source)
for i in 0..<4 { try paint(&source,sourceID,2*i,64+Double(i)*72,"#F34E26") }
try CelExposure.stamp(rootID:sourceID,at:source.frameClock.seconds(1),mode:.reuse,in:&source)
try paint(&source,sourceID,10,350,"#2BC373")
try CelExposure.eraseKey(rootID:sourceID,at:source.frameClock.seconds(10),in:&source)
let shelf = try save(source,"T16-Source",render:false)
check(try CelExposure.drawingLibrary(rootID:sourceID,in:shelf).last?.uses == 0,"unused drawing retained")
var target = sample("目标 · 可编辑副本")
let root = try CelExposure.create(name:"角色",in:&target)
try paint(&target,root,0,32,"#2758F5")
try paint(&target,root,24,320,"#2758F5")
let before = try save(target,"T16-Before")
let choice = Transfer(destination:0,content:.strip,start:4,count:8)
let first = try CelExposure.transfer(choice,from:shelf,into:before)
check(first.added == 4 && first.cuts == 5 && first.reused == 0,"four source drawings; same-drawing cut preserved")
check(shelf == source && target == before,"pure preview")
check(Set(shelf.layers.map(\.id)).isDisjoint(with:first.project.layers.map(\.id)),"no foreign layer identities")
let reopened = try save(first.project,"T16-First",render:false)
var again = choice; again.start = 14
let second = try CelExposure.transfer(again,from:shelf,into:reopened)
check(second.mapped == first.mapped && second.added == 0 && second.reused == 4,"reuse after reopen")
var single = Transfer(destination:0,content:.drawing,slot:4,start:24,count:4,insert:true)
let third = try CelExposure.transfer(single,from:shelf,into:second.project)
check(third.added == 1 && third.cuts == 1,"bring back an unexposed drawing via ripple insert")
let after = try save(third.project,"T16-After")
for f in 0..<48 {
    let n = (4..<12).contains(f) ? (f-4)/2 : ((14..<22).contains(f) ? (f-14)/2 : -1)
    let expected = n >= 0 ? first.mapped[n] : ((24..<28).contains(f) ? third.mapped[4] : target.layer(root)?.childIDs[f < 28 ? 0 : 1])
    check(visible(after,root,f).id == expected,"independent cut oracle \(f)")
    check(visible(before,root,f).id == target.layer(root)!.childIDs[f/24],"baseline hold")
}
check(try CelExposure.sheetCells(rootID:root,startFrame:4,count:8,in:after).map(\.isCut) == [true,true,true,false,true,false,true,false],"explicit boundary on a held drawing")
var edited = after
try CelExposure.append(dot(136,"#FFCE3B",60),rootID:root,at:edited.frameClock.seconds(6),in:&edited)
let savedEdited = try save(edited,"T16-Edited")
for f in 0..<48 {
    let changed = [6,7,16,17].contains(f)
    check(visible(savedEdited,root,f).art?.shapes.count == (changed ? 2 : 1),"shared drawing edit propagates only to its own exposures")
}
var later = again; later.start = 32
let fork = try CelExposure.transfer(later,from:shelf,into:savedEdited)
check(fork.added == 1 && fork.reused == 3 && fork.mapped[1] != first.mapped[1],"local art edit forces safe fork only for that drawing")
check(fork.project.layer(first.mapped[1]) == savedEdited.layer(first.mapped[1]),"never overwrite edited original")
later.reuse = false
let isolated = try CelExposure.transfer(later,from:shelf,into:savedEdited)
check(isolated.added == 4 && isolated.reused == 0,"explicit independent copy")
var altered = shelf
try CelExposure.append(dot(100,"#FFC23B",55),rootID:sourceID,at:0,in:&altered)
later.reuse = true
let changed = try CelExposure.transfer(later,from:altered,into:after)
check(changed.added == 1 && changed.reused == 3 && changed.mapped[0] != first.mapped[0],"modified source with same IDs never overwrites previous copy")
let catalog = try CelExposure.transfer(.init(destination:0,content:.library),from:shelf,into:target)
check(catalog.added == 5 && catalog.cuts == 0 && catalog.project.layer(root)?.anim == target.layer(root)?.anim,"library includes unexposed art without touching switches")
denied("duplicate import") { try CelExposure.transfer(.init(destination:0,content:.library),from:shelf,into:catalog.project) }
let fresh = try CelExposure.transfer(.init(content:.strip,slot:1,start:0,count:7),from:shelf,into:sample("新工程"))
check(fresh.added == 4 && fresh.cuts == 4 && visible(fresh.project,fresh.root,7).art == nil,"new track restores blank")
var frac = sample("分数帧率")
try frac.setFrameRate(numerator:24000,denominator:1001)
let fractional = try CelExposure.transfer(.init(content:.strip,start:9,count:8),from:shelf,into:frac)
for f in 9..<17 {
    check(visible(fractional.project,fractional.root,f).id == fractional.mapped[(f-9)/2],"rational frame-exact paste")
}
print("T16 EDIT: 4 drawings + held boundary, unexposed insert, linked reuse, edited forks, full catalog, fresh target, 24000/1001")
print("T16 REOPEN: independent ZIP reload, local editable IDs, 48-frame before/after/shared-edit Pose oracles")

var animation = source
let drawable = animation.layerIndex(animation.layer(sourceID)!.childIDs[0])!
let oldKey = Keyframe(time:0,value:42,easing:.linear)
animation.layers[drawable].anim.x.keys = [oldKey]
var points = VectorPointAnimation(art:animation.layers[drawable].art!)
points.keys = [.init(time:0,positions:PointEditing.points(in:animation.layers[drawable].art!).map(\.position))]
animation.layers[drawable].pointAnimation = points
let timed = try CelExposure.transfer(choice,from:animation,into:target)
let timedSaved = try save(timed.project,"T16-Keyed",render:false)
let timedArt = timedSaved.layer(timed.mapped[0])!
check(timedArt.anim.x.keys.first?.id != oldKey.id && timedArt.anim.x.keys.first?.value == 42,"fresh scalar key ID")
check(timedArt.pointAnimation?.keys.first?.id != points.keys.first?.id && timedArt.pointAnimation?.keys.first?.positions == points.keys.first?.positions,"fresh point key ID")
let timedReuse = try CelExposure.transfer(again,from:animation,into:timedSaved)
check(timedReuse.added == 0 && timedReuse.reused == 4,"key identity normalization on reimport")
for invalid in [
    Transfer(source:-1),Transfer(destination:22),Transfer(content:.drawing,slot:999),
    Transfer(content:.drawing,slot:49),Transfer(content:.strip,slot:46,count:10),
    Transfer(start:Int.max,count:Int.max),Transfer(count:0),Transfer(start:47,count:2),
    Transfer(content:.library,start:18),Transfer(content:.library,insert:true),
    Transfer(destination:0,start:0,count:25,insert:true)
] { denied("bounds/overflow/eviction") { try CelExposure.transfer(invalid,from:shelf,into:target) } }
var muted = target; muted.layers[muted.layerIndex(root)!].anim.switchIndex.muted = true
denied("muted target") { try CelExposure.transfer(choice,from:shelf,into:muted) }
var bad = shelf; bad.layers[drawable].boundBoneIDs = [UUID()]
denied("bone dependency") { try CelExposure.transfer(choice,from:bad,into:target) }
bad = shelf; bad.layers[drawable].art?.shapes[0].strokeWidth = Double.infinity
denied("hostile vector width") { try CelExposure.transfer(choice,from:bad,into:target) }
bad = shelf; bad.layers[bad.layerIndex(sourceID)!].anim.switchIndex.keys[1].time = 0.01
denied("off-grid source") { try CelExposure.transfer(choice,from:bad,into:target) }
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
defer { try? FileManager.default.removeItem(at:dir) }
let local = out.appendingPathComponent("T16-Source.animuse-pack")
let sym = dir.appendingPathComponent("linked.animuse-pack")
try FileManager.default.createSymbolicLink(at:sym,withDestinationURL:local)
denied("symlink") { try FileDeskStorage.celSource(sym) }
denied("not a file URL") { try FileDeskStorage.celSource(URL(string:"https://example.invalid/not.animuse-pack")!) }
let broken = dir.appendingPathComponent("broken.animuse-pack")
var raw = try Data(contentsOf:local)
raw[58] ^= 1
try raw.write(to:broken)
denied("CRC") { try FileDeskStorage.celSource(broken) }
let empty = dir.appendingPathComponent("empty.animuse-pack")
try ProjectPack.save(sample("没有画格"),audioURL:nil,to:empty)
denied("no cels") { try FileDeskStorage.celSource(empty) }
check(before == target && shelf == source,"no source or original modified during any test")
print("T16 PASS: \(checks) assertions, including archive/driver/invalid-input rejection and animated key identity")
