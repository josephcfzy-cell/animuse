import Foundation

// MARK: - Reviewed AI actions and the native dial editor share these operations

private extension Array where Element: DialStop {
    mutating func putStop(_ value: Element) throws {
        if let index = firstIndex(where: { abs($0.angle - value.angle) <= 1e-7 }) { self[index] = value }
        else { insert(value, at: firstIndex(where: { $0.angle > value.angle }) ?? count) }
        try validateDial()
    }

    mutating func removeStop(_ angle: Double?) throws {
        guard let angle else { removeAll(); return }
        guard let index = firstIndex(where: { abs($0.angle - angle) <= 1e-7 }) else { throw SmartDialError.missing }
        remove(at: index)
    }
}

extension Project {
    private func checkSmartDriver(_ id: UUID) throws {
        guard let b = bone(id), !b.tags.contains("local-rig:anchor") else { throw SmartDialError.driver }
        guard !linkedSceneList.contains(where: { $0.bones.values.contains(id) }) else { throw SmartDialError.ownership }
    }

    private func smartLayerSlot(_ id: UUID) throws -> Int {
        guard let i = layerIndex(id) else { throw SmartDialError.topology }
        guard layers[i].jointPatch == nil, !layers.contains(where: { $0.meshStage != nil && $0.childIDs.contains(id) }),
              !linkedSceneList.contains(where: { $0.layers.values.contains(id) }) else { throw SmartDialError.ownership }
        return i
    }

    /// Sparse deltas from the immutable source art, not the currently displayed
    /// (potentially already corrected, painted and skinned) coordinates.
    mutating func setSmartShape(layerID: UUID, driver: UUID, angle: Double, indices: [Int], deltas: [Vec2],
                                strength: Double = 1, easing: Easing = .linear) throws {
        try checkSmartDriver(driver)
        let i = try smartLayerSlot(layerID)
        var target = layers[i]
        guard target.kind == .vector, let art = target.art else { throw SmartDialError.topology }
        var tracks = target.smartShapes ?? []
        let j = tracks.firstIndex(where: { $0.driver == driver }) ?? tracks.count
        if j == tracks.count {
            tracks.append(SmartShapeTrack(driver: driver, topology: art.pointTopology, stops: []))
        }
        let stop = SmartShapeStop(angle: angle, indices: indices, deltas: deltas, strength: strength, easing: easing)
        try tracks[j].stops.putStop(stop)
        target.smartShapes = tracks
        try target.validateSmartShapes(bones: Set(bones.map(\.id)))
        if art.hasLiquidShapes || art.hasInk {
            let offsets = target.smartOffsets(in: art, rotations: [driver: angle])
            let points = PointEditing.points(in: art).map { $0.position + (offsets[$0.ref] ?? .zero) }
            guard let sample = art.replacingPositions(points) else { throw SmartDialError.topology }
            _ = try sample.resolvingInk(at: 0)
        }
        layers[i] = target
    }

    /// Record a hand-sculpted or generated shape without carrying over its
    /// paint, parenting, keys, or bindings. Keep anchor and handle deltas.
    mutating func setSmartShape(layerID: UUID, driver: UUID, angle: Double, shape: VectorArt,
                                strength: Double = 1, easing: Easing = .linear) throws {
        guard let art = layer(layerID)?.art, art.pointTopology == shape.pointTopology else { throw SmartDialError.topology }
        let rest = PointEditing.points(in: art), goal = PointEditing.points(in: shape)
        guard rest.count == goal.count, (1...4096).contains(rest.count) else { throw SmartDialError.limit }
        var indices: [Int] = [], deltas: [Vec2] = []
        for i in rest.indices {
            let delta = goal[i].position - rest[i].position
            guard delta.x.isFinite, delta.y.isFinite else { throw SmartDialError.point }
            if abs(delta.x) > 1e-8 || abs(delta.y) > 1e-8 { indices.append(i); deltas.append(delta) }
        }
        guard !indices.isEmpty else { throw SmartDialError.capture }
        try setSmartShape(layerID: layerID, driver: driver, angle: angle, indices: indices,
                          deltas: deltas, strength: strength, easing: easing)
    }

    /// Capture a compatible source's *local time track*. In particular a self
    /// capture never samples an earlier corrective into the new target.
    mutating func setSmartShape(layerID: UUID, driver: UUID, angle: Double, source: UUID, time: Double,
                                strength: Double = 1, easing: Easing = .linear) throws {
        guard time.isFinite, time >= 0, time <= duration else { throw SmartDialError.time }
        guard let source = layer(source), source.kind == .vector,
              let shape = source.vectorArt(at: time) else { throw SmartDialError.topology }
        try setSmartShape(layerID: layerID, driver: driver, angle: angle, shape: shape,
                          strength: strength, easing: easing)
    }

    mutating func removeSmartShape(layerID: UUID, driver: UUID, angle: Double? = nil) throws {
        let i = try smartLayerSlot(layerID)
        guard var tracks = layers[i].smartShapes, let j = tracks.firstIndex(where: { $0.driver == driver })
        else { throw SmartDialError.missing }
        try tracks[j].stops.removeStop(angle)
        if tracks[j].stops.isEmpty { tracks.remove(at: j) }
        layers[i].smartShapes = tracks.isEmpty ? nil : tracks
    }

    private mutating func editSmartChannels(target: UUID?, property: SmartProperty,
                                            _ edit: (inout [SmartChannelTrack]) throws -> Void) throws {
        let ids = Set(bones.map(\.id))
        if property.isCamera {
            guard target == nil else { throw SmartDialError.channel }
            var channels = camera.smartChannels ?? []
            try edit(&channels)
            let result = channels.isEmpty ? nil : channels
            try SmartChannelTrack.validate(result, bones: ids)
            camera.smartChannels = result
        } else if property.isBone {
            guard let target, let i = boneIndex(target) else { throw SmartDialError.channel }
            try checkSmartDriver(target)
            var channels = bones[i].smartChannels ?? []
            try edit(&channels)
            let result = channels.isEmpty ? nil : channels
            try SmartChannelTrack.validate(result, bones: ids, bone: target)
            if property == .boneRotation {
                let old = Set((bones[i].smartChannels ?? []).filter { $0.property == .boneRotation }.map(\.driver))
                let next = Set((result ?? []).filter { $0.property == .boneRotation }.map(\.driver))
                for driver in next.subtracting(old) {
                    guard !SmartChannelTrack.closesRotationCycle(bones,driver:driver,target:target)
                    else { throw SmartDialError.dependencyCycle }
                }
            }
            bones[i].smartChannels = result
        } else {
            guard let target else { throw SmartDialError.channel }
            let i = try smartLayerSlot(target)
            var channels = layers[i].smartChannels ?? []
            try edit(&channels)
            let result = channels.isEmpty ? nil : channels
            try SmartChannelTrack.validate(result, bones: ids, layer: layers[i])
            layers[i].smartChannels = result
        }
    }

    mutating func setSmartChannel(target: UUID?, driver: UUID, property: SmartProperty,
                                  angle: Double, delta: Double, easing: Easing = .linear,
                                  scope: SmartPaintScope? = nil) throws {
        try checkSmartDriver(driver)
        if let scope {
            guard let l = layer(target), property.canRecord(on:l,scope:scope) else { throw SmartDialError.paintAddress }
        }
        if let problem = property.optic?.issue(camera.multiplane) { throw problem }
        if (property.isPaint || property.isEffect) && scope == nil {
            guard let layer = layer(target), property.canRecord(on:layer) else { throw SmartDialError.channel }
        }
        if property == .boneRotation, let target,
           chainOwnsRotation(target) || bone(target)?.ikTargetID != nil ||
           bones.contains(where: { $0.parentID == target && $0.ikTargetID != nil && $0.ikChain == nil }) {
            throw SmartDialError.invalidKey
        }
        let keepImportedAngle = mohoOrigin != nil && (property == .boneX || property == .boneY)
        try editSmartChannels(target: target, property: property) { tracks in
            let i = tracks.firstIndex(where: { $0.driver == driver && $0.property == property && $0.scope == scope }) ?? tracks.count
            if i == tracks.count { tracks.append(SmartChannelTrack(driver: driver, property: property, stops: [], scope: scope)) }
            if property == .layerVisibility {
                guard easing == .linear, property.accepts(delta,layer:nil) else { throw SmartDialError.channel }
                try tracks[i].stops.putStop(.displayGate(angle:angle,shown:delta == 1))
                return
            }
            var replacement = SmartChannelStop(angle:angle, delta:delta, easing:easing)
            // Changing a value must not silently replace an action's held cut
            // with an interpolated index, or discard an unchanged custom curve.
            if let old = tracks[i].stops.first(where: { abs($0.angle - angle) <= 1e-7 }) {
                if old.easing == easing || old.incoming?.hold == true { replacement.incoming = old.incoming }
                // A displayed/typed decimal can identify the imported
                // signed stop without rewriting its exact angle.
                if keepImportedAngle { replacement.angle = old.angle }
            }
            try tracks[i].stops.putStop(replacement)
        }
    }

    mutating func removeSmartChannel(target: UUID?, driver: UUID, property: SmartProperty, angle: Double? = nil,
                                     scope: SmartPaintScope? = nil) throws {
        try editSmartChannels(target: target, property: property) { tracks in
            guard let i = tracks.firstIndex(where: { $0.driver == driver && $0.property == property && $0.scope == scope })
            else { throw SmartDialError.missing }
            try tracks[i].stops.removeStop(angle)
            if tracks[i].stops.isEmpty { tracks.remove(at: i) }
        }
    }

    /// Toggle only the requested scalar track, retaining all stops and keys.
    /// editSmartChannels validates the copy before publication, including
    /// subsequent edits/removals that might otherwise break the seam.
    mutating func setSmartFullTurn(target: UUID, driver: UUID, property: SmartProperty, enabled: Bool) throws {
        try checkSmartDriver(driver)
        guard property.supportsFullTurn else { throw SmartDialError.fullTurn }
        try editSmartChannels(target:target,property:property) { tracks in
            guard let i = tracks.firstIndex(where: { $0.driver == driver && $0.property == property && $0.scope == nil })
            else { throw SmartDialError.missing }
            tracks[i].fullTurn = enabled
        }
    }

    func hasSmartFullTurn(_ driver: UUID) -> Bool {
        layers.contains { $0.smartChannels?.contains(where: { $0.driver == driver && $0.fullTurn }) == true }
    }

    /// Exact-time upsert: the editor's ordinary 1/60s hit slop would clobber
    /// adjacent keys in 120-fps materials. Verify the actual IK/FK result on
    /// a draft instead of reporting a key that an existing solver overrides.
    mutating func keySmartDriver(driver: UUID, angle: Double, time: Double, easing: Easing = .linear) throws {
        try checkSmartDriver(driver)
        guard time.isFinite, time >= 0, time <= duration else { throw SmartDialError.time }
        guard angle.isFinite, abs(angle) <= 180 || (abs(angle) <= 3600 && hasSmartFullTurn(driver)),
              let i = boneIndex(driver) else { throw SmartDialError.angle }
        var draft = self
        var track = bones[i].anim.rotation
        guard !track.isMuted else { throw SmartDialError.invalidKey }
        if track.isEmpty && time > 1e-7 {
            let start = Pose(project: self, time: 0).dialRotations[driver] ?? 0
            track.keys.append(Keyframe(time: 0, value: start, easing: easing))
        }
        if let k = track.keys.firstIndex(where: { abs($0.time - time) <= 1e-7 }) {
            track.keys[k].value = angle
            track.keys[k].easing = easing
            track.keys[k].curveWindow = nil
        } else {
            let k = track.keys.firstIndex(where: { $0.time > time }) ?? track.keys.count
            track.keys.insert(Keyframe(time: time, value: angle, easing: easing), at: k)
        }
        draft.bones[i].anim.rotation = track
        guard let resolved = Pose(project: draft, time: time).dialRotations[driver],
              abs(resolved - angle) < 1e-6 else { throw SmartDialError.invalidKey }
        self = draft
    }
}

/// A disposable authoring board. Tapping a stop opens its raw sculpt (before
/// strength, other drivers or time keys), so repeated edits never compound.
struct SmartSculpt {
    let base: VectorArt
    private(set) var shape: VectorArt

    init(layer: Layer, stop: SmartShapeStop? = nil) throws {
        guard layer.kind == .vector, let art = layer.art, !art.isEmpty else { throw SmartDialError.topology }
        let points = PointEditing.points(in: art)
        guard (1...4096).contains(points.count) else { throw SmartDialError.limit }
        base = art
        shape = art
        if let stop {
            var coords = points.map(\.position)
            guard stop.deltas.count == stop.indices.count else { throw SmartDialError.point }
            for (index, delta) in zip(stop.indices, stop.deltas) {
                guard coords.indices.contains(index) else { throw SmartDialError.point }
                coords[index] += delta
            }
            guard let sample = art.replacingPositions(coords) else { throw SmartDialError.topology }
            shape = sample
        }
    }

    mutating func move(_ ref: PointRef, to target: Vec2) throws {
        // Reuse the editor's seam welding and adjacent tangent policy without
        // storing a single key on the user's object.
        var scratch = Layer(name: "", kind: .vector, art: shape)
        try scratch.keyPoint(ref, to: target, at: 0, easing: .linear)
        guard let update = scratch.vectorArt(at: 0) else { throw SmartDialError.topology }
        shape = update
    }

    mutating func copy(_ source: Layer, time: Double) throws {
        guard let sample = source.vectorArt(at: time), sample.pointTopology == base.pointTopology,
              let update = base.replacingPositions(PointEditing.points(in: sample).map(\.position)) else {
            throw SmartDialError.topology
        }
        shape = update
    }
}

// MARK: - Turn a named action into a signed, editable Smart Bone control

struct SmartActionTake {
    enum Driver { case create(String), existing(UUID) }
    enum Issue: LocalizedError {
        case noSource, duplicate, boneLimit, tooMany, blocked, modifier, malformed, occupied, noMotion
        var errorDescription: String? {
            switch self {
            case .noSource: return "请先在动作引用中保存一段带变化的本地动作。"
            case .duplicate: return "请给新拨杆取一个未占用的名称，最多 40 个字符。"
            case .boneLimit: return "工程已达到 512 根骨骼上限，请沿用已有的控制骨。"
            case .tooMany: return "一次最多录制 128 条变化轨，每条正负方向合计最多 32 档。"
            case .blocked: return "请选择独立的本地控制骨和有效的本地目标，避免自驱动、跟随或 IK 旋转冲突。"
            case .modifier: return "时间修饰器不能直接换算成角度。请先复制动作并移除修饰器或烘焙成键。"
            case .malformed: return "源键越界、重叠或不能按当前角度录制。缩放须保持方向，切图须使用有效的本地图稿。"
            case .occupied: return "该驱动已有同一方向、同一属性的档位。请用另一方向或新拨杆，原录制未覆盖。"
            case .noMotion: return "动作只有静止或静音轨。录制以动作第 0 秒为零增量，请选择有变化的动作。"
            }
        }
    }
    struct Row {
        let target: UUID
        let name: String
        let property: SmartProperty
        let stops: [SmartChannelStop]
        func delta(at angle:Double) -> Double {
            var value = 0.0
            stops.sampleDial(at:angle) { value += $0.delta * $1 }
            return value
        }
    }
    let driver: UUID
    let rows: [Row]
    let muted: Int
    let constant: Int
    var summary: String {
        let targets = Set(rows.map(\.target)).count, n = rows.reduce(0) { $0 + $1.stops.count }
        return "\(targets) 个目标 · \(rows.count) 条变化轨 · \(n) 档 · 略过静音 \(muted)、静止 \(constant) 轨"
    }
}

extension Project {
    /// All validation and writes are transactional. No live source reference:
    /// a later change to the action cannot overwrite hand-edited dial stops.
    @discardableResult
    mutating func recordSmartAction(_ id:UUID, on destination:SmartActionTake.Driver,
                                    angle:Double, replayDriverID:UUID? = nil) throws -> SmartActionTake {
        typealias Issue = SmartActionTake.Issue
        guard (0.01...180).contains(abs(angle)) else { throw SmartDialError.angle }
        let matches = actionList.filter { $0.id == id }
        guard matches.count == 1, let clip = matches.first,
              clip.duration > 0, clip.duration < 1_000_000 else { throw Issue.noSource }
        var draft = self
        let driver: UUID
        switch destination {
        case .create(let name):
            // Match the editor planner without importing the AI layer into Core.
            func normalized(_ value:String) -> String {
                value.lowercased().replacingOccurrences(of:" ",with:"_").replacingOccurrences(of:"-",with:"_")
            }
            guard bones.count < 512 else { throw Issue.boneLimit }
            guard Bone.validControlLabel(name), UUID(uuidString:name) == nil,
                  !bones.contains(where: { normalized($0.name) == normalized(name) }) else { throw Issue.duplicate }
            let index = bones.filter { $0.tags.contains("smart-dial") }.count
            let x = canvasWidth * (0.1 + Double(index % 5) * 0.2)
            let y = canvasHeight * (0.86 - Double(index / 5 % 6) * 0.12)
            let controlID = replayDriverID ?? UUID()
            guard bone(controlID) == nil else { throw Issue.duplicate }
            var control = Bone(id:controlID, name:name, head:Vec2(x,y),
                               length:max(1,min(86,min(canvasWidth,canvasHeight) * 0.10)),
                               restAngle:-90, colorHex:"#0CB4A1", tags:["smart-dial"])
            control.controlLabel = name
            draft.bones.append(control)
            driver = control.id
        case .existing(let id):
            guard replayDriverID == nil else { throw Issue.blocked }
            try checkSmartDriver(id)
            guard let b = bone(id), !b.isIKTarget, b.ikTargetID == nil, !chainOwnsRotation(id),
                  !bones.contains(where: { $0.parentID == id && $0.ikTargetID != nil && $0.ikChain == nil }),
                  b.fkFollow == nil, b.smartChannels?.contains(where: { $0.property == .boneRotation }) != true,
                  b.constraints?.clamp(angle) ?? angle == angle,
                  b.constraints?.clamp(0) ?? 0 == 0 else { throw Issue.blocked }
            driver = id
        }
        var rows = [SmartActionTake.Row](), muted = 0, constant = 0
        func collect(_ target:UUID, _ name:String, _ property:SmartProperty,
                     _ track:Track, _ layer:Layer? = nil) throws {
            if track.isEmpty { return }
            if track.isMuted { muted += 1; return }
            guard track.modifier == nil else { throw Issue.modifier }
            guard track.keys.count <= 33 else { throw Issue.tooMany }
            let hold = property == .layerSwitch
            guard hold == track.isDiscrete else { throw Issue.malformed }
            let scale = [.layerScaleX, .layerScaleY, .boneScaleX, .boneScaleY].contains(property)
            let neutral = track.keys[0].time > 0 && hold ? track.defaultValue : track.keys[0].value
            func valid(_ value:Double) -> Bool {
                guard value.isFinite else { return false }
                if hold { return value >= 0 && value < Double(layer?.childIDs.count ?? 0) && value.rounded() == value }
                if scale { return abs(value) >= 0.01 && value.sign == neutral.sign }
                if property == .layerOpacity { return (0...1).contains(value) }
                return true
            }
            guard valid(neutral) else { throw Issue.malformed }
            var stops = [SmartChannelStop](), previous: Keyframe?
            for k in track.keys {
                guard k.time >= 0, k.time <= clip.duration + 1e-9, valid(k.value),
                      previous.map({ k.time - $0.time > 1e-9 }) ?? true else { throw Issue.malformed }
                if k.time > 0 {
                    let degrees = angle * min(1,k.time / clip.duration)
                    let delta = scale ? abs(k.value) - abs(neutral) : k.value - neutral
                    let ease: Easing = hold ? .linear : previous?.easing ?? .linear
                    var stop = SmartChannelStop(angle:degrees, delta:delta, easing:ease)
                    if hold {
                        stop.incoming = .init(hold:true, cp1:nil, cp2:nil, window:nil)
                    } else if let prev = previous, ease == .bezier || prev.curveWindow != nil {
                        stop.incoming = .init(hold:false, cp1:ease == .bezier ? prev.cp1 : nil,
                                              cp2:ease == .bezier ? prev.cp2 : nil, window:prev.curveWindow)
                    }
                    guard abs(degrees) >= 0.01, property.accepts(delta, layer:layer),
                          stop.validSegment(for:property) else { throw Issue.malformed }
                    stops.append(stop)
                }
                previous = k
            }
            guard stops.contains(where: { $0.delta != 0 }) else { constant += 1; return }
            guard rows.count < 128, stops.count <= 32 else { throw Issue.tooMany }
            if angle < 0 { stops.reverse() }
            rows.append(.init(target:target,name:name,property:property,stops:stops))
        }
        // Stable order for preview, receipts and property tracks across reloads.
        for id in clip.bones.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let a = clip.bones[id], !a.isEmpty else { continue }
            guard let b = bone(id) else { throw Issue.blocked }
            try collect(id,b.name,.boneX,a.x); try collect(id,b.name,.boneY,a.y)
            try collect(id,b.name,.boneRotation,a.rotation)
            try collect(id,b.name,.boneScaleX,a.scaleX); try collect(id,b.name,.boneScaleY,a.scaleY)
        }
        for id in clip.layers.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let a = clip.layers[id], !a.isEmpty else { continue }
            guard let l = layer(id), l.sourceSample == nil else { throw Issue.blocked }
            try collect(id,l.name,.layerX,a.x); try collect(id,l.name,.layerY,a.y)
            try collect(id,l.name,.layerRotation,a.rotation)
            try collect(id,l.name,.layerScaleX,a.scaleX); try collect(id,l.name,.layerScaleY,a.scaleY)
            try collect(id,l.name,.layerOpacity,a.opacity); try collect(id,l.name,.layerSwitch,a.switchIndex,l)
        }
        guard !rows.isEmpty else { throw Issue.noMotion }
        for row in rows {
            let target = row.target
            if row.property.isBone {
                guard target != driver, let b = bone(target), !b.isIKTarget, b.fkFollow == nil else { throw Issue.blocked }
                if row.property == .boneRotation, chainOwnsRotation(target) || b.ikTargetID != nil ||
                    bones.contains(where: { $0.parentID == target && $0.ikTargetID != nil && $0.ikChain == nil }) {
                    throw Issue.blocked
                }
            }
            try draft.editSmartChannels(target:target, property:row.property) { tracks in
                if let i = tracks.firstIndex(where: { $0.driver == driver && $0.property == row.property }) {
                    let old = tracks[i].stops
                    guard !old.contains(where: { $0.angle.sign == angle.sign }) else { throw Issue.occupied }
                    guard old.count + row.stops.count <= 32 else { throw Issue.tooMany }
                    tracks[i].stops = angle > 0 ? old + row.stops : row.stops + old
                } else {
                    tracks.append(.init(driver:driver, property:row.property, stops:row.stops))
                }
            }
        }
        self = draft
        return .init(driver:driver, rows:rows, muted:muted, constant:constant)
    }
}
