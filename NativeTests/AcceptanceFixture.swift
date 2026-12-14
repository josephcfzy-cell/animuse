import Foundation
#if !ANIMUSE_PORTABLE_ACCEPTANCE
@testable import Animuse
#endif

/// Test data made only from the production data model. The same checks can be
/// exercised on Linux without replacing Metal, AVFoundation or a model by a mock.
enum AcceptanceFixture {
    static let width = 320, height = 180, fps = 24, frames = 96
    static let prompt = "新建画格轨 ProofCels；曝光表 ProofCels 12 帧起 8 帧 空白；保存图层组合 ProofPass；第 2 秒矢量点 Beacon 0:1 锚点偏移 0,12"
    enum Failure: Error { case planning, review, storage, unexpectedMotion, missingPicture, decoding, timing, sound }

    static func scene() -> Project {
        var p = Project(name: "Acceptance")
        p.canvasWidth = Double(width); p.canvasHeight = Double(height)
        p.duration = Double(frames) / Double(fps); p.fps = fps
        p.transparentBackground = false; p.backgroundHex = "#09182B"
        let face = VectorShape(fillHex: "#FF3524", commands: [
            .move(Vec2(20,60)), .line(Vec2(60,60)), .line(Vec2(60,120)), .line(Vec2(20,120)), .close
        ])
        let art = VectorArt(shapes: [face])
        var beacon = Layer(name: "Beacon", kind: .vector, art: art, pivot: art.bounds.center, bounds: art.bounds)
        beacon.anim.x.setKey(time: 0, value: 0, easing: .linear)
        beacon.anim.x.setKey(time: p.duration, value: 220, easing: .linear)
        p.layers = [beacon]
        return p
    }

    static func expectedX(_ frame: Int) -> Double {
        40.0 + 220.0 * Double(frame % frames) / Double(frames)
    }

    /// The fallback phrase engine is deliberately selected. Never use stored keys.
    static func reviewedScene() async throws -> Project {
        let original = scene()
        let context = PlannerContext(project: original)
        let plan = try await BuiltInPlannerService().plan(prompt: prompt, context: context)
        let tx = await PreparedPlan.prepareForEditor(plan, project: original, at: 0)
        let epoch = UUID(), version = 8
        guard plan.actions.map(\.preset) == ["cel_layer", "x_sheet", "comp_save", "point_key"],
              StudioReview.required(plan, explicit: false, project: original),
              tx.effects.isEmpty, tx.failure == nil,
              let review = StudioReview(tx, original: original, epoch: epoch, revision: version, request: prompt,
                                         at: 0, inChat: true, wasPlaying: false) else { throw Failure.planning }
        var history = History()
        guard review.accept(current: original, time: 0, epoch: epoch, revision: version + 1, history: &history) == nil,
              !history.canUndo,
              let applied = review.accept(current: original, time: 0, epoch: epoch, revision: version, history: &history),
              applied == review.proposed, applied.layerCompList.map(\.name) == ["ProofPass"],
              let cel = applied.layers.first(where: { $0.name == "ProofCels" && CelExposure.isTrack($0) }),
              cel.anim.switchIndex.keys.map(\.time) == [0, 0.5, 20.0 / 24.0],
              cel.anim.switchIndex.keys.map(\.value) == [0, 1, 0],
              cel.childIDs.count == 2,
              applied.layers[0].vectorArt(at: 2)?.shapes.first?.commands[1].endPoint == Vec2(60,72),
              history.undo(current: applied, time: 0)?.0 == original, !history.canUndo,
              history.redo(current: original, time: 0)?.0 == applied else { throw Failure.review }
        guard let query = StudioDiscovery.localPlan("检查图层 ProofCels")?.actions.first else { throw Failure.planning }
        let receipt = StudioDiscovery.answer(query, in: applied)
        guard ["ProofCels", "2 稿", "3 切点", "0→0", "12→1", "20→0"].allSatisfy(receipt.contains)
        else { throw Failure.review }
        let badPlan = try await BuiltInPlannerService().plan(prompt: "新建画格轨 RejectMe；应用图层组合 NoSuchPass", context: context)
        let rejected = await PreparedPlan.prepareForEditor(badPlan, project: original, at: 0)
        guard rejected.failure != nil, rejected.editedProject == nil, rejected.effects.isEmpty else { throw Failure.review }
        let reopened = try ProjectFile.decode(JSONEncoder().encode(applied))
        guard reopened == applied else { throw Failure.storage }
        for frame in 0..<frames {
            let pose = Pose(project: reopened, time: Double(frame) / Double(fps))
            guard let matrix = pose.layerTransform[reopened.layers[0].id],
                  abs(matrix.apply(Vec2(40,90)).x - expectedX(frame)) < 0.001 else { throw Failure.unexpectedMotion }
        }
        return reopened
    }

    /// The marker sweeps horizontally under real keyframes. Inspect decoded
    /// BGRA pixels, not an encoder receipt, to detect black/frozen/wrong-channel video.
    static func inspectBGRA(_ raw: UnsafeRawBufferPointer, stride: Int, frame: Int) throws -> Double {
        guard stride >= width * 4, stride <= 64 * 1024, raw.count >= stride * height else { throw Failure.missingPicture }
        var count = 0, sum = 0
        for x in 0..<width {
            let i = height / 2 * stride + 4 * x
            if raw[i + 2] > 150 && raw[i + 1] < 125 && raw[i] < 125 {
                sum += x
                count += 1
            }
        }
        guard (32...48).contains(count) else { throw Failure.missingPicture }
        let center = Double(sum) / Double(count) + 0.5
        guard abs(center - expectedX(frame)) < 3.5 else { throw Failure.unexpectedMotion }
        return center
    }

    /// A quiet centre with independent head and tail cues, stereo PCM16.
    static func writeCues(_ url: URL) throws {
        var samples = [Float](repeating: 0, count: 4 * 48_000 * 2)
        for k in 0..<(4 * 48_000) {
            let t = Double(k) / 48_000
            if (0.10..<0.50).contains(t) || (3.50..<3.90).contains(t) {
                let wave = Float(sin(2.0 * Double.pi * (t < 1 ? 440.0 : 880.0) * t) * 0.38)
                samples[2 * k] = wave
                samples[2 * k + 1] = wave
            }
        }
        try VoiceSamples.writeWAV(url, samples: samples, sampleRate: 48_000, channels: 2)
    }
}
