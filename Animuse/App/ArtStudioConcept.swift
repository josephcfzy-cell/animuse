import Foundation

extension ArtStudio {
    /// These are newly DRAWN native thumbnails. A pitch alone is never presented as a picture.
    struct Rough:Codable,Hashable {
        let pitch:String,sketch:NativeArtMaster.Block
        func master(_ kind:Kind,id:String)throws->NativeArtMaster {
            guard sketch.id==id,!pitch.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  pitch.utf8.count<=900,(1...36).contains(sketch.marks.count),sketch.anchors?.isEmpty != false,
                  try JSONEncoder().encode(sketch).count<=18000 else {throw Problem("构图小稿格式、尺寸或画笔预算不符。")}
            var m=try NativeArtMaster(name:"Thumbnail",width:kind.width,height:kind.height)
            try m.apply(sketch,expectedID:id,replacing:false);return m
        }
        func drawingGuide()throws->String {
            let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
            return "USER-SELECTED NATIVE THUMBNAIL, a proportional/value/composition guide, NOT final line art. Keep the initial story, framing, light direction and quiet-to-busy rhythm. Redraw anatomy, contours and surfaces at production detail; don't trace coarse polygons. Pitch: "+pitch+"\nOriginal drawing in shared canvas coordinates: "+String(decoding:try enc.encode(sketch),as:UTF8.self)
        }
    }
    struct RoughPair:Codable {
        let a:Rough,b:Rough
        func validate(_ kind:Kind)throws {
            _=try a.master(kind,id:"rough-a");_=try b.master(kind,id:"rough-b")
            guard a.pitch != b.pitch,a.sketch.marks != b.sketch.marks else {throw Problem("收到的是同一个构图，未假装有两个方案。")}
        }
        static let contract="""
        Draw TWO genuinely different small, loose thumbnail compositions of THE SAME brief, preserving the story, character identity and requested tradition. Each should be legible at small size through negative space, silhouette and light/dark shape alone. Change staging, camera height/distance or distribution of masses, not just some colours. For actors find two distinct but story-faithful gestures; for environments design two spatial paths to the narrative focus. A striking thumbnail needn't be complex; avoid mini icons, outlines around everything, equally bright accents or premature texture. Use just enough actual native marks for the design, <=36/thumbnail. Return {"a":{"pitch":"one short Chinese sentence describing what the viewer actually sees","sketch":{"id":"rough-a","name":"A","marks":[...]}},"b":{"pitch":"...","sketch":{"id":"rough-b","name":"B","marks":[...]}}}. Use the ENTIRE supplied shared canvas, paint a field/background if composition requires it, and produce actual paths or brushes. This is concept exploration, not a finished illustration or a film. No extra file, code or existing image.
        """
    }
    enum Option:String,Codable {case A,B
        var blockID:String {self == .A ? "rough-a":"rough-b"}
    }
    struct Choice:Codable {
        let set:UUID,option:Option,rough:Rough
    }
    struct Ideas:Codable {
        let id:UUID,scope:UUID,model:String,document:String,task:UUID,kind:Kind,brief:String,pair:RoughPair
        func checked(scope:UUID,model:String,document:String,task:UUID)throws {
            guard self.scope==scope,self.model==model,self.document==document,self.task==task,
                  !brief.isEmpty,brief.utf8.count<=4800 else {throw Problem("小稿与当前任务或模型配置不符，不读取或发送。")}
            try pair.validate(kind)
        }
        func chosen(_ o:Option,matching id:UUID)throws->Choice {
            guard self.id==id else {throw Problem("构图比稿已更新；请重新查看后选择。")}
            return .init(set:id,option:o,rough:o == .A ? pair.a:pair.b)
        }
    }
    struct Gallery:Identifiable {
        let id:UUID,document:UUID,task:UUID,modelConfig:UUID
        let left:Data,right:Data,a:String,b:String
    }
}
