import Foundation

/// An editable drawing master made from bounded, model-authored semantic blocks.
/// This sidecar is deliberately separate from Project: compiling it never changes an
/// imported rig, existing point indices, user keys, style library or authorizations.
struct NativeArtMaster: Codable, Hashable {
    enum Issue: String, LocalizedError {
        case canvas = "原画母版的尺寸、名称或版本不受支持。"
        case scope = "原画部件 ID 与本次任务不符，或新增、替换状态已变化。"
        case budget = "原画数据超过单部件或整稿预算，请拆分笔迹。"
        case paint = "原画笔迹、颜色、开放线或遮罩不符合原生绘画协议。"
        case empty = "这个部件没有可绘制的笔迹。"
        var errorDescription: String? { rawValue }
    }

    /// Only the host allocates persistent UUIDs. An API model can name its assigned
    /// semantic part, but cannot provide an existing project/layer/asset identifier.
    private struct Slot: Codable, Hashable {
        let layer: UUID
        let mask: UUID
        var block: Block
    }
    private let version: Int
    private(set) var seams:[NativeArtSeam]?
    let name: String
    let width: Int
    let height: Int
    private var slots: [Slot]
    var partIDs: [String] { slots.map { $0.block.id } }
    func block(for id:String) -> Block? { slots.first { $0.block.id == id }?.block }
    static let maximumBlockBytes = 196_608
    static let maximumArchiveBytes = 4_194_304

    struct Block: Codable, Hashable {
        let id: String
        let name: String
        let marks: [Mark]
        /// A local, closed vector silhouette; not a URI or a cross-block pointer.
        let clip: String?
        /// Optional pivot in the same canvas coordinates; an omitted pivot selects the artwork center.
        let pivot: [Double]?
        var anchors:[String:[Int]]? = nil
    }
    struct Mark: Codable, Hashable {
        let path: String?
        let fill: String?
        let stroke: String?
        let width: Double?
        let opacity: Double?
        let gradient: Ramp?
        let brush: String?
        let points: [[Double]]?
        let pressure: [Double]?
        /// One row per original path command. Intermediate values do not become geometry points.
        var pathPressure: [[Double]]? = nil
        let spacing: Double?
        let angle: Double?
        let seed: Int?
    }
    struct Ramp: Codable, Hashable {
        let kind: String
        let from: [Double]
        let to: [Double]
        let radius: Double?
        let stops: [Stop]
    }
    struct Stop: Codable, Hashable { let at:Double; let color:String }

    static let blockInstructions = """
    Return ONE native art block as JSON only, in the host-assigned canvas, with this EXACT id. Write no files, scripts, URLs, SVG markup, layer UUIDs or animation. Canvas origin top-left, positive y down. Painter order back-to-front within marks; previously accepted blocks stay untouched. A replace returns the ENTIRE specified block. Stable ids use lower-case ASCII letters, digits and hyphen, start with a letter, max 40 characters. "name" is a short human-readable layer name. Optional "pivot":[x,y] anchors this part; optional "clip" is a closed path used as its own editable local alpha mask.
    Example structure (invent artwork, do not copy): {"id":"collar","name":"衣领","marks":[{"path":"M 40 40 Q 70 46 104 36 L 88 74 L 56 76 Z","fill":"#803F34","gradient":{"kind":"linear","from":[0,0],"to":[1,1],"stops":[{"at":0,"color":"#B66142"},{"at":1,"color":"#551F29"}]}},{"path":"M 46 44 Q 70 53 99 38","stroke":"#37242A","width":2.4},{"brush":"freehand","points":[[52,59],[59,60],[68,55]],"pressure":[0.14,0.8,0.11],"width":3,"stroke":"#362028"}]}
    If the host assigns registered seams to this part, echo exactly "anchors":{"seam-id":[x,y]} and draw real paint over each specified disk. Do not supply other anchors. Names and transparent guide marks alone cannot certify contact.
    A path mark uses decimal absolute M/L/Q/C/Z commands, with all coordinates separated by whitespace or commas. Repeat the command letter for each segment. No exponent, implicit repeats, arcs or relative commands. Closed fills (including disjoint closed rings) use "fill":"#RRGGBB" or a gradient. Open curves require "stroke":"#RRGGBB","width": number in 0.05…256, no fill. Optional opacity (0…1 excluding 0). Gradient kind linear or radial; from/to are normalized bbox points 0…1 (linear start/end or radial center/focus), 2–16 ordered color stops at 0…1. Only each gradient stop accepts #RRGGBB or #RRGGBBAA (00 transparent, FF opaque); use a same-hue fade for fog or reflected light. Solid fill/stroke remain #RRGGBB, radial also needs radius 0.001…4 enclosing focus. First and last offsets must be 0 and 1.
    For editable tapered ink use pathPressure on an open stroke-only M/L/Q/C path. One row per original command: M has [startForce]; every L/Q/C has 1–9 forces at evenly spaced Bézier parameters up to and including its endpoint (start is inherited). Forces are 0…1; width = pen width times force. Example: {"path":"M 40 80 C 80 54 112 54 151 82","stroke":"#222436","width":12,"pathPressure":[[0],[0.65,1,0.5,0]]}. Zero is a real pointed tip, not a minimum nib. A fresh M resets the hand. This doesn't flatten curves or insert anchors. Don't combine pathPressure with brush pressure, fill, gradients or Z.
    For brush marks use brush=freehand,bristle,chisel,blob or chalk; stroke RGB, width 1…256, points=2…64 canvas points, optional matching pressure 0…1, seed 0…1000000, angle -360…360, spacing 0.25…4. Use freehand pressure for editable line weight, bristle for dry ink, chalk for grain (short strokes), chisel for angular ink planes. Brush or path, never both. Clip and pivot use canvas coordinates. Aim for carefully placed, varied lines, grouped tonal planes, and clean silhouettes, not decorative filler. At most 128 marks per block; choose meaningful detail over volume. Never assume a national genre means only one drawing style.
    """ + "\n" + NativeSurfaceTexture.instructions

    private enum CodingKeys: String,CodingKey { case version,name,width,height,slots,seams }
    init(name: String, width: Int, height: Int,seams:[NativeArtSeam]?=nil) throws {
        guard Self.safeName(name), (64...4096).contains(width), (64...4096).contains(height) else { throw Issue.canvas }
        try NativeArtSeam.check(seams ?? [],width:width,height:height)
        self.seams=(seams?.isEmpty==false) ? seams:nil
        self.name=name; self.width=width; self.height=height; version=self.seams==nil ? 1:2; slots=[]
    }
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        let v=try c.decode(Int.self,forKey:.version), declared=try c.decodeIfPresent([NativeArtSeam].self,forKey:.seams)
        guard (v==1 && declared==nil) || (v==2 && declared?.isEmpty==false) else {throw Issue.canvas}
        try self.init(name:c.decode(String.self,forKey:.name),width:c.decode(Int.self,forKey:.width),height:c.decode(Int.self,forKey:.height),seams:declared)
        slots=try c.decode([Slot].self,forKey:.slots)
        _=try project()
    }
    static func decodeBlock(_ data:Data) throws -> Block {
        guard !data.isEmpty, data.count <= maximumBlockBytes else { throw Issue.budget }
        return try JSONDecoder().decode(Block.self,from:data)
    }
    static func reopen(_ data:Data) throws -> Self {
        guard !data.isEmpty, data.count <= maximumArchiveBytes else { throw Issue.budget }
        return try JSONDecoder().decode(Self.self,from:data)
    }
    func archive() throws -> Data {
        let data=try JSONEncoder().encode(self)
        guard data.count <= Self.maximumArchiveBytes else { throw Issue.budget }
        return data
    }

    /// An additive patch is bound to one immutable snapshot. It has no field for
    /// selecting a sibling, replacing a mark, changing the pivot/mask or removing data.
    enum Pass:String,Codable { case lineColor, material, touchUp
        var label:String { switch self { case .lineColor:return "线稿与色面";case .material:return "材质细节";case .touchUp:return "局部补笔" } }
        var allowance:Int { switch self { case .lineColor:return 40;case .material:return 32;case .touchUp:return 24 } }
    }
    struct MarkPatch:Codable {
        let id:String, pass:Pass, baseCount:Int, marks:[Mark]
        init(from decoder:Decoder) throws {
            let c=try decoder.artKeys("id pass baseCount marks")
            id=try c.required("id");pass=try c.required("pass");baseCount=try c.required("baseCount");marks=try c.required("marks")
        }
    }
    private func existingLayer(_ id:String) throws -> Layer {
        guard let result=try project().layers.first(where:{$0.tags.contains("art-part:"+id)}) else { throw Issue.scope }
        return result
    }
    mutating func append(_ patch:MarkPatch,to expected:Block,pass:Pass) throws {
        guard patch.id==expected.id,patch.pass==pass,block(for:expected.id)==expected,
              patch.baseCount==expected.marks.count else { throw Issue.scope }
        guard !patch.marks.isEmpty,patch.marks.count<=pass.allowance,
              expected.marks.count+patch.marks.count<=128 else { throw Issue.budget }
        let base=try existingLayer(expected.id)
        let original=base.bounds
        let pad=min(64,max(8,max(original.width,original.height)*0.12))
        let scope=original.insetBy(-pad,-pad)
        // Check the actual native geometry including width and brush footprint.
        // Detail passes cannot substitute an opaque silhouette-sized wash for the
        // approved base; these are conservative geometric limits, not an art score.
        var seen=Set(expected.marks)
        for m in patch.marks {
            guard seen.insert(m).inserted else { throw Issue.paint }
            let native=try paint(m);let b=VectorArt(shapes:native).bounds
            guard b.minX>=scope.minX,b.maxX<=scope.maxX,b.minY>=scope.minY,b.maxY<=scope.maxY else { throw Issue.scope }
            let area=max(1,original.width*original.height)
            let limit=pass == .lineColor ? 0.90 : 0.54
            // A true alpha ramp is not a flat opaque wash. Use a trapezoidal
            // stop-weighted alpha, not just the fallback colour at stop zero.
            var alpha=1.0
            if let stops=m.gradient?.stops {
                alpha=zip(stops,stops.dropFirst()).reduce(0.0) { a,p in
                    a+(p.1.at-p.0.at)*(HexColor.parse(p.0.color).a+HexColor.parse(p.1.color).a)/2
                }
            }
            if (m.fill != nil || m.gradient != nil),(m.opacity ?? 1)*alpha>0.89,b.width*b.height>area*limit { throw Issue.scope }
        }
        // Pin the implicit centre BEFORE adding any geometry. Otherwise an extension
        // of the bounds could silently move the pivot of the previously approved layer.
        let next=Block(id:expected.id,name:expected.name,marks:expected.marks+patch.marks,
                       clip:expected.clip,pivot:expected.pivot ?? [base.pivot.x,base.pivot.y],anchors:expected.anchors)
        try apply(next,expectedID:expected.id,replacing:true)
    }
    /// Build and validate the entire candidate before replacing the value. No
    /// partial commit of an earlier mark or mutation of unrelated accepted blocks.
    mutating func apply(_ block:Block, expectedID:String, replacing:Bool) throws {
        guard block.id==expectedID, Self.safeID(expectedID), Self.safeName(block.name) else { throw Issue.scope }
        let found=slots.firstIndex { $0.block.id==expectedID }
        guard replacing == (found != nil), replacing || slots.count<64 else { throw Issue.scope }
        var candidate=self
        if let index=found {
            let previous=slots[index].block
            if seams?.contains(where:{$0.behind==expectedID || $0.front==expectedID})==true {
                guard let old=try project().layers.first(where:{$0.id==slots[index].layer}) else {throw Issue.scope}
                let pivot=[old.pivot.x,old.pivot.y]
                guard (block.clip==nil || block.clip==previous.clip),block.pivot == nil || block.pivot == pivot else {
                    throw ArtRegistrationError("返修已登记部件不可改变已核准的轴心或局部遮罩。")
                }
                candidate.slots[index].block=Block(id:block.id,name:block.name,marks:block.marks,clip:previous.clip,pivot:pivot,anchors:block.anchors)
            } else {candidate.slots[index].block=block}
        }
        else { candidate.slots.append(Slot(layer:UUID(),mask:UUID(),block:block)) }
        _=try candidate.project()
        _=try candidate.archive()
        self=candidate
    }

    /// Compile each block to native vector geometry, not an SVG/Image wrapper.
    /// The result is a fresh production-independent editable document. Never
    /// use this snapshot to overwrite a separately edited published project.
    func project() throws -> Project {
        let ids=slots.flatMap { [$0.layer,$0.mask] }
        guard slots.count<=64,Set(ids).count==ids.count,Set(partIDs).count==slots.count else { throw Issue.scope }
        var project=Project(name:name),totalShapes=0,totalCommands=0,totalMarks=0
        project.canvasWidth=Double(width); project.canvasHeight=Double(height)
        project.transparentBackground=true
        var layers=[Layer]()
        for (i,slot) in slots.enumerated() {
            let block=slot.block
            guard Self.safeID(block.id),Self.safeName(block.name),!block.marks.isEmpty else { throw Issue.scope }
            guard block.marks.count<=128 else { throw Issue.budget }
            totalMarks += block.marks.count
            guard totalMarks<=3072 else { throw Issue.budget }
            guard try JSONEncoder().encode(block).count<=Self.maximumBlockBytes else { throw Issue.budget }
            var shapes=[VectorShape](),commands=0
            for mark in block.marks {
                let addition=try paint(mark)
                commands += addition.reduce(0) { $0+$1.commands.count }
                guard shapes.count+addition.count<=2048,commands<=32768,
                      totalShapes+shapes.count+addition.count<=8192,totalCommands+commands<=131072 else { throw Issue.budget }
                shapes.append(contentsOf:addition)
            }
            let art=VectorArt(shapes:shapes)
            guard !art.isEmpty else { throw Issue.empty }
            if art.hasInk { try art.validateInk() }
            totalShapes += shapes.count; totalCommands += commands
            let pivot:Vec2
            if let p=block.pivot { pivot=try point(p) } else { pivot=art.bounds.center }
            var layer=Layer(id:slot.layer,name:block.name,kind:.vector,order:i*2+1,
                            art:art,pivot:pivot,bounds:art.bounds,tags:["art-master","art-part:"+block.id])
            if let clip=block.clip {
                let mask=VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:try path(clip,closed:true))])
                totalShapes += 1; totalCommands += mask.shapes[0].commands.count
                guard totalShapes<=8192,totalCommands<=131072 else { throw Issue.budget }
                layers.append(Layer(id:slot.mask,name:block.name+" · 遮罩",kind:.vector,order:i*2,visible:false,
                                    art:mask,pivot:pivot,bounds:mask.bounds,bindingMode:.rigid,tags:["art-mask"]))
                layer.maskLayerID=slot.mask
            }
            layers.append(layer)
        }
        project.layers=layers
        try ProjectFile.validate(project)
        try NativeArtRegistration.verify(seams ?? [],project:project,ids:partIDs,anchors:slots.map{$0.block.anchors})
        return project
    }

    private static func safeName(_ s:String) -> Bool {
        !s.isEmpty && s.utf8.count<=240 && s.count<=64 && s==s.trimmingCharacters(in:.whitespacesAndNewlines) &&
        s.rangeOfCharacter(from:.controlCharacters) == nil
    }
    private static func safeID(_ s:String) -> Bool {
        let bytes=s.utf8
        guard (1...40).contains(bytes.count),let first=bytes.first,(97...122).contains(first) else { return false }
        return bytes.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0==45 }
    }
    private func point(_ pair:[Double]) throws -> Vec2 {
        guard pair.count==2 else { throw Issue.paint }
        let p=Vec2(pair[0],pair[1])
        guard (-Double(width)*0.25...Double(width)*1.25).contains(p.x),
              (-Double(height)*0.25...Double(height)*1.25).contains(p.y) else { throw Issue.paint }
        return p
    }
    private func path(_ d:String,closed:Bool) throws -> [PathCommand] {
        guard !d.isEmpty,d.utf8.count<=16384 else { throw Issue.budget }
        // A small explicit grammar. Unlike a forgiving SVG importer it cannot
        // skip an unrecognized command or silently change a layer's topology.
        var normalized=""
        for c in d.utf8 {
            switch c {
            case 77,76,81,67,90: normalized += " "; normalized.append(Character(UnicodeScalar(c))); normalized += " "
            case 32,44,9,10,13: normalized += " "
            case 45,46,48...57: normalized.append(Character(UnicodeScalar(c)))
            default: throw Issue.paint
            }
        }
        let t=normalized.split(separator:" ")
        var result=[PathCommand](),i=0,vertices=0,active=false
        func nextPoint() throws -> Vec2 {
            guard i+1<t.count,t[i].utf8.count<=20,t[i+1].utf8.count<=20,
                  let x=Double(t[i]),let y=Double(t[i+1]) else { throw Issue.paint }
            i+=2; return try point([x,y])
        }
        while i<t.count {
            let op=t[i];i+=1
            guard result.count<256 else { throw Issue.budget }
            switch op {
            case "M":
                guard !active || (!closed && vertices>=2) else { throw Issue.paint }
                result.append(.move(try nextPoint())); active=true; vertices=1
            case "L":
                guard active else { throw Issue.paint };result.append(.line(try nextPoint()));vertices+=1
            case "Q":
                guard active else { throw Issue.paint }
                let c=try nextPoint(),p=try nextPoint();result.append(.quad(control:c,to:p));vertices+=1
            case "C":
                guard active else { throw Issue.paint }
                let a=try nextPoint(),b=try nextPoint(),p=try nextPoint();result.append(.cubic(c1:a,c2:b,to:p));vertices+=1
            case "Z":
                guard active,vertices>=2 else { throw Issue.paint }
                result.append(.close);active=false;vertices=0
            default: throw Issue.paint
            }
        }
        guard !result.isEmpty, !active || (!closed && vertices>=2) else { throw Issue.paint }
        return result
    }
    private func paint(_ m:Mark) throws -> [VectorShape] {
        let opacity=m.opacity ?? 1
        guard opacity>0,opacity<=1 else { throw Issue.paint }
        if m.path == nil, m.pathPressure != nil { throw Issue.paint }
        if let d=m.path {
            guard m.brush==nil,m.points==nil,m.pressure==nil,m.spacing==nil,m.angle==nil,m.seed==nil,
                  m.fill != nil || m.stroke != nil || m.gradient != nil,
                  m.fill.map(VectorBrush.colorIsValid) != false, m.stroke.map(VectorBrush.colorIsValid) != false,
                  (m.stroke==nil) == (m.width==nil),m.width.map({ (0.05...256).contains($0) }) != false else { throw Issue.paint }
            var g:Gradient?
            if let ramp=m.gradient {
                let radial=ramp.kind=="radial"
                guard radial || ramp.kind=="linear",radial == (ramp.radius != nil),
                      ramp.from.count==2,ramp.to.count==2,(2...16).contains(ramp.stops.count),
                      ramp.stops.first?.at==0,ramp.stops.last?.at==1,
                      ramp.stops.allSatisfy({let c=$0.color; return (c.utf8.count==7 || c.utf8.count==9) && c.first=="#" && c.dropFirst().allSatisfy{$0.isASCII && $0.isHexDigit}}) else { throw Issue.paint }
                let grad=Gradient(stops:ramp.stops.map { .init(offset:$0.at,hex:$0.color) },
                                  start:Vec2(ramp.from[0],ramp.from[1]),end:Vec2(ramp.to[0],ramp.to[1]),
                                  radial:radial,radius:ramp.radius)
                try PaintStyle.check(grad);g=grad
            }
            let commands=try path(d,closed:m.fill != nil || g != nil)
            var shape=VectorShape(fillHex:m.fill ?? g?.fromHex ?? "#00000000",strokeHex:m.stroke,
                                  strokeWidth:m.width ?? 0,commands:commands,opacity:opacity,gradient:g)
            if let rows=m.pathPressure {
                guard m.fill==nil,g==nil,let pen=m.stroke,let w=m.width,rows.count==commands.count else { throw Issue.paint }
                var ink=InkProfile(),samples=0,visible=false,open=false
                for (i,row) in rows.enumerated() {
                    guard (1...9).contains(row.count),row.allSatisfy({(0...1).contains($0)}),let end=row.last else { throw Issue.paint }
                    if case .move=commands[i] {
                        guard (!open || visible),row.count==1 else { throw Issue.paint }; open=true;visible=false
                    } else if case .close=commands[i] { throw Issue.paint }
                    visible = visible || row.contains(where:{$0>0})
                    samples += row.count;guard samples<=1024 else { throw Issue.budget }
                    let inner=row.count>1 ? row.dropLast().map{$0*w} : nil
                    ink.stops.append(InkStop(command:i,width:end*w,hex:pen,time:nil,segmentWidths:inner))
                }
                guard visible else { throw Issue.paint }
                shape.ink=ink
            }
            return [shape]
        }
        if let raw=m.brush,let texture=NativeSurfaceTexture.Tip(rawValue:raw) {
            guard let points=m.points,(3...12).contains(points.count),let w=m.width,let color=m.stroke,
                  m.fill==nil,m.gradient==nil,m.pressure==nil else { throw Issue.paint }
            return try NativeSurfaceTexture.geometry(texture,polygon:points.map{try point($0)},width:w,
                       spacing:m.spacing ?? 1,angle:m.angle ?? 0,color:color,seed:m.seed ?? 1,opacity:opacity)
        }
        guard let raw=m.brush,let tip=VectorBrush.Tip(rawValue:raw),
              [.freehand,.bristle,.chisel,.blob,.chalk].contains(tip),
              let points=m.points,(2...64).contains(points.count),m.fill==nil,m.gradient==nil,
              let w=m.width,let color=m.stroke,VectorBrush.colorIsValid(color),
              m.pressure.map({ $0.count==points.count }) != false else { throw Issue.paint }
        let native=try VectorBrush.footprint(tip:tip,points:points.map { try point($0) },
                                              pressure:m.pressure ?? [],width:w,color:color,
                                              spacing:m.spacing ?? 1,angle:m.angle ?? 0,seed:m.seed ?? 1)
        return native.shapes.map { shape in var s=shape; s.opacity *= opacity; return s }
    }
}


// Synthesized Decodable ignores unknown keys. The most dangerous result here
// would not be code execution (there is none) but telling an artist that an
// unsupported filter, linked image or request to erase another part succeeded.
// Reject fields outside the declared wire grammar at the decoder used by the
// actual model caller, not just in a standalone import helper.
private struct MasterKey: CodingKey {
    let stringValue:String
    var intValue:Int? { nil }
    init(stringValue:String) { self.stringValue=stringValue }
    init?(intValue:Int) { return nil }
}
private extension Decoder {
    func artKeys(_ names:String) throws -> KeyedDecodingContainer<MasterKey> {
        let c=try container(keyedBy:MasterKey.self)
        let allowed=Set(names.split(separator:" ").map(String.init))
        guard c.allKeys.allSatisfy({ allowed.contains($0.stringValue) }) else { throw NativeArtMaster.Issue.paint }
        return c
    }
}
private extension KeyedDecodingContainer where Key == MasterKey {
    func required<T:Decodable>(_ name:String)throws -> T { try decode(T.self,forKey:MasterKey(stringValue:name)) }
    func optional<T:Decodable>(_ name:String)throws -> T? { try decodeIfPresent(T.self,forKey:MasterKey(stringValue:name)) }
}
extension NativeArtMaster.Block {
    init(from decoder: Decoder) throws {
        let c=try decoder.artKeys("id name marks clip pivot anchors")
        id=try c.required("id");name=try c.required("name");marks=try c.required("marks")
        clip=try c.optional("clip");pivot=try c.optional("pivot");anchors=try c.optional("anchors")
    }
}
extension NativeArtMaster.Mark {
    init(from decoder: Decoder) throws {
        let c=try decoder.artKeys("path fill stroke width opacity gradient brush points pressure pathPressure spacing angle seed")
        path=try c.optional("path");fill=try c.optional("fill");stroke=try c.optional("stroke")
        width=try c.optional("width");opacity=try c.optional("opacity");gradient=try c.optional("gradient")
        brush=try c.optional("brush");points=try c.optional("points");pressure=try c.optional("pressure")
        pathPressure=try c.optional("pathPressure")
        spacing=try c.optional("spacing");angle=try c.optional("angle");seed=try c.optional("seed")
    }
}
extension NativeArtMaster.Ramp {
    init(from decoder: Decoder) throws {
        let c=try decoder.artKeys("kind from to radius stops")
        kind=try c.required("kind");from=try c.required("from");to=try c.required("to")
        radius=try c.optional("radius");stops=try c.required("stops")
    }
}
extension NativeArtMaster.Stop {
    init(from decoder: Decoder) throws {
        let c=try decoder.artKeys("at color")
        at=try c.required("at");color=try c.required("color")
    }
}
