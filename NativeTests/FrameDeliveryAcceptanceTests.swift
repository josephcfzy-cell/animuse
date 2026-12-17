import XCTest
import ImageIO
import CoreGraphics
import UIKit
import UniformTypeIdentifiers
@testable import Animuse

/// Hosted iOS test. The Linux controller harness cannot substitute for this.
final class FrameDeliveryAcceptanceTests: XCTestCase {
    /// Exercise Metal, PNG, ImageIO and the exact iOS dictionary, but never
    /// inspect or replace the test device's current pasteboard.
    @MainActor
    func testCopyRenderedFrameFromAgentUsesReviewedPixels() async throws {
        let vm = AppModel()
        var p = Project(name:"Private render")
        p.canvasWidth = 160; p.canvasHeight = 96; p.fps = 24; p.duration = 2
        p.transparentBackground = true
        let art = VectorArt(shapes:[VectorShape(fillHex:"#FF0000",commands:
            Shapes.rect(Rect(minX:10,minY:10,maxX:70,maxY:70)))])
        var layer = Layer(name:"Animated red",kind:.vector,art:art,bounds:art.bounds)
        layer.anim.x.setKey(time:0,value:0,easing:.linear)
        layer.anim.x.setKey(time:1,value:48)
        p.layers = [layer]
        vm.project = p
        vm.currentTime = 0.52
        vm.plannerKind = .builtin
        await vm.sendChat("Agent：复制当前渲染帧")
        let ticket = try XCTUnwrap(vm.pendingStudioHandoff)
        guard case .copyFrame(let job) = ticket.kind else { return XCTFail("Expected clipboard review") }
        XCTAssertEqual(job.frame,12)
        XCTAssertEqual(job.time,0.5,accuracy:1e-12)
        let preview = try await vm.renderFrameCopyPreview(ticket)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(preview.png as CFData,nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
        XCTAssertEqual(image.width,160); XCTAssertEqual(image.height,96)
        XCTAssertEqual(image.bitsPerComponent,8)
        var rgba = [UInt8](repeating:0,count:160*96*4)
        try rgba.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            let context = try XCTUnwrap(CGContext(data:bytes.baseAddress,width:160,height:96,bitsPerComponent:8,
                bytesPerRow:160*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info))
            context.draw(image,in:CGRect(x:0,y:0,width:160,height:96))
        }
        // At F12 the x-offset is +24, so the shape spans x=34…94.
        XCTAssertEqual(rgba[(48*160+20)*4+3],0)
        XCTAssertGreaterThan(rgba[(48*160+84)*4],220)
        XCTAssertEqual(rgba[(48*160+84)*4+3],255)
        XCTAssertEqual(vm.project,p)
        var writes = 0
        let start = Date()
        let accepted = vm.commitFrameCopy(ticket,preview:preview,foreground:true) { png, deadline in
            FrameCopyPasteboard.write(png,until:deadline) { items,options in
                writes += 1
                XCTAssertEqual(items.count,1)
                XCTAssertEqual(items.first?.count,1)
                XCTAssertEqual(items.first?[UTType.png.identifier] as? Data,preview.png)
                XCTAssertEqual(options.count,2)
                XCTAssertEqual(options[.localOnly] as? Bool,true)
                XCTAssertEqual(options[.expirationDate] as? Date,deadline)
                XCTAssertGreaterThanOrEqual(deadline,start.addingTimeInterval(300))
                XCTAssertLessThanOrEqual(deadline,Date().addingTimeInterval(300))
            }
        }
        XCTAssertTrue(accepted)
        XCTAssertEqual(writes,1)
        XCTAssertNil(vm.pendingStudioHandoff)
        XCTAssertFalse(vm.commitFrameCopy(ticket,preview:preview,foreground:true) { _,_ in XCTFail("replayed") })
        XCTAssertEqual(vm.project,p)
    }

    func testNativeFrameRangeAndBitmaps() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var p = Project(name: "Frames")
        p.canvasWidth = 160; p.canvasHeight = 96; p.fps = 24; p.duration = 2
        p.transparentBackground = true
        let art = VectorArt(shapes: [VectorShape(fillHex: "#FF0000", commands:
            Shapes.rect(Rect(minX: 10, minY: 10, maxX: 70, maxY: 70)))])
        var layer = Layer(name: "Red", kind: .vector, art: art, bounds: art.bounds)
        layer.anim.x.setKey(time: 0, value: 0, easing: .linear)
        layer.anim.x.setKey(time: 1, value: 48)
        p.layers = [layer]
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        for kind in FrameFormat.allCases {
            let request = FrameDeliveryRecipe(format: kind, sequence: true, from: 11, through: 13)
            let url = folder.appendingPathComponent(kind.rawValue + ".zip")
            let count = try request.write(project:p, playhead:0, to:url, prepare:{ project in
                XCTAssertNotEqual(kind, .svg)
                renderer.prepare(project:project,streamingShotAssets:true)
            },render:{ project,t,w,h in
                let bgra = try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:w,height:h))
                XCTAssertEqual(bgra[(30*w + 50)*4 + 2],255)
                XCTAssertEqual(bgra[(30*w + 10)*4 + 3],0)
                return bgra
            },progress:{ _ in })
            XCTAssertEqual(count, 3)
            let entries = try ZipReader.read(Data(contentsOf:url))
            XCTAssertEqual(entries.map(\.name), (11...13).map { "frame_000\($0).\(kind.rawValue)" })
            let frame = try XCTUnwrap(entries.dropFirst().first?.data)
            switch kind {
            case .svg:
                let xml = String(decoding:frame,as:UTF8.self)
                XCTAssertTrue(xml.contains("data-frame=\"12\""))
                XCTAssertTrue(xml.contains("matrix(1 0 0 1 24 0)"))
            case .tga:
                XCTAssertEqual(Array(frame.prefix(3)), [0,0,2])
                XCTAssertEqual(frame[18 + (30*160 + 50)*4 + 2],255)
                XCTAssertEqual(frame[18 + (30*160 + 10)*4 + 3],0)
            default:
                let source = try XCTUnwrap(CGImageSourceCreateWithData(frame as CFData, nil))
                let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
                XCTAssertEqual(image.width,160); XCTAssertEqual(image.height,96)
            }
        }

        // Camera-aware SVG delivery must not invoke the raster backend.
        var tilted = p
        try Camera3DEdit.key(.orbitYaw,-20).apply(to:&tilted,at:0)
        try Camera3DEdit.key(.orbitYaw,20).apply(to:&tilted,at:1)
        let command = try XCTUnwrap(StudioTool.localPlan("导出透明透视 SVG 序列 11 到 13 帧")?.actions.first)
        XCTAssertThrowsError(try StudioHandoff.resolve(command,project:p))
        guard case .frames(let intent) = try StudioHandoff.resolve(command,project:tilted) else {
            return XCTFail("Missing perspective SVG review")
        }
        let projected = try XCTUnwrap(intent.recipe)
        XCTAssertTrue(projected.requirePerspective && intent.explanation.contains("近裁面"))
        let destination = folder.appendingPathComponent("tilted.zip")
        let count = try projected.write(project:tilted, playhead:0, to:destination,
            prepare:{ _ in XCTFail("Unexpected raster preparation") },
            render:{ _,_,_,_ in XCTFail("Unexpected GPU readback"); return [] },progress:{ _ in })
        XCTAssertEqual(count,3)
        let drawings = try ZipReader.read(Data(contentsOf:destination))
        XCTAssertEqual(drawings.map(\.name),(11...13).map { "frame_000\($0).svg" })
        XCTAssertEqual(Set(drawings.map(\.data)).count,3)
        for item in drawings {
            let xml = String(decoding:item.data,as:UTF8.self)
            XCTAssertTrue(xml.contains("<path") && !xml.contains("<image") && !xml.contains("<script"))
        }

        var prism = tilted
        prism.layers[0].art?.shapes[0].gradient = Gradient(fromHex:"#211045",toHex:"#2AD080",angleDeg:18)
        let paintedCommand = try XCTUnwrap(StudioTool.localPlan("导出透明透视渐变 SVG 序列 11 到 13 帧")?.actions.first)
        guard case .frames(let review) = try StudioHandoff.resolve(paintedCommand,project:prism) else {
            return XCTFail("Missing perspective gradient SVG review")
        }
        XCTAssertTrue(review.explanation.contains("渐变"))
        let painted = try XCTUnwrap(review.recipe)
        XCTAssertEqual(painted,projected)
        let archive = folder.appendingPathComponent("painted.zip")
        XCTAssertEqual(try painted.write(project:prism,playhead:0,to:archive,
            prepare:{ _ in XCTFail("Unexpected raster preparation") },
            render:{ _,_,_,_ in XCTFail("Unexpected GPU readback"); return [] },progress:{ _ in }),3)
        let gradients = try ZipReader.read(Data(contentsOf:archive))
        XCTAssertEqual(gradients.count,3)
        for item in gradients {
            let xml = String(decoding:item.data,as:UTF8.self)
            XCTAssertTrue(xml.contains("<linearGradient") && xml.contains("<clipPath") &&
                          xml.contains("gradientTransform=") && !xml.contains("<image"))
        }

        var edge = tilted
        var stops = try XCTUnwrap(PaintEdgeEdit.inserting(in:[.init(offset:0,hex:"#FF0000"),
                                                .init(offset:1,hex:"#0000FF")],after:0)).stops
        let id = edge.layers[0].id
        try edge.setPaintStyle(layerID:id,shape:0,name:"切分",gradient:Gradient(stops:stops,start:.zero,end:.unitX))
        PaintEdgeEdit.move(in:&stops,at:2,to:0.75)
        try edge.setPaintStyle(layerID:id,shape:0,name:"切分",gradient:Gradient(stops:stops,start:.zero,end:.unitX),time:1)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(edge))
        XCTAssertEqual(reopened,edge)
        let edgeCommand = try XCTUnwrap(StudioTool.localPlan("导出透明透视硬切渐变 SVG 序列 11 到 13 帧")?.actions.first)
        guard case .frames(let reviewCut) = try StudioHandoff.resolve(edgeCommand,project:reopened) else {
            return XCTFail("Missing hard-edge SVG proposal")
        }
        let edgeRecipe = try XCTUnwrap(reviewCut.recipe)
        XCTAssertEqual(edgeRecipe,projected)
        let cutURL = folder.appendingPathComponent("cut.zip")
        XCTAssertEqual(try edgeRecipe.write(project:reopened,playhead:0,to:cutURL,
            prepare:{ _ in XCTFail("Unexpected raster preparation") },
            render:{ _,_,_,_ in XCTFail("Unexpected GPU readback"); return [] },progress:{ _ in }),3)
        let files = try ZipReader.read(Data(contentsOf:cutURL))
        let midSVG = String(decoding:try XCTUnwrap(files.dropFirst().first).data,as:UTF8.self)
        XCTAssertEqual(midSVG.components(separatedBy:"<stop offset=\"0.625\"").count-1,2)
        XCTAssertFalse(midSVG.contains("<image"))
        // Native preview uses CoreGraphics/Metal rather than SVG markup.
        renderer.prepare(project:reopened,streamingShotAssets:true)
        let bytes = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0.5,width:160,height:96))
        let insideRed = 4 * (40*160+50), insideBlue = 4 * (40*160+80)
        XCTAssertGreaterThan(bytes[insideRed+2],220)
        XCTAssertLessThan(bytes[insideRed],35)
        XCTAssertGreaterThan(bytes[insideBlue],220)
        XCTAssertLessThan(bytes[insideBlue+2],35)

        // Exercise the real GPU worker with non-default encodings, not
        // merely the synthetic host rows. Some legacy BMP readers ignore
        // V4 alpha; catch that specifically in Apple's actual ImageIO.
        for (kind, profile) in [(FrameFormat.bmp, FrameProfile.bmp32),
                                (.tga,.tgaRLE),(.tiff,.tiffPackBits),(.tiff,.tiff16),(.tiff,.tiff16PackBits)] {
            let request = FrameDeliveryRecipe(format:kind, sequence:true, from:11, through:13,
                                              transparent:true, profile:profile)
            let url = folder.appendingPathComponent(profile.rawValue + ".zip")
            let count = try request.write(project:p, playhead:0, to:url, prepare:{
                renderer.prepare(project:$0,streamingShotAssets:true)
            }, render:{ project,t,w,h in
                try XCTUnwrap(renderer.renderBGRA(project:project,time:t,width:w,height:h))
            },progress:{ _ in })
            XCTAssertEqual(count,3)
            let entries = try ZipReader.read(Data(contentsOf:url))
            XCTAssertEqual(entries.map(\.name), (11...13).map { "frame_000\($0).\(kind.rawValue)" })
            let frame = try XCTUnwrap(entries.dropFirst().first?.data)
            if kind == .tga {
                XCTAssertEqual(Array(frame.prefix(3)),[0,0,10])
                XCTAssertEqual(frame[17],0x28)
                XCTAssertLessThan(frame.count,18+160*96*4)
                continue // ImageIO has no guaranteed TGA decoder.
            }
            let source = try XCTUnwrap(CGImageSourceCreateWithData(frame as CFData,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
            XCTAssertEqual(image.width,160); XCTAssertEqual(image.height,96)
            XCTAssertEqual(image.bitsPerComponent,profile.isDeep ? 16 : 8)
            var rgba = [UInt8](repeating:0,count:160*96*4)
            try rgba.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                let context = try XCTUnwrap(CGContext(data:bytes.baseAddress,width:160,height:96,bitsPerComponent:8,
                    bytesPerRow:160*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info))
                context.draw(image,in:CGRect(x:0,y:0,width:160,height:96))
            }
            XCTAssertEqual(rgba[(48*160+10)*4+3],0)
            XCTAssertGreaterThan(rgba[(48*160+50)*4],220)
            XCTAssertEqual(rgba[(48*160+50)*4+3],255)
        }
    }
}
