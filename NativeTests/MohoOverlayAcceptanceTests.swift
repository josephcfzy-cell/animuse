import Foundation
import XCTest
@testable import Animuse

final class MohoOverlayAcceptanceTests: XCTestCase {
    func testLayerScalePatchesOnlyTheExistingNativeAxisValue() throws {
        var p = Project(name:"原生缩放")
        p.fps = 24
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#ED6644",
            commands:Shapes.rect(Rect(minX:10,minY:10,maxX:55,maxY:60)))])
        var layer = Layer(name:"袖口",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        for (frame,x,y) in [(0,1.0,1.0),(24,1.3,1.4),(47,0.9,1.1)] {
            layer.anim.scaleX.setKey(time:p.frameClock.seconds(frame),value:x,easing:.linear)
            layer.anim.scaleY.setKey(time:p.frameClock.seconds(frame),value:y,easing:.linear)
        }
        p.layers = [layer]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:url) }
        let before = try MohoExchange.encode(p).bytes
        try before.write(to:url)
        let baseline = try MohoExchange.load(url).project
        var edited = baseline
        let key = try XCTUnwrap(edited.layers[0].anim.scaleX.keys.firstIndex(where:{ $0.time == 1 }))
        edited.layers[0].anim.scaleX.keys[key].value = 1.55
        let patch = try MohoOverlay.preview(edited,original:url)
        XCTAssertEqual(patch.receipt.changedValues,1)
        func channel(_ bytes:Data) throws -> [String:Any] {
            let (_, tree, _) = try MohoExchange.prepared(bytes)
            let layers = try XCTUnwrap(tree["layers"] as? [[String:Any]])
            let stored = try XCTUnwrap(layers.first?["transforms"] as? [String:Any])
            return try XCTUnwrap(stored["scale"] as? [String:Any])
        }
        var expected = try channel(before)
        let frames = try XCTUnwrap(expected["when"] as? [Int])
        let whereToWrite = try XCTUnwrap(frames.firstIndex(of:25))
        var values = try XCTUnwrap(expected["val"] as? [[String:Double]])
        values[whereToWrite]["x"] = 1.55
        expected["val"] = values
        XCTAssertEqual(NSDictionary(dictionary:try channel(patch.output.bytes)),NSDictionary(dictionary:expected))
        let restored = try MohoExchange.decode(patch.output.bytes,name:"回读").project.layers[0]
        XCTAssertEqual(restored.anim.scaleX.keys.map(\.time),baseline.layers[0].anim.scaleX.keys.map(\.time))
        XCTAssertEqual(restored.anim.scaleX.value(at:1),1.55,accuracy:1e-8)
        XCTAssertEqual(restored.anim.scaleY.keys.map(\.value),baseline.layers[0].anim.scaleY.keys.map(\.value))
        XCTAssertEqual(try Data(contentsOf:url),before)
    }

    func testSparseMirroredScaleKeepsNativeFlipAndAnimatedZ() throws {
        var p = Project(name:"镜像缩放")
        p.fps = 24; p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#ED6644",
            commands:Shapes.rect(Rect(minX:10,minY:10,maxX:55,maxY:60)))])
        var layer = Layer(name:"衣袖",kind:.vector,art:art,bounds:art.bounds)
        for (frame,x,y) in [(0,1.0,1.0),(24,1.2,1.1),(47,1.35,1.25)] {
            let time = p.frameClock.seconds(frame)
            layer.anim.scaleX.setKey(time:time,value:x,easing:.linear)
            layer.anim.scaleY.setKey(time:time,value:y,easing:.linear)
        }
        p.layers = [layer]
        let (_, originalDoc, _) = try MohoExchange.prepared(MohoExchange.encode(p).bytes)
        var doc = originalDoc
        var layers = try XCTUnwrap(doc["layers"] as? [[String:Any]])
        var transforms = try XCTUnwrap(layers[0]["transforms"] as? [String:Any])
        var flip = try XCTUnwrap(transforms["flip_h"] as? [String:Any])
        flip["val"] = [true]
        transforms["flip_h"] = flip
        var scale = try XCTUnwrap(transforms["scale"] as? [String:Any])
        var values = try XCTUnwrap(scale["val"] as? [[String:Double]])
        let frames = try XCTUnwrap(scale["when"] as? [Int])
        let slot = try XCTUnwrap(frames.firstIndex(of:25))
        values[slot]["z"] = 1.45
        scale["val"] = values
        transforms["scale"] = scale
        layers[0]["transforms"] = transforms
        doc["layers"] = layers
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mohoproj")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try JSONSerialization.data(withJSONObject:doc,options:.sortedKeys)
        try bytes.write(to:original)
        var edited = try MohoExchange.load(original).project
        let key = try XCTUnwrap(edited.layers[0].anim.scaleX.keys.firstIndex(where:{ $0.time == 1 }))
        XCTAssertEqual(edited.layers[0].anim.scaleX.keys[key].value,-1.2,accuracy:1e-8)
        edited.layers[0].anim.scaleX.keys[key].value = -1.6
        let patch = try MohoOverlay.preview(edited,original:original)
        XCTAssertEqual(patch.receipt.changedValues,1)
        let (_, reviewed, _) = try MohoExchange.prepared(patch.output.bytes)
        let reviewedLayers = try XCTUnwrap(reviewed["layers"] as? [[String:Any]])
        let stored = try XCTUnwrap(reviewedLayers[0]["transforms"] as? [String:Any])
        let keptFlip = try XCTUnwrap(stored["flip_h"] as? [String:Any])
        XCTAssertEqual(NSDictionary(dictionary:keptFlip),NSDictionary(dictionary:flip))
        let updatedScale = try XCTUnwrap(stored["scale"] as? [String:Any])
        values[slot]["x"] = 1.6
        XCTAssertEqual(updatedScale["val"] as? [[String:Double]],values)
        XCTAssertEqual(updatedScale["when"] as? [Int],frames)
        XCTAssertEqual(patch.output.preview.project.layers[0].anim.scaleX.value(at:1),-1.6,accuracy:1e-8)
        var newClock = edited
        newClock.layers[0].anim.scaleX.setKey(time:0.5,value:-1.3)
        XCTAssertThrowsError(try MohoOverlay.preview(newClock,original:original))

        // The importer inserts two additional X keys at pictures 12/13.
        // The independent Y clock and the native scale clock stay sparse.
        let mode = try XCTUnwrap((flip["interp"] as? [[String:Any]])?.first)
        flip["when"] = [0,13]
        flip["val"] = [false,true]
        flip["interp"] = [mode,mode]
        transforms["flip_h"] = flip
        layers[0]["transforms"] = transforms
        doc["layers"] = layers
        let source = try JSONSerialization.data(withJSONObject:doc,options:.sortedKeys)
        try source.write(to:original)
        let imported = try MohoExchange.load(original).project
        var dynamic = imported
        let lastX = try XCTUnwrap(dynamic.layers[0].anim.scaleX.keys.indices.last)
        let middleY = try XCTUnwrap(dynamic.layers[0].anim.scaleY.keys.firstIndex(where:{ $0.time == 1 }))
        XCTAssertEqual(dynamic.layers[0].anim.scaleX.keys.count,dynamic.layers[0].anim.scaleY.keys.count+2)
        XCTAssertEqual(dynamic.layers[0].anim.scaleX.keys[lastX].value,-1.35,accuracy:1e-8)
        dynamic.layers[0].anim.scaleX.keys[lastX].value = -1.75
        dynamic.layers[0].anim.scaleY.keys[middleY].value = 1.4
        let result = try MohoOverlay.preview(dynamic,original:original)
        XCTAssertEqual(result.receipt.changedValues,2)
        let (_, finalDoc, _) = try MohoExchange.prepared(result.output.bytes)
        let finalLayers = try XCTUnwrap(finalDoc["layers"] as? [[String:Any]])
        let xf = try XCTUnwrap(finalLayers[0]["transforms"] as? [String:Any])
        XCTAssertEqual(NSDictionary(dictionary:try XCTUnwrap(xf["flip_h"] as? [String:Any])),NSDictionary(dictionary:flip))
        let updated = try XCTUnwrap(xf["scale"] as? [String:Any])
        var expected = try XCTUnwrap(scale["val"] as? [[String:Double]])
        expected[expected.count-1]["x"] = 1.75
        expected[slot]["y"] = 1.4
        XCTAssertEqual(updated["val"] as? [[String:Double]],expected)
        XCTAssertEqual(updated["when"] as? [Int],frames)
        var synthetic = dynamic
        let inserted = try XCTUnwrap(synthetic.layers[0].anim.scaleX.keys.firstIndex(where:{ $0.time == 0.5 }))
        synthetic.layers[0].anim.scaleX.keys[inserted].value = -1.9
        XCTAssertThrowsError(try MohoOverlay.preview(synthetic,original:original))
        var changedGrid = imported
        changedGrid.layers[0].anim.scaleY.setKey(time:0.25,value:1.4)
        XCTAssertThrowsError(try MohoOverlay.preview(changedGrid,original:original))
        XCTAssertEqual(try Data(contentsOf:original),source)
    }

    func testLayerRotationPatchesAnExistingNativeValueWithoutResampling() throws {
        var p = Project(name:"原生旋转")
        p.fps = 24
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"ED6644",commands:Shapes.rect(Rect(minX:10,minY:10,maxX:55,maxY:60)))])
        var layer = Layer(name:"袖口",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        layer.anim.rotation.keys = [.init(time:0,value:4,easing:.linear),
                                    .init(time:1,value:30,easing:.linear),
                                    .init(time:47.0/24,value:10,easing:.linear)]
        p.layers = [layer]
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:original)
        let baseline = try MohoExchange.load(original).project
        var edited = baseline
        let key = try XCTUnwrap(edited.layers[0].anim.rotation.keys.firstIndex(where:{ $0.time > 0 }))
        edited.layers[0].anim.rotation.keys[key].value += 12
        let patch = try MohoOverlay.preview(edited,original:original)
        XCTAssertEqual(patch.receipt.changedValues,1)
        XCTAssertEqual(patch.receipt.sampledFrames,0)
        let next = try MohoExchange.decode(patch.output.bytes,name:"回读").project.layers[0].anim.rotation.keys
        XCTAssertEqual(next.map(\.time),baseline.layers[0].anim.rotation.keys.map(\.time))
        XCTAssertEqual(next[key].value,edited.layers[0].anim.rotation.keys[key].value,accuracy:1e-7)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
    }

    func testExistingOpacityAndCameraZoomKeysKeepTheirSourceClocks() throws {
        var p = Project(name:"原生透明度和变焦")
        p.fps = 24
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#ED6644",
            commands:Shapes.rect(Rect(minX:10,minY:10,maxX:55,maxY:60)))])
        var layer = Layer(name:"前景",kind:.vector,art:art,bounds:art.bounds)
        for (frame,opacity,zoom) in [(0,0.8,1.0),(24,0.6,1.2),(47,0.9,1.05)] {
            let time = p.frameClock.seconds(frame)
            layer.anim.opacity.setKey(time:time,value:opacity,easing:.linear)
            p.camera.zoom.setKey(time:time,value:zoom,easing:.linear)
        }
        p.layers = [layer]
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:original)
        let baseline = try MohoExchange.load(original).project
        var edited = baseline
        let opacity = try XCTUnwrap(edited.layers[0].anim.opacity.keys.firstIndex(where:{ $0.time == 1 }))
        let zoom = try XCTUnwrap(edited.camera.zoom.keys.firstIndex(where:{ $0.time == 1 }))
        edited.layers[0].anim.opacity.keys[opacity].value = 0.43
        edited.camera.zoom.keys[zoom].value = 1.32
        let patch = try MohoOverlay.preview(edited,original:original)
        XCTAssertEqual(patch.receipt.changedValues,2)
        XCTAssertEqual(patch.receipt.sampledFrames,0)
        let saved = try MohoExchange.decode(patch.output.bytes,name:"回读").project
        XCTAssertEqual(saved.layers[0].anim.opacity.keys.map(\.time),baseline.layers[0].anim.opacity.keys.map(\.time))
        XCTAssertEqual(saved.camera.zoom.keys.map(\.time),baseline.camera.zoom.keys.map(\.time))
        XCTAssertEqual(saved.layers[0].anim.opacity.value(at:1),0.43,accuracy:1e-8)
        XCTAssertEqual(saved.camera.zoom.value(at:1),1.32,accuracy:1e-8)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
    }

    func testSparseLayerTranslationPreservesAnimatedZAndSetup() throws {
        var p = Project(name:"原生图层纵深")
        p.fps = 24
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#EE5566",
            commands:Shapes.rect(Rect(minX:8,minY:9,maxX:98,maxY:76)))])
        var layer = Layer(name:"窗框",kind:.vector,art:art,bounds:art.bounds)
        for frame in [0,24,47] {
            let time = p.frameClock.seconds(frame)
            layer.anim.x.setKey(time:time,value:Double(frame),easing:.linear)
            layer.anim.y.setKey(time:time,value:Double(frame)*2,easing:.linear)
        }
        p.layers = [layer]
        let (_, document, _) = try MohoExchange.prepared(MohoExchange.encode(p).bytes)
        var doc = document
        var layers = try XCTUnwrap(doc["layers"] as? [[String:Any]])
        var xf = try XCTUnwrap(layers[0]["transforms"] as? [String:Any])
        var channel = try XCTUnwrap(xf["translation"] as? [String:Any])
        let frames = try XCTUnwrap(channel["when"] as? [Int])
        let slot = try XCTUnwrap(frames.firstIndex(of:25))
        var positions = try XCTUnwrap(channel["val"] as? [[String:Double]])
        positions[slot]["z"] = -0.75
        channel["val"] = positions
        xf["translation"] = channel
        layers[0]["transforms"] = xf
        doc["layers"] = layers
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mohoproj")
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = try JSONSerialization.data(withJSONObject:doc,options:.sortedKeys)
        try bytes.write(to:url)
        var edit = try MohoExchange.load(url).project
        let middle = try XCTUnwrap(edit.layers[0].anim.y.keys.firstIndex { $0.time == 1 })
        edit.layers[0].anim.y.keys[middle].value = edit.canvasHeight/8
        let result = try MohoOverlay.preview(edit,original:url)
        XCTAssertEqual(result.receipt.changedValues,1)
        let (_, reviewed, _) = try MohoExchange.prepared(result.output.bytes)
        let rows = try XCTUnwrap(reviewed["layers"] as? [[String:Any]])
        let transforms = try XCTUnwrap(rows[0]["transforms"] as? [String:Any])
        let stored = try XCTUnwrap(transforms["translation"] as? [String:Any])
        positions[slot]["y"] = -0.25
        channel["val"] = positions
        XCTAssertEqual(NSDictionary(dictionary:stored),NSDictionary(dictionary:channel))
        edit.layers[0].anim.x.setKey(time:0.5,value:300,easing:.linear)
        XCTAssertThrowsError(try MohoOverlay.preview(edit,original:url))
        XCTAssertEqual(try Data(contentsOf:url),bytes)
    }

    func testSparseCameraPanAndZoomPreserveAnimatedDepth() throws {
        var p = Project(name:"带纵深的原生摄影机")
        p.fps = 24
        p.duration = 2
        let art = VectorArt(shapes:[VectorShape(fillHex:"#ED6644",
            commands:Shapes.rect(Rect(minX:10,minY:10,maxX:55,maxY:60)))])
        p.layers = [Layer(name:"前景",kind:.vector,art:art,bounds:art.bounds)]
        for (frame,x,y) in [(0,620.0,330.0),(24,700.0,350.0),(47,720.0,380.0)] {
            let t = p.frameClock.seconds(frame)
            p.camera.x.setKey(time:t,value:x,easing:.linear)
            p.camera.y.setKey(time:t,value:y,easing:.linear)
            p.camera.zoom.setKey(time:t,value:1.2,easing:.linear)
        }
        p.camera.useTrackCenter = true
        let (_, doc, _) = try MohoExchange.prepared(MohoExchange.encode(p).bytes)
        var fixture = doc
        var channels = try XCTUnwrap(doc["animated_values"] as? [String:Any])
        var camera = try XCTUnwrap(channels["camera_track"] as? [String:Any])
        var positions = try XCTUnwrap(camera["val"] as? [[String:Double]])
        let frames = try XCTUnwrap(camera["when"] as? [Int])
        let slot = try XCTUnwrap(frames.firstIndex(of:25))
        positions[slot]["z"] = 4.1
        camera["val"] = positions
        channels["camera_track"] = camera
        fixture["animated_values"] = channels
        let bytes = try JSONSerialization.data(withJSONObject:fixture,options:[.sortedKeys])
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mohoproj")
        defer { try? FileManager.default.removeItem(at:original) }
        try bytes.write(to:original)
        let baseline = try MohoExchange.load(original).project
        var edited = baseline
        let key = try XCTUnwrap(edited.camera.x.keys.firstIndex(where:{ $0.time == 1 }))
        edited.camera.x.keys[key].value += 32
        let zoom = try XCTUnwrap(edited.camera.zoom.keys.firstIndex(where:{ $0.time == 1 }))
        edited.camera.zoom.keys[zoom].value = 1.35
        let patch = try MohoOverlay.preview(edited,original:original)
        XCTAssertEqual(patch.receipt.changedValues,2)
        let (_, patched, _) = try MohoExchange.prepared(patch.output.bytes)
        let settings = try XCTUnwrap(patched["animated_values"] as? [String:Any])
        let stored = try XCTUnwrap(settings["camera_track"] as? [String:Any])
        let values = try XCTUnwrap(stored["val"] as? [[String:Double]])
        XCTAssertEqual(stored["when"] as? [Int],frames)
        XCTAssertEqual(values.map { $0["y"] },positions.map { $0["y"] })
        XCTAssertEqual(values.map { $0["z"] },positions.map { $0["z"] })
        let returned = patch.output.preview.project.camera
        XCTAssertEqual(returned.x.value(at:1),edited.camera.x.value(at:1),accuracy:1e-7)
        XCTAssertEqual(returned.zoom.keys.map(\.time),baseline.camera.zoom.keys.map(\.time))
        XCTAssertEqual(returned.zoom.value(at:1),1.35,accuracy:1e-8)
        let zoomBefore = try XCTUnwrap(channels["camera_zoom"] as? [String:Any])
        let zoomAfter = try XCTUnwrap(settings["camera_zoom"] as? [String:Any])
        let beforeValues = try XCTUnwrap(zoomBefore["val"] as? [Double])
        let afterValues = try XCTUnwrap(zoomAfter["val"] as? [Double])
        XCTAssertEqual(zoomBefore["when"] as? [Int],zoomAfter["when"] as? [Int])
        XCTAssertEqual(afterValues[slot],1.35*2*4.1/3.732051,accuracy:1e-9)
        XCTAssertEqual(afterValues.enumerated().filter { $0.offset != slot }.map(\.element),
                       beforeValues.enumerated().filter { $0.offset != slot }.map(\.element))
        var unsupported = edited
        unsupported.camera.zoom.setKey(time:0.5,value:1.1)
        XCTAssertThrowsError(try MohoOverlay.preview(unsupported,original:original))
        XCTAssertEqual(try Data(contentsOf:original),bytes)
    }

    /// Native acceptance, not a claim that the desktop app can open the file.
    @MainActor
    func testSourceReopenPatchAndNativePixels() throws {
        let art = VectorArt(shapes:[VectorShape(fillHex:"#EC6C45",
            commands:Shapes.polygon([Vec2(8,8),Vec2(32,8),Vec2(32,32),Vec2(8,32)]))])
        var p = Project(name:"Overlay")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 12
        p.layers = [Layer(name:"Tile",kind:.vector,art:art,pivot:Vec2(32,32),bounds:art.bounds)]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:url)
        var target = try MohoExchange.load(url).project
        XCTAssertEqual(target.mohoOrigin, PortableMedia.fingerprint(bytes))
        target.layers[0].anim.x = Track(keys:[
            .init(time:0,value:0,easing:.linear), .init(time:11.0/12,value:22,easing:.linear)])
        let saved = try ProjectFile.decode(JSONEncoder().encode(target))
        let patch = try MohoOverlay.preview(saved,original:url)
        XCTAssertEqual(patch.receipt.sampledFrames,12)
        XCTAssertEqual(patch.receipt.changedValues,3)
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        let copy = try MohoExchange.decode(patch.output.bytes,name:"Loaded").project
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:copy)
        var first: Data?
        for n in 0..<12 {
            let t = Double(n)/12
            let a = try XCTUnwrap(renderer.renderBGRA(project:saved,time:t,width:64,height:64))
            let b = try XCTUnwrap(renderer.renderBGRA(project:copy,time:t,width:64,height:64))
            XCTAssertEqual(a,b)
            if n == 0 { first = Data(a) }
            if n == 11 { XCTAssertNotEqual(first,Data(a)) }
        }
        try Data("wrong source".utf8).write(to:url)
        XCTAssertThrowsError(try MohoOverlay.preview(saved,original:url))
    }
    @MainActor
    func testSourceOutlinePreservesControlPointsAndNativePixels() throws {
        var p = Project(name:"Outline correction")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 24
        let rect = Shapes.rect(Rect(minX:16,minY:16,maxX:42,maxY:42))
        let art = VectorArt(shapes:[VectorShape(fillHex:"#D74866",strokeHex:"#102030",strokeWidth:2,commands:rect)])
        p.layers = [Layer(name:"Tile",kind:.vector,art:art,pivot:Vec2(29,29),bounds:art.bounds)]
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:original)
        let unmodified = try MohoExchange.load(original).project
        var edited = unmodified
        try VectorOutlineEdit.apply(layer:edited.layers[0].id,shape:0,colorHex:"#58C5EE",strokeWidth:8,in:&edited)
        let patch = try MohoOverlay.preview(edited,original:original)
        let reopened = try MohoExchange.decode(patch.output.bytes,name:"Reviewed").project
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        XCTAssertEqual(reopened.layers[0].art?.shapes[0].commands,unmodified.layers[0].art?.shapes[0].commands)
        XCTAssertEqual(reopened.layers[0].art?.shapes[0].strokeHex,"#58C5EE")
        XCTAssertEqual(reopened.layers[0].art?.shapes[0].strokeWidth,8)
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project:edited)
        let expected = try XCTUnwrap(renderer.renderBGRA(project:edited,time:0,width:64,height:64))
        renderer.prepare(project:reopened)
        let patched = try XCTUnwrap(renderer.renderBGRA(project:reopened,time:0,width:64,height:64))
        renderer.prepare(project:unmodified)
        let originalPicture = try XCTUnwrap(renderer.renderBGRA(project:unmodified,time:0,width:64,height:64))
        XCTAssertEqual(expected,patched)
        XCTAssertNotEqual(originalPicture,patched)
    }


    /// Real Metal/Apple gate; the portable chat suite cannot satisfy this.
    @MainActor
    func testReviewedPointBindingPreservesOriginalAndMetalPixels() async throws {
        var p = Project(name:"Rig witness")
        p.canvasWidth = 128; p.canvasHeight = 96; p.duration = 1; p.fps = 24
        p.transparentBackground = true
        var push = Bone(name:"Push",head:Vec2(32,32),length:20)
        let base = Bone(name:"Base",head:Vec2(16,32),length:40)
        push.anim.x.setKey(time:0,value:0,easing:.linear)
        push.anim.x.setKey(time:23.0/24,value:32,easing:.linear)
        p.bones = [base,push]
        let art = VectorArt(shapes:[VectorShape(fillHex:"#ED4762",commands:Shapes.polygon([
            Vec2(16,24),Vec2(48,24),Vec2(48,72),Vec2(16,72)
        ]))])
        p.layers = [Layer(name:"Flag",kind:.vector,art:art,bounds:art.bounds,boundBoneIDs:[base.id],bindingMode:.smooth)]
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:original)
        let before = try MohoExchange.load(original).project
        let prompt = "逐点绑定 Flag 形状0 节点1,2 到 Push；逐点释放 Flag 形状0 节点3"
        let plan = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:before))
        let draft = await PreparedPlan.prepareForEditor(plan,project:before,at:0)
        let epoch = UUID()
        var history = History()
        let review = try XCTUnwrap(StudioReview(draft,original:before,epoch:epoch,revision:1,
            request:prompt,at:0,inChat:true,wasPlaying:false))
        let accepted = try XCTUnwrap(review.accept(current:before,time:0,epoch:epoch,revision:1,history:&history))
        XCTAssertEqual(history.undo(current:accepted,time:0)?.0,before)
        let saved = try ProjectFile.decode(JSONEncoder().encode(accepted))
        let patch = try MohoOverlay.preview(saved,original:original)
        XCTAssertEqual(patch.receipt.changedValues,3)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        let reopened = try MohoExchange.decode(patch.output.bytes,name:"Copy").project
        let renderer = try XCTUnwrap(Renderer.make())
        func image(_ project: Project, _ f: Int) throws -> [UInt8] {
            renderer.prepare(project:project)
            return try XCTUnwrap(renderer.renderBGRA(project:project,time:Double(f)/24,width:128,height:96))
        }
        let probe = (48*128+63)*4+3
        XCTAssertLessThan(try image(before,23)[probe],8)
        XCTAssertGreaterThan(try image(reopened,23)[probe],245)
        for f in 0..<24 { XCTAssertEqual(try image(saved,f),try image(reopened,f)) }
    }

    @MainActor
    func testReviewedOrderAndLongerTailMatchNativeFrames() async throws {
        var p = Project(name:"Order witness")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 1; p.fps = 24
        func tile(_ name:String, _ fill:String, _ order:Int) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:fill,commands:Shapes.rect(
                Rect(minX:16,minY:16,maxX:48,maxY:48)))])
            return Layer(name:name,kind:.vector,order:order,art:art,pivot:Vec2(32,32),bounds:art.bounds)
        }
        p.layers = [tile("红方","#FF0000",0),tile("蓝方","#0000FF",1)]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:url) }
        let bytes = try MohoExchange.encode(p).bytes
        try bytes.write(to:url)
        let input = try ChatAttachment([PortableMediaFiles.snapshot(url)])
        let stage = try await ChatAttachmentImporter.apple.stage([input],project:Project(),time:0,
            filmSeconds:nil,audioDirectory:FileManager.default.temporaryDirectory)
        let source = stage.project
        XCTAssertEqual(source.mohoOrigin,PortableMedia.fingerprint(bytes))
        let request = "调整层序 红方 置顶；延长片长 36帧"
        let plan = try await BuiltInPlannerService().plan(prompt:request,context:PlannerContext(project:source))
        XCTAssertEqual(plan.actions.map(\.preset),["layer_order","extend_reel"])
        let proposal = await PreparedPlan.prepareForEditor(plan,project:source,at:0)
        let epoch = UUID()
        let review = try XCTUnwrap(StudioReview(proposal,original:source,epoch:epoch,revision:1,
            request:request,at:0,inChat:true,wasPlaying:false))
        var history = History()
        XCTAssertNil(review.accept(current:source,time:0,epoch:epoch,revision:2,history:&history))
        XCTAssertFalse(history.canUndo)
        let edited = try XCTUnwrap(review.accept(current:source,time:0,epoch:epoch,revision:1,history:&history))
        XCTAssertEqual(history.undo(current:edited,time:0)?.0,source)
        let preview = try MohoOverlay.preview(edited,original:url)
        let copy = try MohoExchange.decode(preview.output.bytes,name:"Copy").project
        XCTAssertEqual(preview.receipt.changedValues,2)
        XCTAssertEqual(copy.duration,1.5)
        XCTAssertEqual(copy.layers.map(\.id),[p.layers[1].id,p.layers[0].id])
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        let renderer = try XCTUnwrap(Renderer.make())
        func frame(_ project:Project,_ index:Int) throws -> [UInt8] {
            renderer.prepare(project:project)
            return try XCTUnwrap(renderer.renderBGRA(project:project,time:Double(index)/24,width:64,height:64))
        }
        let pixel = (32*64+32)*4
        XCTAssertGreaterThan(try frame(source,0)[pixel],245)
        XCTAssertGreaterThan(try frame(copy,35)[pixel+2],245)
        for i in 0..<36 { XCTAssertEqual(try frame(copy,i),try frame(edited,i)) }
    }

    @MainActor
    func testChatAttachmentFrameHandleMainlineMatchesMetalReadback() async throws {
        var p = Project(name:"帆绘测试")
        p.canvasWidth = 160; p.canvasHeight = 100
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.duration = p.frameClock.seconds(48)
        let art = VectorArt(shapes:[VectorShape(fillHex:"#41B6A0",strokeHex:"#132F4C",strokeWidth:2,commands:[
            .move(Vec2(20,60)),.cubic(c1:Vec2(50,16),c2:Vec2(102,20),to:Vec2(137,60)),
            // Three independent anchors: with only two, native chord bisectors
            // collapse and the clean writer legitimately falls back to lines.
            .cubic(c1:Vec2(126,84),c2:Vec2(95,92),to:Vec2(78,86)),
            .cubic(c1:Vec2(63,89),c2:Vec2(36,89),to:Vec2(20,60)),.close
        ])])
        let layer = Layer(name:"蓝帆 · 前片",kind:.vector,art:art,pivot:art.bounds.center,bounds:art.bounds)
        p.layers = [layer]
        let bytes = try MohoExchange.encode(p).bytes
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".moho")
        defer { try? FileManager.default.removeItem(at:original) }
        try bytes.write(to:original)
        let input = try ChatAttachment([PortableMediaFiles.snapshot(original)])
        let stage = try await ChatAttachmentImporter.apple.stage([input],project:Project(),time:0,
            filmSeconds:nil,audioDirectory:FileManager.default.temporaryDirectory)
        let initial = stage.project
        XCTAssertEqual(initial.layers.first?.art?.pointTopology,["MCCCZ"])
        let prompt = "第24帧 矢量点 蓝帆 · 前片 0:1 入柄 偏移 -7,18"
        let vm = AppModel()
        vm.project = initial
        vm.currentTime = p.frameClock.seconds(40)
        await vm.sendChat(prompt)
        let review = try XCTUnwrap(vm.pendingStudioReview)
        XCTAssertEqual(review.plan.actions.map(\.preset),["point_key"])
        XCTAssertEqual(review.initialTime,p.frameClock.seconds(24))
        XCTAssertEqual(vm.project,initial)
        vm.finishStudioReview(review,apply:true)
        let target = vm.project
        XCTAssertNotEqual(target,initial)
        XCTAssertNotNil(target.layers[0].pointAnimation?.key(at:p.frameClock.seconds(24)))
        vm.undo()
        XCTAssertEqual(vm.project,initial)
        let result = try MohoOverlay.preview(target,original:original)
        let copy = try MohoExchange.decode(result.output.bytes,name:target.name).project
        XCTAssertEqual(copy.frameClock,p.frameClock)
        XCTAssertEqual(try Data(contentsOf:original),bytes)
        let render = try XCTUnwrap(Renderer.make())
        func pixels(_ project:Project,_ frame:Int)throws ->[UInt8] {
            render.prepare(project:project)
            return try XCTUnwrap(render.renderBGRA(project:project,time:project.frameClock.seconds(frame),width:160,height:100))
        }
        XCTAssertNotEqual(try pixels(initial,24),try pixels(target,24))
        for f in [0,1,12,24,47] {
            XCTAssertEqual(try pixels(copy,f),try pixels(target,f))
        }
    }

}
