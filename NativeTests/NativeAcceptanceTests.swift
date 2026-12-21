import XCTest
import CoreGraphics
import ImageIO
@preconcurrency import AVFoundation
@testable import Animuse

/// On a simulator, these tests describe the simulator. Only a real iOS destination
/// tests the phone's encoder and GPU. No "unsupported" skips or alternate renders.
final class NativeAcceptanceTests: XCTestCase {
    typealias Fixture = AcceptanceFixture
    typealias Failure = AcceptanceFixture.Failure

    func testReviewedEditsPersistAndRenderInMetal() async throws {
        let p = try await Fixture.reviewedScene()
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = DocumentLibrary(directory: directory)
        let doc = DocumentLibrary.draft(name: p.name)
        try library.save(p, to: doc)
        let loaded = try library.open(id: doc.id).0
        XCTAssertEqual(loaded, p)
        let renderer = try XCTUnwrap(Renderer.make(), "No Metal device")
        XCTAssertNil(renderer.setupError)
        renderer.prepare(project: loaded)
        for index in [0, 1, 23, 24, 47, 48, 72, 95] {
            let pixels = try XCTUnwrap(renderer.renderBGRA(project: loaded,
                time: Double(index) / Double(Fixture.fps), width: Fixture.width, height: Fixture.height))
            _ = try pixels.withUnsafeBytes {
                try Fixture.inspectBGRA($0, stride: Fixture.width * 4, frame: index)
            }
        }
    }

    func testEditableLiquidOperationsHaveExpectedMetalPixels() throws {
        var p = Project(name: "Mask")
        p.canvasWidth = 128; p.canvasHeight = 96
        p.transparentBackground = true
        let art = VectorArt(shapes: [
            VectorShape(fillHex: "#FF0000", commands: Shapes.rect(Rect(minX: 10, minY: 10, maxX: 80, maxY: 86))),
            VectorShape(fillHex: "#0000FF", commands: Shapes.rect(Rect(minX: 50, minY: 20, maxX: 115, maxY: 76)))
        ])
        let renderer = try XCTUnwrap(Renderer.make())
        XCTAssertNil(renderer.setupError)
        let cases: [(LiquidOperation, [String])] = [
            (.subtract, ["red","clear","clear"]), (.clip, ["red","blue","clear"]),
            (.intersect, ["clear","red","clear"]), (.add, ["red","red","red"])
        ]
        for (mode, expected) in cases {
            var layer = Layer(name: "L", kind: .vector, art: art, pivot: art.bounds.center, bounds: art.bounds)
            try layer.setLiquidShape(at: 1, operation: mode)
            p.layers = [layer]
            let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
            XCTAssertEqual(reopened.layers.first?.art?.shapes.count, 2)
            renderer.prepare(project: reopened)
            let bgra = try XCTUnwrap(renderer.renderBGRA(project: reopened, time: 0, width: 128, height: 96))
            guard bgra.count == 128 * 96 * 4 else { throw Failure.missingPicture }
            for (x, want) in zip([30,65,95], expected) {
                let i = (48 * 128 + x) * 4
                let (b,g,r,a) = (bgra[i], bgra[i+1], bgra[i+2], bgra[i+3])
                let actual: String
                if a < 6 { actual = "clear" }
                else if a > 248 && b > 245 && g < 15 && r < 15 { actual = "blue" }
                else if a > 248 && r > 245 && g < 15 && b < 15 { actual = "red" }
                else { actual = "other" }
                XCTAssertEqual(actual, want, "\(mode) @ (\(x),48), BGRA \(b),\(g),\(r),\(a)")
            }
        }
    }

    /// The host unit tests use a Linux PNG shim. This one demands the real iOS
    /// ImageIO gray conversion and will also catch an inverted image coordinate.
    func testNativeTrackingBakesActualVisualDisplacement() async throws {
        var p = Project(name: "Tracking")
        p.canvasWidth = 320; p.canvasHeight = 180; p.fps = 24; p.duration = 1
        func makeFrame(_ n: Int, blank: Bool = false) throws -> ImageSequence.Frame {
            var pixels = [UInt8](repeating: 0, count: 128 * 100 * 4)
            for i in 0..<(128 * 100) { pixels[4 * i + 3] = 255 }
            if !blank {
                var random = SeededRandom(seed: 375)
                for v in -9...9 {
                    for u in -9...9 {
                        let x = 32 + u + 3 * n, y = 48 + v + n
                        let i = (y * 128 + x) * 4
                        let value = UInt8(10 + Int(random.next() * 225))
                        pixels[i] = value; pixels[i+1] = value; pixels[i+2] = value
                    }
                }
            }
            let png = try SequencePNG.encodeStraight(pixels, width: 128, height: 100, color: .linearSRGB)
            return ImageSequence.Frame(name: "Input\(n)", pngBase64: png.base64EncodedString(), width: 128, height: 100)
        }
        let frames = try (0..<12).map { try makeFrame($0) }
        let seq = try XCTUnwrap(ImageSequence.build(project: &p, frames: frames, fps: 24, hold: 2, name: "Guide"))
        var target = Fixture.scene().layers[0]
        target.anim = LayerAnimation(); target.order = 100
        p.layers.append(target)
        let prompt = "运动跟踪 Guide 0.25,0.48 到 Beacon"
        let plan = try await BuiltInPlannerService().plan(prompt: prompt, context: PlannerContext(project: p))
        XCTAssertEqual(plan.actions.map(\.preset), ["track_motion"])
        let prepared = await PreparedPlan.prepareForEditor(plan, project: p, at: 0)
        let epoch = UUID()
        let review = try XCTUnwrap(StudioReview(prepared, original: p, epoch: epoch,
                                                revision: 0, request: prompt, at: 0, inChat: true, wasPlaying: false))
        var history = History()
        let edited = try XCTUnwrap(review.accept(current: p, time: 0, epoch: epoch, revision: 0, history: &history))
        XCTAssertTrue(p.layer(target.id)?.anim.x.isEmpty == true)
        for f in 0..<24 {
            let pose = Pose(project: edited, time: Double(f) / 24)
            XCTAssertEqual(pose.activeChild[seq.id], seq.childIDs[f/2])
            let xy = try XCTUnwrap(pose.layerTransform[target.id]).apply(.zero)
            XCTAssertEqual(xy.x, Double(f / 2 * 3), accuracy: 0.05)
            XCTAssertEqual(xy.y, Double(f / 2), accuracy: 0.05)
        }
        XCTAssertEqual(history.undo(current: edited, time: 0)?.0, p)
        p.assets[7].pngBase64 = try makeFrame(7, blank: true).pngBase64
        let bad = await PreparedPlan.prepareForEditor(plan, project: p, at: 0)
        XCTAssertNil(bad.editedProject, "Occlusion must not publish a partial track")
        XCTAssertNotNil(bad.failure)
        // Still use actual ImageIO PNG decoding. Recovery is a new reviewed
        // request, never an automatic fallback from the failed strict solve.
        let retry = prompt + " 遮挡补间最多1张"
        let request = try await BuiltInPlannerService().plan(prompt: retry, context: PlannerContext(project: p))
        XCTAssertEqual(request.actions.first?.value, 1)
        let tx = await PreparedPlan.prepareForEditor(request, project: p, at: 0)
        let proposal = try XCTUnwrap(StudioReview(tx, original: p, epoch: epoch,
                                                 revision: 1, request: retry, at: 0, inChat: true, wasPlaying: false))
        XCTAssertEqual(proposal.initialTime, 14.0 / 24, accuracy: 1e-7)
        XCTAssertTrue(proposal.summary.joined().contains("补间 1 张"))
        let resumed = try XCTUnwrap(proposal.accept(current: p,time: 0,epoch: epoch,revision: 1,history: &history))
        let decoded = try ProjectFile.decode(JSONEncoder().encode(resumed))
        XCTAssertEqual(decoded, resumed)
        let anim = try XCTUnwrap(decoded.layer(target.id)?.anim)
        for track in [anim.x,anim.y] {
            let orange = track.keys.filter { $0.editorialLabel == .orange }
            XCTAssertEqual(orange.map { Int(($0.time*24).rounded()) }, [14,15])
        }
        for frame in 14...15 {
            let pose = Pose(project:decoded,time:Double(frame)/24)
            let xy = try XCTUnwrap(pose.layerTransform[target.id]).apply(.zero)
            XCTAssertEqual(xy.x,21,accuracy:0.05)
            XCTAssertEqual(xy.y,7,accuracy:0.05)
        }
        XCTAssertEqual(history.undo(current: resumed,time: 0)?.0,p)
        // The estimate and recovery now run with an explicit 13x13 template,
        // ±12 candidate reach and a range starting inside the first hold.
        let tuned = retry + " 半径6/12 范围1到21帧"
        let exact = try await BuiltInPlannerService().plan(prompt:tuned,context:PlannerContext(project:p))
        XCTAssertEqual(exact.actions.first?.side,"frames:1:21|r:6/12")
        let custom = await PreparedPlan.prepareForEditor(exact,project:p,at:0)
        let preview = try XCTUnwrap(StudioReview(custom,original:p,epoch:epoch,revision:2,request:tuned,
                                                 at:0,inChat:true,wasPlaying:false))
        XCTAssertTrue(preview.summary.joined().contains("1:6/12"))
        let result = try XCTUnwrap(preview.accept(current:p,time:0,epoch:epoch,revision:2,history:&history))
        for f in 0..<24 {
            let pose = Pose(project:result,time:p.frameClock.seconds(f))
            let xy = try XCTUnwrap(pose.layerTransform[target.id]).apply(.zero)
            let exposure = (1...21).contains(f) ? f/2 : 0
            XCTAssertEqual(xy.x,Double(exposure * 3),accuracy:0.05)
            XCTAssertEqual(xy.y,Double(exposure),accuracy:0.05)
            XCTAssertEqual(pose.activeChild[seq.id],seq.childIDs[f/2])
        }
        XCTAssertEqual(history.undo(current:result,time:0)?.0,p)
    }

    func testPointGroupAndStillPNGUseExactFrame() async throws {
        var project = Project(name: "Points and transparent still")
        project.canvasWidth = 160; project.canvasHeight = 104
        project.duration = 2; project.fps = 24
        project.transparentBackground = true
        project.backgroundGradient = nil
        let art = VectorArt(shapes: [
            VectorShape(fillHex: "#E80070", commands: Shapes.rect(Rect(minX: 10, minY: 15, maxX: 90, maxY: 62)))
        ])
        let target = Layer(name: "PointGroup", kind: .vector, art: art, bounds: art.bounds)
        project.layers = [target]
        try PointGroupEdit.apply(layerID: target.id, shape: 0, anchors: [],
            operation: .affine(scale: Vec2(1,1), rotation: 0, shear: .zero, offset: Vec2(36,0)),
            time: 1, keyed: true, in: &project)
        let guide = try DrawingGuide.addLine(from: Vec2(10,75), to: Vec2(152,80), guide: .gridAngle45,
                                          name: "Guide", color: "#21C996", width: 4, in: &project)
        XCTAssertEqual(project.layer(guide)?.art?.shapes[0].commands, Shapes.line(Vec2(16,80),Vec2(160,80)))
        let reopened = try ProjectFile.decode(JSONEncoder().encode(project))
        let renderer = try XCTUnwrap(Renderer.make())
        renderer.prepare(project: reopened)
        let a = try XCTUnwrap(renderer.renderBGRA(project: reopened, time: 0, width: 160, height: 104))
        let b = try XCTUnwrap(renderer.renderBGRA(project: reopened, time: 1, width: 160, height: 104))
        let at = (45 * 160 + 110) * 4
        XCTAssertLessThan(a[at + 3], 5)
        XCTAssertGreaterThan(b[at + 3], 250)
        XCTAssertGreaterThan(b[at + 2], 180)
        var options = try ExportOptions.sequenceRecipe(format: "png", fps: 24)
        options.singlePNG = true; options.sequenceFrames = 24..<25
        let file = try await Exporter().export(project: reopened, options: options, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: file.url) }
        XCTAssertEqual(file.frameCount, 1)
        XCTAssertEqual(file.url.pathExtension, "png")
        let bytes = try Data(contentsOf: file.url)
        let exact = try SequencePNG.encode(bgra: b, width: 160, height: 104, color: .linearSRGB)
        XCTAssertEqual(bytes, exact)
    }

    func testEXRAndTaggedPNGSequenceRoundTrip() async throws {
        var p = Fixture.scene()
        p.duration = 1.0 / Double(Fixture.fps)
        p.layers[0].anim = LayerAnimation()
        let exporter = Exporter()
        for (format, color) in [("exr","acescg"), ("png","p3")] {
            var options = try ExportOptions.sequenceRecipe(format: format, color: color, fps: Fixture.fps)
            if format == "exr" { options.exrFloat32 = true; options.exrZIP = true }
            let file = try await exporter.export(project: p, options: options, progress: { _ in })
            defer { try? FileManager.default.removeItem(at: file.url) }
            XCTAssertEqual(file.frameCount, 1)
            let entries = try ZipReader.read(Data(contentsOf: file.url))
            let image = try XCTUnwrap(entries.first(where: { $0.name == "frame_00000." + format }))
            if format == "exr" {
                let decoded = try EXRImage.decode(image.data)
                XCTAssertEqual(decoded.color, .linearACEScg)
                XCTAssertEqual(decoded.width, Fixture.width)
                XCTAssertEqual(decoded.height, Fixture.height)
                guard decoded.rgba.count == Fixture.width * Fixture.height * 4 else { throw Failure.missingPicture }
                let i = 4 * (Fixture.width * 90 + 40)
                XCTAssertGreaterThan(decoded.rgba[i], 210)
                XCTAssertLessThan(decoded.rgba[i+1], 110)
                XCTAssertLessThan(decoded.rgba[i+2], 110)
                XCTAssertEqual(decoded.rgba[i+3], 255)
                XCTAssertEqual(decoded.rgba[3], 0)
            } else {
                let source = try XCTUnwrap(CGImageSourceCreateWithData(image.data as CFData, nil))
                let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
                XCTAssertEqual(cg.width, Fixture.width)
                XCTAssertEqual(cg.height, Fixture.height)
                let space = try XCTUnwrap(cg.colorSpace)
                XCTAssertTrue(space.isWideGamutRGB)
                let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
                let profile = try XCTUnwrap(properties[kCGImagePropertyProfileName as String] as? String)
                XCTAssertTrue(profile.lowercased().contains("p3"), "Missing Display P3 profile")
                let rgba = Exporter.rgbaBytes(cg, width: Fixture.width, height: Fixture.height)
                guard rgba.count == Fixture.width * Fixture.height * 4 else { throw Failure.missingPicture }
                XCTAssertGreaterThan(rgba[(90 * Fixture.width + 40) * 4], 180)
                XCTAssertEqual(rgba[3], 0)
            }
        }
    }

    /// A complete decode, including the actual saved mux, not just nominal frame
    /// rate or the number of calls to the writer. The three-part reel has a mute
    /// middle and two independent cue pairs, guarding against audio sliding early.
    func testMP4AndThreeCutReelDecodeWithAudioGaps() async throws {
        let scratch = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let tone = ProjectStore.audioDirectory.appendingPathComponent("acceptance-\(UUID().uuidString).wav")
        try Fixture.writeCues(tone)
        defer { try? FileManager.default.removeItem(at: tone) }
        var scene = try await Fixture.reviewedScene()
        scene.audio = AudioTrack(fileName: tone.lastPathComponent, displayName: "QA", duration: scene.duration)
        let pack = scratch.appendingPathComponent("Apple-proof.animuse-pack")
        try ProjectPack.save(scene, audioURL: tone, to: pack)
        let data = try Data(contentsOf: pack)
        let roundTrip = try ProjectPack.load(data)
        XCTAssertEqual(roundTrip.0, scene)
        XCTAssertEqual(roundTrip.1, try Data(contentsOf: tone))
        let source = XCTAttachment(data: data, uniformTypeIdentifier: "public.zip-archive")
        source.name = "Apple-proof.animuse-pack"
        source.lifetime = .keepAlways
        add(source)
        scene = roundTrip.0
        let exporter = Exporter()
        var outputs = [BatchMovie]()
        for withSound in [true,false] {
            var options = ExportOptions()
            options.fps = Fixture.fps; options.format = .mp4
            options.includeAudio = withSound; options.highQualityMP4 = true
            let output = try await exporter.export(project: scene, options: options,
                                                   workingDirectory: scratch, progress: { _ in })
            XCTAssertEqual(output.frameCount, Fixture.frames)
            let spec = BatchMovieSpec(width: Fixture.width, height: Fixture.height, fps: Fixture.fps,
                                      frames: Fixture.frames, hasAudio: withSound)
            let movie = BatchMovie(url: output.url, spec: spec)
            try await Self.inspect(movie, audible: withSound ? [0] : [])
            outputs.append(movie)
            if withSound {
                let attachment = XCTAttachment(data: try Data(contentsOf: movie.url),
                                               uniformTypeIdentifier: "public.mpeg-4")
                attachment.name = "QA-96-frames.mp4"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        let plan = try BatchReelPlan([outputs[0], outputs[1], outputs[0]])
        XCTAssertEqual(plan.cuts.map(\.startFrame), [0,96,192])
        let reel = scratch.appendingPathComponent("reel.mp4")
        try await NativeBatchReel.assemble(plan, to: reel, progress: { _ in })
        try await Self.inspect(BatchMovie(url: reel, spec: plan.result), audible: [0,2])
    }

    /// Deliberately run the production worker twice without the queue's normal
    /// post-success cleanup to model a stop between assembly and publication.
    func testSegmentRecoveryReassemblesGlobalFramesAndAudio() async throws {
        final class Counts: @unchecked Sendable {
            private let lock = NSLock()
            private var events = [BatchSliceCache.Event]()
            func append(_ e: BatchSliceCache.Event) { lock.lock(); events.append(e); lock.unlock() }
            func read() -> [BatchSliceCache.Event] { lock.lock(); defer { lock.unlock() }; return events }
        }
        let scratch = try Self.scratch()
        defer { try? FileManager.default.removeItem(at:scratch) }
        let tone = ProjectStore.audioDirectory.appendingPathComponent("resume-\(UUID().uuidString).wav")
        try Fixture.writeCues(tone)
        defer { try? FileManager.default.removeItem(at:tone) }
        var scene = try await Fixture.reviewedScene()
        scene.audio = AudioTrack(fileName:tone.lastPathComponent,displayName:"Cue",duration:scene.duration)
        try scene.setRenderCheckpoint(seconds:1)
        let doc = DocumentLibrary.draft(name:"Segment check")
        _ = try ProjectStore.library.save(scene,to:doc)
        defer { try? ProjectStore.library.delete(id:doc.id,matching:doc) }
        let counts = Counts()
        let cache = BatchSliceCache(parent:scratch,job:UUID()) { counts.append($0) }
        let worker = NativeBatchRenderer()
        let request = BatchRenderRequest.document(id:doc.id,settings:BatchRenderSettings())
        for step in 0..<2 {
            let dir = scratch.appendingPathComponent("render-\(step)")
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            let target = dir.appendingPathComponent("video.mp4")
            let spec = try await worker.render(request,to:target,cache:cache) { _ in }
            XCTAssertEqual(spec.frames,Fixture.frames)
            try await Self.inspect(BatchMovie(url:target,spec:spec),audible:[0])
            if step == 0 {
                let bad = cache.folder.appendingPathComponent("1.mp4")
                var bytes = try Data(contentsOf:bad)
                guard !bytes.isEmpty else { throw Failure.decoding }
                bytes[bytes.count / 2] ^= 1
                try bytes.write(to:bad,options:.atomic)
            }
        }
        XCTAssertEqual(counts.read().map(\.reusedLast),[false,false,false,false,true,false,true,true])
        XCTAssertEqual(counts.read().last?.reused,3)
    }

    private static func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        return dir
    }

    private static func inspect(_ movie: BatchMovie, audible: Set<Int>) async throws {
        try await NativeBatchReel.verify(movie)
        let asset = AVURLAsset(url: movie.url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(tracks.first)
        let descriptions = try await video.load(.formatDescriptions)
        let format = try XCTUnwrap(descriptions.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), kCMVideoCodecType_H264)
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let output = AVAssetReaderTrackOutput(track: video, outputSettings: settings)
        guard reader.canAdd(output) else { throw Failure.decoding }
        reader.add(output)
        guard reader.startReading() else { throw Failure.decoding }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var index = 0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard pts.isFinite, abs(pts * Double(movie.spec.fps) - Double(index)) <= 0.05 else { throw Failure.timing }
            guard let buffer = CMSampleBufferGetImageBuffer(sample),
                  CVPixelBufferGetWidth(buffer) == movie.spec.width,
                  CVPixelBufferGetHeight(buffer) == movie.spec.height,
                  CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
                  CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { throw Failure.decoding }
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let start = CVPixelBufferGetBaseAddress(buffer) else { throw Failure.decoding }
            let stride = CVPixelBufferGetBytesPerRow(buffer)
            _ = try Fixture.inspectBGRA(UnsafeRawBufferPointer(start: start, count: stride * movie.spec.height),
                                        stride: stride, frame: index)
            index += 1
        }
        guard reader.status == .completed, index == movie.spec.frames else { throw Failure.decoding }
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio.count, audible.isEmpty ? 0 : 1)
        if !audible.isEmpty {
            try inspectSound(asset: asset, track: XCTUnwrap(audio.first), parts: index / Fixture.frames, audible: audible)
        }
        print("Native verification: \(index) full BGRA frames at \(movie.spec.fps)fps; audible 4s cuts \(audible.sorted())")
    }

    private static func inspectSound(asset: AVAsset, track: AVAssetTrack, parts: Int, audible: Set<Int>) throws {
        let reader = try AVAssetReader(asset: asset)
        let format: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
                                     AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                                     AVLinearPCMIsNonInterleaved: false]
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: format)
        guard reader.canAdd(out) else { throw Failure.sound }
        reader.add(out)
        guard reader.startReading() else { throw Failure.sound }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var peaks = [Int](repeating: 0, count: parts * 3)
        var counts = [Int](repeating: 0, count: parts * 3)
        while let sample = out.copyNextSampleBuffer() {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            // AVComposition may represent a silent edit as an empty interval.
            // Only ignore metadata-only samples entirely inside an expected mute.
            if CMSampleBufferGetNumSamples(sample) == 0 {
                let end = pts + CMSampleBufferGetDuration(sample).seconds
                guard pts.isFinite, end.isFinite, pts >= 0, pts < Double(parts * 4),
                      end > pts, end <= Double((Int(pts / 4) + 1) * 4) + 1e-6,
                      !audible.contains(Int(pts / 4)) else { throw Failure.sound }
                continue
            }
            guard pts.isFinite, let desc = CMSampleBufferGetFormatDescription(sample),
                  let format = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
                  format.mSampleRate > 0, format.mChannelsPerFrame >= 1,
                  let data = CMSampleBufferGetDataBuffer(sample) else { throw Failure.sound }
            let frames = CMSampleBufferGetNumSamples(sample)
            let step = Int(format.mChannelsPerFrame)
            guard (1...1_000_000).contains(frames), step <= 8,
                  format.mBitsPerChannel == 16, Int(format.mBytesPerFrame) == step * 2,
                  CMBlockBufferGetDataLength(data) == frames * step * 2 else { throw Failure.sound }
            var pcm = [Int16](repeating: 0, count: frames * step)
            let code: OSStatus = pcm.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!)
            }
            guard code == noErr else { throw Failure.sound }
            for i in 0..<frames {
                let t = pts + Double(i) / format.mSampleRate
                guard t >= 0 && t < Double(parts * 4) else { continue }
                let part = Int(t / 4), offset = t - Double(4 * part)
                let window: Int
                if (0.2..<0.4).contains(offset) { window = part * 3 }
                else if (1.0..<3.0).contains(offset) { window = part * 3 + 1 }
                else if (3.6..<3.8).contains(offset) { window = part * 3 + 2 }
                else { continue }
                counts[window] += 1
                for c in 0..<step { peaks[window] = max(peaks[window], abs(Int(pcm[i * step + c]))) }
            }
        }
        guard reader.status == .completed else { throw Failure.sound }
        for part in 0..<parts {
            for i in 0..<3 {
                let slot = 3 * part + i
                if audible.contains(part) {
                    // Empty samples are legal on explicit silent edits only.
                    XCTAssertGreaterThan(counts[slot], 1_000)
                }
                if audible.contains(part) && i != 1 { XCTAssertGreaterThan(peaks[slot], 2_000) }
                else { XCTAssertLessThan(peaks[slot], 250) }
            }
        }
    }
}
