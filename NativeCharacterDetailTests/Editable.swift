import Foundation

/// No illustration generator/provider: four small recipes exercise the actual editable
/// strict importer, native shapes, and ProjectFile bytes. Separate from numerical tests.
@main private enum EditableDetails {
    typealias D=NativeCharacterDetails
    static func main()throws {
        let raw=##"{"id":"seam-a","kind":"stitchedSeam","guide":[[151,112],[155,138],[136,182],[141,207]],"widths":[4,17,1],"region":[112,83,76,150],"palette":["#263547","#566B78","#A6B8BE"],"density":7,"seed":23}"##
        var recipe=try JSONDecoder().decode(D.Recipe.self,from:Data(raw.utf8))
        var label=0,body="",expected=0
        for kind in [D.Kind.hairLock,.clothFold,.stitchedSeam,.fabricWeave] {
            recipe.kind=kind;let markup=try D.expand(recipe,canvasWidth:1200,canvasHeight:1600)
            expected+=markup.components(separatedBy:"<path ").count-1
            body+="<g id=\"detail-\(label)\">"+markup+"</g>";label+=1
            recipe.guide=recipe.guide.map{[$0[0]+100,$0[1]]};recipe.region[0]+=100
        }
        let source="<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1200 1600\">"+body+"</svg>"
        var p=Project(name:"Native character brush test");p.canvasWidth=1200;p.canvasHeight=1600
        var opt=SVGScene.Options();opt.strictArtwork=true;opt.makeRig=false;opt.center=Vec2(600,800);opt.size=1600
        let receipt=SVGScene.load(source,into:&p,options:opt)
        func check(_ b:Bool,_ text:String)throws {if !b{throw D.Invalid("Editable test: "+text)}}
        try check(receipt.rootID != nil && p.assets.isEmpty && p.bones.isEmpty,"only native paint")
        let shapes=p.layers.compactMap(\.art).flatMap(\.shapes)
        try check(shapes.count==expected && shapes.allSatisfy{$0.commands.contains(.close) && $0.commands.contains(where:{if case .quad=$0 {return true};return false})},"every expanded brush mark stays an editable, closed quadratic shape")
        try check(Set(p.layers.filter{$0.kind == .group}.map(\.name)).isSuperset(of:["detail-0","detail-1","detail-2","detail-3"]),"four independent recipe groups")
        for s in shapes {try check(s.opacity*HexColor.parse(s.fillHex).a>0,"no disappearing imported marks")}
        try ProjectFile.validate(p)
        let saved=try ProjectFile.decode(JSONEncoder().encode(p));try check(saved==p,"native roundtrip equality")
        let index=p.layers.firstIndex{$0.art?.shapes.isEmpty==false}!,before=p.layers[index].art!.shapes[0]
        var edited=before;edited.fillHex="#F63262";edited.commands[0] = .move(Vec2(1,2))
        p.layers[index].art!.shapes[0]=edited;let resaved=try ProjectFile.decode(JSONEncoder().encode(p))
        try check(resaved.layers[index].art!.shapes[0]==edited && resaved.layers[index].id==saved.layers[index].id,"local geometry/recolor survives persistence on original layer")
        var normalized=resaved;normalized.layers[index].art!.shapes[0]=before
        try check(normalized==saved,"local edit leaves siblings and all other state untouched")
        print("PASS strict native SVGScene -> \(expected) closed editable shapes in 4 brush groups -> validated .animuse bytes -> reopen, modify one control+fill, reopen; siblings and layer UUID retained. Not an artwork-quality sample.")
    }
}
