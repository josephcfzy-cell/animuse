import Foundation

let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
var checks = 0
func check(_ value:Bool,_ label:String) {
    precondition(value,label); checks += 1
}
func write(_ text:String,_ leaf:String) throws { try Data(text.utf8).write(to:out.appendingPathComponent(leaf)) }
func save(_ project:Project,_ name:String) throws -> Project {
    let data = try JSONEncoder().encode(project)
    try data.write(to:out.appendingPathComponent(name+".animuse"))
    let loaded = try ProjectFile.decode(data)
    check(project == loaded,"project round trip")
    try write(HTMExport.encode(project:loaded,audio:nil,options:.init(fps:project.fps)),name+".html")
    return loaded
}

let still = ##"""
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 180">
 <g id="portal" transform="translate(10 10)" fill="#00A9BC">
  <path id="arch" d="M10 80A50 50 0 0 1 110 80Z" style="stroke:#D71363;stroke-width:2"/>
  <path id="moon" d="M145 85a55 32 25 1 1 80 36Z" fill="#000" style="fill:red; fill:#F47B20"/>
 </g>
</svg>
"""##
let dynamic = ##"""
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 180">
 <g id="carrier">
  <animateTransform attributeName="transform" type="translate" values="0 0;48 0;144 0" keyTimes="0;0.25;1" dur="1000ms" repeatCount="2" fill="freeze"/>
  <path id="fin" style="fill:#2080EE" d="M20 140L50 110L80 140Z">
   <animate attributeName="d" values="M20 140L50 110L80 140Z;M20 140L50 30L80 140Z" dur="1s" fill="freeze"/>
   <animate attributeName="opacity" values="1;0.5;1" keyTimes="0;0.5;0.75" calcMode="discrete" dur="1s" fill="freeze"/>
  </path>
 </g>
 <rect id="dial" x="260" y="39" width="28" height="12" style="fill:#F96028">
  <animateTransform attributeName="transform" type="rotate" begin="250ms" from="0 260 45" to="90 260 45" dur="1s" fill="freeze"/>
 </rect>
 <g transform="translate(255,130)">
  <circle id="disc" r="10" fill="#00C090">
   <animateTransform attributeName="transform" type="scale" from="1" to="2" dur="1s" calcMode="spline" keySplines=".42 0 .58 1"/>
  </circle>
 </g>
</svg>
"""##
try write(still,"source-still.svg"); try write(dynamic,"source-motion.svg")
var base = Project(name:"潮汐")
base.canvasWidth = 320; base.canvasHeight = 180; base.fps = 24; base.duration = 3; base.transparentBackground = true
var opts = SVGScene.Options(); opts.size = 320; opts.center = Vec2(160,90); opts.start = 0.25; opts.makeRig = false
var staticOptions = opts; staticOptions.strictArtwork = true
var art = base
let summary = SVGScene.load(still,into:&art,options:staticOptions)
check(summary.layers == 4 && summary.tracks == 0,"hierarchy order")
let recovered = try save(art,"art")
let arc = recovered.layers.first { $0.name == "arch" }!
check(arc.art!.pointTopology == ["MCCCCZ"],"editable four cubic half-arc")
check(arc.art!.shapes[0].fillHex == "#00A9BC","inherited paint")
check(arc.art!.shapes[0].strokeHex == "#D71363" && arc.art!.shapes[0].strokeWidth == 2,"inline stroke")
check(recovered.layers.first { $0.name == "moon" }?.art?.shapes[0].fillHex == "#F47B20","inline overrides presentation")
try StandaloneSVG.encode(recovered,time:0).write(to:out.appendingPathComponent("still.svg"))
for large in [0,1] { for sweep in [0,1] { for k in -8...8 {
    let d = "M1e1,30 a40 20 \(k*20) \(large)\(sweep)25 -12 l1 1"
    let path = SVGParser.pathCommands(from:d)
    check(path.last == .line(Vec2(36,19)) && path.count >= 3,"arc compact flag / exponent / exact relative endpoint")
    for cmd in path.dropFirst().dropLast() {
        if case .cubic(let a,let b,let p) = cmd { check([a,b,p].allSatisfy(VectorPointAnimation.valid),"finite handles") }
        else { fatalError("elliptical arc reduced to chord") }
    }
} } }
check(SVGParser.pathCommands(from:"M1 2A0 20 0 0 0 4 8A1 1 0 1 0 4 8") == [.move(Vec2(1,2)),.line(Vec2(4,8))],"zero radius / coincident endpoint")
var live = base
let info = SVGScene.load(dynamic,into:&live,options:opts)
check(info.tracks == 5 && info.layers == 6,"all typed channels")
let p = try save(live,"motion")
let fin = p.layers.first { $0.name == "fin" }!, dial = p.layers.first { $0.name == "dial" }!
let disc = p.layers.first { $0.name == "disc" }!, carrier = p.layers.first { $0.name == "carrier" }!
check(fin.hasPointKeys && fin.anim.x.isEmpty,"point keys independent of group")
check(fin.anim.opacity.isDiscrete && fin.anim.opacity.value(at:0.75) == 0.5 && fin.anim.opacity.value(at:1) == 1,"exact stepped exposure")
check(dial.pivot == Vec2(260,45) && dial.anim.rotation.value(at:0.5) == 0 && dial.anim.rotation.value(at:1) == 45,"offset and explicit pivot")
check(abs(disc.anim.scaleX.value(at:0.75) - 1.5) < 0.00001 && disc.anim.scaleX.value(at:1.25) == 1,"spline and remove")
for f in 0..<72 {
    let t = Double(f)/24, pose = Pose(project:p,time:t)
    let progress = max(0,t-0.25), phase = progress >= 2 ? 1 : progress.truncatingRemainder(dividingBy:1)
    let x = phase <= 0.25 ? phase*192 : 48+(phase-0.25)*128
    let apex = PointEditing.points(in:fin.vectorArt(at:t)!).map(\.position)[1]
    let world = pose.layerTransform[fin.id]!.apply(apex)
    check(abs(world.x - x - 50) < 0.001 && abs(world.y - (110-80*min(1,progress))) < 0.001,"composed pose \(f)")
    check(abs(carrier.anim.x.value(at:t) - x) < 0.001,"group clock \(f)")
    try StandaloneSVG.encode(p,time:t).write(to:out.appendingPathComponent("frame-\(f).svg"))
}
var edited = p
let i = edited.layers.firstIndex { $0.id == fin.id }!
try edited.layers[i].keyPoint(PointRef(shape:0,command:1,role:.anchor),to:Vec2(50,80),at:1.25,easing:.linear)
let changed = try save(edited,"edited")
try StandaloneSVG.encode(changed,time:1.25).write(to:out.appendingPathComponent("edited.svg"))
check(changed != p && changed.layers.first(where: { $0.id == carrier.id }) == carrier,"fresh edit after reopen leaves parent keys")
let failures = [
    ("repeatCount=\"2\"","repeatCount=\"5000000\""),("keyTimes=\"0;0.25;1\"","keyTimes=\"0;0.8;0.7\""),
    ("keyTimes=\"0;0.25;1\"","keyTimes=\"0;bad;0.25;1\""), ("r=\"10\"","r=\"nan\""),
    ("dur=\"1000ms\"","dur=\"nan\""), ("M20 140L50 30L80 140Z","M20 140L50 30Z"),
    ("M20 140L50 30L80 140Z","M20 140L50 30L80 140Z L5"),
    ("<g id=\"carrier\">","<g id=\"carrier\" onload=\"bad()\">"), ("</svg>","<script>bad()</script></svg>"),
    ("</svg>","<use href=\"https://example.invalid/a.svg\"/></svg>"), ("type=\"scale\"","type=\"skewX\""),
    ("attributeName=\"opacity\"","attributeName=\"fill\""), ("repeatCount=\"2\"","begin=\"other.end\""),
    ("<svg ","<!DOCTYPE svg><svg "), ("</svg>",""), ("keySplines=\".42 0 .58 1\"","keySplines=\"-2 0 1 2\""),
    ("</svg>",String(repeating:"<g>",count:40)+String(repeating:"</g>",count:40)+"</svg>")]
for (from,to) in failures {
    var draft = p
    let input = dynamic.replacingOccurrences(of:from,with:to)
    let refused = SVGScene.load(input,into:&draft,options:opts)
    check(refused.layers == 0 && draft == p,"non-mutating rejection: \(to)")
}
var unchanged = p
check(SVGScene.load(dynamic,into:&unchanged,options:staticOptions).layers == 0 && unchanged == p,"mode substitution blocked")
print("PASS SVG: \(checks) checks; 68 rotated arc cases, 5 timeline channels, 72 composed poses, \(failures.count) invalid documents + mode substitution, editable project reopens")

// Same typed, path-free plan, bounded snapshot and review candidate as the
// app's two controller entry points. The app-host suite covers consent/undo.
let selectedChecks = checks
let decorated = ##"""
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 180 180">
 <defs>
  <linearGradient id="wash" x1="0%" x2="100%" y1="0" y2="0">
   <stop offset="0" stop-color="#FF0000"/>
   <stop offset="50%" style="stop-color:#800080;stop-opacity:80%"/>
   <stop offset="1" stop-color="#0000FF"/>
  </linearGradient>
  <radialGradient id="flare" cx="50%" cy="50%" r="50%" fx="40%" fy="50%">
   <stop offset="0" stop-color="#FFFFFF"/>
   <stop offset="1" stop-color="#00C000"/>
  </radialGradient>
  <clipPath id="window"><circle cx="45" cy="85" r="35"/></clipPath>
 </defs>
 <g id="plate" transform="translate(5,5)" clip-path="url(#window)">
  <rect id="panel" x="5" y="45" width="80" height="80" style="fill:url(#wash)"/>
 </g>
 <circle id="orb" cx="130" cy="90" r="35" fill="url(#flare)"/>
</svg>
"""##
var target = base
target.canvasWidth = 200; target.canvasHeight = 200
let beforeChoice = target
let rawChoice = out.appendingPathComponent("selected.svg")
try write(decorated,"selected.svg")
let command = StudioMedia.localPlan("导入静态 SVG")!
let choice = StudioMedia.decode(command.actions[0])!
check(choice.mode == .svgArt && choice.needsPicker,"local svgArt route without filename")
let natural = "把静态 SVG 导入当前工程"
check(StudioMedia.freePlan(natural)?.actions == command.actions && StudioMedia.checked(command,prompt:natural).actions == command.actions,"conversational svgArt wire guard")
var injected = command
injected.actions[0].svg = decorated
check(StudioMedia.decode(injected.actions[0]) == nil && StudioMedia.checked(injected,prompt:natural).actions.isEmpty,"reject model-supplied content")
let proposal = try StudioMedia.selectedSVG(choice,file:rawChoice,project:target,at:0.25)
check(proposal.project != target && target == beforeChoice && proposal.message.contains("2 处渐变") && proposal.message.contains("1 个裁剪"),"uncommitted review summary")
let selected = try save(proposal.project,"selected")
let panel = selected.layers.firstIndex { $0.name == "panel" }!
let clip = selected.layers.firstIndex { $0.id == selected.layers[panel].maskLayerID }!
let orb = selected.layers.first { $0.name == "orb" }!
let wash = selected.layers[panel].art!.shapes[0].gradient!
check(wash.stops?.count == 3 && wash.stops?[1].offset == 0.5 && wash.stops?[1].hex == "#800080CC","inline and percentage color stops")
check(orb.art?.shapes.first?.gradient?.radialFocus == Vec2(0.4,0.5) && orb.art?.shapes.first?.gradient?.isRadial == true,"radial focus")
check(!selected.layers[clip].visible && selected.layers[clip].tags.contains("clip") && selected.layers[clip].parentID == proposal.focus && selected.layers[clip].art?.pointTopology == ["MCCCCZ"],"real editable cubic clip in imported tree")
check(selected.layers[clip].bounds.center == Vec2(60,100),"clip in transformed target coordinate space")
try StandaloneSVG.encode(selected,time:0).write(to:out.appendingPathComponent("selected-before.svg"))
var repainted = selected
repainted.layers[clip].anim.x.setKey(time:0,value:12,easing:.linear)
var colors = wash.stops!
colors[0].hex = "#00FF00"; colors[1].hex = "#00FF80"
repainted.layers[panel].art!.shapes[0].gradient = Gradient(stops:colors,start:Vec2(0,0),end:Vec2(1,0))
let second = try save(repainted,"selected-edit")
check(second.layers.first(where:{ $0.id == orb.id }) == orb,"independent radial layer preserved")
try StandaloneSVG.encode(second,time:0).write(to:out.appendingPathComponent("selected-after.svg"))
let malformed = [
    ("url(#wash)","url(#absent)"),("url(#window)","url(#wash)"),
    ("url(#window)","url(http://example.invalid/file.svg#window)"),
    ("url(#wash)","url(file:///tmp/test.svg#wash)"),("url(#wash)","url(#wash) #777777"),
    ("url(#wash)","url(#wash)url(http://example.invalid)"),
    ("<linearGradient ","<linearGradient href=\"#flare\" "),
    ("<linearGradient ","<linearGradient gradientTransform=\"rotate(30)\" "),
    ("<radialGradient ","<radialGradient gradientUnits=\"userSpaceOnUse\" "),
    ("<clipPath ","<clipPath clipPathUnits=\"objectBoundingBox\" "),
    ("id=\"panel\"","id=\"wash\""),("id=\"panel\"","id=\"panel\" clip-path=\"url(#window)\""),
    ("translate(5,5)","matrix(1 0 0.5 1 0 0)"),("offset=\"50%\"","offset=\"150%\""),
    ("offset=\"1\"","offset=\"0.1\""),("stop-opacity:80%","stop-opacity:-5%"),
    ("fx=\"40%\"","fx=\"0\""),("r=\"35\"","r=\"0\""),
    ("<stop offset=\"50%\"","<stop onload=\"bad()\" offset=\"50%\""),
    ("<g id=\"plate\"","<g onclick=\"bad()\" id=\"plate\""),
    ("</svg>","<script>bad()</script></svg>"),("<svg ","<!DOCTYPE svg><svg "),
    ("</linearGradient>",String(repeating:"<stop offset=\"1\"/>",count:32)+"</linearGradient>"),
    ("</clipPath>",String(repeating:"<rect width=\"5\" height=\"5\"/>",count:16)+"</clipPath>")]
let badURL = out.appendingPathComponent("refused.svg")
for (from,to) in malformed {
    let candidate = decorated.replacingOccurrences(of:from,with:to)
    try write(candidate,"refused.svg")
    let rejected = try? StudioMedia.selectedSVG(choice,file:badURL,project:target,at:0.25)
    check(candidate != decorated && rejected == nil && target == beforeChoice,"selected file atomic refusal: \(to.prefix(48))")
}
try FileManager.default.removeItem(at:badURL)
check((try? StudioMedia.selectedSVG(choice,file:URL(string:"https://example.invalid/a.svg")!,project:target,at:0.25)) == nil,"no remote URL")
check((try? StudioMedia.selectedSVG(choice,file:out.appendingPathComponent("source-motion.svg"),project:target,at:0.25)) == nil,"no animation in static route")
check((try? StudioMedia.selectedSVG(.init(.svg),file:rawChoice,project:target,at:0.25)) == nil,"no static document in dynamic route")
print("PASS svgArt selected: \(checks-selectedChecks) checks; typed chat intent, local snapshot, linear + radial gradient, editable clip, \(malformed.count) malformed files, two mode substitutions, project reopen and repaint.")

// Strict artwork regression. This is synthetic test geometry, not a sample of
// model-generated art. The private full-size original may be supplied separately.
let richStart=checks
let rich = ##"""
<svg viewBox="0 0 320 180" stroke-linecap="round" stroke-linejoin="round">
 <defs><linearGradient id="ink" x2="1" y2="1"><stop offset="0" stop-color="#142853"/><stop offset="1" stop-color="#ffba64"/></linearGradient></defs>
 <g id="actor" transform="translate(200 40) rotate(17)"><g id="eye" transform="scale(-1 1.3)">
  <ellipse id="iris" cx="5" cy="4" rx="10" ry="7" fill="url(#ink)"/>
  <path id="seams" d="M0 0H13 M0 10H8" fill="none" stroke="#012345" stroke-dasharray="3 2"/>
 </g></g>
</svg>
"""##
func strictResult(_ source:String)->(SVGScene.Summary,Project) {
    var p=base; let r=SVGScene.load(source,into:&p,options:staticOptions); return (r,p)
}
let (rs,rp)=strictResult(rich)
check(rs.gradients==1 && rs.layers==5 && rp.layers.allSatisfy{$0.art?.shapes.allSatisfy{!$0.commands.isEmpty} ?? true},"live group/gradient hierarchy")
let e=rp.layers.first{$0.name=="eye"}!, irisLayer=rp.layers.first{$0.name=="iris"}!
check(irisLayer.parentID==e.id && e.anim.scaleY.value(at:0) < 0 && irisLayer.art?.shapes[0].gradient?.stops?.count==2,"mirrored editable coordinate frame")
let seam=rp.layers.first{$0.name=="seams"}!.art!.shapes[0]
let points:[Vec2]=[Vec2(0,0),Vec2(3,0),Vec2(5,0),Vec2(8,0),Vec2(10,0),Vec2(13,0),Vec2(0,10),Vec2(3,10),Vec2(5,10),Vec2(8,10)]
check(seam.commands.count==points.count && zip(seam.commands,points).enumerated().allSatisfy { index,pair in
    switch pair.0 { case .move(let p):return index.isMultiple(of:2) && p.distance(to:pair.1)<1e-8
    case .line(let p):return !index.isMultiple(of:2) && p.distance(to:pair.1)<1e-8
    default:return false }
},"editable dash lengths, off gaps, phase reset at each M")
let reopenedRich=try save(rp,"rich"); try write(rich,"source-rich.svg")
try StandaloneSVG.encode(reopenedRich,time:0).write(to:out.appendingPathComponent("rich.svg"))
for (a,b) in [("3 2","0.00001 2"),("H13 M0","H13Z M0"),("round","square"),("stroke-dasharray=","stroke-dashoffset=\"1\" stroke-dasharray="),
              ("rotate(17)","spin(17)"),("rotate(17)","matrix(1 0 0.5 1 0 0)"),("rotate(17)","rotate(17)trailing"),("rotate(17)","scale(0 0)") ] {
    let (r,p)=strictResult(rich.replacingOccurrences(of:a,with:b));check(r.rootID==nil && p==base,"atomic conservative refusal: \(b)")
}
func circles(_ n:Int)->String { "<svg viewBox=\"0 0 100 100\"><g id=\"marks\">" + String(repeating:"<circle cx=\"40\" cy=\"50\" r=\"4\"/>",count:n)+"</g></svg>" }
check(strictResult(circles(550)).0.layers==552,"fine detail exceeds former 512 primitive cap")
check(strictResult(circles(2049)).0.rootID==nil,"static paint budget")
let excessNodes="<svg viewBox=\"0 0 10 10\"><rect width=\"1\" height=\"1\"/>"+String(repeating:"<g/>",count:4095)+"</svg>"
check(strictResult(excessNodes).0.rootID==nil,"total static XML budget")
let pathLimit="<svg viewBox=\"0 0 10 10\"><path d=\"M0 0"+String(repeating:" L1 1",count:8192)+"\"/></svg>"
check(strictResult(pathLimit).0.rootID==nil,"per-path geometric budget")
print("PASS detailed artwork: \(checks-richStart) checks; editable parent transforms, phase-reset round dashes, save/reopen and finite budgets.")
let penDrawing=##"""
<svg viewBox="0 0 320 180" stroke-linecap="round" stroke-linejoin="round"><defs>
<linearGradient id="gold" x1="0" y1="0" x2=".9" y2=".65"><stop offset="0" stop-color="#defcff"/><stop offset=".4" stop-color="#855034"/><stop offset="1" stop-color="#ffd64f"/></linearGradient>
</defs><g transform="translate(2 0)"><path id="ribbon" d="M35 34 Q220 14 200 98 M189 126 Q155 168 81 121" fill="none" stroke="url(#gold)" stroke-width="7"/></g></svg>
"""##
let penResult=strictResult(penDrawing)
check(penResult.0.gradients==1,"editable gradient pen recognized")
let mattePen=penResult.1.layers.first{$0.tags.contains("stroke-matte")}!, planePen=penResult.1.layers.first{$0.tags.contains("stroke-paint")}!
check(!mattePen.visible && mattePen.art!.pointTopology==["MQMQ"] && mattePen.art!.shapes[0].strokeWidth==7 &&
      planePen.maskLayerID==mattePen.id && planePen.art!.shapes[0].gradient!.stops?.count==3,"original curve and stroke width mask independently editable")
let restoredPen=try save(penResult.1,"pen")
try write(penDrawing,"source-pen.svg")
try StandaloneSVG.encode(restoredPen,time:0).write(to:out.appendingPathComponent("pen.svg"))
for (a,b) in [("fill=\"none\"","fill=\"#808080\""),("stroke-linecap=\"round\"","stroke-linecap=\"square\""),
              ("stroke-width=\"7\"","stroke-width=\"7\" stroke-dasharray=\"3 4\""),("81 121","81 121Z")] {
    let bad=strictResult(penDrawing.replacingOccurrences(of:a,with:b));check(bad.0.rootID==nil && bad.1==base,"refuse unimplemented gradient stroke combination")
}
print("PASS native gradient stroke: original multiple quadratic centreline + width, editable gradient and four unsupported combinations.")
