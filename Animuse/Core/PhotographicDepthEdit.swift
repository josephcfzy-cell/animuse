import Foundation

enum PhotographicDepthEdit {
    enum Edit {
        case lens(focalMM:Double,fNumber:Double,sensorMM:Double)
        case iris(blades:Int, angle:Double, squeeze:Double)
        case apertureKey(time:Double, fNumber:Double, ease:Easing)
        case removeApertureKey(time:Double)
        case gaussian
        case legacy
    }
    enum Problem:LocalizedError {
        case settings, follow, pupil, missing, key
        var errorDescription: String? {
            switch self {
            case .settings:return "焦距为 18–200 mm，光圈为 f/1.2–f/22，感光面宽度为 16–70 mm。"
            case .pupil:return "光圈叶片应为圆形或 3–11 片，角度 −180° 至 180°，宽高比 0.5–2。"
            case .key:return "请选择工程内的光圈帧和 f/1.2–f/22；删帧必须精确匹配原时间。"
            case .missing:return "请先启用多平面和摄影景深。"
            case .follow:return "多平面会暂停旧版跟随，请先在「主体跟随」中重新保存旧时段。"
            }
        }
    }
    /// Calibration and finite pupil must be installed atomically. The
    /// ordinary Gaussian lens command must not implicitly create a pupil.
    static func setLens(focal:Double,aperture:Double,sensor:Double,iris:CineIris?,in project:inout Project) throws {
        let optical = PhotographicDefocus(focalMM:focal,fNumber:aperture,sensorMM:sensor,
            iris:iris,irisStops:project.camera.multiplane?.photoDefocus?.irisStops)
        guard optical.valid else { throw Problem.settings }
        guard project.camera.multiplane?.enabled == true ||
              project.camera.subjectCues?.contains(where:{ $0.tracksDepth != true }) != true
        else { throw Problem.follow }
        var candidate = project
        var existing = candidate.camera.multiplane ?? MultiplaneCamera()
        existing.enabled = true; existing.photoDefocus = optical
        candidate.camera.multiplane = existing
        if !CompositeMaskGraph.sources(in:candidate.layers).isEmpty {
            try GroupCompositeEdit.validate(candidate)
        }
        project = candidate
    }

    static func apply(_ edit:Edit,in project:inout Project) throws {
        var p = project
        switch edit {
        case let .lens(focal,aperture,sensor):
            try setLens(focal:focal,aperture:aperture,sensor:sensor,
                        iris:p.camera.multiplane?.photoDefocus?.iris,in:&p)
        case let .iris(blades, angle, squeeze):
            let iris = CineIris(blades: blades, angle: angle, squeeze: squeeze)
            guard iris.valid else { throw Problem.pupil }
            guard p.camera.multiplane?.enabled == true, p.camera.multiplane?.photoDefocus != nil
            else { throw Problem.missing }
            p.camera.multiplane?.photoDefocus?.iris = iris
        case let .apertureKey(time, value, ease):
            guard var lens=p.camera.multiplane?.photoDefocus,p.camera.multiplane?.enabled==true else { throw Problem.missing }
            guard (1.2...22).contains(value), ease != .bezier, time >= 0, time <= p.duration, time < 1_000_000,
                  (1...1000).contains(p.fps) else { throw Problem.key }
            var track=lens.irisStops ?? Track(defaultValue:lens.fNumber)
            let snapped=min(p.duration,(time*p.frameRate).rounded()/p.frameRate)
            let position=track.key(at:time,tolerance:1e-8)?.time ?? snapped
            if let k=track.key(at:position,tolerance:1e-8) {
                track.update(id:k.id,value:value)
                track.update(id:k.id,easing:ease)
            } else {
                let i = track.keys.firstIndex(where: { $0.time > position }) ?? track.keys.endIndex
                track.keys.insert(Keyframe(time:position,value:value,easing:ease),at:i)
            }
            lens.irisStops=track
            guard lens.validKeys else { throw Problem.key }
            p.camera.multiplane?.photoDefocus=lens
        case let .removeApertureKey(time):
            guard var lens=p.camera.multiplane?.photoDefocus,p.camera.multiplane?.enabled==true else { throw Problem.missing }
            guard time.isFinite,time >= 0, time <= p.duration, var t=lens.irisStops,
                  let k=t.key(at:time,tolerance:1e-8),t.remove(id:k.id) else { throw Problem.key }
            lens.irisStops=t.isEmpty ? nil : t
            p.camera.multiplane?.photoDefocus=lens
        case .gaussian:
            guard p.camera.multiplane?.photoDefocus != nil else { throw Problem.missing }
            p.camera.multiplane?.photoDefocus?.iris = nil
        case .legacy:
            p.camera.multiplane?.photoDefocus=nil
        }
        if !CompositeMaskGraph.sources(in:p.layers).isEmpty {
            // The same capability check applies to the native inspector as
            // to model proposals. An unsupported lens must not be stored.
            try GroupCompositeEdit.validate(p)
        }
        project = p
    }
}
