import Foundation

/// A user-selected exchange file: no images, camera, audio, project IDs,
/// installation paths, or timelines to overwrite. It makes a new local source.
enum PortableAction {
    static let maxBytes = 4 * 1024 * 1024
    static let maxChannels = 512, maxKeys = 20_000
    struct BoneMotion: Codable {
        var path: [String]
        var ikHandle: Bool
        var parentScale: Double
        var motion: BoneAnimation
    }
    struct LayerMotion: Codable {
        var path: [String]
        var kind: LayerKind
        var switches: [String]?
        var motion: LayerAnimation
    }
    struct Packet: Codable {
        var format: String = "animuse.action"
        var version: Int = 1
        var name: String
        var duration: Double
        var bones: [BoneMotion]
        var layers: [LayerMotion]
    }
    struct Draft {
        let action: ActionClip
        let targets: [String]
        fileprivate let base: Project
    }

    enum Problem: LocalizedError {
        case badFile, tooLarge, noKeys, badChannel, unresolved([String]), duplicate, stale
        var errorDescription: String? {
            switch self {
            case .badFile: return "无法读取此动作包，或它的版本不受支持。"
            case .tooLarge: return "动作包超出大小、层级、通道或关键帧上限。"
            case .noKeys: return "动作没有可交换的关键帧。"
            case .badChannel: return "动作包含无效关键帧、曝光层换画或不受支持的通道。"
            case .unresolved(let items): return "找不到唯一的匹配目标：\(items.joined(separator: "、"))。请先核对名称、层级和类型。"
            case .duplicate: return "已有同名动作、预览已导入，或工程动作库已满。"
            case .stale: return "工程已切换或修改，请重新预览动作。"
            }
        }
    }

    private static func normalize(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }
    private static func clean(_ s: String, max: Int = 512) -> Bool {
        !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.utf8.count <= max &&
        s.rangeOfCharacter(from: .controlCharacters) == nil
    }
    private static func paths<T: Identifiable>(_ elements: [T], name: (T) -> String, parent: (T) -> UUID?) -> [UUID: [String]]
    where T.ID == UUID {
        var index: [UUID: T] = [:]
        for element in elements {
            if index.updateValue(element, forKey: element.id) != nil { return [:] }
        }
        return index.reduce(into: [:]) { result, pair in
            var path: [String] = [], seen: Set<UUID> = []
            var current: T? = pair.value
            while let node = current {
                guard path.count < 32, seen.insert(node.id).inserted, clean(name(node)) else { return }
                path.append(normalize(name(node)))
                guard let id = parent(node) else {
                    result[pair.key] = Array(path.reversed()); return
                }
                guard let ancestor = index[id] else { return }
                current = ancestor
            }
        }
    }
    private static func checked(_ packet: Packet) throws {
        guard packet.format == "animuse.action", (1...2).contains(packet.version),
              packet.name.count <= 64, clean(packet.name),
              packet.duration.isFinite, (0.000_001...600).contains(packet.duration) else { throw Problem.badFile }
        guard !packet.bones.isEmpty || !packet.layers.isEmpty else { throw Problem.noKeys }
        guard packet.bones.count + packet.layers.count <= maxChannels else { throw Problem.tooLarge }
        var channelCount = 0, keyCount = 0
        func pathOK(_ p: [String]) -> Bool { (1...32).contains(p.count) && p.allSatisfy { clean($0) && normalize($0) == $0 } }
        func check(_ track: Track, within values: ClosedRange<Double> = -10_000_000...10_000_000,
                   discrete: Bool = false) throws {
            guard track.isDiscrete == discrete, values.contains(track.defaultValue),
                  !discrete || track.defaultValue.rounded() == track.defaultValue else { throw Problem.badChannel }
            if track.modifier != nil || track.noiseClockOffset != nil || track.muted == true {
                guard packet.version == 2, !track.isEmpty,
                      !discrete || (track.modifier == nil && track.noiseClockOffset == nil),
                      track.modifier?.safeForAction != false else { throw Problem.badChannel }
                if let phase = track.noiseClockOffset {
                    guard case .noise = track.modifier, abs(phase) <= 1_000_000 else { throw Problem.badChannel }
                }
            }
            if track.isEmpty { return }
            channelCount += 1
            keyCount += track.keys.count
            guard channelCount <= maxChannels && keyCount <= maxKeys else { throw Problem.tooLarge }
            var previous = -1.0, ids = Set<UUID>()
            for k in track.keys {
                guard k.time.isFinite, k.time >= 0, k.time > previous + 1e-9, k.time <= packet.duration + 1e-9,
                      values.contains(k.value), !discrete || k.value.rounded() == k.value,
                      ids.insert(k.id).inserted else { throw Problem.badChannel }
                for cp in [k.cp1, k.cp2].compactMap({ $0 }) {
                    guard (0...1).contains(cp.x), (-16...16).contains(cp.y) else { throw Problem.badChannel }
                }
                if let window = k.curveWindow {
                    guard window.x >= 0, window.y <= 1, window.x < window.y else { throw Problem.badChannel }
                }
                previous = k.time
            }
        }
        var bonePaths: Set<[String]> = [], layerPaths: Set<[String]> = []
        for b in packet.bones {
            guard pathOK(b.path), bonePaths.insert(b.path).inserted, !b.motion.isEmpty,
                  (0.0...10_000_000).contains(b.parentScale) else { throw Problem.badChannel }
            for t in [b.motion.x, b.motion.y, b.motion.rotation, b.motion.scaleX, b.motion.scaleY] { try check(t) }
        }
        for l in packet.layers {
            guard pathOK(l.path), layerPaths.insert(l.path).inserted, !l.motion.isEmpty else { throw Problem.badChannel }
            for t in [l.motion.x, l.motion.y, l.motion.rotation, l.motion.scaleX, l.motion.scaleY] { try check(t) }
            try check(l.motion.opacity, within: 0...1)
            if let names = l.switches {
                guard l.kind == .switchLayer, (1...256).contains(names.count),
                      Set(names).count == names.count,
                      names.allSatisfy({ clean($0) && normalize($0) == $0 && drawingLabel($0) != nil }),
                      !l.motion.switchIndex.isEmpty else { throw Problem.badChannel }
                try check(l.motion.switchIndex, within: 0...Double(names.count - 1), discrete: true)
            } else {
                guard l.motion.switchIndex.isEmpty else { throw Problem.badChannel }
                try check(l.motion.switchIndex, discrete: true)
            }
        }
        guard keyCount > 0 else { throw Problem.noKeys }
    }

    private static func referenceScale(_ b: Bone, in p: Project) -> Double {
        let length = p.bone(b.parentID)?.length ?? b.length
        return length.isFinite && length > 1e-6 ? length : 0
    }
    /// The type prefix is part of the archived identity. Split once only:
    /// the drawing itself may contain colons, Unicode, or a literal slash.
    static func drawingLabel(_ key: String) -> (kind: LayerKind, name: String)? {
        guard let colon = key.firstIndex(of:":"),
              let kind = LayerKind(rawValue:String(key[..<colon])) else { return nil }
        let name = String(key[key.index(after:colon)...])
        guard clean(name, max:480) else { return nil }
        return (kind,name)
    }

    private static func switchNames(_ layer: Layer, in p: Project) throws -> [String] {
        guard layer.kind == .switchLayer, !CelExposure.isTrack(layer), layer.mediaSamples == nil,
              layer.meshStage == nil, (1...256).contains(layer.childIDs.count) else {
            throw Problem.badChannel
        }
        let names: [String] = try layer.childIDs.map { id in
            guard let child = p.layer(id), child.parentID == layer.id, clean(child.name, max: 480) else { throw Problem.badChannel }
            // A type prefix ensures image and vector cels of the same name cannot match.
            return child.kind.rawValue + ":" + normalize(child.name)
        }
        guard Set(names).count == names.count else { throw Problem.badChannel }
        return names
    }

    static func export(_ clip: ActionClip, from p: Project) throws -> Data {
        let bonePaths = paths(p.bones, name: { $0.name }, parent: { $0.parentID })
        let layerPaths = paths(p.layers, name: { $0.name }, parent: { $0.parentID })
        let boneCounts = Dictionary(grouping: bonePaths.values, by: { $0 })
        let layerCounts = Dictionary(grouping: layerPaths.values, by: { $0 })
        var packet = Packet(name: clip.name, duration: clip.duration, bones: [], layers: [])
        for (id, motion) in clip.bones where !motion.isEmpty {
            guard let bone = p.bone(id), let path = bonePaths[id], boneCounts[path]?.count == 1 else {
                throw Problem.unresolved([p.bone(id)?.name ?? "骨骼"])
            }
            packet.bones.append(.init(path: path, ikHandle: bone.isIKTarget, parentScale: referenceScale(bone, in: p), motion: motion))
        }
        for (id, motion) in clip.layers where !motion.isEmpty {
            guard let layer = p.layer(id), let path = layerPaths[id], layerCounts[path]?.count == 1 else {
                throw Problem.unresolved([p.layer(id)?.name ?? "图层"])
            }
            let switches = try motion.switchIndex.isEmpty ? nil : switchNames(layer, in: p)
            packet.layers.append(.init(path: path, kind: layer.kind, switches: switches, motion: motion))
        }
        packet.bones.sort { $0.path.lexicographicallyPrecedes($1.path) }
        packet.layers.sort { $0.path.lexicographicallyPrecedes($1.path) }
        // Emit a v1 file when possible; an older reader must reject rather
        // than silently flatten a modifier, mute, or a seeded source clock.
        let tracks = packet.bones.flatMap { b in
            [b.motion.x, b.motion.y, b.motion.rotation, b.motion.scaleX, b.motion.scaleY]
        } + packet.layers.flatMap { l in
            [l.motion.x, l.motion.y, l.motion.rotation, l.motion.scaleX, l.motion.scaleY, l.motion.opacity, l.motion.switchIndex]
        }
        if tracks.contains(where: { $0.modifier != nil || $0.noiseClockOffset != nil || $0.muted == true }) {
            packet.version = 2
        }
        try checked(packet)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(packet)
        guard data.count <= maxBytes else { throw Problem.tooLarge }
        return data
    }

    /// Explicit mapping never changes the packet and cannot target a different
    /// layer kind, a referenced object, or the same receiver twice. Keys are
    /// arrays, not slash-delimited text; names may legitimately contain "/".
    struct Mapping: Equatable {
        var bones: [[String]: UUID] = [:]
        var layers: [[String]: UUID] = [:]
        // [source Switch path][type-qualified child name] -> recipient child.
        // Never use row numbers; order differs between actors.
        var drawings: [[String]: [String: UUID]] = [:]
    }
    struct Slot: Identifiable {
        let isBone: Bool
        let path: [String]
        let choices: [UUID]
        let names: [UUID: String]
        var switches: [String]? = nil
        var automatic: UUID? = nil
        var id: String { (isBone ? "b:" : "l:") + path.joined(separator: "\u{001F}") }
    }

    static func slots(_ data: Data, in p: Project) throws -> [Slot] {
        let packet = try read(data)
        let bp = paths(p.bones, name: { $0.name }, parent: { $0.parentID })
        let lp = paths(p.layers, name: { $0.name }, parent: { $0.parentID })
        let lockedB = Set(p.linkedSceneList.flatMap { $0.bones.values })
        let lockedL = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        // Share immutable choice lists between rows. A large scene should not
        // allocate (all layers × all channels) UUIDs or construct that many names.
        let bNames = bp.mapValues { $0.joined(separator: " / ") }
        let lNames = lp.mapValues { $0.joined(separator: " / ") }
        let b = Dictionary(grouping:p.bones.filter { bp[$0.id] != nil && !lockedB.contains($0.id) },
                           by:{ $0.isIKTarget }).mapValues { $0.map(\.id) }
        let l = Dictionary(grouping:p.layers.filter { lp[$0.id] != nil && !lockedL.contains($0.id) },
                           by:{ $0.kind }).mapValues { $0.map(\.id) }
        let byPath = Dictionary(grouping:lp, by:{ $0.value })
        let bones = packet.bones.map { Slot(isBone:true,path:$0.path,choices:b[$0.ikHandle] ?? [],names:bNames) }
        let layers = packet.layers.map { item -> Slot in
            let candidates = byPath[item.path] ?? []
            return Slot(isBone:false,path:item.path,choices:l[item.kind] ?? [],names:lNames,
                        switches:item.switches,automatic:candidates.count == 1 ? candidates[0].key : nil)
        }
        return bones + layers
    }

    struct DrawingGroup: Identifiable {
        let slot: Slot
        let parent: UUID
        let sources: [String]
        let choices: [LayerKind:[UUID]]
        var id: String { slot.id }
    }

    /// A parent must resolve first. Only its *direct*, type-compatible
    /// children are offered. Commit rechecks the same rule on the document.
    static func drawingGroups(_ slots: [Slot], mapping: Mapping, in p: Project) -> [DrawingGroup] {
        let owned = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        return slots.compactMap { slot in
            guard let sources = slot.switches, let parent = mapping.layers[slot.path] ?? slot.automatic,
                  slot.choices.contains(parent), let target = p.layer(parent),
                  (try? switchNames(target,in:p)) != nil else { return nil }
            var choices = [LayerKind:[UUID]]()
            for id in target.childIDs where !owned.contains(id) {
                if let child = p.layer(id) { choices[child.kind,default:[]].append(id) }
            }
            return DrawingGroup(slot:slot,parent:parent,sources:sources,choices:choices)
        }
    }

    /// Local, in-memory subtree retarget. Every keyed packet path below the
    /// source is resolved under the destination, or the whole action fails.
    /// Unaffected paths keep strict normal matching. No external file reads.
    static func retarget(_ clip: ActionClip, in p: Project, bone: Bool, source: UUID, destination: UUID,
                         scaleTranslations: Bool, branches: [UUID: UUID] = [:]) throws -> Draft {
        guard source != destination else { throw Problem.badChannel }
        let data = try export(clip, from:p)
        let packet = try read(data)
        let table = bone ? paths(p.bones, name:{ $0.name },parent:{ $0.parentID })
                         : paths(p.layers, name:{ $0.name },parent:{ $0.parentID })
        guard let old = table[source], let new = table[destination],
              !old.starts(with:new), !new.starts(with:old) else { throw Problem.badChannel }
        let slots = Dictionary(grouping:table,by:{ $0.value })
        let input = bone ? packet.bones.map(\.path) : packet.layers.map(\.path)
        func compatible(_ a:UUID,_ b:UUID) -> Bool {
            if bone { return p.bone(a)?.isIKTarget == p.bone(b)?.isIKTarget }
            return p.layer(a)?.kind == p.layer(b)?.kind
        }
        guard compatible(source,destination), slots[old]?.count == 1, slots[new]?.count == 1,
              Set(branches.values).count == branches.count, branches.count <= maxChannels
        else { throw Problem.badChannel }
        // A branch may override a name, never its depth, parent or type.
        // Direct names have no special delimiters, including a literal "/".
        var renames = [[String]:[String]]()
        for (a,b) in branches {
            guard let left = table[a], let right = table[b], compatible(a,b),
                  left.count > old.count, left.starts(with:old), right.starts(with:new),
                  left.count - old.count == right.count - new.count,
                  slots[left]?.count == 1, slots[right]?.count == 1 else { throw Problem.badChannel }
            renames[left] = right
        }
        func redirect(_ path:[String]) -> [String] {
            var result = new
            for i in old.count..<path.count {
                let segment = Array(path.prefix(i+1))
                result.append(renames[segment]?.last ?? path[i])
            }
            return result
        }
        for (left,right) in renames where redirect(left) != right { throw Problem.badChannel }
        var used = Set<[String]>()
        var owners = [UUID:UUID]()
        func resolve(_ path:[String]) throws -> UUID {
            var alternate = new, result = destination
            for i in old.count..<path.count {
                let prefix = Array(path.prefix(i+1))
                alternate.append(renames[prefix]?.last ?? path[i])
                // Check even unkeyed ancestors. Matching leaf names must not
                // merge two limbs or cross an IK handle/regular bone boundary.
                guard let sources = slots[prefix], sources.count == 1,
                      let targets = slots[alternate], targets.count == 1,
                      compatible(sources[0].key,targets[0].key) else {
                    throw Problem.unresolved([alternate.joined(separator:" / ")])
                }
                result = targets[0].key
                guard owners[result] == nil || owners[result] == sources[0].key else { throw Problem.badChannel }
                owners[result] = sources[0].key
                if renames[prefix] != nil { used.insert(prefix) }
            }
            return result
        }
        var map: [[String]: UUID] = [:]
        var drawings = [[String]:[String:UUID]]()
        for path in input where path.starts(with:old) { map[path] = try resolve(path) }
        guard !map.isEmpty else { throw Problem.noKeys }
        if !bone {
            for item in packet.layers where item.path.starts(with:old) {
                for key in item.switches ?? [] {
                    guard let label = drawingLabel(key) else { throw Problem.badChannel }
                    let path = item.path + [label.name]
                    if renames[path] != nil { drawings[item.path,default:[:]][key] = try resolve(path) }
                }
            }
        }
        guard used.count == renames.count else { throw Problem.badChannel }
        return try prepare(data, in:p, scaleTranslations:scaleTranslations,
                           mapping:bone ? Mapping(bones:map) : Mapping(layers:map,drawings:drawings))
    }

    /// Chat names below the root are resolved only inside that rooted tree.
    /// A duplicate branch name fails rather than retargeting the first match.
    static func retarget(_ clip:ActionClip, in p:Project, bone:Bool, sources:[String],
                         targets:[String], scaleTranslations:Bool) throws -> Draft {
        guard !sources.isEmpty, sources.count == targets.count, sources.count <= maxChannels else {
            throw Problem.badChannel
        }
        let table = bone ? paths(p.bones,name:{ $0.name },parent:{ $0.parentID })
                         : paths(p.layers,name:{ $0.name },parent:{ $0.parentID })
        func ids(_ names:[String]) throws -> [UUID] {
            var prefix = [String](), resolved = [UUID]()
            for name in names {
                let hits = table.filter {
                    $0.value.count > prefix.count && $0.value.starts(with:prefix) &&
                    $0.value.last?.caseInsensitiveCompare(name) == .orderedSame
                }
                guard hits.count == 1, let hit = hits.first, !resolved.contains(hit.key) else {
                    throw Problem.unresolved([name])
                }
                if resolved.isEmpty { prefix = hit.value }
                resolved.append(hit.key)
            }
            return resolved
        }
        let from = try ids(sources), to = try ids(targets)
        let branches = Dictionary(uniqueKeysWithValues:zip(from.dropFirst(),to.dropFirst()))
        return try retarget(clip,in:p,bone:bone,source:from[0],destination:to[0],
                            scaleTranslations:scaleTranslations,branches:branches)
    }

    private static func read(_ data: Data) throws -> Packet {
        guard !data.isEmpty else { throw Problem.badFile }
        guard data.count <= maxBytes else { throw Problem.tooLarge }
        guard let packet = try? JSONDecoder().decode(Packet.self, from: data) else { throw Problem.badFile }
        try checked(packet)
        return packet
    }

    static func prepare(_ data: Data, in p: Project, scaleTranslations: Bool, mapping: Mapping = Mapping()) throws -> Draft {
        let packet = try read(data)
        guard Set(packet.bones.map(\.path)).isSuperset(of:mapping.bones.keys),
              Set(packet.layers.map(\.path)).isSuperset(of:mapping.layers.keys),
              Set(packet.layers.filter { $0.switches != nil }.map(\.path)).isSuperset(of:mapping.drawings.keys)
        else { throw Problem.badChannel }
        let boneSlots = Dictionary(grouping: paths(p.bones, name: { $0.name }, parent: { $0.parentID }), by: { $0.value })
        let lockedBones = Set(p.linkedSceneList.flatMap { $0.bones.values })
        let lockedLayers = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        let layerSlots = Dictionary(grouping: paths(p.layers, name: { $0.name }, parent: { $0.parentID }), by: { $0.value })
        var action = ActionClip(name: packet.name, duration: packet.duration, bones: [:], layers: [:])
        var targets: [String] = [], missing: [String] = []
        for b in packet.bones {
            let title = b.path.joined(separator: " / ")
            let candidates = boneSlots[b.path] ?? []
            let slot = mapping.bones[b.path] ?? (candidates.count == 1 ? candidates[0].key : nil)
            guard let slot, let target = p.bone(slot), !lockedBones.contains(target.id),
                  target.isIKTarget == b.ikHandle, action.bones[slot] == nil else {
                missing.append("骨骼 " + title); continue
            }
            var motion = b.motion
            if scaleTranslations && (!motion.x.isEmpty || !motion.y.isEmpty) {
                let targetScale = referenceScale(target, in: p)
                guard b.parentScale > 0, targetScale > 0 else { throw Problem.badChannel }
                let ratio = targetScale / b.parentScale
                guard (0.01...100).contains(ratio) else { throw Problem.badChannel }
                try scale(&motion.x, by: ratio)
                try scale(&motion.y, by: ratio)
            }
            targets.append("骨骼 · " + title + (mapping.bones[b.path] == nil ? "" : " → " + target.name))
            action.bones[target.id] = motion
        }
        // If a switched drawing also carries animation, the transform must
        // follow that same drawing. Resolve all parent identities first so
        // packet row order cannot detach a switch from its animated child.
        var rebound = [[String]:[Int]]()
        var receivers = mapping.layers
        let keyedTypes = Dictionary(uniqueKeysWithValues:packet.layers.map { ($0.path,$0.kind) })
        let parents = packet.layers.filter { $0.switches != nil }.sorted { a,b in
            a.path.count == b.path.count ? a.path.lexicographicallyPrecedes(b.path) : a.path.count < b.path.count
        }
        for l in parents {
            let candidates = layerSlots[l.path] ?? []
            let slot = receivers[l.path] ?? (candidates.count == 1 ? candidates[0].key : nil)
            guard let slot, let parent = p.layer(slot), parent.kind == .switchLayer, !lockedLayers.contains(slot),
                  let original = l.switches else { throw Problem.unresolved([l.path.joined(separator:" / ")]) }
            let destination = try switchNames(parent,in:p)
            let manual = mapping.drawings[l.path] ?? [:]
            guard Set(original).isSuperset(of:manual.keys) else { throw Problem.badChannel }
            var taken = Set<UUID>(), indices = [Int]()
            for key in original {
                guard let source = drawingLabel(key) else { throw Problem.badChannel }
                let index: Int?
                if let id = manual[key] { index = parent.childIDs.firstIndex(of:id) }
                else { index = destination.firstIndex(of:key) }
                guard let i = index, let mapped = drawingLabel(destination[i]), mapped.kind == source.kind else {
                    throw Problem.unresolved(["换图 " + parent.name + " · " + source.name])
                }
                let id = parent.childIDs[i]
                guard !lockedLayers.contains(id), taken.insert(id).inserted else { throw Problem.badChannel }
                indices.append(i)
                let drawingPath = l.path + [source.name]
                if keyedTypes[drawingPath] == source.kind {
                    guard receivers[drawingPath] == nil || receivers[drawingPath] == id else { throw Problem.badChannel }
                    receivers[drawingPath] = id
                }
                if manual[key] != nil { targets.append("换图 · " + parent.name + " · " + source.name + " → " + mapped.name) }
            }
            rebound[l.path] = indices
        }
        for l in packet.layers {
            let title = l.path.joined(separator: " / ")
            let candidates = layerSlots[l.path] ?? []
            let slot = receivers[l.path] ?? (candidates.count == 1 ? candidates[0].key : nil)
            guard let slot, let target = p.layer(slot), !lockedLayers.contains(target.id),
                  target.kind == l.kind, action.layers[slot] == nil else {
                missing.append("图层 " + title); continue
            }
            var motion = l.motion
            if let indices = rebound[l.path] {
                motion.switchIndex.defaultValue = Double(indices[Int(motion.switchIndex.defaultValue)])
                for i in motion.switchIndex.keys.indices {
                    motion.switchIndex.keys[i].value = Double(indices[Int(motion.switchIndex.keys[i].value)])
                }
            }
            targets.append("图层 · " + title + (receivers[l.path] == nil ? "" : " → " + target.name))
            action.layers[target.id] = motion
        }
        guard missing.isEmpty else { throw Problem.unresolved(Array(missing.prefix(8))) }
        for id in action.bones.keys {
            guard var a = action.bones[id] else { continue }
            for keyPath in [\BoneAnimation.x, \.y, \.rotation, \.scaleX, \.scaleY] { renew(&a[keyPath: keyPath]) }
            action.bones[id] = a
        }
        for id in action.layers.keys {
            guard var a = action.layers[id] else { continue }
            for keyPath in [\LayerAnimation.x, \.y, \.rotation, \.scaleX, \.scaleY, \.opacity, \.switchIndex] { renew(&a[keyPath: keyPath]) }
            action.layers[id] = a
        }
        return Draft(action: action, targets: targets, base: p)
    }

    private static func scale(_ track: inout Track, by ratio: Double) throws {
        if case let .noise(amplitude, seed) = track.modifier {
            let phase = track.noiseClockOffset
            let noise = TrackModifier.noise(amplitude:amplitude * ratio, seed:seed)
            guard noise.safeForAction else { throw Problem.badChannel }
            track.modifier = noise
            track.noiseClockOffset = phase
        }
        track.defaultValue *= ratio
        guard (-10_000_000...10_000_000).contains(track.defaultValue) else { throw Problem.badChannel }
        for i in track.keys.indices {
            track.keys[i].value *= ratio
            if let noise = track.keys[i].motion, noise.mode == .customNoise {
                let next = SegmentMotion.noise(amplitude:noise.a*abs(ratio),frequency:noise.b,seed:noise.seed)
                guard next.valid else { throw Problem.badChannel }
                track.keys[i].motion = next
            }
            guard (-10_000_000...10_000_000).contains(track.keys[i].value) else { throw Problem.badChannel }
        }
    }
    private static func renew(_ track: inout Track) {
        for i in track.keys.indices { track.keys[i].id = UUID() }
    }

    static func install(_ draft: Draft, name: String, in p: inout Project) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 64, clean(name) else { throw ActionInstanceError.invalidName }
        guard p == draft.base, draft.action.hasTargets(in: p),
              draft.action.bones.keys.allSatisfy({ p.bone($0) != nil }),
              draft.action.layers.keys.allSatisfy({ p.layer($0) != nil }) else { throw Problem.stale }
        guard p.actionList.count < 256, !p.actionList.contains(where: {
            normalize($0.name).lowercased() == normalize(name).lowercased() || $0.id == draft.action.id
        }) else { throw Problem.duplicate }
        var source = draft.action
        source.name = name
        try p.storeAction(source)
    }
}
