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
            try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:w,height:h))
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
}
