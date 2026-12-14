import XCTest
@testable import Animuse

final class WarpCageAcceptanceTests: XCTestCase {
    /// Exercise exactly the native vector texture and padded image UV paths.
    /// Check both forward playback and scrubbing back through the cache.
    func testVectorAndImageWarpAfterReopen() throws {
        for kind in [LayerKind.vector,.image] {
            for quad in [false,true] {
                var p = Project(name:"Warp cage")
                p.duration = 1.25; p.fps = 24; p.canvasWidth = 320; p.canvasHeight = 192
                p.transparentBackground = false; p.backgroundHex = "#0B1327"
                let id = UUID(), b = Rect(minX:16,minY:24,maxX:304,maxY:168)
                if kind == .vector {
                    let art = VectorArt(shapes:[
                        VectorShape(fillHex:"#183555",commands:Shapes.rect(b)),
                        VectorShape(fillHex:"#FFA943",commands:Shapes.circle(center:b.center,r:11))
                    ])
                    p.layers = [Layer(id:id,name:"Vector",kind:kind,art:art,pivot:b.center,bounds:b)]
                } else {
                    var rgba = [UInt8]()
                    for y in 0..<144 {
                        for x in 0..<288 {
                            let delta = Vec2(Double(x)+0.5-144,Double(y)+0.5-72)
                            let color:[UInt8] = delta.length < 11 ? [255,169,67,255] : [24,53,85,255]
                            rgba.append(contentsOf:color)
                        }
                    }
                    let data = APNGEncoder.encode(frames:[.init(rgba:rgba,width:288,height:144,delayNum:1,delayDen:24)])
                    let asset = Asset(name:"Cloth",pngBase64:data.base64EncodedString())
                    p.assets = [asset]
                    p.layers = [Layer(id:id,name:"Image",kind:kind,assetID:asset.id,pivot:b.center,bounds:b)]
                }
                if quad {
                    for i in 0..<2 {
                        try p.setWarpCage(layerID:id,columns:1,rows:1,vertex:i,offset:Vec2(i == 0 ? 72 : -72,0),time:1,easing:.linear)
                    }
                } else {
                    try p.setWarpCage(layerID:id,columns:2,rows:2,vertex:4,offset:Vec2(36,-20),time:1,easing:.linear)
                    try p.splitWarpCage(layerID:id,face:0,u:0.33,v:0.33)
                    try p.rebindWarpPin(layerID:id,vertex:9,local:Vec2(78,53))
                    try p.flipWarpEdge(layerID:id,vertex:2,other:4)
                }
                let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
                XCTAssertEqual(p,reopened)
                let gpu = try XCTUnwrap(Renderer.make())
                XCTAssertNil(gpu.setupError)
                gpu.prepare(project:reopened)
                for t in [0.0,0.5,1.0,0.0] {
                    let data = try XCTUnwrap(gpu.renderBGRA(project:reopened,time:t,width:320,height:192))
                    XCTAssertEqual(data.count,320*192*4)
                    let top = 288-144*t
                    let pos = quad ? Vec2(160,24+144*top/(top+288)) : b.center+Vec2(36,-20)*t
                    let address = 4*(Int(pos.y.rounded())*320+Int(pos.x.rounded()))
                    XCTAssertGreaterThan(data[address+2],180,"\(kind) quad=\(quad) at \(t)")
                    if t == 1 { XCTAssertLessThan(data[4*(96*320+160)+2],90) }
                }
            }
        }
    }
}
