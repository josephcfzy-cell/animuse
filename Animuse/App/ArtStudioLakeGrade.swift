import Foundation

extension ArtStudio.Lake {
    /// A local colour script of an approved still, NOT a second generative pass or new shadow map.
    enum Hour:String,CaseIterable {
        case warm,blue
        var title:String {self == .warm ? "暖晨":"蓝调暮色"}
        func map(_ c:RGB)->RGB {
            func v(_ x:Int,_ gain:Int,_ lift:Int)->Int {(x*gain+50)/100+lift}
            switch self {
            case .warm:return .init(r:v(c.r,83,35),g:v(c.g,80,22),b:v(c.b,76,12))
            case .blue:return .init(r:v(c.r,63,12),g:v(c.g,70,18),b:v(c.b,84,30))
            }
        }
        func pigment(_ ink:String)throws->String {
            guard (ink.utf8.count==7 || ink.utf8.count==9),let rgb=RGB.parse(String(ink.prefix(7))) else {throw NativeArtMaster.Issue.paint}
            let c=map(rgb)
            return String(format:"#%02X%02X%02X",c.r,c.g,c.b)+String(ink.dropFirst(7)) // including transparent gradient stops
        }
        func variant(_ src:NativeArtMaster)throws->NativeArtMaster {
            // Replacing each typed block on a value copy keeps the internal layer and mask UUIDs.
            // Do not recolour via JSON/string replacement: names, coordinates and alpha are not pigments.
            var copy=src
            for id in src.partIDs {
                guard let block=src.block(for:id) else {throw NativeArtMaster.Issue.scope}
                let marks=try block.marks.map{m -> NativeArtMaster.Mark in
                    let ramp=try m.gradient.map{g -> NativeArtMaster.Ramp in
                        let stops=try g.stops.map{NativeArtMaster.Stop(at:$0.at,color:try pigment($0.color))}
                        return .init(kind:g.kind,from:g.from,to:g.to,radius:g.radius,stops:stops)
                    }
                    return try .init(path:m.path,fill:m.fill.map(pigment),stroke:m.stroke.map(pigment),width:m.width,
                                     opacity:m.opacity,gradient:ramp,brush:m.brush,points:m.points,pressure:m.pressure,
                                     pathPressure:m.pathPressure,spacing:m.spacing,angle:m.angle,seed:m.seed)
                }
                let next=NativeArtMaster.Block(id:id,name:block.name,marks:marks,clip:block.clip,pivot:block.pivot,anchors:block.anchors)
                try copy.apply(next,expectedID:id,replacing:true)
            }
            return copy
        }
        /// Same geometry is a construction invariant. Also inspect two independently rendered
        /// composites: alpha everywhere; expected grading of opaque pixels in every 16px tile.
        /// No source screenshot, colour packet or storage receipt leaves the device.
        func verify(_ before:[UInt8],_ after:[UInt8],w:Int,h:Int)throws {
            guard w==800,h==450,before.count==w*h*4,after.count==before.count else {throw ArtStudio.Problem("湖山时段对照缺少两张同尺寸合成。")}
            var opaque=0,changed=0
            for y in stride(from:0,to:h,by:16) {for x in stride(from:0,to:w,by:16) {
                var count=0,bad=0
                for j in y..<min(y+16,h) {for k in x..<min(x+16,w) {
                    let i=(j*w+k)*4
                    guard abs(Int(before[i+3])-Int(after[i+3]))<=1 else {throw ArtStudio.Problem("时段副本改变了原画透明轮廓。")}
                    guard before[i+3]>=252 else {continue}
                    count+=1;opaque+=1
                    let src=RGB(r:Int(before[i+2]),g:Int(before[i+1]),b:Int(before[i])),c=map(src)
                    let now=RGB(r:Int(after[i+2]),g:Int(after[i+1]),b:Int(after[i]))
                    if !now.near(c,16) {bad+=1}
                    if !now.near(src,7) {changed+=1}
                }}
                if bad>max(2,count/18) {throw ArtStudio.Problem("时段副本的局部实画色调偏离原色映射，未保存。")}
            }}
            guard opaque>=w*h/8,changed>=opaque/4 else {throw ArtStudio.Problem("时段差别或可核验的不透明画面不足。")}
        }
    }
}
