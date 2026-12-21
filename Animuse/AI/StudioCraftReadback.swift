import Foundation

/// Read the committed model, never messages, media bytes, file labels or a
/// provider's claim of success. Long tracks and large lists remain bounded.
enum StudioCraftReadback {
    static func optics(_ p: Project) -> [String] {
        var lines = [String]()
        if let lens = p.camera.multiplane?.photoDefocus {
            let iris = lens.iris.map { " pupil=\($0.blades) blades, \($0.angle)°, \($0.squeeze) squeeze" } ?? ""
            lines.append("depth_lens \(lens.focalMM)mm f/\(lens.fNumber) sensor=\(lens.sensorMM)mm enabled=\(p.camera.multiplane?.enabled == true)" + iris)
            if CompositeMaskGraph.usesSampledPupil(p) {
                lines.append("离屏光栅逐光圈重算组合成蒙版，画布使用裁切后虚化近似；本次检查没有渲染。")
            }
        }
        for cue in (p.camera.subjectCues ?? []).prefix(24) {
            let targets = cue.targets.compactMap { p.layer($0).map { StudioDiscovery.label($0.name) } }.joined(separator:",")
            let active: String
            if cue.tracksDepth != true { active = p.camera.multiplane?.enabled == true ? " paused legacy" : " flat-only legacy" }
            else if p.camera.multiplane?.enabled != true { active = " flat" }
            else { active = p.isPerspectiveCamera ? " perspective" : " multiplane" }
            lines.append("subject_camera \(cue.mode.rawValue) \(cue.start)–\(cue.end)s\(active) · \(targets) · margin=\(cue.margin) look=\(cue.lookAhead) smooth=\(cue.smooth) blend=\(cue.blend) hint=\(cue.motion?.rawValue ?? "steady")")
        }
        return lines
    }

    static func timeline(_ p: Project) -> String {
        let frames = Int(exactly:ceil(p.duration * p.frameRate - 1e-8)) ?? 0
        let cues = p.markersList.prefix(24).compactMap { Int(exactly:($0.time * p.frameRate).rounded()) }.map(String.init)
        var text = "timeline_ripple \(p.duration)s · \(p.frameClock.label) fps · \(frames) 帧 · 标记帧 [\(cues.joined(separator:","))]"
        if !p.fileLinkedSceneList.isEmpty { text += " · 有跨工程引用，不可做全片波纹" }
        else if !p.liveRigReferences.isEmpty { text += " · 本工程角色的来源和独立轨随波纹同步；不改外部工程" }
        if p.audio != nil || p.audioArrangement != nil { text += " · 涉及声音，需手动核对混音" }
        return text
    }

    static func scene(_ l: Layer, limit: Int = 16) -> [String] {
        guard let m = l.meshStage else { return [] }
        let title = StudioDiscovery.label(l.name)
        var lines = ["mesh_scene \(title) objects=\(m.objectCount) frames=\(m.frames) projectcamera=\(m.projectRadius ?? 0) projectdof=\(m.projectPupil == true ? 1 : 0)"]
        for i in -1..<min(m.objectCount,limit) {
            let keys = ["x","y","z","yaw","pitch","roll","dx","dy","dz","spin"] + (i == -1 ? ["near","far","focal"] : ["sx","sy","sz"])
            let values = keys.compactMap { key -> String? in
                guard let n = try? m.sceneValue(object:i,channel:key) else { return nil }
                return "\(key)=\(n)"
            }.joined(separator:" ")
            if i == -1 {
                let mode = m.projectRadius == nil ? "camera " : "camera (inactive; resample projectcamera after edits) "
                lines.append("\(title) -1 " + mode + values); continue
            }
            guard let obj = try? m.sceneObject(i) else { continue }
            let keysText = obj.pose.keys.prefix(8).map { k in
                "\(k.vertex)@\(k.frame):\(k.offset.x),\(k.offset.y),\(k.offset.z)"
            }.joined(separator:" ")
            var material = " blend=\(obj.pose.blendAlpha == nil ? 0 : 1) opacity=\(obj.pose.blendAlpha ?? 1)"
            if let atlas = obj.pose.atlas {
                let kind = atlas.automatic ? "box" : "obj"
                let count = atlas.faces.lazy.filter { $0.x >= 0 }.count
                material += " UV=\(kind) faces=\(count)/\(atlas.faces.count) uvx=\(atlas.offset.x) uvy=\(atlas.offset.y)"
                material += " uscale=\(atlas.scale.x) vscale=\(atlas.scale.y) uvturn=\(atlas.turn) tile=\(atlas.tile)"
            }
            lines.append("\(title) \(i) \(obj.source) \(obj.color) vertices=\(obj.vertices.count) map=\(obj.pose.map != nil) vertexKeys=\(obj.pose.keys.count) \(keysText) " + values + material)
        }
        return lines
    }

    private static func channels(_ tracks: [SmartChannelTrack]?, _ target: String, _ p: Project) -> [String] {
        (tracks ?? []).prefix(32).map { track in
            let source = p.bone(track.driver).map { StudioDiscovery.label($0.name) } ?? "?"
            let values = track.stops.prefix(32).map { stop in
                let curve = stop.incoming?.hold == true ? "hold" : stop.easing.rawValue
                return "\(stop.angle)°:\(stop.delta) \(curve)" + (stop.incoming?.window == nil ? "" : " [segment]")
            }.joined(separator:",")
            let address = track.scope.map { $0.label + " · " } ?? "整层"
            var scope = track.property.paintTitle.map { " [" + address + $0 + "]" } ?? ""
            if track.fullTurn { scope = " [整圈 360°；270° 读取 −90°]" }
            if track.property == .layerVisibility { scope = " [整层显隐 0=隐藏 1=跟随原显隐，不改透明度]" }
            if let optic = track.property.optic {
                let status = optic.issue(p.camera.multiplane).map { "暂停：" + $0.localizedDescription } ?? "启用"
                scope = " [相机" + optic.title + " " + optic.unit + " " + status + "]"
            }
            return "smart_channel \(target) \(track.property.rawValue) ← \(source) \(values)" + scope
        }
    }
    static func smart(_ l: Layer, _ p: Project) -> [String] {
        let name = StudioDiscovery.label(l.name)
        var lines = channels(l.smartChannels,name,p)
        for track in (l.smartShapes ?? []).prefix(16) {
            let driver = p.bone(track.driver).map { StudioDiscovery.label($0.name) } ?? "?"
            let stops = track.stops.prefix(16).map { "\($0.angle)°:\($0.indices.count)pts ×\($0.strength) \($0.easing.rawValue)" }.joined(separator:",")
            lines.append("smart_shape \(name) ← \(driver) \(stops)")
        }
        return lines
    }

    static func points(_ l: Layer) -> String? {
        guard let art = l.art, art.shapes.count <= 4096 else { return nil }
        let points = PointEditing.points(in:art)
        let values = points.prefix(20).enumerated().map { i, pt in
            "\(i):\(pt.ref.shape)/\(pt.ref.command)/\(pt.ref.role.rawValue)(\(pt.position.x),\(pt.position.y))"
        }.joined(separator:" ")
        let paint = art.shapes.prefix(12).enumerated().map { i,s in
            let fill = s.gradient == nil ? "填色" : "色标×\(s.dialStopCount)"
            let pen = s.ink != nil || (s.strokeHex != nil && s.strokeWidth > 0) ? " 有线" : ""
            return "\(i):\(fill)\(pen)"
        }.joined(separator:" ")
        return "smart_shape \(StudioDiscovery.label(l.name)) 原稿形状(从0起) " + paint +
            " · 点号→形状/命令/类型(局部位置) 共 \(points.count) · " + values
    }
    /// Local inspection only. Keep the planner's lightweight authored-state
    /// hints separate from playhead-dependent, fully evaluated measurements.
    static func lensReading(_ p: Project, at time: Double) -> [String] {
        guard let tracks = p.camera.smartChannels, tracks.contains(where: { $0.property.optic != nil }),
              time.isFinite, time >= 0, time <= p.duration,
              let lens = Pose(project:p,time:time).depthPlanes?.resolvedLens else { return [] }
        let keys = Set(tracks.map(\.property))
        let values = SmartProperty.allCases.compactMap { key -> String? in
            guard keys.contains(key), let optic = key.optic, let v = optic.value(in:lens,at:time) else { return nil }
            return optic.title + "=" + String(format:"%.6g",v) + optic.unit
        }
        guard !values.isEmpty else { return [] }
        return ["合成镜头 @" + String(format:"%.3fs · ",time) + values.joined(separator:" · ")]
    }

    static func dials(_ p: Project, maxLines: Int) -> [String] {
        var lines = channels(p.camera.smartChannels,"camera",p)
        var drivers = Set<UUID>()
        for l in p.layers where lines.count < maxLines && (l.smartShapes != nil || l.smartChannels != nil) {
            lines += smart(l,p)
            drivers.formUnion((l.smartShapes ?? []).map(\.driver))
            drivers.formUnion((l.smartChannels ?? []).map(\.driver))
        }
        drivers.formUnion((p.camera.smartChannels ?? []).map(\.driver))
        for b in p.bones where lines.count < maxLines && b.smartChannels != nil {
            lines += channels(b.smartChannels,StudioDiscovery.label(b.name),p)
            drivers.formUnion((b.smartChannels ?? []).map(\.driver))
        }
        for bone in p.bones where lines.count < maxLines && drivers.contains(bone.id) {
            let keys = bone.anim.rotation.keys.prefix(16).map { "\($0.time)s:\($0.value)°" }.joined(separator:",")
            lines.append("smart_driver \(StudioDiscovery.label(bone.name)) keys=[\(keys)]")
        }
        return Array(lines.prefix(maxLines))
    }

    static func paints(_ l: Layer) -> [String] {
        guard let art = l.art else { return [] }
        var lines = [String]()
        for (i,s) in art.shapes.enumerated() where s.paintStyle != nil {
            guard let style = s.paintStyle else { continue }
            let name = style.name.isEmpty ? "〈独立〉" : StudioDiscovery.label(style.name)
            let stops = (style.base.stops ?? []).prefix(32).map { "\($0.offset):\($0.hex)" }.joined(separator:" ")
            let times = style.keys.prefix(16).map { String($0.time) }.joined(separator:",")
            lines.append("paint_style \(StudioDiscovery.label(l.name)) \(i) \(name) \(style.base.isRadial ? "radial" : "linear") keys=[\(times)] \(stops)")
            if lines.count == 32 { break }
        }
        return lines
    }
    static func palette(_ p: Project, maxLines: Int) -> [String] {
        var lines = [String]()
        if !p.sharedStyles.isEmpty {
            let counts = StyleBook.counts(in:p)
            let index = (try? SharedStyle.index(p.sharedStyles)) ?? [:]
            for style in p.sharedStyles.prefix(maxLines) {
                let v = style.values
                var fields = [String]()
                if let fill = v.fill { fields.append("fill:" + fill) }
                if let stroke = v.stroke { fields.append("stroke:" + stroke) }
                if let width = v.width { fields.append("width:\(width)") }
                if let b = v.brush { fields.append("brush:\(b.jitter),\(b.widthNoise),\(b.colorNoise),\(b.seed),\(b.fps)") }
                lines.append("style_update \(StudioDiscovery.label(style.name)) \(fields.joined(separator:" ")) uses=\(counts[style.id] ?? 0)")
            }
            for l in p.layers where lines.count < maxLines {
                guard let art = l.art else { continue }
                for (i,s) in art.shapes.enumerated() where lines.count < maxLines {
                    guard let links = s.styleLinks else { continue }
                    let fields = StyleChannel.allCases.compactMap { c -> String? in
                        guard let id = links[c], let value = index[id] else { return nil }
                        return c.rawValue + ":" + StudioDiscovery.label(value.name)
                    }
                    lines.append("style_link \(StudioDiscovery.label(l.name)) \(i) \(fields.joined(separator:" "))")
                }
            }
        }
        for l in p.layers where lines.count < maxLines && l.kind == .vector { lines += paints(l) }
        return Array(lines.prefix(maxLines))
    }
    static func hints(_ p: Project) -> [String] {
        var lines = Array(optics(p).prefix(3))
        lines += dials(p,maxLines:4)
        lines += palette(p,maxLines:3)
        for l in p.layers where l.meshStage?.scene != nil && lines.count < 13 {
            lines += scene(l,limit:2)
        }
        return lines
    }
}
