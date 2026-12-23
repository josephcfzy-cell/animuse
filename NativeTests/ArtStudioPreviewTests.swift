import XCTest
import ImageIO
import CoreGraphics
@testable import Animuse

/// Hosted iOS/Metal diagnostic. No actual model is contacted, and this fixture is not an art sample.
final class ArtStudioPreviewTests:XCTestCase {
    func testFullNativeCanvasAndDistinctUnscaledDetailWindows() async throws {
        let parts=["left","right","ink"].enumerated().map { i,id in
            ArtStudio.Part(id:id,name:id,direction:"Test placement",x:[25,75,50][i],y:50)
        }
        let plan=ArtStudio.Plan(name:"Preview isolation",look:"test",palette:["#FF0000","#0000FF"],parts:parts)
        var candidate=try ArtStudio.Draft(kind:.environment,brief:"test",plan:plan,scope:UUID(),model:"fixture",review:true)
        let fills=["#FF0000","#0000FF","#FFFF00"],xs=[(0,800),(800,1600),(798,802)]
        for (i,part) in parts.enumerated() {
            let (l,r)=xs[i]
            let raw="{\"id\":\"\(part.id)\",\"name\":\"\(part.id)\",\"marks\":[{\"path\":\"M \(l) 0 L \(r) 0 L \(r) 900 L \(l) 900 Z\",\"fill\":\"\(fills[i])\"}]}"
            try candidate.accept(NativeArtMaster.decodeBlock(Data(raw.utf8)),part:part,replacing:false)
        }
        let frames=try await ArtStudioRender().pictures(candidate,details:[parts[0],parts[1]])
        XCTAssertEqual(frames.count,3)
        func image(_ d:Data)throws -> CGImage {
            let src=try XCTUnwrap(CGImageSourceCreateWithData(d as CFData,nil))
            return try XCTUnwrap(CGImageSourceCreateImageAtIndex(src,0,nil))
        }
        let overview=try image(frames[0]),left=try image(frames[1]),right=try image(frames[2])
        XCTAssertEqual(overview.width,640);XCTAssertEqual(overview.height,360)
        XCTAssertEqual(left.width,384);XCTAssertEqual(left.height,384)
        XCTAssertEqual(right.width,384);XCTAssertEqual(right.height,384)
        func channels(_ image:CGImage)throws -> [UInt8] {
            let ctx=try XCTUnwrap(CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            ctx.draw(image,in:CGRect(x:0,y:0,width:1,height:1))
            let p=try XCTUnwrap(ctx.data).assumingMemoryBound(to:UInt8.self)
            return (0..<4).map{p[$0]}
        }
        let a=try channels(left),b=try channels(right)
        XCTAssertGreaterThan(Int(a[0])-Int(a[2]),100);XCTAssertGreaterThan(Int(b[2])-Int(b[0]),100)
    }
    func testNativeStudyUsesRealLayerContributionAndProtectedPixels() async throws {
        let parts=["far","middle","near"].map{ArtStudio.Part(id:$0,name:$0,direction:"Visible edge",x:50,y:40)}
        let colors=["#E02030","#208040","#3050E0"],xs=[200,700,1100]
        let guide=ArtStudio.StudyGuide(track:"route",nodes:[2,1,0].map{i in
            .init(part:parts[i].id,ink:colors[i],x:xs[i]*1000/1600,y:310)
        })
        let plan=ArtStudio.Plan(name:"Route",look:"flat",palette:colors,parts:parts,proof:guide)
        var d=try ArtStudio.Draft(kind:.environment,brief:"route",plan:plan,scope:UUID(),model:"mock",review:true,staged:true)
        func block(_ i:Int,_ color:String,_ x:Int)throws->NativeArtMaster.Block {
            let json="{\"id\":\"\(parts[i].id)\",\"name\":\"\(parts[i].id)\",\"marks\":[{\"path\":\"M \(x) 200 L \(x+80) 200 L \(x+80) 360 L \(x) 360 Z\",\"fill\":\"\(color)\"}]}"
            return try NativeArtMaster.decodeBlock(Data(json.utf8))
        }
        for i in parts.indices {try d.accept(block(i,colors[i],xs[i]),part:parts[i],replacing:false)}
        let renderer=ArtStudioRender()
        let actual=try await renderer.structure(d)
        XCTAssertTrue(actual.isEmpty)
        var changed=d
        try changed.accept(block(1,"#920292",xs[1]),part:parts[1],replacing:true)
        let faulty=try await renderer.structure(changed)
        XCTAssertEqual(faulty,[1])
        let focus=ArtStudio.Part(id:"middle",name:"middle",direction:"edge",x:46,y:31)
        let box=ArtStudio.StudyWindow(focus:focus,width:1600,height:900)
        try await renderer.protect(d,changed,box)
        var escaped=d
        try escaped.accept(block(1,colors[1],1280),part:parts[1],replacing:true)
        do {try await renderer.protect(d,escaped,box);XCTFail("escape outside local window")}
        catch let e as ArtStudio.Problem {XCTAssertTrue(e.message.contains("窗口以外"))}
    }
    func testTwoStreetCamerasAreMeasuredFromNativePaint() async throws {
        let bytes=Data(##"{"camera":{"x":0,"eye":16,"focal":850,"vp":800,"horizon":415},"near":{"part":"near","x":-95,"z":130,"width":42,"depth":50,"height":44,"edge":"#282F38","front":"#C79168","side":"#685147"},"middle":{"part":"middle","x":-70,"z":265,"width":25,"depth":75,"height":55,"edge":"#303440","front":"#C69E80","side":"#63554E"},"far":{"part":"far","x":16,"y":28,"z":470,"ink":"#504550"},"frontLit":true}"##.utf8),street=try JSONDecoder().decode(ArtStudio.Street.self,from:bytes)
        let parts=["far","middle","near"].map{ArtStudio.Part(id:$0,name:$0,direction:"walls",x:50,y:40)}
        var original=ArtStudio.Plan(name:"Street",look:"level",palette:["#FFFFFF","#282F38"],parts:parts)
        original.street=street;original.proof=street.route
        func art(_ plan:ArtStudio.Plan,geometry:ArtStudio.Street,omitShadow:Bool=false)throws->ArtStudio.Draft {
            var d=try ArtStudio.Draft(kind:.environment,brief:"native test",plan:plan,scope:UUID(),model:"test",review:true,staged:true)
            func draw(_ part:ArtStudio.Part,_ marks:[[String:Any]])throws {
                let data=try JSONSerialization.data(withJSONObject:["id":part.id,"name":part.name,"marks":marks])
                try d.accept(NativeArtMaster.decodeBlock(data),part:part,replacing:false)
            }
            func fmt(_ p:Vec2)->String {String(format:"%.2f %.2f",locale:Locale(identifier:"en_US_POSIX"),p.x,p.y)}
            func path(_ pts:[Vec2],closed:Bool)->String {"M "+pts.map(fmt).joined(separator:" L ")+(closed ? " Z":"")}
            let f=geometry.project(Double(geometry.far.x),Double(geometry.far.y),Double(geometry.far.z))
            try draw(parts[0],[["path":path([f,f+Vec2(60,0),f+Vec2(60,50),f+Vec2(0,50)],closed:true),"fill":geometry.far.ink]])
            for (i,a) in [geometry.middle,geometry.near].enumerated() {
                let v=geometry.corners(a)
                var marks:[[String:Any]]=[["path":path([v[0],v[1],v[7],v[6]],closed:true),"fill":a.front],["path":path([v[2],v[4],v[5],v[3]],closed:true),"fill":a.side]]
                if let sun=geometry.sun {
                    let e=a.part==geometry.near.part ? sun.near:sun.middle,q=geometry.shadeLayout(a,e,sun)
                    if !omitShadow {marks.append(["path":path(q.shadow,closed:true),"fill":e.shade])}
                    marks.append(["path":path(q.canopy,closed:true),"fill":a.side])
                    marks.append(["path":path([q.canopy[3],q.canopy[2]],closed:false),"stroke":a.edge,"width":6])
                }
                for (a1,b1) in [(0,1),(2,3),(2,4),(6,7)] {marks.append(["path":path([v[a1],v[b1]],closed:false),"stroke":a.edge,"width":6])}
                try draw(parts[i+1],marks)
            }
            return d
        }
        let renderer=ArtStudioRender(),alternate=try street.cameraPlan(from:original,right:true)
        let a=try art(original,geometry:street),b=try art(alternate,geometry:XCTUnwrap(alternate.street))
        let base=try await renderer.measurement(a),target=try await renderer.measurement(b,reference:base.1)
        XCTAssertTrue(base.0.isEmpty);XCTAssertEqual(base.1.count,12);XCTAssertTrue(target.0.isEmpty)
        let stale=try art(alternate,geometry:street),bad=try await renderer.measurement(stale,reference:base.1)
        XCTAssertFalse(bad.0.isEmpty,"copying old screen positions must not pass a new camera")
        var lit=street;lit.sun=try JSONDecoder().decode(ArtStudio.Street.Sun.self,from:Data(##"{"drift":18,"drop":130,"near":{"from":15,"to":83,"height":90,"reach":6,"shade":"#755748"},"middle":{"from":14,"to":84,"height":90,"reach":6,"shade":"#786355"}}"##.utf8))
        var src=original;src.street=lit;src.proof=lit.route
        let anchor=try await renderer.measurement(art(src,geometry:lit))
        XCTAssertTrue(anchor.0.isEmpty);XCTAssertEqual(anchor.1.count,24)
        for shot in [ArtStudio.StreetAngle.high,.low] {
            let plan=try lit.cameraPlan(from:src,right:shot == .high,angle:shot),geometry=try XCTUnwrap(plan.street)
            let correct=try await renderer.measurement(art(plan,geometry:geometry),reference:anchor.1)
            XCTAssertTrue(correct.0.isEmpty)
            let missing=try await renderer.measurement(art(plan,geometry:geometry,omitShadow:true),reference:anchor.1)
            XCTAssertTrue(missing.0.contains(56),"an unpainted projected shadow cannot pass")
        }
    }
    func testNativeMetalFogPreservesTransparentFirstStopAndMarkOpacity() throws {
        let json=##"{"id":"mist","name":"Fog","marks":[{"path":"M 0 0 L 256 0 L 256 256 L 0 256 Z","opacity":0.5,"gradient":{"kind":"linear","from":[0,0],"to":[1,0],"stops":[{"at":0,"color":"#AABBCC00"},{"at":1,"color":"#AABBCCFF"}]}}]}"##
        var art=try NativeArtMaster(name:"Fog test",width:256,height:256)
        try art.apply(NativeArtMaster.decodeBlock(Data(json.utf8)),expectedID:"mist",replacing:false)
        let project=try art.project(),renderer=try XCTUnwrap(Renderer.make())
        renderer.prepare(project:project)
        let px=try XCTUnwrap(renderer.renderBGRA(project:project,time:0,width:256,height:256))
        func alpha(_ x:Int)->Int {Int(px[(128*256+x)*4+3])}
        XCTAssertLessThan(alpha(12),17);XCTAssertTrue((48...80).contains(alpha(128)))
        XCTAssertTrue((105...139).contains(alpha(242)))
    }

}
