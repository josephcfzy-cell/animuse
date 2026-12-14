import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Portable relink proposals never authorize file reads. A file selection,
/// its staging file, decoded samples and the authority to install are never Codable.
enum PortableMedia {
    enum Problem: LocalizedError {
        case missing, unlinked, changed, mismatch, duplicate, invalid, size, file, format, layout, timeline, busy
        var errorDescription: String? {
            switch self {
            case .missing: return "没有找到可重连的媒体。请确认所选对象不属于只读引用或网格缓存。"
            case .unlinked: return "该媒体没有关联外部来源。"
            case .changed: return "工程或素材发生过变化。未写入，请重新选择。"
            case .mismatch: return "文件指纹不同。重连不会换掉原素材；若已修改原件，请选择「更新版本」。"
            case .duplicate: return "请选择不同的媒体或目标。"
            case .invalid: return "源媒体信息无效。"
            case .size: return "每个源文件和每批音源上限 128 MiB，解码图片总量上限 192 MiB。"
            case .file: return "无法读取选中的媒体。请选择本地或可用的普通文件，不能是目录或符号链接。"
            case .format: return "文件无法解码，或格式与目标类型不符。"
            case .layout: return "视频抽帧已增删或重新分组，无法一一替换。原片段未改变。"
            case .timeline: return "新音源或视频过短，无法保留当前剪辑范围。"
            case .busy: return "请先结束录制、生成或导出任务，再更新外部媒体。"
            }
        }
    }

    enum Target: Hashable {
        case image(UUID), video(UUID), master, clip(UUID)
        var title: String {
            switch self {
            case .image: return "图像"
            case .video: return "视频参考"
            case .master: return "主音轨"
            case .clip: return "混音片段"
            }
        }
        var audio: Bool {
            switch self { case .master, .clip: return true; default: return false }
        }
    }

    struct Entry: Equatable, Identifiable {
        var id: Target
        let slot: Int
        let name: String // for the local picker only
        let stamp: MediaIdentity?
        let samples: MediaSamples?
        var leaf: String? = nil
    }

    static func entries(in p: Project) -> [Entry] {
        let locked = Set(p.linkedSceneList.flatMap { Array($0.layers.values) + [$0.groupID] })
        let generated = Set(p.layers.lazy.filter { $0.meshStage != nil || $0.mediaSamples != nil }.map(\.id))
        var result = [Entry]()
        for layer in p.layers where !locked.contains(layer.id) {
            if layer.kind == .image, layer.parentID.map(generated.contains) != true {
                result.append(.init(id: .image(layer.id), slot: result.count + 1, name: layer.name,
                                    stamp: layer.externalMedia, samples: nil, leaf: layer.portableLeaf))
            } else if layer.kind == .switchLayer, let samples = layer.mediaSamples, layer.meshStage == nil {
                result.append(.init(id: .video(layer.id), slot: result.count + 1, name: layer.name,
                                    stamp: layer.externalMedia, samples: samples, leaf: layer.portableLeaf))
            }
        }
        if let track = p.audio {
            result.append(.init(id: .master, slot: result.count + 1, name: track.displayName,
                                stamp: track.externalMedia, samples: nil, leaf: track.portableLeaf))
        }
        for clip in p.audioArrangement?.fileClips ?? [] {
            result.append(.init(id: .clip(clip.id), slot: result.count + 1, name: clip.source.displayName,
                                stamp: clip.source.externalMedia, samples: nil, leaf: clip.source.portableLeaf))
        }
        return result
    }

    /// No local paths, asset names, hashes, media bytes, filesystem access or
    /// file availability guesses are allowed in planner-facing output.
    static func summary(in project: Project) -> String {
        let list = entries(in: project)
        let linked = list.reduce(0) { $0 + ($1.stamp == nil ? 0 : 1) }
        let rows = list.prefix(64).map { "#\($0.slot) \($0.id.title) · " + ($0.stamp == nil ? "未关联" : $0.leaf == nil ? "已记录指纹" : "可跨机按同名更新") }
        return (["可管理媒体 \(list.count) 项，已关联 \(linked) 项。未读取文件，未检查设备上的可用性。可发送「登记跨机媒体」「刷新跨机媒体」，自行选取文件并确认。"] + rows +
                (list.count > rows.count ? ["仅列出前 64 项，其余请打开媒体管理。"] : [])).joined(separator: "\n")
    }

    /// A name mapping is bound to this entry, not to every object sharing
    /// the same bytes. A changed source clears the mapping unless this is a
    /// reviewed portable update of that exact binding.
    static func bindLeaf(_ leaf: String, target: Target, in project: inout Project) throws {
        switch target {
        case .image(let id), .video(let id):
            guard let i = project.layerIndex(id) else { throw Problem.missing }
            try MediaIdentity.validateLeaf(leaf, stamp: project.layers[i].externalMedia)
            project.layers[i].portableLeaf = leaf
        case .master:
            try MediaIdentity.validateLeaf(leaf, stamp: project.audio?.externalMedia)
            project.audio?.portableLeaf = leaf
        case .clip(let id):
            guard let i = project.audioArrangement?.clips.firstIndex(where: { $0.id == id }) else { throw Problem.missing }
            try MediaIdentity.validateLeaf(leaf, stamp: project.audioArrangement?.clips[i].source.externalMedia)
            project.audioArrangement?.clips[i].source.portableLeaf = leaf
        }
    }

    static func detach(in project: inout Project, slot: Int) throws {
        let list = entries(in: project)
        guard (1...32768).contains(slot), slot <= list.count else { throw Problem.missing }
        try detach(in: &project, target: list[slot - 1].id)
    }

    static func detach(in project: inout Project, target: Target) throws {
        guard let item = entries(in: project).first(where: { $0.id == target }) else { throw Problem.missing }
        guard item.stamp != nil else { throw Problem.unlinked }
        switch target {
        case .image(let id), .video(let id):
            guard let i = project.layerIndex(id) else { throw Problem.missing }
            project.layers[i].externalMedia = nil
        case .master: project.audio?.externalMedia = nil
        case .clip(let id):
            guard let i = project.audioArrangement?.clips.firstIndex(where: { $0.id == id }) else { throw Problem.missing }
            project.audioArrangement?.clips[i].source.externalMedia = nil
        }
    }

    /// Non-relink editing paths must not silently reattach a stale original on
    /// the next bulk repair. An edit to a baked frame breaks its reel identity.
    static func sourceEdited(_ assetID: UUID, in p: inout Project, replacement: MediaIdentity? = nil) {
        var reels = Set<UUID>()
        for i in p.layers.indices where p.layers[i].assetID == assetID && p.layers[i].kind == .image {
            if let parent = p.layers[i].parentID, p.layer(parent)?.mediaSamples != nil {
                reels.insert(parent)
                p.layers[i].externalMedia = nil
            } else {
                p.layers[i].externalMedia = replacement
            }
        }
        for i in p.layers.indices where reels.contains(p.layers[i].id) { p.layers[i].externalMedia = nil }
    }

    static func fingerprint(_ bytes: Data) -> MediaIdentity {
        #if canImport(CryptoKit)
        let digest = Array(SHA256.hash(data: bytes))
        #else
        let digest = mediaSHA256(bytes)
        #endif
        return MediaIdentity(sha256: digest.map { String(format: "%02x", $0) }.joined(), bytes: bytes.count)
    }

    /// Retain exact original sampling after retiming, reordered switch children,
    /// document/library moves and UUID remapping. Never use a switch name as ID.
    static func identifyVideo(_ id: UUID, in p: inout Project, fps: Int, hold: Int,
                              stamp: MediaIdentity?, originFrame: Int? = nil) throws {
        guard let idx = p.layerIndex(id), p.layers[idx].kind == .switchLayer,
              p.layers[idx].meshStage == nil, !p.linkedSceneList.contains(where: { $0.layers.values.contains(id) })
        else { throw Problem.missing }
        let ids = p.layers[idx].childIDs
        let timing = MediaSamples(fps: fps, hold: hold, count: ids.count,
                                  frameRateDenominator:fps == p.fps ? p.frameRateDenominator : nil,
                                  originFrame:originFrame)
        try timing.validate()
        try stamp?.validate()
        let children = try ids.map { child -> Int in
            guard let j = p.layerIndex(child), p.layers[j].kind == .image,
                  p.layers[j].parentID == id, p.layers[j].assetID != nil else { throw Problem.layout }
            return j
        }
        guard Set(children).count == ids.count else { throw Problem.layout }
        p.layers[idx].externalMedia = stamp
        p.layers[idx].mediaSamples = timing
        for (ordinal, j) in children.enumerated() {
            p.layers[j].sourceSample = ordinal
            p.layers[j].externalMedia = nil
        }
    }

    enum Payload {
        case still(Data)
        case reel([Data])
        case audio(localName: String, duration: Double)
    }
    struct Update {
        let entry: Entry
        let stamp: MediaIdentity
        let payload: Payload
    }
    enum Intent { case exact, replace }

    /// All changes (including every decoded video frame) land in one document
    /// transaction. Never mutate a shared PNG in place: other uses, source scenes,
    /// render caches and undo snapshots must keep the old image.
    static func install(_ changes: [Update], intent: Intent, in project: inout Project) throws {
        guard !changes.isEmpty else { throw Problem.missing }
        guard changes.count <= 256 else { throw Problem.size }
        let items = entries(in: project)
        var reserved = Set<Target>(), replaced = Set<UUID>()
        var pixelBudget = 192 * 1024 * 1024
        var p = project
        func replaceImage(_ index: Int, _ image: Data, stamp: MediaIdentity?) throws {
            guard !image.isEmpty, image.starts(with: [137,80,78,71,13,10,26,10]) else { throw Problem.format }
            let encoded = image.base64EncodedString()
            guard encoded.utf8.count <= pixelBudget else { throw Problem.size }
            pixelBudget -= encoded.utf8.count
            if let old = p.layers[index].assetID {
                if let asset = p.assets.first(where: { $0.id == old }), asset.pngBase64 == encoded {
                    p.layers[index].externalMedia = stamp
                    return
                }
                replaced.insert(old)
            }
            let asset = Asset(name: p.layers[index].name, pngBase64: encoded)
            p.assets.append(asset)
            p.layers[index].assetID = asset.id
            p.layers[index].externalMedia = stamp
        }
        for edit in changes {
            try edit.stamp.validate()
            let entry = edit.entry
            guard reserved.insert(entry.id).inserted else { throw Problem.duplicate }
            guard entry.slot > 0, entry.slot <= items.count, items[entry.slot - 1] == entry else { throw Problem.changed }
            if intent == .exact, entry.stamp != edit.stamp { throw Problem.mismatch }
            switch (entry.id, edit.payload) {
            case (.image(let id), .still(let data)):
                guard let i = p.layerIndex(id) else { throw Problem.missing }
                try replaceImage(i, data, stamp: edit.stamp)
            case (.video(let id), .reel(let frames)):
                guard let reel = p.layer(id), let timing = reel.mediaSamples, frames.count == timing.count,
                      reel.childIDs.count == timing.count, Set(reel.childIDs).count == timing.count,
                      p.layers.filter({ $0.parentID == id }).count == timing.count, let index = p.layerIndex(id)
                else { throw Problem.layout }
                try timing.validate()
                if reel.stageLane?.playback?.window?.sound != nil, edit.stamp != entry.stamp {
                    throw StageLane.Problem.paired
                }
                let locked = Set(p.linkedSceneList.flatMap { $0.layers.values })
                var seen = Set<Int>()
                for child in reel.childIDs {
                    guard !locked.contains(child), let i = p.layerIndex(child), p.layers[i].kind == .image,
                          p.layers[i].parentID == id, let n = p.layers[i].sourceSample,
                          frames.indices.contains(n), seen.insert(n).inserted else { throw Problem.layout }
                    try replaceImage(i, frames[n], stamp: nil)
                }
                p.layers[index].externalMedia = edit.stamp
            case (.master, .audio(let name, let duration)), (.clip, .audio(let name, let duration)):
                guard ProjectFile.isFileName(name), name.utf8.count <= 255, duration.isFinite, duration > 0,
                      duration <= AudioArrangement.maximumSourceDuration else { throw Problem.format }
                if entry.id == .master {
                    guard let previous = p.audio else { throw Problem.missing }
                    let oldName = previous.fileName
                    p.audio?.fileName = name
                    p.audio?.duration = duration
                    p.audio?.externalMedia = edit.stamp
                    if var mix = p.audioArrangement, mix.printedFileName == oldName {
                        // An unrelated replacement is no longer the published mix.
                        if previous.externalMedia == edit.stamp { mix.printedFileName = name }
                        else { mix.printedFileName = nil; mix.needsRender = true }
                        p.audioArrangement = mix
                    }
                } else {
                    guard case .clip(let id) = entry.id, var mix = p.audioArrangement,
                          let i = mix.clips.firstIndex(where: { $0.id == id }) else { throw Problem.missing }
                    let clip = mix.clips[i]
                    guard clip.trimIn + clip.length <= duration + 1e-7 else { throw Problem.timeline }
                    mix.clips[i].source.fileName = name
                    mix.clips[i].source.duration = duration
                    mix.clips[i].source.externalMedia = edit.stamp
                    if clip.source.externalMedia != edit.stamp { mix.needsRender = true }
                    p.audioArrangement = mix
                }
            default: throw Problem.format
            }
        }
        let used = Set(p.layers.compactMap(\.assetID)).union(p.linkedSceneList.flatMap { $0.assets.values })
        p.assets.removeAll { replaced.contains($0.id) && !used.contains($0.id) }
        try ProjectFile.validate(p)
        project = p
    }
}

#if !canImport(CryptoKit)
// Bounded, constant additional memory FIPS 180-4 SHA-256 for Linux hosts.
// The iOS build always uses CryptoKit. Tests include independent digest vectors.
private func mediaSHA256(_ bytes: Data) -> [UInt8] {
    let k: [UInt32] = [
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
        0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
        0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
        0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
        0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2
    ]
    var h: [UInt32] = [0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]
    var w = [UInt32](repeating: 0, count: 64)
    func rotate(_ x: UInt32, _ n: Int) -> UInt32 { (x >> n) | (x << (32 - n)) }
    let bits = UInt64(bytes.count) &* 8
    let end = ((bytes.count + 72) / 64) * 64
    bytes.withUnsafeBytes { (s: UnsafeRawBufferPointer) in
        func byte(_ i: Int) -> UInt32 {
            if i < s.count { return UInt32(s[i]) }
            if i == s.count { return 128 }
            if i >= end - 8 { return UInt32((bits >> ((end - 1 - i) * 8)) & 255) }
            return 0
        }
        for start in stride(from: 0, to: end, by: 64) {
            for i in 0..<16 {
                let j = start + 4 * i
                w[i] = (byte(j) << 24) | (byte(j+1) << 16) | (byte(j+2) << 8) | byte(j+3)
            }
            for i in 16..<64 {
                let x = w[i-15], y = w[i-2]
                w[i] = w[i-16] &+ (rotate(x,7) ^ rotate(x,18) ^ (x >> 3)) &+ w[i-7]
                    &+ (rotate(y,17) ^ rotate(y,19) ^ (y >> 10))
            }
            var (a,b,c,d,e,f,g,t) = (h[0],h[1],h[2],h[3],h[4],h[5],h[6],h[7])
            for i in 0..<64 {
                let left = t &+ (rotate(e,6) ^ rotate(e,11) ^ rotate(e,25)) &+ ((e & f) ^ (~e & g)) &+ k[i] &+ w[i]
                let right = (rotate(a,2) ^ rotate(a,13) ^ rotate(a,22)) &+ ((a & b) ^ (a & c) ^ (b & c))
                (a,b,c,d,e,f,g,t) = (left &+ right, a,b,c,d &+ left,e,f,g)
            }
            for (i, v) in [a,b,c,d,e,f,g,t].enumerated() { h[i] &+= v }
        }
    }
    return h.flatMap { [UInt8($0 >> 24),UInt8(truncatingIfNeeded: $0 >> 16),UInt8(truncatingIfNeeded: $0 >> 8),UInt8(truncatingIfNeeded: $0)] }
}
#endif
