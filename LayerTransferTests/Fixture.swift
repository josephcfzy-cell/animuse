import Foundation

enum BranchFixture {
    static func source() throws -> Project {
        var p = MarqueeFixture.source()
        var lantern = p.layers[0], shelf = Layer(name:"灯架",kind:.group,order:10,pivot:Vec2(118,120))
        let axis = Bone(name:"支架",head:Vec2(120,120),length:44)
        var lever = Bone(name:"拉杆",parentID:axis.id,head:Vec2(4,0),length:33)
        lever.anim.rotation.setKey(time:0,value:-24,easing:.linear)
        lever.anim.rotation.setKey(time:1.5,value:35,easing:.linear)
        let alternate = Bone(name:"替身",head:Vec2(120,120),length:33)
        p.bones = [axis,lever,alternate]
        let rig = try p.addRigSet(name:"角度",roots:[axis.id,alternate.id])
        try p.switchRig(id:rig,rootID:alternate.id,at:1.5)
        try p.switchRig(id:rig,rootID:axis.id,at:1.75)
        lantern.parentID = shelf.id; lantern.boundBoneIDs = [lever.id]; lantern.bindingMode = .rigid
        let asset = Asset(name:"红蓝",pngBase64:"iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFUlEQVR4nGP4z8AAQQwz/6OgoSUBAMTTV6kOAfP2AAAAAElFTkSuQmCC")
        let pos = Vec2(128,235)
        var leaf = Layer(name:"色签",kind:.image,parentID:shelf.id,order:6,assetID:asset.id,
                         pivot:pos,bounds:Rect(center:pos,size:Vec2(96,52)))
        let outline = VectorArt(shapes:[VectorShape(fillHex:"#FFFFFF",commands:Shapes.circle(center:pos,r:40))])
        let mask = Layer(name:"签框",kind:.vector,parentID:shelf.id,order:5,visible:false,art:outline,pivot:pos,bounds:outline.bounds)
        leaf.maskLayerID = mask.id
        shelf.childIDs = [lantern.id,mask.id,leaf.id]
        shelf.anim.x.setKey(time:0,value:0,easing:.linear); shelf.anim.x.setKey(time:1.8,value:62,easing:.linear)
        p.layers = [shelf,lantern,mask,leaf]; p.assets = [asset]
        p.smartBones = [SmartBone(name:"摆动",boneID:lever.id,targets:[.init(kind:.layerX,targetID:leaf.id,from:-9,to:7)])]
        var track = LayerAnimation()
        track.y.setKey(time:0,value:0,easing:.linear); track.y.setKey(time:1,value:20,easing:.linear)
        let clip = ActionClip(name:"落下",duration:1,bones:[:],layers:[shelf.id:track])
        p.actions = [clip]; try p.linkAction(clipID:clip.id,name:"两次",start:0,duration:2,repeats:2)
        try ProjectFile.validate(p)
        return p
    }

    static func output(_ p:Project,label:String,to folder:URL) throws -> Project {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent(label + ".animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:file)
        let reopened = try ProjectPack.load(Data(contentsOf:file)).0
        guard reopened == p else { throw LayerTransfer.Problem.invalid }
        let html = HTMExport.encode(project:reopened,audio:nil,options:.init(fps:p.fps))
        try Data(html.utf8).write(to:folder.appendingPathComponent(label + ".html"))
        for f in [0,6,20,31,38,44] {
            try StandaloneSVG.encode(reopened,time:Double(f)/24).write(to:folder.appendingPathComponent(label + "-\(f).svg"))
        }
        return reopened
    }
}
