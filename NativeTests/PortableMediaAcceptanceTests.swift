import XCTest
@preconcurrency import AVFoundation
@testable import Animuse

/// Hosted iOS test. No Linux decoder or recording receiver is used here.
final class PortableMediaAcceptanceTests: XCTestCase {
    func testRenamedOriginalsReachMetalAndAudio() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let sound = dir.appendingPathComponent("renamed.wav")
        try AcceptanceFixture.writeCues(sound)
        let pngURL = dir.appendingPathComponent("renamed.png")
        let pixels: [UInt8] = Array(repeating: [UInt8(255), UInt8(0), UInt8(0), UInt8(255)], count: 64*64).flatMap { $0 }
        let png = try SequencePNG.encodeStraight(pixels, width: 64, height: 64, color: .linearSRGB)
        try png.write(to: pngURL)
        var p = Project(name: "Media")
        p.canvasWidth = 64; p.canvasHeight = 64; p.duration = 4
        var plate = Layer(name: "Plate", kind: .image, pivot: Vec2(32,32),
                          bounds: Rect(center: Vec2(32,32), size: Vec2(64,64)))
        plate.externalMedia = PortableMedia.fingerprint(png)
        p.layers = [plate]
        p.audio = AudioTrack(fileName: "absent.wav", displayName: "Cue", duration: 4)
        p.audio?.externalMedia = PortableMedia.fingerprint(try Data(contentsOf: sound))
        let preview = try PortableMediaFiles.match([sound,pngURL], in: p)
        XCTAssertEqual(preview.choices.count, 2)
        let stage = try await PortableMediaFiles.stage(preview, in: p, directory: dir, decoder: .apple)
        let opened = try ProjectFile.decode(JSONEncoder().encode(stage.project))
        let track = try XCTUnwrap(opened.audio)
        XCTAssertNotEqual(track.fileName, "absent.wav")
        let local = dir.appendingPathComponent(track.fileName)
        XCTAssertEqual(try Data(contentsOf: local), try Data(contentsOf: sound))
        XCTAssertEqual(try AVAudioPlayer(contentsOf: local).duration, 4, accuracy: 0.01)
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project: opened)
        let image = try XCTUnwrap(gpu.renderBGRA(project: opened, time: 0, width: 64, height: 64))
        let center = (32*64+32)*4
        XCTAssertGreaterThan(image[center+2], 240)
        XCTAssertLessThan(image[center], 15)
        XCTAssertEqual(image[center+3],255)
        // Verify the new portable revision path through the actual ImageIO and
        // Metal boundary. The second folder simulates a different device root.
        let registration = try PortableMediaFiles.portable([sound,pngURL],in:opened,register:true)
        let binding = try await PortableMediaFiles.stage(registration,in:opened,directory:dir,decoder:.apple)
        XCTAssertTrue(binding.files.isEmpty)
        XCTAssertEqual(binding.project.assets,opened.assets)
        let mapped = try ProjectFile.decode(JSONEncoder().encode(binding.project))
        let keys = PortableMedia.entries(in:mapped).compactMap(\.leaf)
        XCTAssertEqual(keys.count,2)
        let other = dir.appendingPathComponent("B",isDirectory:true)
        try fm.createDirectory(at:other,withIntermediateDirectories:false)
        let green = other.appendingPathComponent(pngURL.lastPathComponent)
        let alternate = other.appendingPathComponent(sound.lastPathComponent)
        try fm.copyItem(at:sound,to:alternate)
        let nextPixels: [UInt8] = Array(repeating: [UInt8(0), UInt8(255), UInt8(0), UInt8(255)], count: 64*64).flatMap { $0 }
        try SequencePNG.encodeStraight(nextPixels,width:64,height:64,color:.linearSRGB).write(to:green)
        let refresh = try PortableMediaFiles.portable([green,alternate],in:mapped,register:false)
        XCTAssertTrue(refresh.isChange)
        let updated = try await PortableMediaFiles.stage(refresh,in:mapped,directory:dir,decoder:.apple)
        let saved = try ProjectFile.decode(JSONEncoder().encode(updated.project))
        XCTAssertEqual(PortableMedia.entries(in:saved).compactMap(\.leaf),keys)
        let current = try XCTUnwrap(saved.audio)
        let audioFile = dir.appendingPathComponent(current.fileName)
        XCTAssertEqual(try AVAudioPlayer(contentsOf:audioFile).duration,4,accuracy:0.01)
        XCTAssertEqual(saved.layers[0].id,opened.layers[0].id)
        gpu.prepare(project:saved)
        let second = try XCTUnwrap(gpu.renderBGRA(project:saved,time:0,width:64,height:64))
        XCTAssertGreaterThan(second[center+1],240)
        XCTAssertLessThan(second[center+2],15)
        XCTAssertEqual(second[center+3],255)
        updated.discard()
        XCTAssertFalse(fm.fileExists(atPath:audioFile.path))
        XCTAssertTrue(fm.fileExists(atPath:alternate.path))
        stage.discard()
        XCTAssertFalse(fm.fileExists(atPath: local.path))
        XCTAssertTrue(fm.fileExists(atPath: sound.path))
        try await checkSameNameSourcesKeepTheirOwnTargetAfterTransfer()
    }

    private func checkSameNameSourcesKeepTheirOwnTargetAfterTransfer() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory:true)
        defer { try? fm.removeItem(at:dir) }
        func image(_ c:[UInt8]) throws -> Data {
            let rgba = Array(repeating:c,count:64*64).flatMap { $0 }
            return try SequencePNG.encodeStraight(rgba,width:64,height:64,color:.linearSRGB)
        }
        func pick(_ root:String,_ shot:String,_ bytes:Data) throws -> URL {
            let folder = dir.appendingPathComponent(root).appendingPathComponent(shot).appendingPathComponent("Scene")
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            let url = folder.appendingPathComponent("Plate.png")
            try bytes.write(to:url)
            return url
        }
        let initial = try image([255,0,0,255])
        var originals = PortableMediaFiles.Selection()
        try originals.append([pick("first","A",initial)])
        try originals.append([pick("first","B",initial)])
        var p = Project(name:"Same name")
        p.canvasWidth = 128; p.canvasHeight = 64; p.duration = 4
        let placeholder = Asset(name:"Placeholder",pngBase64:initial.base64EncodedString())
        p.assets = [placeholder]
        for i in 0..<2 {
            let pivot = Vec2(Double(32 + i * 64),32)
            var image = Layer(name:"Plate \(i)",kind:.image,order:i,assetID:placeholder.id,pivot:pivot,
                              bounds:Rect(center:pivot,size:Vec2(64,64)))
            image.externalMedia = PortableMedia.fingerprint(initial)
            originals.assignments[.image(image.id)] = 1-i
            p.layers.append(image)
        }
        XCTAssertThrowsError(try PortableMediaFiles.portable(originals.urls,in:p,register:true))
        let plan = try PortableMediaFiles.portable(originals.urls,in:p,register:true,assignments:originals.assignments)
        let bound = try await PortableMediaFiles.stage(plan,in:p,directory:dir,decoder:.apple)
        let reopened = try ProjectFile.decode(JSONEncoder().encode(bound.project))
        XCTAssertNotEqual(reopened.layers[0].portableLeaf,reopened.layers[1].portableLeaf)
        var revision = PortableMediaFiles.Selection()
        try revision.append([pick("second","B",image([0,255,0,255]))])
        try revision.append([pick("second","A",image([0,0,255,255]))])
        let selection = try PortableMediaFiles.portable(revision.urls,in:reopened,register:false)
        let prepared = try await PortableMediaFiles.stage(selection,in:reopened,directory:dir,decoder:.apple)
        let final = try ProjectFile.decode(JSONEncoder().encode(prepared.project))
        XCTAssertEqual(final.layers.map(\.portableLeaf),reopened.layers.map(\.portableLeaf))
        let gpu = try XCTUnwrap(Renderer.make())
        XCTAssertNil(gpu.setupError)
        gpu.prepare(project:final)
        let pixels = try XCTUnwrap(gpu.renderBGRA(project:final,time:0,width:128,height:64))
        let left = (32*128+32)*4, right = (32*128+96)*4
        XCTAssertGreaterThan(pixels[left+1],240)
        XCTAssertLessThan(pixels[left],15)
        XCTAssertGreaterThan(pixels[right],240)
        XCTAssertLessThan(pixels[right+1],15)
    }
}
