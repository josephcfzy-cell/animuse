import Foundation

@main struct LiveMaterialProbe {
    struct Fail: Error { let why:String;init(_ s:String){why=s} }
    static func main() throws {
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);var checks=0
        func check(_ ok:Bool,_ what:String)throws {guard ok else {throw Fail(what)};checks+=1}
        let id="native-surface-sleeve",link=[id:"sleeve"]
        let contour="M20 20L195 20L195 142L135 142L115 102L81 142L20 142Z"
        let surface="<path id='sleeve' d='"+contour+"' fill='#264D65'/>"
        let clip="<clipPath id='"+id+"'><path d='"+contour+"'/></clipPath>"
        let wrapper="<g clip-path='url(#"+id+")'><g id='local-ink'><rect id='light' x='0' y='45' width='255' height='65' fill='#FADC63'/><circle id='grain' cx='87' cy='72' r='9' fill='#FA7851'/></g></g>"
        let bar="<rect id='strap' x='135' y='5' width='15' height='187' fill='#0C1B2C'/>"
        let src="<svg xmlns='http://www.w3.org/2000/svg' width='360' height='230' viewBox='0 0 360 230'><defs>"+clip+"</defs><g id='cloth'>"+surface+wrapper+bar+"</g></svg>"
        func read(_ x:String,_ links:[String:String])throws->Project {
            var p=Project(name:"Live material");p.canvasWidth=360;p.canvasHeight=230;p.transparentBackground=true
            var opt=SVGScene.Options();opt.size=360;opt.center=Vec2(180,115);opt.makeRig=false;opt.strictArtwork=true;opt.liveMaterialTargets=links
            guard SVGScene.load(x,into:&p,options:opt).rootID != nil else {throw Fail("invalid SVG")}
            try ProjectFile.validate(p);return p
        }
        func emit(_ p:Project,_ time:Double,_ name:String)throws {
            let file=out.appendingPathComponent(name+".animuse");try JSONEncoder().encode(p).write(to:file)
            let disk=try ProjectFile.decode(Data(contentsOf:file))
            try check(disk==p,"roundtrip")
            try StandaloneSVG.encode(disk,time:time).write(to:out.appendingPathComponent(name+".svg"))
        }
        func rejects(_ name:String,_ run:()throws->Void)throws {do {try run()}catch {checks+=1;return};throw Fail("accepted "+name)}
        var p=try read(src,link)
        let owner=p.layers.firstIndex{$0.name=="sleeve"}!, sid=p.layers[owner].id
        let light=p.layers.firstIndex{$0.name=="light"}!, mark=p.layers[light].id
        let leaves=p.layers.filter{$0.followsMaterialSurface==true}
        try check(Set(leaves.map(\.name))==["light","grain"] && leaves.allSatisfy{$0.maskLayerID==sid},"live UUID stencil")
        try check(!p.layers.contains{$0.tags.contains("clip")},"unexpected stale hidden snapshot")
        let snapshot=try read(src,[:]);try check(!snapshot.layers.contains{$0.followsMaterialSurface==true} && snapshot.layers.contains{$0.tags.contains("clip")},"generic bare SVG owns snapshot")
        try emit(p,0,"rest");try emit(snapshot,0,"snapshot")
        var main=p.layers[owner].art!;PointEditing.move(.init(shape:0,command:1,role:.anchor),in:&main,to:Vec2(97,20),moveHandles:true)
        var edited=p;edited.layers[owner].art=main;edited.layers[owner].bounds=main.bounds;try emit(edited,0,"edited")
        var keyp=p;let base=p.layers[owner].art!;var keys=VectorPointAnimation(art:base)
        keys.keys=[VectorPointKey(time:0,positions:PointEditing.points(in:base).map(\.position),easing:.linear),VectorPointKey(time:1,positions:PointEditing.points(in:main).map(\.position),easing:.linear)]
        keyp.layers[owner].pointAnimation=keys;try emit(keyp,0,"key0");try emit(keyp,1,"key1")
        var eye=p;eye.layers[owner].visible=false;try emit(eye,0,"eye-off")
        var muted=p;for i in muted.layers.indices where muted.layers[i].followsMaterialSurface==true {muted.layers[i].visible=false};try emit(muted,0,"paint-off")
        let curve=Track(keys:[Keyframe(time:0,value:0),Keyframe(time:1,value:51)])
        var rig=p;var bone=Bone(name:"Material test bone",parentID:nil,head:Vec2(20,20),length:62,restAngle:0)
        bone.anim.x=curve;rig.bones=[bone];rig.layers[owner].boundBoneIDs=[bone.id];rig.layers[owner].bindingMode = .rigid
        try emit(rig,0,"bone0");try emit(rig,1,"bone1")
        var nonrigid=rig;nonrigid.layers[owner].bindingMode = .smooth
        try rejects("unsupported skinning mode"){try ProjectFile.validate(nonrigid)}
        try check(!Pose(project:nonrigid,time:1).isVisible(nonrigid.layers[light]),"unsupported skinning leaked paint")
        p.layers[owner].anim.x=curve;try emit(p,1,"translated")
        let motion=Pose(project:p,time:1);try check(abs((motion.layerTransform[mark] ?? .identity).tx-51)<0.001,"rigid paint didn't follow moving owner")
        let parent=p.layers.firstIndex{$0.name=="cloth"}!;p.layers[parent].anim.x=Track(keys:[Keyframe(time:0,value:18)])
        try emit(p,1,"nested-move");try check(abs((Pose(project:p,time:1).layerTransform[mark] ?? .identity).tx-69)<0.001,"double parent transform")
        var rotate=p;rotate.layers[owner].anim.rotation=Track(keys:[Keyframe(time:0,value:17)]);rotate.layers[owner].anim.scaleX=Track(keys:[Keyframe(time:0,value:1.2)])
        let pose=Pose(project:rotate,time:0.6)
        try check((pose.layerTransform[mark]!).array.elementsEqual(pose.layerTransform[sid]!.array,by:{abs($0-$1)<0.000001}),"fractional rigid affine")
        var corrupt=p;corrupt.layers[light].maskLayerID=nil
        try rejects("unclipped live material"){try ProjectFile.validate(corrupt)}
        try check(!Pose(project:corrupt,time:0).isVisible(corrupt.layers[light]),"orphaned paint displayed")
        try rejects("clear protected stencil"){_=try MaskStackEdit.apply(.clear(target:mark),in:&p)}
        try check(p.layers[light].maskLayerID==sid,"failed clear mutated mask")
        try p.removeLayerCheckingMattes(sid);try emit(p,1,"source-deleted")
        try check(Set(leaves.map(\.id)).isDisjoint(with:Set(p.layers.map(\.id))) && p.layers.contains{$0.name=="strap"},"owner removal orphaned paint/removed foreground")
        try rejects("wrong target identity"){_=try read(src,[id:"strap"])}
        try rejects("requested unused clip"){_=try read(src,link.merging(["native-surface-other":"other"]){a,_ in a})}
        try rejects("misordered wrapper"){_=try read(src.replacingOccurrences(of:surface+wrapper+bar,with:surface+bar+wrapper),link)}
        try rejects("wrong clip geometry"){_=try read(src.replacingOccurrences(of:clip,with:clip.replacingOccurrences(of:"195 20",with:"193 20")),link)}
        try rejects("nested wrapper with other clips"){_=try read(src.replacingOccurrences(of:wrapper,with:wrapper.replacingOccurrences(of:"<g id='local-ink'",with:"<g clip-path='url(#"+id+")' id='local-ink'")),link)}
        print("PASS \(checks) live native surface checks: UUID, authored point edits, layer affine/parent, eye, cold reopen, no orphan, strict identity. No device/Metal build.")
    }
}
