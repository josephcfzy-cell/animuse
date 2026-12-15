import Foundation

// MARK: - Non-destructive commands shared by the gesture editor + AI planner

extension Project {
    private func curverLayerIndex(_ layerID: UUID) throws -> Int {
        guard let slot = layerIndex(layerID), layers[slot].jointPatch == nil,
              !layers.contains(where: { $0.meshStage != nil && $0.childIDs.contains(layerID) }),
              !layers.contains(where: { $0.jointPatch?.source == layerID }),
              !linkedSceneList.contains(where: { $0.layers.values.contains(layerID) }) else {
            throw CurverError.owned
        }
        if layers[slot].kind == .image {
            guard let asset = layers[slot].assetID, assets.contains(where: { $0.id == asset }),
                  !layers.contains(where: { $0.maskStencils.contains(where: { $0.source == layerID }) }) else { throw CurverError.image }
        }
        return slot
    }

    /// Index == count appends. Replace an existing key at the same time rather
    /// than stacking contradictory poses. Bind, falloff, mode and control
    /// parents belong to the entire curve; point locations/widths are keyed.
    mutating func setCurver(layerID: UUID, index: Int, start: Vec2, end: Vec2,
                            controls: [Vec2], widths: [Double], compress: Bool, time: Double,
                            easing: Easing = .easeInOut, hold: Bool = false,
                            bones: [UUID?] = [], radius: Double = 0,
                            restPath: [Vec2]? = nil, straightRest: Bool = false) throws {
        let slot = try curverLayerIndex(layerID)
        var layer = layers[slot]
        var list = layer.curvers ?? []
        guard (0...list.count).contains(index), index < CurverTrack.capacity else { throw CurverError.index }
        guard time.isFinite, (0...duration).contains(time), time < 1e6 else { throw CurverError.time }
        guard (2...16).contains(controls.count), widths.count == controls.count,
              bones.isEmpty || bones.count == controls.count else { throw CurverError.controls }
        guard !linkedSceneList.contains(where: { link in
            bones.compactMap({ $0 }).contains(where: { link.bones.values.contains($0) })
        }) else { throw CurverError.owned }
        if let restPath {
            guard !straightRest, CurverTrack.validRest(restPath,start:start,end:end,count:controls.count)
            else { throw CurverError.topology }
        }
        let key = CurverKey(time: time, controls: controls, widths: widths, easing: easing, hold: hold)
        if index == list.count {
            var keys = [key]
            if time > 1e-7 {
                let points = restPath ?? controls.indices.map { start.lerp(end, Double($0) / Double(controls.count - 1)) }
                keys.insert(CurverKey(time: 0, controls: points, widths: Array(repeating: 1, count: points.count),
                                      easing: easing, hold: false), at: 0)
            }
            list.append(CurverTrack(start: start, end: end, compress: compress, radius: radius, bones: bones, keys: keys, restPath: restPath))
        } else {
            var track = list[index]
            guard track.keys.first?.controls.count == controls.count else { throw CurverError.topology }
            track.start = start; track.end = end; track.compress = compress; track.radius = radius
            if straightRest { track.restPath = nil }
            else if let restPath { track.restPath = restPath }
            if track.axisKeys != nil, track.start != list[index].start || track.end != list[index].end || track.restPath != list[index].restPath {
                throw CurverError.axisKey
            }
            // Omitted bindings on a later prompt preserve the rig.
            if !bones.isEmpty { track.bones = bones }
            if let old = track.keys.firstIndex(where: { abs($0.time - time) < 1e-7 }) {
                track.keys[old] = key
            } else {
                track.keys.insert(key, at: track.keys.firstIndex(where: { $0.time > time }) ?? track.keys.count)
            }
            list[index] = track
        }
        layer.curvers = list
        try commitCurver(layer,slot:slot,index:index,time:time)
    }

    /// The source axis can change at times where no drawing controls, dial
    /// angles, widths or layer transforms have a key. Nil/nil deletes a key.
    mutating func editCurverAxis(layerID:UUID,index:Int,time:Double,
                                 points:[Vec2]? = nil,tensions:[Double]? = nil,
                                 easing:Easing = .linear,hold:Bool = false) throws {
        let slot = try curverLayerIndex(layerID)
        var layer = layers[slot]
        guard var tracks = layer.curvers, tracks.indices.contains(index) else { throw CurverError.index }
        guard time.isFinite, (0...duration).contains(time),time < 1e6 else { throw CurverError.time }
        var keys = tracks[index].axisKeys ?? []
        let hit = keys.firstIndex(where:{ abs($0.time-time) < 1e-7 })
        if let points, let tensions {
            let key = CurverAxisKey(time:time,points:points,tensions:tensions,easing:easing,hold:hold)
            if let hit { keys[hit] = key }
            else {
                if keys.isEmpty && time >= 1e-7 { keys.append(tracks[index].neutralAxis) }
                keys.insert(key,at:keys.firstIndex(where:{ $0.time > time }) ?? keys.count)
            }
        } else {
            guard points == nil, tensions == nil, let hit else { throw CurverError.axisKey }
            keys.remove(at:hit)
        }
        tracks[index].axisKeys = keys.isEmpty ? nil : keys
        layer.curvers = tracks
        try commitCurver(layer,slot:slot,index:index,time:time)
    }

    /// A dial alters the evaluated XY and local thickness, never the stored
    /// timeline samples. Removing one signed stop cannot erase the other side.
    mutating func editCurverDial(layerID:UUID, index:Int, driver:UUID, angle:Double,
                                 offsets:[Vec2]? = nil, factors:[Double]? = nil,
                                 easing:Easing = .linear, time:Double = 0) throws {
        let slot = try curverLayerIndex(layerID)
        var layer = layers[slot]
        guard var list = layer.curvers, list.indices.contains(index) else { throw CurverError.index }
        guard time.isFinite, (0...duration).contains(time), (0.01...180).contains(abs(angle))
        else { throw SmartDialError.angle }
        guard let bone = bone(driver), !bone.tags.contains("local-rig:anchor"),
              !linkedSceneList.contains(where:{ $0.bones.values.contains(driver) })
        else { throw CurverError.binding }
        var board = list[index].dials ?? []
        let target = board.firstIndex(where:{ $0.driver == driver }) ?? board.count
        if let offsets, let factors {
            if target == board.count { board.append(CurverDial(driver:driver,stops:[])) }
            let stop = CurverDialStop(angle:angle,offsets:offsets,factors:factors,easing:easing)
            if let k = board[target].stops.firstIndex(where:{ abs($0.angle-angle) <= 1e-7 }) {
                board[target].stops[k] = stop
            } else {
                board[target].stops.append(stop)
                board[target].stops.sort { $0.angle < $1.angle }
            }
        } else {
            guard offsets == nil, factors == nil, board.indices.contains(target),
                  let key = board[target].stops.firstIndex(where:{ abs($0.angle-angle) <= 1e-7 })
            else { throw SmartDialError.missing }
            board[target].stops.remove(at:key)
            if board[target].stops.isEmpty { board.remove(at:target) }
        }
        list[index].dials = board.isEmpty ? nil : board
        layer.curvers = list
        try commitCurver(layer,slot:slot,index:index,time:time)
    }

    /// One atomic value transaction. Resolve every peer before mutation,
    /// validate native render inputs on each affected layer, then publish.
    private mutating func commitCurver(_ layer:Layer, slot:Int, index:Int, time:Double) throws {
        var draft = self
        draft.layers[slot] = layer
        var affected = [slot]
        if let curve = layer.curvers?[index], let group = curve.sharedID {
            try validateSharedCurvers()
            for peer in sharedCurverSlots(group) where peer.layer != slot {
                draft.layers[peer.layer].curvers?[peer.curve] = curve
                affected.append(peer.layer)
            }
        }
        try draft.preflightCurvers(affected, at:time)
        self = draft
    }

    private func preflightCurvers(_ slots:[Int], at time:Double) throws {
        guard time.isFinite, (0...duration).contains(time), time < 1e6 else { throw CurverError.time }
        let ids = Set(bones.map(\.id))
        for i in slots {
            let layer = layers[i]
            _ = try curverLayerIndex(layer.id)
            guard layer.hasCurvers else { continue }
            try layer.validateCurvers(bones:ids)
            if layer.kind == .image {
                guard let source = assets.first(where:{$0.id == layer.assetID}),
                      MaskStackEdit.validPNG(source.pngBase64) else { throw CurverError.image }
            }
        }
        let pose = Pose(project:self,time:time)
        for i in slots where layers[i].hasCurvers {
            let layer = layers[i]
            if layer.kind == .vector {
                guard let sample = VectorPointPose(layer:layer,pose:pose) else { throw CurverError.layer }
                _ = try sample.renderedArt(layer:layer,pose:pose)
            } else {
                _ = try CurverImageGrid(layer:layer,pose:pose)
            }
        }
    }

    /// Append a live shared value. Never replace an existing target slot.
    /// The group is symmetric: source removal leaves the other peers usable.
    mutating func shareCurver(layerID:UUID, index:Int, with target:UUID, time:Double = 0) throws {
        let start = try curverLayerIndex(layerID), end = try curverLayerIndex(target)
        guard start != end, let curves = layers[start].curvers, curves.indices.contains(index)
        else { throw CurverError.sharing }
        try validateSharedCurvers()
        var curve = curves[index]
        let group = curve.sharedID ?? UUID()
        let recipients = layers[end].curvers ?? []
        guard recipients.count < CurverTrack.capacity else { throw CurverError.index }
        guard !recipients.contains(where:{ $0.sharedID == group }),
              !linkedSceneList.contains(where:{ link in
                  curve.bones.compactMap({$0}).contains(where:link.bones.values.contains) ||
                  (curve.dials ?? []).contains(where:{ link.bones.values.contains($0.driver) })
              }) else { throw CurverError.sharing }
        curve.sharedID = group
        var draft = self
        draft.layers[start].curvers?[index] = curve
        draft.layers[end].curvers = recipients + [curve]
        try draft.validateSharedCurvers()
        try draft.preflightCurvers(draft.sharedCurverSlots(group).map { $0.layer },at:time)
        self = draft
    }

    /// Freeze this layer's complete editable curve, or explicitly remove this
    /// source from the entire group. Both preserve all unrelated tracks.
    mutating func releaseCurver(layerID:UUID,index:Int,eraseGroup:Bool = false,time:Double = 0) throws {
        let slot = try curverLayerIndex(layerID)
        guard let list = layers[slot].curvers, list.indices.contains(index),
              let group = list[index].sharedID else { throw CurverError.sharing }
        try validateSharedCurvers()
        let targets = sharedCurverSlots(group)
        var draft = self
        if eraseGroup {
            for peer in targets { draft.dropCurve(slot:peer.layer,index:peer.curve) }
        } else {
            draft.layers[slot].curvers?[index].sharedID = nil
            draft.localizeLastCurver(group)
        }
        try draft.preflightCurvers(targets.map { $0.layer },at:time)
        self = draft
    }

    private mutating func dropCurve(slot:Int,index:Int) {
        layers[slot].curvers?.remove(at:index)
        if layers[slot].curvers?.isEmpty == true { layers[slot].curvers = nil }
    }

    /// Deleting a key edits the shared source; removing a whole curve is
    /// layer-local unless the explicit eraseGroup command was approved.
    mutating func removeCurver(layerID: UUID, index: Int, time: Double? = nil) throws {
        let slot = try curverLayerIndex(layerID)
        guard var list = layers[slot].curvers, list.indices.contains(index) else { throw CurverError.index }
        let group = list[index].sharedID
        if let time {
            guard let k = list[index].keys.firstIndex(where: { abs($0.time - time) < 1e-7 })
            else { throw CurverError.time }
            list[index].keys.remove(at:k)
            if !list[index].keys.isEmpty {
                var layer = layers[slot]
                layer.curvers = list
                try commitCurver(layer,slot:slot,index:index,time:time)
                return
            }
            if group != nil { throw CurverError.lastSharedKey }
        }
        if let group {
            try validateSharedCurvers()
            dropCurve(slot:slot,index:index)
            localizeLastCurver(group)
        } else { dropCurve(slot:slot,index:index) }
    }
}

// MARK: - Editable triangle topology, shared UI and AI transactions

extension Project {
    /// A request edits one pin at an absolute displacement from its bind
    /// coordinate. Sampling the other pins preserves earlier operations in
    /// this frame and gives predictable results on a newly inserted frame.
    mutating func setWarpCage(layerID:UUID, columns:Int, rows:Int, vertex:Int, offset:Vec2,
                              time:Double, easing:Easing = .easeInOut, hold:Bool = false,
                              bone:UUID? = nil, unbind:Bool = false) throws {
        let slot = try curverLayerIndex(layerID)
        let layer = layers[slot]
        guard (0...duration).contains(time), time.isFinite, time < 1e6 else { throw WarpCageError.key }
        var mesh = try layer.warpCage ?? WarpCage(bounds:layer.bounds,columns:columns,rows:rows)
        guard mesh.columns == columns && mesh.rows == rows else { throw WarpCageError.dimensions }
        guard mesh.rest.indices.contains(vertex), abs(offset.x) <= 100_000, abs(offset.y) <= 100_000,
              var key = mesh.sample(at:time), key.controls.count == mesh.rest.count,
              mesh.bones.count == mesh.rest.count else { throw WarpCageError.vertex }
        guard !unbind || bone == nil else { throw WarpCageError.binding }
        if layer.warpCage == nil { mesh.keys[0].easing = easing }
        if unbind || bone != nil { mesh.bones[vertex] = bone }
        key.controls[vertex] = mesh.rest[vertex] + offset
        key.time = time; key.easing = easing; key.hold = hold; key.curveWindow = nil
        mesh.put(key)
        try installWarpCage(layerID:layerID,mesh:mesh,at:time)
    }

    /// Single history transaction, even after editing several pins. Validate
    /// both serialized topology and a live sample before replacing the layer.
    mutating func installWarpCage(layerID:UUID, mesh:WarpCage, at time:Double) throws {
        let slot = try curverLayerIndex(layerID)
        guard time.isFinite, time >= 0, time <= duration, time < 1e6 else { throw WarpCageError.key }
        var layer = layers[slot]
        if layer.kind == .image {
            guard let source = assets.first(where:{$0.id == layer.assetID}),
                  MaskStackEdit.validPNG(source.pngBase64) else { throw CurverError.image }
        }
        guard !linkedSceneList.contains(where:{ link in
            mesh.bones.compactMap({$0}).contains(where:{link.bones.values.contains($0)})
        }) else { throw WarpCageError.owned }
        layer.warpCage = mesh
        try layer.validateCurvers(bones:Set(bones.map(\.id)))
        var sampleProject = self
        sampleProject.layers[slot] = layer
        let pose = Pose(project:sampleProject,time:time)
        if layer.kind == .image {
            _ = try CurverImageGrid(layer:layer,pose:pose)
        } else {
            _ = try WarpCageField(mesh,pose:pose)
            guard let sample = VectorPointPose(layer:layer,pose:pose) else { throw CurverError.layer }
            _ = try sample.renderedArt(layer:layer,pose:pose)
        }
        layers[slot] = layer
    }

    mutating func createCustomWarpCage(layerID:UUID, text:String, time:Double = 0) throws {
        let slot = try curverLayerIndex(layerID)
        // Never discard an existing cage's keys, pins or bindings.
        guard layers[slot].warpCage == nil else { throw WarpCageError.owned }
        let mesh = try WarpCage.custom(bounds:layers[slot].bounds,text:text)
        var draft = self
        try draft.installWarpCage(layerID:layerID,mesh:mesh,at:time)
        try ProjectFile.validate(draft)
        self = draft
    }

    mutating func splitWarpCage(layerID:UUID, face:Int, u:Double, v:Double, time:Double = 0) throws {
        let slot = try curverLayerIndex(layerID)
        guard var mesh = layers[slot].warpCage else { throw WarpCageError.topology }
        try mesh.validate(boneIDs:Set(bones.map(\.id)))
        try mesh.split(face:face,u:u,v:v)
        try installWarpCage(layerID:layerID,mesh:mesh,at:time)
    }

    mutating func flipWarpEdge(layerID:UUID, vertex:Int, other:Int, time:Double = 0) throws {
        let slot = try curverLayerIndex(layerID)
        guard var mesh = layers[slot].warpCage else { throw WarpCageError.topology }
        try mesh.validate(boneIDs:Set(bones.map(\.id)))
        try mesh.flip(vertex:vertex,other:other)
        try installWarpCage(layerID:layerID,mesh:mesh,at:time)
    }

    mutating func removeWarpCage(layerID:UUID, time:Double? = nil) throws {
        guard let slot = layerIndex(layerID), var mesh = layers[slot].warpCage else { throw WarpCageError.topology }
        guard !linkedSceneList.contains(where:{$0.layers.values.contains(layerID)}) else { throw WarpCageError.owned }
        if let time {
            guard let i = mesh.keys.firstIndex(where:{abs($0.time-time) < 1e-7}) else { throw WarpCageError.key }
            mesh.keys.remove(at:i)
            if !mesh.keys.isEmpty {
                try installWarpCage(layerID:layerID,mesh:mesh,at:time)
                return
            }
        }
        layers[slot].warpCage = nil
    }
}

extension WarpCage {
    /// Move the pin in the undeformed drawing. Rebase all authored poses by
    /// the same delta; their displacements and driver identity are unchanged.
    mutating func rebind(vertex:Int, local:Vec2) throws {
        guard rest.indices.contains(vertex), !perimeter.contains(vertex), bounds.contains(local),
              keys.allSatisfy({$0.controls.count == rest.count}) else { throw WarpCageError.vertex }
        let delta = local-rest[vertex]
        rest[vertex] = local
        for i in keys.indices { keys[i].controls[vertex] += delta }
        try validateTopology()
    }
}

extension Project {
    mutating func rebindWarpPin(layerID:UUID, vertex:Int, local:Vec2, time:Double = 0) throws {
        let slot = try curverLayerIndex(layerID)
        guard var mesh = layers[slot].warpCage else { throw WarpCageError.topology }
        try mesh.rebind(vertex:vertex,local:local)
        try installWarpCage(layerID:layerID,mesh:mesh,at:time)
    }
}
