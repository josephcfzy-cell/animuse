// D10: exercise the production touch controller and a 32×16 source with 256
// distinct alpha levels. The independent HTML pixel checker reconstructs it.
do {
    typealias Stamp = VectorBrush.ImageStamp
    var pixels = Data()
    for y in 0..<16 {
        for x in 0..<32 {
            let a = UInt8((x + 32*y) % 256)
            pixels.append(contentsOf:[x < 16 ? a : 0, y >= 8 ? a : 0, a, a])
        }
    }
    let surface = MeshStage.Surface(width:32,height:16,rgba:pixels)
    let colored = try Stamp(surface,channel:.color,edge:32)
    let alpha = try Stamp(surface,channel:.alpha,edge:32)
    let dark = try Stamp(surface,channel:.dark,edge:32)
    check(colored.columns == 32 && colored.rows == 16 && colored.pixels.count == 2048)
    check(Set(alpha.pixels).count == 256 && alpha.pixels.count == 512)
    check(dark.pixels[511] == 54 && dark.pixels[271] == 0 && dark.pixels[255] == 237)
    // Fractional overlap at either edge, not nearest-neighbor resize.
    let tiny = MeshStage.Surface(width:3,height:1,rgba:Data([0,0,0,0, 23,56,99,255, 0,0,0,0]))
    let mask = try Stamp(tiny,channel:.alpha,edge:8)
    let rgba = try Stamp(tiny,channel:.color,edge:8)
    check(mask.columns == 8 && mask.rows == 3)
    check(Array(mask.pixels.prefix(8)) == [0,0,85,255,255,85,0,0])
    check(Array(rgba.pixels[8..<12]) == [23,56,99,85],"do not darken partially covered cells")
    let solid = MeshStage.Surface(width:2,height:1,rgba:Data([12,34,56,255,12,34,56,255]))
    let smooth = try Stamp(solid,channel:.color,edge:32)
    let block = try VectorBrush.footprint(tip:.stamp,points:[.zero],width:180,color:"#AABBCC",imageStamp:smooth)
    check(block.shapes.count == 1 && block.shapes[0].commands.count == 5)
    let bounds = Rect.bounding(points:block.shapes[0].commands.compactMap(\.endPoint))
    check(bounds.width == 180 && bounds.height == 90 && block.shapes[0].fillHex == "#0C2238")
    let stale = VectorBrush.Recipe()
    let legacy = try JSONDecoder().decode(VectorBrush.Recipe.self,from:JSONEncoder().encode(stale))
    check(legacy.valid && legacy.imageStamp == nil)
    var nib = stale
    nib.tip = .stamp
    nib.width = 256
    nib.imageStamp = colored
    let preset = VectorBrush.Preset(id:UUID(),folder:"布料",name:"风筝",recipe:nib)
    let shelf = try JSONEncoder().encode([preset])
    check(VectorBrush.Preset.load(shelf) == [preset])
    let broken = String(decoding:shelf,as:UTF8.self).replacingOccurrences(of:"\"edge\":32",with:"\"edge\":0")
    check(VectorBrush.Preset.load(Data(broken.utf8)).isEmpty)
    let dense = try Stamp(.init(width:32,height:32,rgba:pixels+pixels),channel:.color,edge:32)
    var maximum = nib
    maximum.imageStamp = dense
    let all = (0..<48).map { VectorBrush.Preset(id:UUID(),folder:"版画",name:String($0),recipe:maximum) }
    check(VectorBrush.Preset.load(try JSONEncoder().encode(all)) == all)
    let high = try Stamp(solid,channel:.color,edge:64)
    check(high.columns == 64 && high.rows == 32 && high.valid)
    let fine = try VectorBrush.footprint(tip:.stamp,points:[.zero],width:180,color:"#AABBCC",imageStamp:high)
    check(fine == block,"64-grid solid preserves merged vector coverage")
    var fineRecipe = nib
    fineRecipe.imageStamp = high
    let finePreset = VectorBrush.Preset(id:UUID(),folder:"高清",name:"64格",recipe:fineRecipe)
    check(VectorBrush.Preset.load(try JSONEncoder().encode([finePreset])) == [finePreset])
    reject { _ = try Stamp(surface,channel:.alpha,edge:128) }
    reject { _ = try Stamp(.init(width:Int.max,height:Int.max,rgba:Data()),channel:.dark,edge:32) }
    reject { _ = try Stamp(.init(width:3,height:1,rgba:pixels),channel:.color,edge:8) }
    reject { _ = try Stamp(.init(width:1,height:1,rgba:Data([9,0,0,7])),channel:.color,edge:16) }
    reject { _ = try Stamp(.init(width:1,height:1,rgba:Data([255,255,255,255])),channel:.dark,edge:16) }
    reject { _ = try VectorBrush.footprint(tip:.stamp,points:[.zero],width:30,color:"#AABBCC",
                                          texture:VectorBrush.sampleTexture,imageStamp:colored) }
    reject { _ = try VectorBrush.footprint(tip:.leaf,points:[.zero],width:30,color:"#AABBCC",imageStamp:colored) }

    let brush = AppModel()
    brush.project = blank()
    brush.useVectorBrush = true
    let before = brush.project
    for (i,stamp) in [colored,alpha,dark,colored].enumerated() {
        let center = Vec2(i % 2 == 0 ? 128 : 384,i < 2 ? 96 : 288)
        nib.imageStamp = stamp
        nib.color = i == 1 ? "#FF0000" : "#00FF00"
        nib.width = i == 3 ? 128 : 256
        nib.angle = i == 3 ? 90 : 0
        brush.vectorBrush = nib
        let preview = try nib.preview(points:[center],pressure:[1])
        brush.toolBegan(at:center*2,size:.zero,force:1)
        brush.toolEnded()
        check(brush.project.layers.count == i+1 && brush.history.undoStack.count == i+1)
        check(brush.project.layers.last?.art == preview,"true gesture equals preview")
    }
    let painted = brush.project
    check(painted.assets.isEmpty && painted.layers.allSatisfy({ $0.kind == .vector }))
    try save("Brush-ImageStamp",painted)
    var back = painted
    for _ in 0..<4 { back = brush.history.undo(current:back,time:0)!.0 }
    check(back == before)
    for _ in 0..<4 { back = brush.history.redo(current:back,time:0)!.0 }
    check(back == painted)
    reject { try maximum.apply(layerID:nil,points:[.zero,Vec2(1000,0)],pressure:[],time:0,in:&back) }
    check(back == painted,"over-budget brush stroke must not leave a partial edit")
    print("PASS D10: 8-bit masks, full-color image brush, source aspect, preset validation, pressure preview and touch, 4 undos/redos and saved pack")
}
