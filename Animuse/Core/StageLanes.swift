import Foundation

/// One transactional editor for the native inspector and model tools.
/// No command resolves a file, imports media or replaces a published mix.
enum StageLanes {
    typealias Problem = StageLane.Problem
    enum Edit {
        case bone(name: String, root: UUID)
        case audio(name: String, clip: Int)
        case video(layer: UUID)
        case note(name: String, text: String, start: Double, end: Double)
        case mesh(layer: UUID)
        case range(layer: UUID, start: Double, end: Double)
        case playback(layer: UUID, offset: Double, rate: Double, loop: Bool)
        case muted(layer: UUID, muted: Bool)
        case text(layer: UUID, text: String)
        case detach(layer: UUID)
    }

    /// Called in the mixer's transaction. Removing a clip deletes exactly
    /// its proxy; reordering clips or changing the master never rebinds one.
    static func installMix(_ mix: AudioArrangement, in project: inout Project) {
        let kept = Set(mix.clips.map(\.id))
        var dead = [UUID]()
        for layer in project.layers {
            if let id = layer.stageLane?.clip, !kept.contains(id) { dead.append(layer.id) }
        }
        for id in dead { project.removeLayer(id) }
        for i in project.layers.indices {
            guard case .video(let span,var play) = project.layers[i].stageLane,
                  let stem = play.window?.sound, !kept.contains(stem) else { continue }
            play.window?.sound = nil; play.window?.soundStamp = nil; play.window?.pitchFrames = nil
            project.layers[i].stageLane = .video(span:span,playback:play)
        }
        project.audioArrangement = mix.clips.isEmpty && mix.busList.isEmpty ? nil : mix
    }

    static func range(of layer: Layer, in project: Project) -> Range<Double>? {
        guard let lane = layer.stageLane else { return nil }
        if let span = lane.span, span.valid { return span.start..<span.end }
        if let id = lane.clip, let clip = project.audioArrangement?.clips.first(where: { $0.id == id }),
           clip.start.isFinite, clip.length.isFinite, clip.length > 0 {
            return clip.start..<clip.playbackEnd
        }
        return nil
    }
    static func isMuted(_ layer: Layer, in project: Project) -> Bool {
        if let id = layer.stageLane?.clip {
            return project.audioArrangement?.clips.first(where: { $0.id == id })?.muted ?? true
        }
        return !layer.visible
    }
    static func notes(in pose: Pose) -> [Layer] {
        pose.project.layers.filter { $0.stageLane?.kind == .note && pose.effectiveOpacity($0) > 0.001 }
            .sorted { ($0.order, $0.name) < ($1.order, $1.name) }
    }

    private static func timed(_ start: Double, _ end: Double, in p: Project) throws -> StageLane.Span {
        let span = StageLane.Span(start: start, end: end)
        guard span.valid, end <= p.duration else { throw Problem.span }
        return span
    }
    private static func text(_ raw: String) throws -> String {
        let note = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StageLane.validText(note) else { throw Problem.text }
        return note
    }
    private static func insert(_ lane: StageLane, name: String, in p: inout Project) throws -> UUID {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...48).contains(name.count), name.utf8.count <= 192,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              !p.layers.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              p.layers.count < 32_768, p.maxOrder <= Int.max - 10 else { throw Problem.name }
        var l = Layer(name: name, kind: .group, order: p.maxOrder + 10)
        l.stageLane = lane
        p.layers.append(l)
        return l.id
    }
    private static func index(_ id: UUID, in p: Project) throws -> Int {
        guard !p.linkedSceneList.contains(where: { $0.groupID == id || $0.layers.values.contains(id) }) else {
            throw Problem.locked
        }
        guard let i = p.layerIndex(id) else { throw Problem.source }
        return i
    }
    private static func audio(_ id: UUID, in p: Project) throws -> (Int, AudioArrangement.Clip) {
        guard let clips = p.audioArrangement?.clips, let i = clips.firstIndex(where: { $0.id == id }) else {
            throw Problem.source
        }
        return (i, clips[i])
    }
    private static func promote(_ id: UUID, mesh: Bool, in p: inout Project) throws -> UUID {
        let i = try index(id, in: p)
        let layer = p.layers[i]
        guard layer.stageLane == nil else { throw Problem.duplicate }
        let n = mesh ? layer.meshStage?.frames : layer.mediaSamples?.count
        guard layer.kind == .switchLayer, let n, layer.childIDs.count == n, n > 0,
              Set(layer.childIDs).count == n else { throw Problem.source }
        let assets = Set(p.assets.map(\.id))
        var samples = Set<Int>()
        for id in layer.childIDs {
            guard let child = p.layer(id), child.parentID == layer.id, child.kind == .image,
                  let assetID = child.assetID, assets.contains(assetID) else { throw Problem.source }
            if !mesh {
                guard let ordinal = child.sourceSample, (0..<n).contains(ordinal), samples.insert(ordinal).inserted
                else { throw Problem.source }
            }
        }
        let span = try timed(0, p.duration, in: p)
        p.layers[i].stageLane = mesh ? .mesh(span: span, playback: .init()) : .video(span: span, playback: .init())
        return id
    }
    @discardableResult
    static func apply(_ edit: Edit, in project: inout Project) throws -> UUID {
        var p = project
        let id = try change(edit, in: &p)
        try ProjectFile.validate(p)
        project = p
        return id
    }

    private static func change(_ edit: Edit, in p: inout Project) throws -> UUID {
        switch edit {
        case .bone(let name, let root):
            guard let b = p.bone(root), !b.isIKTarget else { throw Problem.source }
            guard !p.linkedSceneList.contains(where: { $0.bones.values.contains(root) }) else { throw Problem.locked }
            guard !p.layers.contains(where: { $0.stageLane?.root == root }) else { throw Problem.duplicate }
            let span = try timed(0, p.duration, in: p)
            return try insert(.bone(root: root, span: span), name: name, in: &p)
        case .audio(let name, let clip):
            guard let clips = p.audioArrangement?.clips, clips.indices.contains(clip) else { throw Problem.source }
            let id = clips[clip].id
            guard !p.layers.contains(where: { $0.stageLane?.clip == id }) else { throw Problem.duplicate }
            return try insert(.audio(clip: id), name: name, in: &p)
        case .note(let name, let content, let start, let end):
            let span = try timed(start, end, in: p)
            return try insert(.note(span: span, text: text(content)), name: name, in: &p)
        case .video(let layer): return try promote(layer, mesh: false, in: &p)
        case .mesh(let layer): return try promote(layer, mesh: true, in: &p)
        case .range(let id, let start, let end):
            let i = try index(id, in: p)
            guard let lane = p.layers[i].stageLane else { throw Problem.source }
            guard lane.playback?.window?.sound == nil else { throw Problem.paired }
            let span = try timed(start, end, in: p)
            switch lane {
            case .bone(let root, _): p.layers[i].stageLane = .bone(root: root, span: span)
            case .audio(let clip):
                guard !p.layers.contains(where: { $0.stageLane?.playback?.window?.sound == clip })
                else { throw Problem.paired }
                let (slot, source) = try audio(clip, in: p)
                let length = end - start
                try AudioArrangement.edit(&p, clipIndex: slot, start: start, length: length,
                                           fadeIn: min(source.fadeIn, length), fadeOut: min(source.fadeOut, length))
            case .note(_, let text): p.layers[i].stageLane = .note(span: span, text: text)
            case .video(_, let play): p.layers[i].stageLane = .video(span: span, playback: play)
            case .mesh(_, let play): p.layers[i].stageLane = .mesh(span: span, playback: play)
            }
            return id
        case .playback(let id, let offset, let rate, let loop):
            let i = try index(id, in: p)
            guard p.layers[i].stageLane?.playback?.window?.sound == nil else { throw Problem.paired }
            let play = StageLane.Playback(offset: offset, rate: rate, loop: loop,
                                          clock: p.layers[i].stageLane?.playback?.clock,
                                          window: p.layers[i].stageLane?.playback?.window)
            switch p.layers[i].stageLane {
            case .video(let span, _): p.layers[i].stageLane = .video(span: span, playback: play)
            case .mesh(let span, _): p.layers[i].stageLane = .mesh(span: span, playback: play)
            default: throw Problem.source
            }
            return id
        case .muted(let id, let muted):
            let i = try index(id, in: p)
            guard let lane = p.layers[i].stageLane else { throw Problem.source }
            if let clip = lane.clip {
                let (slot, _) = try audio(clip, in: p)
                try AudioArrangement.edit(&p, clipIndex: slot, muted: muted)
            } else { p.layers[i].visible = !muted }
            return id
        case .text(let id, let content):
            let i = try index(id, in: p)
            guard case .note(let span, _) = p.layers[i].stageLane else { throw Problem.source }
            p.layers[i].stageLane = .note(span: span, text: try text(content))
            return id
        case .detach(let id):
            let i = try index(id, in: p)
            guard let lane = p.layers[i].stageLane else { throw Problem.source }
            if lane.playback != nil {
                // Preserve the complete source, keys, visibility and identifiers.
                p.layers[i].stageLane = nil
            } else {
                guard p.layers[i].childIDs.isEmpty, !p.layers.contains(where: { $0.parentID == id }) else {
                    throw Problem.attached
                }
                p.removeLayer(id)
            }
            return id
        }
    }
}
