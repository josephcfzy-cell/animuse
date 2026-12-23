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
