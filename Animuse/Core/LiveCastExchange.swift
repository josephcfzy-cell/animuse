import Foundation

/// A movement-only exchange, independent of project names, UUIDs and files.
/// Curves come from the staged editable *output*, never from a sensor buffer.
/// Discrete roles and proportional gaze survive reordered cels and new rigs.
extension LiveCast {
    static let maxBytes = 4 * 1024 * 1024

    struct Lane: Codable {
        var roll: [Double]?
        var dial: [Double]?
        var lookX: [Double]?
        var lookY: [Double]?
        var eyes: [Int]?
        var mouth: [Int]?

        var description: String {
            var result = [String]()
            if roll != nil { result.append("歪头") }
            if eyes != nil { result.append(lookX != nil ? "眨眼与视线" : "眨眼") }
            if mouth != nil { result.append("口型") }
            if dial != nil { result.append("拨杆") }
            return result.joined(separator: "、")
        }

        func check(count: Int) throws {
            func checkValues<T>(_ values: [T]?, _ range: ClosedRange<T>) throws where T: Comparable {
                guard let values else { return }
                guard values.count == count, values.allSatisfy(range.contains) else { throw Issue.packet }
            }
            guard roll != nil || dial != nil || eyes != nil || mouth != nil,
                  (lookX == nil) == (lookY == nil), eyes != nil || lookX == nil else { throw Issue.packet }
            try checkValues(roll, -65...65)
            try checkValues(dial, -360...360)
            try checkValues(lookX, -1...1)
            try checkValues(lookY, -1...1)
            try checkValues(eyes, 0...1)
            try checkValues(mouth, 0...4)
        }
    }

    struct Packet: Codable {
        var format = "animuse.cast"
        var version = 1
        var fps: Int
        var frames: Int
        var lanes: [Lane]
        func check() throws {
            guard format == "animuse.cast", version == 1, (1...240).contains(fps),
                  (1...30 * fps).contains(frames), (2...4).contains(lanes.count) else { throw Issue.packet }
            for lane in lanes { try lane.check(count: frames + 1) }
        }
    }

    private static func mouthIndices(_ r: Route) -> [Int] {
        [r.mouthClosed, r.mouthSmall, r.mouthOpen, r.mouthWide, r.mouthSmile]
    }

    static func packet(_ draft: Draft) throws -> Packet {
        let fps = draft.base.fps
        guard draft.base.isIntegerFrameRate, draft.clips.count == draft.routes.count, (1...240).contains(fps),
              (1...30 * fps).contains(draft.frames) else { throw Issue.packet }
        func steps(_ track: Track, options: [Int]) throws -> [Int] {
            var result = [Int](), index = 0
            var value = track.defaultValue
            for f in 0...draft.frames {
                let target = Double(f) / Double(fps)
                while index < track.keys.count && track.keys[index].time <= target {
                    value = track.keys[index].value
                    index += 1
                }
                guard let role = options.firstIndex(where: { Double($0) == value }) else { throw Issue.slot }
                result.append(role)
            }
            return result
        }
        var lanes = [Lane]()
        for (i, clip) in draft.clips.enumerated() {
            let r = draft.routes[i]
            var lane = Lane()
            if let id = r.head {
                guard let b = clip.bones[id] else { throw Issue.slot }
                lane.roll = b.rotation.keys.map(\.value)
            }
            if let id = r.dial {
                guard let b = clip.bones[id] else { throw Issue.slot }
                lane.dial = b.rotation.keys.map(\.value)
            }
            if let id = r.eyes {
                guard let l = clip.layers[id] else { throw Issue.slot }
                lane.eyes = try steps(l.switchIndex, options: [r.eyeOpen, r.eyeClosed])
                if r.gaze {
                    let radius = FP.eyeRadius(draft.base, r)
                    guard radius > 0 else { throw Issue.slot }
                    lane.lookX = l.x.keys.map { min(1, max(-1, $0.value / radius)) }
                    lane.lookY = l.y.keys.map { min(1, max(-1, $0.value / (radius * 0.75))) }
                }
            }
            if let id = r.mouth {
                guard let l = clip.layers[id] else { throw Issue.slot }
                lane.mouth = try steps(l.switchIndex, options: mouthIndices(r))
            }
            lanes.append(lane)
        }
        let result = Packet(fps: fps, frames: draft.frames, lanes: lanes)
        try result.check()
        return result
    }

    static func encode(_ draft: Draft) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(packet(draft))
        guard data.count <= maxBytes else { throw Issue.packet }
        return data
    }

    static func decode(_ bytes: Data) throws -> Packet {
        guard !bytes.isEmpty, bytes.count <= maxBytes,
              let packet = try? JSONDecoder().decode(Packet.self, from: bytes) else { throw Issue.packet }
        try packet.check()
        return packet
    }

    static func replay(_ packet: Packet, in p: Project, routes input: [Route],
                       start: Double, name: String) throws -> Draft {
        try packet.check()
        guard input.count == packet.lanes.count else { throw Issue.slot }
        // No input hardware is associated with a file. Unused destination
        // channels are omitted, not reset to a neutral pose over existing keys.
        let routes: [Route] = try zip(input, packet.lanes).map { bound, lane in
            var r = bound
            r.source = .touch; r.button = nil
            guard lane.roll == nil || r.head != nil, lane.dial == nil || r.dial != nil,
                  lane.eyes == nil || r.eyes != nil, lane.mouth == nil || r.mouth != nil else { throw Issue.slot }
            if lane.roll == nil { r.head = nil }
            if lane.dial == nil { r.dial = nil }
            if lane.eyes == nil { r.eyes = nil }
            if lane.mouth == nil { r.mouth = nil }
            r.gaze = lane.lookX != nil
            return r
        }
        let names = try preflight(routes, in: p, start: start, name: name)
        let fps = p.frameRate
        let first = (start * fps).rounded() / fps
        let frames = max(1, Int((Double(packet.frames) * fps / Double(packet.fps)).rounded()))
        let duration = Double(frames) / fps
        guard first + duration <= max(600, p.duration) else { throw FP.Issue.timeline }
        // Integer ratios avoid a step landing one frame early at 24/30/60.
        func sourcePosition(_ index: Int) -> (Int, Double) {
            if index == frames { return (packet.frames, 0) }
            let numerator = index * packet.fps * p.frameClock.denominator
            return (min(packet.frames, numerator / p.frameClock.numerator), Double(numerator % p.frameClock.numerator) / Double(p.frameClock.numerator))
        }
        func curve(_ values: [Double], scale: Double = 1) -> Track {
            var t = Track()
            for f in 0...frames {
                let (a, fraction) = sourcePosition(f)
                let b = min(packet.frames, a + 1)
                let v = values[a] + (values[b] - values[a]) * fraction
                t.keys.append(Keyframe(time: Double(f) / fps, value: v * scale, easing: .linear))
            }
            return t
        }
        func discrete(_ values: [Int], options: [Int]) -> Track {
            var t = Track(defaultValue: Double(options[values[0]]), isDiscrete: true)
            for f in 0...frames {
                let v = Double(options[values[sourcePosition(f).0]])
                if t.keys.last?.value != v {
                    t.keys.append(Keyframe(time: Double(f) / fps, value: v, easing: .linear))
                }
            }
            return t
        }
        var project = p, clips = [ActionClip]()
        for i in routes.indices {
            let r = routes[i], lane = packet.lanes[i]
            var clip = ActionClip(name: names[i], duration: duration, bones: [:], layers: [:])
            if let id = r.head, let v = lane.roll { clip.bones[id, default: BoneAnimation()].rotation = curve(v) }
            if let id = r.dial, let v = lane.dial { clip.bones[id, default: BoneAnimation()].rotation = curve(v) }
            if let id = r.eyes, let v = lane.eyes {
                var l = LayerAnimation()
                l.switchIndex = discrete(v, options: [r.eyeOpen, r.eyeClosed])
                if let x = lane.lookX, let y = lane.lookY {
                    let radius = FP.eyeRadius(p, r)
                    l.x = curve(x, scale: radius); l.y = curve(y, scale: radius * 0.75)
                }
                clip.layers[id] = l
            }
            if let id = r.mouth, let v = lane.mouth {
                clip.layers[id, default: LayerAnimation()].switchIndex = discrete(v, options: mouthIndices(r))
            }
            try project.storeAction(clip)
            try project.linkAction(clipID: clip.id, name: names[i], start: first, duration: duration)
            clips.append(clip)
        }
        project.duration = max(p.duration, first + duration)
        return Draft(base: p, project: project, routes: routes, clips: clips, start: first,
                     frames: frames, keyCount: clips.reduce(0) { $0 + countKeys($1) })
    }

    /// Private player, no access to the open project. Works on an empty device.
    /// Deliberately uses stock avatars instead of bundling the user's art,
    /// project, identifiers or external dependencies into a shared file.
    static func player(_ packet: Packet) throws -> Draft {
        try packet.check()
        var stage = Project(name: "Animuse · 合演")
        stage.fps = packet.fps
        stage.duration = Double(packet.frames) / Double(packet.fps)
        stage.canvasWidth = 320 * Double(packet.lanes.count); stage.canvasHeight = 360
        stage.transparentBackground = false; stage.backgroundHex = "#111A32"
        let choices: [CharacterSpec.Preset] = [.robot, .cat, .blob, .robot]
        let accents = ["#FFBF3F", "#FF7867", "#F08DCD", "#72FFDA"]
        var routes = [Route]()
        for i in packet.lanes.indices {
            let build = CharacterFactory.make(.init(preset: choices[i], accentHex: accents[i],
                                                    position: Vec2(160 + Double(i) * 320, 402)))
            stage.bones += build.bones; stage.layers += build.layers
            guard let head = build.bones.first(where: { $0.tags.contains("head") }) else { throw Issue.slot }
            var route = suggested(stage, head: head.id)
            route.dial = build.bones.first(where: { $0.name == "arm_l_upper" })?.id
            routes.append(route)
        }
        return try replay(packet, in: stage, routes: routes, start: 0, name: "合演")
    }
}

extension LiveCast {
    /// A permissions-free stage, including for an empty or one-character file.
    static func example() throws -> Draft {
        var p = Project(name: "内置合演示例")
        p.fps = 24; p.duration = 2
        p.canvasWidth = 640; p.canvasHeight = 360
        p.transparentBackground = false; p.backgroundHex = "#111A32"
        CharacterFactory.insert(.init(preset: .robot, position: Vec2(160,402)), into: &p)
        CharacterFactory.insert(.init(preset: .cat, position: Vec2(480,402)), into: &p)
        let routes = heads(in: p).map { suggested(p, head: $0) }
        return try rehearsal(in: p, routes: routes, start: 0, name: "示例")
    }
}
