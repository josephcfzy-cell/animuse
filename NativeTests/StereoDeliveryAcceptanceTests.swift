import XCTest
import AVFoundation
import ImageIO
@testable import Animuse

/// This test must run against Animuse.app; the Linux host cannot verify Metal,
/// VideoToolbox, AVFoundation's MOV reader or presentation on Apple displays.
final class StereoDeliveryAcceptanceTests: XCTestCase {
    func testStereoEyesAndMovie() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        var p = Project(name:"Stereo")
        p.canvasWidth = 320; p.canvasHeight = 180; p.duration = 1; p.fps = 24
        let r = Rect(center:Vec2(120,90),size:Vec2(28,34))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:Shapes.rect(r))])
        var layer = Layer(name:"Foreground",kind:.vector,art:art,bounds:art.bounds)
        layer.planeDistance = 4
        p.layers = [layer]
        try StereoEdit.set(baselineMM:240,convergenceM:10,layout:.pair,swapEyes:false).apply(to:&p)
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        func prepare(_ project: Project) { renderer.prepare(project:project,streamingShotAssets:true) }
        func render(_ project: Project, _ t: Double, _ w: Int, _ h: Int) throws -> [UInt8] {
            try renderer.renderStereoBGRA(project:project,time:t,width:w,height:h)
        }
        func centroid(_ pixels: [UInt8]) throws -> Double {
            var mass = 0.0, moment = 0.0
            for x in 0..<320 {
                let a = Double(pixels[(90*320+x)*4+3])
                mass += a; moment += (Double(x)+0.5)*a
            }
            XCTAssertGreaterThan(mass,2550)
            return moment / mass
        }
        for pinhole in [false,true] {
            var camera = p
            if pinhole { try Camera3DEdit.enable(true).apply(to:&camera,at:0) }
            prepare(camera)
            let left = try centroid(render(camera.stereoView(.left),0,320,180))
            let right = try centroid(render(camera.stereoView(.right),0,320,180))
            let expected = 160.0 * sqrt(3.0) * 0.24 * 0.15
            XCTAssertEqual(left-right,expected,accuracy:1.2)
            // A convergence distance of 8 m places the near calibration
            // target on this same 4 m sheet. Compare the inspector with
            // actual device pixel centroids in both eye orders.
            for reverse in [false, true] {
                var calibrated = camera
                calibrated.camera.multiplane?.stereo?.convergenceM = 8
                calibrated.camera.multiplane?.stereo?.swapEyes = reverse
                let probe = try StereoProbe(calibrated,at:0)
                let near = try XCTUnwrap(probe.samples.first(where:{ $0.metres == 4 }))
                let expectedDelta = try XCTUnwrap(near.delta)
                prepare(calibrated)
                let l = try centroid(render(calibrated.stereoView(.left),0,320,180))
                let r = try centroid(render(calibrated.stereoView(.right),0,320,180))
                XCTAssertEqual(l - r, expectedDelta.x,accuracy:1.2)
                XCTAssertEqual(expectedDelta.y,0,accuracy:1e-7)
            }
        }
        var job = StereoDelivery(settings:try XCTUnwrap(p.camera.multiplane?.stereo),first:0,last:2)
        let zip = folder.appendingPathComponent("eyes.zip")
        let n = try job.write(p,to:zip,prepare:prepare,render:render,progress:{ _ in })
        XCTAssertEqual(n,6)
        let entries = try ZipReader.read(Data(contentsOf:zip))
        let a = try XCTUnwrap(entries.first { $0.name == "left/frame_00000000.tiff" })
        let b = try XCTUnwrap(entries.first { $0.name == "right/frame_00000000.tiff" })
        XCTAssertNotEqual(a.data,b.data)
        let image = try XCTUnwrap(CGImageSourceCreateWithData(a.data as CFData,nil))
        XCTAssertEqual(CGImageSourceCreateImageAtIndex(image,0,nil)?.width,320)
        job.output = .mov; job.settings.layout = .sideBySide
        let mov = folder.appendingPathComponent("pair.mov")
        try job.write(p,to:mov,prepare:prepare,render:render,progress:{ _ in })
        let movie = AVURLAsset(url:mov)
        let tracks = try await movie.loadTracks(withMediaType:.video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size,CGSize(width:640,height:180))
        let duration = try await movie.load(.duration)
        XCTAssertEqual(duration.seconds,3.0/24,accuracy:0.00001)
        let generator = AVAssetImageGenerator(asset:movie)
        let first = try await generator.image(at:.zero)
        XCTAssertEqual(first.image.width,640)
    }

    func testSharpCrossDepthNestedAlphaUsesTheActualEye() throws {
        var p = Project(name:"Cross-depth stereo alpha")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 1
        p.transparentBackground = true
        p.camera.multiplane = MultiplaneCamera(aperture:0,perspective:0.65)
        func plate(_ name:String,_ depth:Double,_ order:Int,_ left:Double,_ right:Double,
                   opacity:Double, visible:Bool = true) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:
                Shapes.rect(Rect(minX:left,minY:44,maxX:right,maxY:136)))])
            var layer = Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
            layer.planeDistance = depth
            layer.anim.opacity.setKey(time:0,value:opacity)
            return layer
        }
        let raw = plate("Hidden raw trim",16,0,104,211,opacity:1,visible:false)
        let near = plate("Near original",5,1,80,184,opacity:0.7)
        let auxNear = plate("Unused A child",6,2,38,45,opacity:0,visible:false)
        let mid = plate("Nested consumer",12,3,96,237,opacity:0.9)
        let auxMid = plate("Unused B child",6,4,47,54,opacity:0,visible:false)
        let cover = plate("Delivered red",8,5,34,286,opacity:0.85)
        p.layers = [raw,near,auxNear,mid,auxMid,cover]
        let a = try GroupCompositeEdit.create(name:"Hidden matte A",members:[near.id,auxNear.id],in:&p)
        let b = try GroupCompositeEdit.create(name:"Hidden matte B",members:[mid.id,auxMid.id],in:&p)
        try GroupCompositeEdit.apply(target:a,isolate:true,blend:.normal,opacity:0.65,at:0,in:&p)
        try GroupCompositeEdit.apply(target:b,isolate:true,blend:.normal,opacity:0.75,at:0,in:&p)
        try MaskStackEdit.apply(.set(target:a,entries:[.init(source:raw.id,opacity:0.8)]),in:&p)
        try MaskStackEdit.apply(.set(target:mid.id,entries:[.init(source:a,composited:true)]),in:&p)
        try MaskStackEdit.apply(.set(target:cover.id,entries:[.init(source:b,opacity:0.72,composited:true)]),in:&p)
        let ai = try XCTUnwrap(p.layerIndex(a)), bi = try XCTUnwrap(p.layerIndex(b))
        p.layers[ai].visible = false
        p.layers[bi].visible = false
        try StereoEdit.set(baselineMM:380,convergenceM:9,layout:.pair,swapEyes:false).apply(to:&p)
        let renderer = try XCTUnwrap(Renderer.make())

        for pinhole in [false,true] {
            var master = p
            if pinhole { try Camera3DEdit.enable(true).apply(to:&master,at:0) }
            let reopened = try ProjectFile.decode(JSONEncoder().encode(master))
            XCTAssertEqual(reopened,master)
            renderer.prepare(project:reopened,streamingShotAssets:true)

            func row(_ eye:StereoEye) throws -> [UInt8] {
                let view = try reopened.stereoView(eye)
                let pixels = try renderer.renderStereoBGRA(project:view,time:0,width:320,height:180)
                XCTAssertEqual(pixels.count,320*180*4)
                return (0..<320).map { pixels[(90*320+$0)*4+3] }
            }
            func expected(_ x:Double,_ eye:StereoEye) -> Double {
                func inside(_ z:Double,_ left:Double,_ right:Double) -> Bool {
                    let offset = Double(eye.rawValue)*0.19
                    let shift = (160 * sqrt(3.0))*offset*(1/9.0 - 1/z)
                    let scale = pinhole ? 10/z : 1 + 0.65*(10/z - 1)
                    let original = 160 + (x-160-shift)/scale
                    return left <= original && original < right
                }
                guard inside(5,80,184), inside(16,104,211), inside(12,96,237),
                      inside(8,34,286) else { return 0 }
                return 255*0.7*0.65*0.8*0.9*0.75*0.85*0.72
            }
            let left = try row(.left), right = try row(.right)
            XCTAssertEqual(try row(.left),left,"the right-eye atlas must not leak into the next left-eye pass")
            var mismatches = 0, hitCount = 0
            for (eye,actual) in [(StereoEye.left,left),(.right,right)] {
                for x in 2..<318 {
                    let px = Double(x)+0.5, a = expected(px,eye)
                    guard expected(px-1.2,eye) == a && expected(px+1.2,eye) == a else { continue }
                    XCTAssertEqual(Double(actual[x]),a,accuracy:5)
                    if a > 0 { hitCount += 1 }
                    if left[x] != right[x] { mismatches += 1 }
                }
            }
            XCTAssertGreaterThan(hitCount,50)
            XCTAssertGreaterThan(mismatches,3)
        }
    }

    func testProjectLinkedMeshReprojectsRealDepthForEachEye() throws {
        var p = Project(name:"Stereo mesh")
        p.canvasWidth = 480; p.canvasHeight = 270; p.duration = 1
        try Camera3DEdit.enable(true).apply(to:&p,at:0)
        var mesh = try MeshStage.make(shape:"quad",in:p)
        mesh.side = 192
        mesh.projectRadius = 0.42
        try mesh.appendObject(MeshStage.make(shape:"quad",in:p))
        var layout = try XCTUnwrap(mesh.scene)
        layout.primary = MeshStage.Spatial(position:.init(0,0.35,0.7),scale:.init(repeating:0.19))
        layout.objects[0].pose = MeshStage.Spatial(position:.init(0,-0.35,-0.8),scale:.init(repeating:0.19))
        mesh.scene = layout
        try mesh.setObjectColor(0,color:"#FF0000")
        try mesh.setObjectColor(1,color:"#0000FF")
        try mesh.bake(name:"Depth",in:&p)
        try StereoEdit.set(baselineMM:400,convergenceM:10,layout:.pair,swapEyes:false).apply(to:&p)
        let copy = try ProjectFile.decode(JSONEncoder().encode(p))
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project:copy,streamingShotAssets:true)
        func eye(_ side: StereoEye) throws -> [UInt8] {
            try renderer.renderStereoBGRA(project:copy.stereoView(side),time:0,width:480,height:270)
        }
        func centroid(_ bytes: [UInt8], channel: Int) -> Vec2 {
            var mass = 0.0, center = Vec2.zero
            for i in 0..<(480*270) {
                let j = i*4, other = channel == 2 ? 0 : 2
                if Int(bytes[j+channel]) - Int(bytes[j+other]) < 32 { continue }
                let a = Double(bytes[j+3])
                mass += a; center += Vec2(Double(i%480)+0.5,Double(i/480)+0.5)*a
            }
            XCTAssertGreaterThan(mass,1000)
            return center/max(1,mass)
        }
        let a = try eye(.left), b = try eye(.right)
        XCTAssertGreaterThan(centroid(a,channel:2).x-centroid(b,channel:2).x,1)
        XCTAssertLessThan(centroid(a,channel:0).x-centroid(b,channel:0).x,-1)
        XCTAssertEqual(centroid(a,channel:2).y,centroid(b,channel:2).y,accuracy:0.4)
        XCTAssertEqual(try eye(.left),a,"right-eye texture must not leak into the next call")
        XCTAssertEqual(copy,p)
    }
}
