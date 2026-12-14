import XCTest
@testable import Animuse

/// Hosted, not a Linux render substitute. Verifies the Apple image decoder
/// and the final composited switch as well as the CPU-generated sample.
final class MeshSceneAcceptanceTests: XCTestCase {
    func testSharedDepthAndProjectiveImageReachMetal() throws {
        var p = Project()
        p.canvasWidth = 480; p.canvasHeight = 480; p.fps = 24
        p.transparentBackground = true
        var card = try MeshStage.make(shape: "quad",in: p)
        card.frames = 3; card.color = "#EF1813"
        var other = card
        other.color = "#1565FC"
        try card.appendObject(other)
        for axis in ["sx","sy","sz"] { try card.setSceneValue(object: 1,channel: axis,value: 1) }
        try card.setSceneValue(object: 1,channel: "x",value: 0)
        try card.setSceneValue(object: 0,channel: "yaw",value: 40)
        try card.setSceneValue(object: 1,channel: "yaw",value: -40)
        let id = try card.bake(name: "Depth",in: &p)
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project: p)
        let frame = try XCTUnwrap(gpu.renderBGRA(project: p,time: 0,width: 480,height: 480))
        let left = (240*480+212)*4, right = (240*480+268)*4
        XCTAssertGreaterThan(frame[left+2],frame[left]) // red at left
        XCTAssertGreaterThan(frame[right],frame[right+2]) // blue at right
        XCTAssertEqual(frame[left+3],255)
        var rgba: [UInt8] = []
        for i in 0..<(32*32) { rgba += (i < 32*16 ? [0,255,0,255] : [0,0,255,255]) }
        let bytes = try SequencePNG.encodeStraight(rgba,width: 32,height: 32,color: .linearSRGB)
        let asset = Asset(name: "Card",pngBase64: bytes.base64EncodedString())
        let image = Layer(name: "Embedded",kind: .image,visible: false,assetID: asset.id)
        p.assets.append(asset); p.layers.append(image)
        try MeshStage.editScene(id: id,object: 1,channel: "remove",value: 1,in: &p)
        try MeshStage.editScene(id: id,object: 0,channel: "yaw",value: 0,in: &p)
        try MeshStage.tintObject(id: id,object: 0,color: "#FFFFFF",in: &p)
        try MeshStage.mapQuad(id: id,object: 0,source: image.id,in: &p)
        try MeshStage.keyVertex(id: id,object: 0,vertex: 0,frame: 2,offset: .init(0.45,0,0),in: &p)
        let decoded = try ProjectFile.decode(JSONEncoder().encode(p))
        gpu.prepare(project: decoded)
        let before = try XCTUnwrap(gpu.renderBGRA(project: decoded,time: 0,width: 480,height: 480))
        let after = try XCTUnwrap(gpu.renderBGRA(project: decoded,time: 2.0/24,width: 480,height: 480))
        XCTAssertGreaterThan(before[(190*480+240)*4+1],210)
        XCTAssertGreaterThan(before[(290*480+240)*4],210)
        XCTAssertTrue(before != after)
        XCTAssertEqual(before[(145*480+150)*4+3],255)
        XCTAssertEqual(after[(145*480+150)*4+3],0)
    }
}

extension MeshSceneAcceptanceTests {
    func testOBJSeamedUVOpacityReopensInMetal() throws {
        var p = Project()
        p.canvasWidth = 480; p.canvasHeight = 480; p.fps = 24
        p.transparentBackground = true
        let pixels: [UInt8] = [255,0,0,255, 0,0,255,255, 255,0,0,255, 0,0,255,255]
        let png = try SequencePNG.encodeStraight(pixels,width:2,height:2,color:.linearSRGB)
        let item = Asset(name:"Pigment",pngBase64:png.base64EncodedString())
        let paint = Layer(name:"Ink",kind:.image,visible:false,assetID:item.id)
        p.assets = [item]; p.layers = [paint]
        var mesh = try MeshStage.obj(Data("""
        v -1 -1 0
        v 1 -1 0
        v 1 1 0
        v -1 1 0
        vt 0.25 0.5
        vt 0.75 0.5
        f 1/1 2/1 3/1
        f 1/2 3/2 4/2
        """.utf8))
        mesh.yaw = 0; mesh.pitch = 0; mesh.side = 192; mesh.color = "#FFFFFF"
        try mesh.setSurface(.snapshot(paint.id,in:p),on:0)
        try mesh.setSceneValue(object:0,channel:"opacity",value:0.55)
        let target = try mesh.bake(name:"Sail",in:&p)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:reopened)
        let data = try XCTUnwrap(gpu.renderBGRA(project:reopened,time:0,width:480,height:480))
        let top = (205*480+205)*4, bottom = (275*480+275)*4
        XCTAssertGreaterThan(data[top],data[top+2])
        XCTAssertGreaterThan(data[bottom+2],data[bottom])
        XCTAssertLessThanOrEqual(abs(Int(data[top+3])-140),2)
        XCTAssertLessThanOrEqual(abs(Int(data[bottom+3])-140),2)
        var changed = reopened
        try MeshStage.editScene(id:target,object:0,channel:"uvturn",value:180,in:&changed)
        gpu.prepare(project:changed)
        let rotated = try XCTUnwrap(gpu.renderBGRA(project:changed,time:0,width:480,height:480))
        XCTAssertGreaterThan(rotated[top+2],rotated[top])
        XCTAssertGreaterThan(rotated[bottom],rotated[bottom+2])
    }
}
