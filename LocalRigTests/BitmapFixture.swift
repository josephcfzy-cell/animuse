import Foundation

/// Unflattened PNG plate (three colored discs at x=104,160,216, y=90),
/// two opposite, already animated bones and a user-added pin.
enum BitmapRigFixture {
    static let prompt = "第0.5秒多骨保姿绑定 织物 到 肩,肘；新建针骨 袖扣 源 织物 位置160,90 半径56；针骨半径 袖扣 源 织物 42；第0.5秒移动针骨 袖扣 到160,90；第1秒移动针骨 袖扣 到160,112"
    static let wire = #"""
    {"actions":[
      {"preset":"rig_bind_offset","target":"织物","shape":"smooth","switchTo":"肩,肘","start":0.5},
      {"preset":"local_pin","target":"袖扣","switchTo":"织物","x":160,"y":90,"size":56},
      {"preset":"local_pin_radius","target":"袖扣","switchTo":"织物","size":42},
      {"preset":"local_pin_move","target":"袖扣","start":0.5,"x":160,"y":90},
      {"preset":"local_pin_move","target":"袖扣","start":1,"x":160,"y":112}
    ]}
    """#
    static let png = "iVBORw0KGgoAAAANSUhEUgAAAOAAAABwCAYAAAAHS3yiAAAA2UlEQVR42u3aQQ2AMAxA0YkCY1wQgQoMoAsXxUCX7MClzXtJBSzpP3VjAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAZceyRTZf3bc8d2XR533m9kY3NLhpelxBn4XUJcRaeEAUoQAHyR3xVI1yNr2qEq/GJUIACFCACFCACFKAAEaAAEaAABShCZwhnCAQoQAEK0Ve0XiHabAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADq+ABUzufuKEFASwAAAABJRU5ErkJggg=="
    static func make() -> Project {
        var p = Project(name:"袖口 · 三点校准")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 1.5; p.fps = 12; p.transparentBackground = true
        let asset = Asset(name:"织物",pngBase64:png)
        p.assets = [asset]
        var image = Layer(name:"织物",kind:.image,bounds:Rect(center:Vec2(160,90),size:Vec2(224,112)))
        image.assetID = asset.id; image.pivot = image.bounds.center
        p.layers = [image]
        for (name,x,delta) in [("肩",104.0,24.0),("肘",216.0,-24.0)] {
            var b = Bone(name:name,head:Vec2(x,34),length:112,restAngle:90)
            b.anim.y.keys = [Keyframe(time:0,value:8,easing:.linear),Keyframe(time:1,value:8+delta)]
            p.bones.append(b)
        }
        return p
    }
    static func makeEdit(_ source:Project) throws -> Project {
        var p=source
        let layer = source.layers[0].id
        try RigidBindEdit.apply(.smooth(layer:layer,bones:p.bones.map(\.id),time:0.5),in:&p)
        let id = try LocalRigTools.apply(.pin(layer:layer,name:"袖扣",center:Vec2(160,90),radius:56),in:&p)[0]
        try LocalRigTools.apply(.resizePin(layer:layer,id:id,radius:42),in:&p)
        try LocalRigTools.apply(.movePin(id:id,time:0.5,position:Vec2(160,90)),in:&p)
        try LocalRigTools.apply(.movePin(id:id,time:1,position:Vec2(160,112)),in:&p)
        return p
    }
    static func grid(_ p:Project,_ t:Double) throws -> CurverImageGrid {
        try CurverImageGrid(layer:p.layers[0],pose:Pose(project:p,time:t))
    }
    static func same(_ a:Project,_ b:Project) throws -> Bool {
        guard a.assets == b.assets, a.layers[0].smoothBindOffsets == b.layers[0].smoothBindOffsets else { return false }
        for frame in 0..<18 {
            let time = a.frameClock.seconds(frame)
            if try grid(a,time).vertices != grid(b,time).vertices { return false }
        }
        return true
    }
    static func save(_ p:Project,_ stem:String,at out:URL,emit:Bool=true) throws -> Project {
        let url=out.appendingPathComponent(stem+".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:url)
        let reopened = try ProjectPack.load(Data(contentsOf:url)).0
        guard reopened == p else { throw RigidBindEdit.Problem.layer }
        if emit {
            let page = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:12,everySourceFrame:true))
            guard !page.isEmpty else { throw RigidBindEdit.Problem.layer }
            try Data(page.utf8).write(to:out.appendingPathComponent(stem+".html"))
            #if ANIMUSE_CONTROLLER_HOST
            for frame in [0,6,12] {
                let svg = try StandaloneSVG.encode(reopened,time:p.frameClock.seconds(frame))
                try svg.write(to:out.appendingPathComponent("\(stem)-\(frame).svg"))
            }
            #endif
        }
        return reopened
    }

    static func exercise(_ check:(Bool,String)->Void) throws {
        let original = make(), layer=original.layers[0].id, ids = original.bones.map(\.id)
        let edited = try makeEdit(original), pin = edited.bones[2].id
        let bind=try grid(edited,0.5), end=try grid(edited,1)
        check(zip(bind.vertices,bind.source).allSatisfy({$0.0.distance(to:$0.1)<1e-7}),"R06 bind frame preserves every mesh vertex")
        let center=bind.source.firstIndex(of:Vec2(160,90))!
        check(end.vertices[center].distance(to:Vec2(160,112))<1e-6,"R06 weighted base and secondary pin")
        var dense = edited
        for j in 1...15 {
            let pt = Vec2(64+Double(j%5)*40,54+Double(j/5)*24)
            let key = try LocalRigTools.apply(.pin(layer:layer,name:"袖口\(j)",center:pt,radius:32),in:&dense)[0]
            if j == 15 {
                try LocalRigTools.apply(.movePin(id:key,time:1,position:pt+Vec2(0,-20)),in:&dense)
            }
        }
        let restored = try ProjectFile.decode(JSONEncoder().encode(dense))
        let denseGrid = try grid(restored,1)
        check(restored.layers[0].overlayPins.count == 16 && restored.layers[0].skinBaseIDs == ids &&
              zip(denseGrid.vertices,end.vertices).contains { $0.0.distance(to:$0.1) > 1 },
              "16th pin deforms reopened image without changing base skin")
        do {
            try LocalRigTools.apply(.pin(layer:layer,name:"越界",center:Vec2(120,70),radius:40),in:&dense)
            check(false,"17th pin accepted")
        } catch LocalRigTools.Problem.limit { check(dense == restored,"17th pin atomic rejection") }
        var painted=edited
        WeightTools.smooth(project:&painted,layerID:layer,passes:2)
        WeightTools.normalize(project:&painted,layerID:layer)
        _ = WeightTools.mirror(project:&painted,layerID:layer)
        let rows = painted.layers[0].weightOverrides ?? [:]
        check(!rows.isEmpty && rows.values.allSatisfy { $0.keys.allSatisfy(ids.contains) } &&
              painted.layers[0].overlayPins == [pin],"R06 weight tools never pick the pin as an ordinary influence")
        try ProjectFile.validate(painted)
        var removed=edited
        try LocalRigTools.apply(.removePin(layer:layer,id:pin),in:&removed)
        let bare=try grid(removed,1)
        check(bare.vertices[center].distance(to:Vec2(160,90))<1e-6 && removed.layers[0].skinBaseIDs==ids,
              "R06 delete pin keeps ordinary skin")
        try RigidBindEdit.apply(.clear(layer:layer),in:&removed)
        check(removed==original,"R06 release restores original proof plate")
        var mixed=original
        mixed.layers[0].boundBoneIDs=ids
        mixed.layers[0].weightOverrides=[0:[ids[0]:0.76,ids[1]:0.24],7:[ids[0]:0.25,ids[1]:0.75]]
        let before=mixed, weights=mixed.layers[0].weightOverrides
        let a=try LocalRigTools.apply(.pin(layer:layer,name:"A",center:Vec2(160,90),radius:56),in:&mixed)[0]
        let left=try grid(mixed,1), base=try grid(before,1)
        check(left.vertices==base.vertices && mixed.layers[0].weightOverrides==weights,"R06 unmoved overlay preserves painted bitmap")
        let b=try LocalRigTools.apply(.pin(layer:layer,name:"B",center:Vec2(160,90),radius:56),in:&mixed)[0]
        try LocalRigTools.apply(.movePin(id:a,time:1,position:Vec2(180,90)),in:&mixed)
        try LocalRigTools.apply(.movePin(id:b,time:1,position:Vec2(160,70)),in:&mixed)
        let overlay=try grid(mixed,1)
        check(overlay.vertices[center].distance(to:base.vertices[center]+Vec2(10,-10))<1e-6 &&
              mixed.layers[0].weightOverrides==weights,"R06 overlapping pins normalized separately from paint")
        try LocalRigTools.apply(.removePin(layer:layer,id:a),in:&mixed)
        try LocalRigTools.apply(.removePin(layer:layer,id:b),in:&mixed)
        check(mixed==before,"R06 mixed removal restores original weight table and every key")
        var single=original
        try RigidBindEdit.apply(.capture(layer:layer,bone:ids[0],time:0.5),in:&single)
        let pinOnly=try LocalRigTools.apply(.pin(layer:layer,name:"A",center:Vec2(160,90),radius:56),in:&single)[0]
        let rigid=try grid(single,1)
        check(rigid.vertices[center].distance(to:Vec2(160,102))<1e-6,"R06 rigid bitmap offset applied once")
        try RigidBindEdit.apply(.clear(layer:layer),in:&single)
        check(single.layers[0].overlayPins==[pinOnly] && single.layers[0].skinBaseIDs.isEmpty,"R06 keep pins while releasing offset")
        var part=edited; part.removeBone(ids[0])
        try ProjectFile.validate(part)
        check(part.layers[0].rigidBindOffset==edited.layers[0].smoothBindOffsets?.last &&
              part.layers[0].skinBaseIDs==[ids[1]] && part.layers[0].overlayPins==[pin],"R06 deleting ordinary influence remaps its inverse")
        var vector=original
        let art=VectorArt(shapes:[VectorShape(fillHex:"#FF7235",commands:Shapes.circle(center:Vec2(160,90),r:30))])
        vector.layers=[Layer(name:"袖标",kind:.vector,art:art,bounds:art.bounds)]
        let vid=vector.layers[0].id
        try RigidBindEdit.apply(.smooth(layer:vid,bones:ids,time:0.5),in:&vector)
        let v=try LocalRigTools.apply(.pin(layer:vid,name:"V",center:Vec2(160,60),radius:48),in:&vector)[0]
        try LocalRigTools.apply(.movePin(id:v,time:1,position:Vec2(175,60)),in:&vector)
        let roundtrip=try ProjectFile.decode(JSONEncoder().encode(vector))
        let posed=VectorPointPose(layer:roundtrip.layers[0],pose:Pose(project:roundtrip,time:1))
        check(roundtrip==vector && posed?.posed != nil && posed?.posed != art,"R06 vector mixed smooth skin + pins survive reopen")
        for n in 0..<8 {
            var p=original
            if n==0 {p.assets=[]}
            if n==1 {p.bones[0].anim.scaleX.setKey(time:0,value:0)}
            if n==2 {p.layers[0].tags.append("animuse:linked:fixture")}
            if n==5 {p.layers[0].boundBoneIDs=ids}
            if n==7 {p.layers[0].sourceSample=0}
            if n==6 {p=edited; p.bones.append(Bone(name:"under pin",parentID:pin))}
            let old=p
            do {
                if n==4 { try LocalRigTools.apply(.pin(layer:layer,name:"Tiny",center:Vec2(160,90),radius:8),in:&p) }
                else if n==6 { try LocalRigTools.apply(.removePin(layer:layer,id:pin),in:&p) }
                else { try RigidBindEdit.apply(.smooth(layer:layer,bones:n==3 ? [ids[0],ids[0]]:ids,time:0.5),in:&p) }
                check(false,"R06 invalid edit \(n)")
            } catch {check(p==old,"R06 atomic refusal \(n)")}
        }
        for n in 0..<3 {
            var p=edited
            if n==0 {p.layers[0].smoothBindOffsets=[.identity]}
            if n==1 {p.layers[0].pinOverlayCount=2}
            if n==2 {p.layers[0].smoothBindOffsets=[.identity,.scale(0,1)]}
            do {try ProjectFile.validate(p);check(false,"R06 invalid palette \(n)")}
            catch {check(true,"R06 rejected corrupt bind \(n)")}
        }
    }
}
