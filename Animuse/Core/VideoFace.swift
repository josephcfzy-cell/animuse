import Foundation
#if canImport(Vision) && canImport(ImageIO) && canImport(CoreGraphics)
import Vision
import ImageIO
import CoreGraphics
#endif

/// Single-subject retargeting from a bounded, already imported visual track.
/// An observation is intentionally not Codable. Discard all raw geometry after
/// extracting the six animation channels. No camera, network or file handle.
enum VideoFace {
    typealias FP = FacePerformance
    typealias Detector = @Sendable (Data, Int) throws -> [Observation]
    struct Observation {
        // All points in top-left-origin, square-pixel coordinates.
        var width: Int, height: Int
        var leftEye: [Vec2], rightEye: [Vec2]
        var innerLips: [Vec2], outerLips: [Vec2]
        var leftPupil: Vec2?, rightPupil: Vec2?
        var confidence: Double = 1
    }
    enum Issue: LocalizedError {
        case unavailable, source, neutral, gap, insufficient, lost(Int), multiple(Int), jump(Int), rig
        var errorDescription: String? {
            switch self {
            case .unavailable: return "此平台没有 Apple Vision，无法读取视频人脸。"
            case .source: return "请在对话里导入一段单人正面视频或图片序列，指定唯一的参考层名称。"
            case .neutral: return "首张请保持正面、睁眼、闭嘴的自然表情。请换一个起点。"
            case .gap: return "相邻曝光须不超过 0.25 秒；请增加采样率，或缩短停帧。"
            case .insufficient: return "视频面捕需 3–180 张有效曝光，跨度 0.1–30 秒。"
            case .lost(let i): return "第 \(i+1) 张没有可靠的双眼和嘴唇。请剪掉遮挡或使用更清晰的正脸视频。"
            case .multiple(let i): return "第 \(i+1) 张检测到多张脸，已停止。请先裁成单人素材。"
            case .jump(let i): return "第 \(i+1) 张附近脸部位置、比例或角度突变，已停止。请分镜处理。"
            case .rig: return "网格目标需要独立、未绑定的居中正面头像（顶层 PNG 或矢量），且有足够的骨骼和动作空间。"
            }
        }
    }

    private struct Reading {
        let eyes: Vec2
        let span: Double
        let roll: Double
        let eyeAspect: Double
        let open: Double
        let width: Double
        let gaze: Vec2?
        let size: Vec2

        init(_ f:Observation, index i:Int) throws {
            guard (24...4096).contains(f.width), (24...4096).contains(f.height),
                  (0.5...1).contains(f.confidence) else { throw Issue.lost(i) }
            for group in [f.leftEye,f.rightEye,f.innerLips,f.outerLips] {
                guard (4...256).contains(group.count), group.allSatisfy({
                    (0...Double(f.width)).contains($0.x) && (0...Double(f.height)).contains($0.y)
                }) else { throw Issue.lost(i) }
            }
            let a = Rect.bounding(points:f.leftEye).center
            let b = Rect.bounding(points:f.rightEye).center
            let axis = (b.x >= a.x ? b-a : a-b)
            let d = axis.length
            guard d >= 16, abs(axis.angle) <= 1.25 else { throw Issue.lost(i) }
            let origin = (a+b)/2
            // Anatomical left/right changes with mirroring; sorting the centres
            // instead of trusting labels avoids accidental 180-degree head turns.
            func local(_ p: Vec2) -> Vec2 { (p-origin).rotated(by:-axis.angle)/d }
            let l = Rect.bounding(points:f.leftEye.map(local))
            let r = Rect.bounding(points:f.rightEye.map(local))
            let inside = Rect.bounding(points:f.innerLips.map(local))
            let outside = Rect.bounding(points:f.outerLips.map(local))
            guard (0.10...0.85).contains(l.width), (0.10...0.85).contains(r.width),
                  (0.15...1.65).contains(outside.width), (0.18...2.2).contains(outside.center.y),
                  abs(outside.center.x) < 0.8, inside.height <= 1.1, inside.width <= 1.65 else { throw Issue.lost(i) }
            size = Vec2(Double(f.width),Double(f.height))
            eyes = origin
            span = d
            roll = axis.angle * Angle.rad2deg
            eyeAspect = (l.height/l.width+r.height/r.width)*0.5
            open = inside.height
            width = outside.width
            guard eyeAspect.isFinite, eyeAspect <= 1.2 else { throw Issue.lost(i) }
            // Pupils are optional. If Vision loses them (e.g. a blink), preserve
            // the last measured direction instead of fabricating a saccade.
            if eyeAspect > 0.08, let p = f.leftPupil, let q = f.rightPupil,
               l.insetBy(-0.04,-0.04).contains(local(p)),
               r.insetBy(-0.04,-0.04).contains(local(q)) {
                let v = ((local(p)-l.center)/l.width+(local(q)-r.center)/r.width)*0.5
                gaze = Vec2(v.x*4.5,v.y*6)
            } else { gaze = nil }
        }
    }

    /// Use visible exposure times including non-zero trim, holds and reversal.
    /// Output starts at the requested playhead, independently of the source lane.
    static func recording(_ p:Project, source:UUID, route:FP.Route, detector:Detector,
                          progress:@Sendable (Int,Int) -> Void = { _,_ in }) throws -> FP.Recorder {
        try Task.checkCancellation()
        let frames = try MotionTracking.faceExposures(source,in:p)
        guard frames.count >= 3, let first = frames.first, let end = frames.last,
              (0.1...FP.Recorder.maximum).contains(end.time-first.time) else { throw Issue.insufficient }
        guard route.source == .face, route.button == nil, route.dialInput == nil,
              (0.25...3).contains(route.gain), (0...0.3).contains(route.smoothing)
        else { throw FP.Issue.binding }
        var track = FP.Recorder(route:route)
        var calibration:Reading?, last:Reading?
        var look = Vec2.zero
        func unit(_ v:Double) -> Double { min(1,max(0,v)) }
        for (i,row) in frames.enumerated() {
            try Task.checkCancellation()
            if i > 0 && row.time - frames[i-1].time > 0.25 { throw Issue.gap }
            let png = try TrackingFrame.pngData(row.png)
            let observations = try detector(png,i)
            try Task.checkCancellation()
            guard observations.count == 1 else { throw observations.isEmpty ? Issue.lost(i) : Issue.multiple(i) }
            let value = try Reading(observations[0],index:i)
            if let last {
                guard last.size == value.size,
                      value.eyes.distance(to:last.eyes) <= min(value.span,last.span)*0.65,
                      (0.72...1.40).contains(value.span/last.span),
                      abs(value.roll-last.roll) <= 32 else { throw Issue.jump(i) }
            } else {
                guard value.eyeAspect >= 0.11, value.open <= 0.16 else { throw Issue.neutral }
                calibration = value
            }
            guard let base = calibration else { throw Issue.neutral }
            if let origin = base.gaze, let current = value.gaze { look = current-origin }
            let signal = FP.Signal(roll:value.roll-base.roll,
                horizontal:min(1,max(-1,look.x)),vertical:min(1,max(-1,look.y)),
                blink:unit((1-value.eyeAspect/base.eyeAspect-0.05)/0.74),
                jaw:unit((value.open-base.open)/0.31),
                smile:unit((value.width/base.width-1)/0.27))
            try track.append(signal,at:row.time-first.time)
            last = value
            progress(i+1,frames.count)
        }
        try Task.checkCancellation()
        return track
    }

    static func detect(_ png:Data, index:Int) throws -> [Observation] {
        #if canImport(Vision) && canImport(ImageIO) && canImport(CoreGraphics)
        return try autoreleasepool {
            let image = try TrackingFrame.thumbnail(png)
            let detector = VNDetectFaceLandmarksRequest()
            let handler = VNImageRequestHandler(cgImage:image,orientation:.up,options:[:])
            try handler.perform([detector])
            try Task.checkCancellation()
            let faces = detector.results ?? []
            guard faces.count <= 1 else { throw Issue.multiple(index) }
            return try faces.map { face in
                guard let marks = face.landmarks else { throw Issue.lost(index) }
                func points(_ region:VNFaceLandmarkRegion2D?) -> [Vec2] {
                    guard let region else { return [] }
                    return region.normalizedPoints.map { p in
                        let u = face.boundingBox.minX + p.x * face.boundingBox.width
                        let v = face.boundingBox.minY + p.y * face.boundingBox.height
                        return Vec2(Double(u)*Double(image.width),(1-Double(v))*Double(image.height))
                    }
                }
                return Observation(width:image.width,height:image.height,
                    leftEye:points(marks.leftEye), rightEye:points(marks.rightEye),
                    innerLips:points(marks.innerLips),outerLips:points(marks.outerLips),
                    leftPupil:points(marks.leftPupil).first,rightPupil:points(marks.rightPupil).first,
                    confidence:Double(face.confidence))
            }
        }
        #else
        throw Issue.unavailable
        #endif
    }
}
