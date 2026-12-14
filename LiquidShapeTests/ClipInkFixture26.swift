import Foundation

/// One project from native source shapes, not a baked SVG or animation.
enum ClipInkFixture26 {
    private static func rect(_ x:Double,_ y:Double,_ right:Double,_ bottom:Double,
                             _ fill:String, pen:String? = nil, width:Double = 0) -> VectorShape {
        VectorShape(fillHex:fill,strokeHex:pen,strokeWidth:width,
                    commands:Shapes.rect(Rect(minX:x,minY:y,maxX:right,maxY:bottom)))
    }

    static func base() throws -> Project {
        var p = Project(name:"雨幕 · 液态裁剪原笔触")
        p.canvasWidth = 128; p.canvasHeight = 96; p.fps = 24; p.duration = 1.0
        p.transparentBackground = true
        let base = rect(12,14,116,83,"#384252")
        let hole = rect(54,32,74,63,"#FF8800")
        let pressure = VectorShape(fillHex:"#00000000",strokeHex:"#005588",strokeWidth:5,
                                   commands:[.move(Vec2(-16,48)),.line(Vec2(36,48)),
                                             .line(Vec2(72,48)),.line(Vec2(112,48)),.line(Vec2(144,48))])
        let band = rect(3,22,125,28,"#8539BF",pen:"#E2FBFF",width:6)
        let art = VectorArt(shapes:[base,hole,pressure,band])
        var layer = Layer(name:"雨幕",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        let tips:[(Double,String)] = [(5,"#08086F"),(13,"#08B4E0"),(22,"#04DB9A"),(15,"#EBCD22"),(8,"#901833")]
        for (index,tip) in tips.enumerated() { try layer.setInkStop(shape:2,command:index,width:tip.0,hex:tip.1) }
        try layer.setInkStop(shape:2,command:2,width:16,hex:"#08BDF2",time:0)
        try layer.setInkStop(shape:2,command:2,width:22,hex:"#04DB9A",time:1)
        try layer.setInkKey(shape:2,time:0,start:0,end:0)
        try layer.setInkKey(shape:2,time:1,start:0,end:1)
        p.layers = [layer]
        try ShapeStackEdit.configure(layerID:layer.id,at:1,operation:.subtract,in:&p)
        try p.layers[0].moveLiquidShape(at:1,by:Vec2(16,0),time:1)
        try p.layers[0].moveLiquidShape(at:2,by:Vec2(0,9),time:1)
        return p
    }

    static func edit(_ p:inout Project) throws {
        for i in 2...3 { try ShapeStackEdit.configure(layerID:p.layers[0].id,at:i,operation:.clipInk,in:&p) }
    }

    static let prompt = "液态形状 雨幕 2 裁剪保留笔触；液态形状 雨幕 3 保留笔触裁剪"
    static let wire = #"{"request":"液态形状 雨幕 2 裁剪保留笔触；液态形状 雨幕 3 保留笔触裁剪","actions":[{"preset":"liquid_shape","target":"雨幕","from":2,"shape":"clip_ink"},{"preset":"liquid_shape","target":"雨幕","from":3,"shape":"clip_ink"}]}"#

    /// A separate, uncut ordinary illustration to be stencilled in an
    /// independent program. Derive it from the same editable base artwork.
    static func uncut(_ p:Project) -> Project {
        var copy = p
        for i in copy.layers[0].art!.shapes.indices {
            copy.layers[0].art!.shapes[i].liquidOperation = nil
            if i < 2 { copy.layers[0].art!.shapes[i].fillHex = "#00000000" }
        }
        return copy
    }

    static func stencil(_ p:Project, excludingStrokes:Bool) throws -> Project {
        var result = p
        result.layers[0].visible = false
        result.layers[0].art!.shapes[0].fillHex = "#38425266"
        let art = VectorArt(shapes:[rect(0,0,128,96,"#F88A28")])
        let plate = Layer(name:"蒙版目标",kind:.vector,order:1,art:art,bounds:art.bounds)
        result.layers.append(plate)
        try MaskStackEdit.apply(.set(target:plate.id,entries:[MaskStencil(source:p.layers[0].id,
                                                                           excludeStrokes:excludingStrokes ? true : nil)]),
                                in:&result)
        return result
    }
}
