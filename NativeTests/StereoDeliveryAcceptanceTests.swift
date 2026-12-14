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
