import Foundation

extension StudioDynamics {
    static func placement(_ name: String, in p: Project) -> ActionInstance? {
        let items = p.actionInstanceList.filter { $0.name == name }
        return items.count == 1 ? items.first : nil
    }

    /// Build the same Core edits as the panels, on a private value. Resolve
    /// names at execution time: an earlier command may have created a key,
    /// changed topology, or removed the referenced layer.
    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double, status:String) {
        guard let args = Arguments(self,a), t.isFinite, t >= 0, t <= p.duration else {
            return (t,"bad studio arguments")
        }
        let bad = "bad " + rawValue
        // The source/receiver finder is deliberately coarse. Once the caller
        // names its mask endpoints, run the native edit and return its reason.
        guard self == .mask || prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p, status = "ok"
        func layer(_ name: String) -> UUID? { StudioActions.exactLayer(name,in:p)?.id }
        func bone(_ name: String) -> UUID? { StudioActions.exactBone(name,in:p)?.id }
        do {
            switch self {
            case .transition:
                guard let root = bone(a.target) else { return (t,bad) }
                if a.shape == "rotationGroup" {
                    let rest = a.switchTo.components(separatedBy:",")
                    let ids = rest.compactMap(bone)
                    guard ids.count == rest.count else { return (t,bad) }
                    status = try CurveStudio.repairRotationTransition([root]+ids,first:Int(a.from),last:Int(a.to),cut:Int(a.value),
                        maxStep:a.x,maxDelta:a.y,maxShift:a.size,in:&draft)
                } else if a.shape == "plantedRoot" {
                    guard let left = bone(a.text),let right = bone(a.switchTo) else { return (t,bad) }
                    status = try CurveStudio.repairTransition(root:root,first:Int(a.from),last:Int(a.to),cut:Int(a.value),
                        maxCrossing:a.x,maxVelocityDelta:a.y,maxShift:a.size,feet:[left,right],contactTolerance:a.moveX,in:&draft)
                } else {
                    status = try CurveStudio.repairTransition(root:root,first:Int(a.from),last:Int(a.to),cut:Int(a.value),
                        maxCrossing:a.x,maxVelocityDelta:a.y,maxShift:a.size,in:&draft)
                }
            case .support:
                guard let center = bone(a.target),let left = bone(a.text),let right = bone(a.switchTo) else { return (t,bad) }
                let schedule = CurveStudio.SupportSchedule(left:Int(a.from)...Int(a.to),right:Int(a.x)...Int(a.y))
                if a.shape == "contactSupport" {
                    status = try CurveStudio.repairSupportContacts(center:center,left:left,right:right,schedule:schedule,
                        floorY:a.floorY,tolerance:a.value,halfWidth:a.size,maxShift:a.moveX,maxFootShift:a.moveY,in:&draft)
                } else {
                    status = try CurveStudio.repairSupport(center:center,left:left,right:right,schedule:schedule,
                        floorY:a.floorY,tolerance:a.value,halfWidth:a.size,maxShift:a.moveX,in:&draft)
                }
            case .handoff:
                guard let prop = bone(a.target),let giver = bone(a.text),let receiver = bone(a.switchTo) else { return (t,bad) }
                status = try CurveStudio.handoff(prop:prop,giver:giver,receiver:receiver,frame:Int(a.from),tolerance:a.value,in:&draft)
            case .plant:
                guard let id = bone(a.target) else { return (t,bad) }
                let boneReference = ["boneContact","mutualContact","gaitDrift"].contains(a.shape)
                let reference = a.switchTo.isEmpty || boneReference ? nil : layer(a.switchTo)
                guard a.switchTo.isEmpty || boneReference || reference != nil else { return (t,bad) }
                if a.shape == "gaitDrift" {
                    guard let second = bone(a.switchTo) else { return (t,bad) }
                    status = try CurveStudio.repairGaitDrift(left:id,right:second,first:Int(a.from),last:Int(a.to),
                        floorY:a.floorY,floorTolerance:a.size,maxSpeed:a.x,minRun:Int(a.hold),
                        driftTolerance:a.value,maxShift:a.moveX,in:&draft)
                } else if a.shape == "mutualContact" {
                    guard let second = bone(a.switchTo) else { return (t,bad) }
                    status = try CurveStudio.repairMutualContact(id,second,first:Int(a.from),last:Int(a.to),
                        tolerance:a.value,maxShift:a.x,in:&draft)
                } else if a.shape == "boneContact" {
                    guard let source = bone(a.switchTo) else { return (t,bad) }
                    status = try CurveStudio.repairPlant(tipID:id,referenceBoneID:source,
                        first:Int(a.from),last:Int(a.to),tolerance:a.value,in:&draft).summary
                } else if a.shape == "gripGroup" {
                    let names = a.text.components(separatedBy:",")
                    let others = names.compactMap { bone($0) }
                    guard let reference,others.count == names.count,
                          let offsets = StudioDynamics.gripOffsets(a.hint,count:names.count+1) else { return (t,bad) }
                    status = try CurveStudio.repairPlantGroup([id]+others,reference:reference,offsets:offsets,
                        first:Int(a.from),last:Int(a.to),tolerance:a.value,in:&draft)
                } else if a.shape == "plantGroup" {
                    let names = a.text.components(separatedBy:",")
                    let others = names.compactMap { bone($0) }
                    guard others.count == names.count else { return (t,bad) }
                    status = try CurveStudio.repairPlantGroup([id]+others,first:Int(a.from),last:Int(a.to),tolerance:a.value,in:&draft)
                } else if a.shape == "dualGrip" {
                    guard let reference,let second = bone(a.text) else { return (t,bad) }
                    status = try CurveStudio.repairDualGrip(id,second,reference:reference,firstOffset:Vec2(a.x,a.y),
                        secondOffset:Vec2(a.moveX,a.moveY),first:Int(a.from),last:Int(a.to),tolerance:a.value,in:&draft)
                } else {
                    status = try CurveStudio.repairPlant(tipID:id,referenceID:reference,first:Int(a.from),last:Int(a.to),tolerance:a.value,in:&draft).summary
                }
            case .cloth:
                guard let settings = args.clothSettings, let id = layer(a.target) else { return (t,bad) }
                let circle = a.switchTo.isEmpty ? nil : layer(a.switchTo)
                guard a.switchTo.isEmpty || circle != nil else { return (t,bad) }
                do { status = try ClothStage.bake(settings,layerID:id,circleID:circle,in:&draft).summary }
                catch { return (t,bad + ": " + error.localizedDescription) }
            case .spring:
                guard let source = bone(a.switchTo), let follower = bone(a.target), let mode = args.springMode
                else { return (t,bad) }
                let settings = SpringFollow.Settings(source:source,follower:follower,mode:mode,first:Int(a.from),last:Int(a.to),
                    delay:Int(a.rotate),gain:a.intensity,mass:a.value,stiffness:a.stiffness,damping:a.moveY,wind:a.x,gravity:a.y,
                    gusts:args.springGusts)
                do { status = try SpringFollow.bake(settings,in:&draft) }
                catch { return (t,bad + ": " + error.localizedDescription) }
            case .rigid:
                var settings = RigidStage.Settings(first:Int(a.from),last:Int(a.to),wind:a.x,gravity:a.y,
                                                   restitution:a.value,friction:a.moveX)
                settings.rolling = a.hint == "roll"
                settings.boundary = args.rigidBoundary
                settings.link = args.rigidLink
                for (name,body) in zip(args.names,args.colliders) {
                    guard let id = layer(name) else { return (t,bad) }
                    settings.bodies.append(.init(id:id,proxy:body.proxy,mass:body.mass,velocity:body.velocity,
                                                 spin:body.spin,followsKeys:body.followsKeys))
                }
                do { status = try RigidStage.bake(settings,in:&draft).summary }
                catch { return (t,bad + ": " + error.localizedDescription) }
            case .follow,.editFollow:
                guard let id = layer(a.target), let rail = layer(a.switchTo), id != rail else { return (t,bad) }
                if self == .follow {
                    try draft.setPathFollow(target:id,guide:rail,shape:Int(a.value),orientation:a.shape != "fixed",
                                            offset:a.rotate,normal:a.moveY,start:a.from,end:a.to,
                                            from:a.x,to:a.y,ease:args.ease,bend:a.shape == "bend")
                    guard let keys = draft.layer(id)?.pathFollow?.progress.keys, let first = keys.first, let last = keys.last else { return (t,bad) }
                    status = "\(first.time)–\(last.time)s · 进度 \(first.value)→\(last.value) · \(a.ease)"
                } else {
                    try draft.editPathFollow(target:id,guide:rail,shape:Int(a.value),orientation:a.shape != "fixed",
                                             offset:a.rotate,normal:a.moveY,bend:a.shape == "bend",time:a.from)
                    status = "整段替换引导参数，保留全部进度键 · 预览 \(a.from)s"
                }
            case .progress,.dropProgress,.unfollow:
                guard let id = layer(a.target) else { return (t,bad) }
                if self == .progress {
                    try draft.keyPathProgress(target:id,time:a.from,value:a.value,ease:args.ease)
                    guard let keys = draft.layer(id)?.pathFollow?.progress.keys,
                          let key = keys.min(by:{ abs($0.time - a.from) < abs($1.time - a.from) }) else { return (t,bad) }
                    status = "\(key.time)s · 进度 \(key.value) · \(key.easing.rawValue)"
                } else if self == .dropProgress {
                    try draft.removePathProgress(target:id,time:a.from)
                } else { try draft.clearPathFollow(target:id) }
            case .mask where Self.isMaskRevision(a):
                let target = try Self.reviseMask(a,in:&draft)
                guard let row = draft.layer(target) else { return (t,bad) }
                if a.shape == "plate" {
                    guard let reflection = MaskStackEdit.PupilPlateRegistration.Reflection(rawValue:a.hint)
                    else { return (t,bad) }
                    status = "「\(a.switchTo)」固定旋转 \(Int(a.rotate))° · \(reflection.label)；不修改蒙版栈及原始图像"
                } else if a.shape == "plate_offset" {
                    status = "「\(a.switchTo)」沿画布 X \(a.moveX)、Y \(a.moveY) 像素偏移；保留旋转、镜像、关键帧及图像"
                } else if a.shape == "strength" {
                    status = "「\(a.switchTo)」强度 \(a.opacity)；其余 \(row.maskStencils.count-1) 项、顺序和来源不变"
                } else {
                    status = "「\(a.switchTo)」移动到「\(a.text)」\(a.shape == "after" ? "之后" : "之前")；保留全部 \(row.maskStencils.count) 项和设置"
                }
            case .mask,.unmask:
                guard let id = layer(a.target), let art = draft.layer(id) else { return (t,bad) }
                if self == .unmask {
                    try MaskStackEdit.apply(.clear(target:id),in:&draft)
                    status = "移除 \(art.maskStencils.count) 个蒙版源，保留原图层"
                } else {
                    var entries = [MaskStencil]()
                    for item in args.mattes {
                        guard let source = layer(item.name) else { return (t,bad) }
                        entries.append(.init(source:source,operation:item.operation,inverted:item.inverted,opacity:item.opacity,
                                             excludeStrokes:item.excludeStrokes ? true : nil,expandPixel:item.expandPixel ? true : nil,
                                             composited:item.composited ? true : nil))
                    }
                    guard entries != art.maskStencils else { return (t,"bad unchanged edit") }
                    try MaskStackEdit.apply(.set(target:id,entries:entries),in:&draft)
                    status = "\(art.maskStencils.count) → \(entries.count) 个蒙版源，源图层显隐不变"
                    let fill = args.mattes.filter(\.excludeStrokes).map(\.name)
                    if !fill.isEmpty { status += "；只采样填充、排除描边：" + fill.joined(separator:"、") }
                    else if art.maskStencils.contains(where:{ $0.excludeStrokes == true }) { status += "；全部计入描边" }
                    let composite = args.mattes.filter(\.composited).map(\.name)
                    if !composite.isEmpty { status += "；采样完整组合成 Alpha：" + composite.joined(separator:"、") }
                    let grown = args.mattes.filter(\.expandPixel).map(\.name)
                    if !grown.isEmpty { status += "；外扩一像素：" + grown.joined(separator:"、") }
                    else if art.maskStencils.contains(where:{ $0.expandPixel == true }) { status += "；取消外扩" }
                }
            case .cage,.dropCageKey,.removeCage,.split,.flip,.rebind:
                guard let id = layer(a.target) else { return (t,bad) }
                switch self {
                case .cage:
                    let binding = a.shape == "bind" ? bone(a.switchTo) : nil
                    guard a.shape != "bind" || binding != nil else { return (t,bad) }
                    if a.shape == "unbind" {
                        guard let cage = draft.layer(id)?.warpCage, cage.bones.indices.contains(Int(a.value)),
                              cage.bones[Int(a.value)] != nil else { return (t,bad) }
                    }
                    try draft.setWarpCage(layerID:id,columns:Int(a.x),rows:Int(a.y),vertex:Int(a.value),
                                          offset:Vec2(a.moveX,a.moveY),time:a.from,easing:args.ease,hold:a.hold == 1,
                                          bone:binding,unbind:a.shape == "unbind")
                case .dropCageKey:
                    guard (draft.layer(id)?.warpCage?.keys.count ?? 0) > 1 else { return (t,bad) }
                    try draft.removeWarpCage(layerID:id,time:a.from)
                case .removeCage: try draft.removeWarpCage(layerID:id)
                case .rebind: try draft.rebindWarpPin(layerID:id,vertex:Int(a.from),local:Vec2(a.x,a.y),time:t)
                case .split: try draft.splitWarpCage(layerID:id,face:Int(a.from),u:a.x,v:a.y,time:t)
                case .flip: try draft.flipWarpEdge(layerID:id,vertex:Int(a.from),other:Int(a.to),time:t)
                default: return (t,bad)
                }
                if let cage = draft.layer(id)?.warpCage {
                    status = "\(cage.rest.count) 点 · \(cage.triangles.count / 3) 面 · \(cage.keys.count) 帧"
                }
            case .curves: status = try CurveStudio.group(a.target,channels:args.names,in:&draft)
            case .removeGroup: status = try CurveStudio.remove(a.target,in:&draft)
            case .transform:
                if a.shape == "snapFrames" {
                    status = try CurveStudio.apply(.snapFrames,a.target,from:a.from,to:a.to,in:&draft)
                } else if a.shape == "removeRedundant" {
                    status = try CurveStudio.removeRedundantGroup(a.target,from:a.from,to:a.to,in:&draft)
                } else if a.shape == "smoothValues" {
                    status = try CurveStudio.smoothGroup(a.target,from:a.from,to:a.to,strength:a.moveX,in:&draft)
                } else {
                    status = try CurveStudio.transform(a.target,from:a.from,to:a.to,shift:a.x,stretch:a.y,
                                                       gain:a.moveX,offset:a.moveY,in:&draft)
                }
            case .handles:
                status = try CurveStudio.handles(a.target,from:a.from,to:a.to,cp1:Vec2(a.x,a.y),
                                                 cp2:Vec2(a.moveX,a.moveY),in:&draft)
            case .easeGroup:
                status = try CurveStudio.apply(args.segmentEdit ?? .easing(args.ease),a.target,from:a.from,to:a.to,in:&draft)
            case .holdFrames:
                status = try CurveStudio.holdFrames(a.target,from:Int(a.from),to:Int(a.to),
                                                     step:Int(a.value),phase:Int(a.x),in:&draft)
            case .values:
                status = try CurveStudio.apply(.setValue(a.value),a.target,from:a.from,to:a.to,in:&draft)
            case .view:
                guard let scale = args.scale else { return (t,bad) }
                status = try CurveStudio.view(a.target,from:a.from,to:a.to,scale:scale,colors:args.colors,in:&draft)
            case .cycle,.stopCycle:
                guard let item = Self.placement(a.target,in:p) else { return (t,bad) }
                if self == .cycle {
                    guard let mode = args.mode else { return (t,bad) }
                    try ActionCycleEdit.apply(.set(id:item.id,mode:mode,rate:a.value,phase:a.from,reverse:a.hint == "reverse"),in:&draft)
                    status = "\(item.start)–\(item.end)s · \(mode.title)"
                } else {
                    try ActionCycleEdit.apply(.clear(id:item.id),in:&draft)
                    status = "恢复按时段重复 \(item.repeats) 次，保留动作源和实例"
                }
            case .reflect:
                guard let root = bone(a.target), let mode = args.reflection else { return (t,bad) }
                var pairs = [PoseReflectEdit.Pair]()
                for i in stride(from:0,to:args.names.count,by:2) {
                    guard let first = bone(args.names[i]), let second = bone(args.names[i+1]),
                          first != root, second != root else { return (t,bad) }
                    pairs.append(.init(first:first,second:second))
                }
                let count: Int
                if a.hint == "singleFrame" {
                    count = try PoseReflectEdit.applyFrame(root:root,pairs:pairs,mode:mode,frame:Int(a.from),axis:PoseReflectEdit.Axis(rawValue:a.text) ?? .bindVertical,in:&draft)
                } else {
                    count = try PoseReflectEdit.apply(root:root,pairs:pairs,mode:mode,at:a.from,in:&draft)
                }
                status = "\(mode.title) · \(count) 根骨骼"
            case .tint,.resetTint:
                guard let side = args.side else { return (t,bad) }
                if self == .tint { try TraceTintEdit.apply(.set(side:side,color:a.color,opacity:a.value),in:&draft) }
                else { try TraceTintEdit.apply(.reset(side:side),in:&draft) }
                status = side.title
            }
        } catch {
            if (self == .mask || self == .unmask),
               error is MaskStackEdit.Problem || error is CompositeMaskGraph.Problem || error is MemberMask.Problem {
                return (t,bad + ": " + error.localizedDescription)
            }
            return (t,bad)
        }
        guard draft != p else { return (t,"bad unchanged edit") }
        p = draft
        return (t,status)
    }
}
