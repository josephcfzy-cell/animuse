import Foundation

enum SubjectCameraEdit {
    enum Edit {
        case set(id:UUID?,targets:[UUID],start:Double,end:Double,mode:SubjectCameraCue.Mode,
                 margin:Double,lookAhead:Double,smooth:Double,blend:Double,motion:SubjectCameraCue.Motion? = nil)
        case remove(id:UUID)
    }
    enum Problem:LocalizedError {
        case targets, values, overlap, missing
        var errorDescription:String? {
            switch self {
            case .targets:return "请选择 1–8 个含可渲染稿件的本地图层或组，不能选纯粒子；每段最多覆盖 128 个稿件。"
            case .values:return "请指定合法起止帧、留边和镜头速度参数。"
            case .overlap:return "跟随时段不得重叠；每个工程最多 24 个。"
            case .missing:return "所选镜头设置已删除。"
            }
        }
    }

    @discardableResult static func apply(_ operation:Edit,in p:inout Project) throws -> UUID {
        var cues = p.camera.subjectCues ?? []
        let id:UUID
        switch operation {
        case let .remove(key):
            guard let index = cues.firstIndex(where: { $0.id == key }) else { throw Problem.missing }
            cues.remove(at:index)
            id = key
        case let .set(key,targets,start,end,mode,margin,look,smooth,blend,motion):
            let selection = Set(targets)
            guard selection.count == targets.count,(1...8).contains(selection.count) else { throw Problem.targets }
            let table = Dictionary(p.layers.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
            let blocked = Set(p.linkedSceneList.flatMap { $0.layers.values })
            var covered = Set<UUID>()
            for id in targets {
                guard let l = table[id], (l.isRenderable && l.kind != .particle || l.isContainer),
                      !blocked.contains(id) else { throw Problem.targets }
                let pieces = ([id]+p.descendants(ofLayer:id)).filter { member in
                    guard let part=table[member] else { return false }
                    return part.isRenderable && part.kind != .particle
                }
                guard !pieces.isEmpty,!pieces.contains(where:blocked.contains) else { throw Problem.targets }
                covered.formUnion(pieces)
            }
            guard (1...128).contains(covered.count), start.isFinite,end.isFinite,start>=0,end<=p.duration+1e-9,
                  (1...1000).contains(p.fps),p.duration.isFinite,p.duration>0 else { throw Problem.values }
            let fps=p.frameRate
            // Use the same rational clock as rendering. Dividing a frame
            // by a rounded Double rate can move a 1001-based boundary one
            // ULP past its image, shifting inclusion by a whole frame.
            guard let first = Int(exactly:(start*fps).rounded()),
                  let stop = Int(exactly:(end*fps).rounded()) else { throw Problem.values }
            let a = p.frameClock.seconds(first), b = p.frameClock.seconds(stop)
            let existing = key ?? cues.first(where: { abs($0.start-a)<1e-9 && abs($0.end-b)<1e-9 })?.id
            let style = motion ?? cues.first(where:{ $0.id == existing })?.motion ?? .steady
            let item = SubjectCameraCue(id:existing ?? UUID(),targets:targets,start:a,end:b,mode:mode,
                                        margin:margin,lookAhead:look,smooth:smooth,blend:blend,tracksDepth:true,
                                        motion:style == .steady ? nil : style)
            guard item.numericOK,b<=p.duration+1e-9 else { throw Problem.values }
            if let existing {
                guard let i=cues.firstIndex(where:{ $0.id==existing }) else { throw Problem.missing }
                cues[i]=item
            } else { cues.append(item) }
            guard SubjectCameraCue.valid(cues,layers:Set(p.layers.map(\.id))) else { throw Problem.overlap }
            id=item.id
        }
        cues.sort { $0.start < $1.start }
        p.camera.subjectCues=cues.isEmpty ? nil : cues
        return id
    }
}
