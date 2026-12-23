import Foundation

/// A window-local, immutable visual branch. Nothing here is Codable or a URL:
/// pasting cannot reopen a document, replace a file, or follow a live reference.
/// Reuse the same dependency closure as project links, not an approximation
/// based only on boundBoneIDs (which misses IK tips, constraints and drivers).
struct LayerTransfer {
    enum Problem: LocalizedError {
        case root, sound, name, invalid, outside
        var errorDescription: String? {
            switch self {
            case .root: return "请选择最上层的图层或组；需连同父级变换和蒙版一起操作。"
            case .sound: return "分支含音频或关联声轨。请先分离音频，避免粘贴后丢声。"
            case .name: return "请输入不同于现有图层的副本名。"
            case .invalid: return "分支依赖不完整或变换超限，未改动工程。"
            case .outside: return "还有其他图层使用此分支的蒙版、缝补或路径；请先一起分组。"
            }
        }
    }
    let name: String
    private let registeredPainterOrder:[UUID]
    private let center: Vec2
    private let contents: Clipboard
    private let controls: [SmartBone]
    private let sets: [RigSet]
    private var libraries: [([ActionClip],[ActionInstance])] = []
    var summary: String { "「\(name)」· \(contents.layers.count) 层 / \(contents.bones.count) 骨，独立快照，不跟随原件" }

    init(_ root: UUID, from source: Project) throws {
        guard let item = source.layer(root), item.parentID == nil else { throw Problem.root }
        let scope = try LinkedScenes.sourceScope(source,root:root)
        name = item.name
        registeredPainterOrder=source.layers.contains(where:{scope.layerIDs.contains($0.id) && StudioMotionAsset.tagID($0,StudioMotionAsset.slot) != nil}) ? source.sortedLayers.filter{scope.layerIDs.contains($0.id) && $0.kind == .vector && StudioMotionAsset.tagID($0,StudioMotionAsset.slot) != nil}.map(\.id):[]
        center = Vec2(source.canvasWidth / 2,source.canvasHeight / 2)
        var clip = Clipboard()
        clip.layers = source.layers.filter { scope.layerIDs.contains($0.id) }
        clip.bones = source.bones.filter { scope.boneIDs.contains($0.id) }
        clip.assets = source.assets.filter { scope.assetIDs.contains($0.id) }
        for i in clip.layers.indices {
            guard clip.layers[i].stageLane?.clip == nil,
                  clip.layers[i].stageLane?.playback?.window?.sound == nil else { throw Problem.sound }
            clip.layers[i].tags.removeAll { $0.hasPrefix("animuse:linked:") }
            clip.layers[i].psdBinding = nil
            clip.layers[i].psdArchive = nil
            clip.layers[i].externalMedia = nil
            // Retain evaluated colour/fill/width, never a mutable pointer to an
            // identically named style owned by the other document.
            if var art = clip.layers[i].art {
                for j in art.shapes.indices { art.shapes[j].styleLinks = nil }
                clip.layers[i].art = art
            }
        }
        for i in clip.bones.indices { clip.bones[i].tags.removeAll { $0.hasPrefix("animuse:linked:") } }
        contents = clip
        controls = scope.drivers
        sets = scope.rigs
        // Child playbacks evaluate before host actions. Scope every clip and
        // placement, including unplaced actions, without ever copying another
        // character's channels, audio or project-level camera.
        func snapshot(_ clips:[ActionClip],_ placements:[ActionInstance]) {
            let local = clips.compactMap { entry -> ActionClip? in
                var c = entry
                c.layers = c.layers.filter { scope.layerIDs.contains($0.key) }
                c.bones = c.bones.filter { scope.boneIDs.contains($0.key) }
                return c.hasTracks ? c : nil
            }
            let ids = Set(local.map(\.id))
            if !local.isEmpty { libraries.append((local,placements.filter { ids.contains($0.clipID) })) }
        }
        for link in source.linkedSceneList {
            if let play = link.actionPlayback { snapshot(play.clips,play.instances) }
        }
        snapshot(source.actionList,source.actionInstanceList)
    }

    /// Use stable aliases for further AI and native editing, even after many
    /// same-document pastes. Match TargetResolver's spaces/hyphens folding.
    private struct Names {
        private var used: Set<String>
        private static func key(_ s:String) -> String {
            s.lowercased().replacingOccurrences(of:" ",with:"_").replacingOccurrences(of:"-",with:"_")
        }
        init(_ names:[String]) { used = Set(names.map(Self.key)) }
        mutating func reserve(_ s:String) -> Bool { used.insert(Self.key(s)).inserted }
        mutating func next(_ raw:String) -> String {
            let clean = raw.components(separatedBy:.controlCharacters).joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
            let stem = clean.isEmpty ? "分支" : String(clean.unicodeScalars.prefix(39))
            var s = stem, n = 1
            while !reserve(s) { n += 1; s = stem + "·" + String(n) }
            return s
        }
    }
    @discardableResult
    func paste(into project:inout Project, as title:String? = nil, offset:Vec2 = .zero, mirrored:Bool = false) throws -> UUID {
        try ProjectFile.validate(project)
        guard abs(offset.x) <= 100000, abs(offset.y) <= 100000,
              project.layers.count + contents.layers.count < 16384,
              project.bones.count + contents.bones.count <= 8192,
              project.maxOrder < Int.max - 20 - contents.layers.count * 10 else { throw Problem.invalid }
        var layerNames = Names(project.layers.map(\.name)), boneNames = Names(project.bones.map(\.name))
        let alias: String
        if let title {
            guard !title.isEmpty, title == title.trimmingCharacters(in:.whitespacesAndNewlines), title.count <= 80,
                  UUID(uuidString:title) == nil,
                  title.rangeOfCharacter(from:.controlCharacters) == nil, layerNames.reserve(title) else { throw Problem.name }
            alias = title
        } else { alias = layerNames.next(name + (mirrored ? "·镜像" : "·副本")) }
        let prefix = String(alias.prefix(15)) + "·"
        var draft = project
        let ids = Clipboard.paste(contents,into:&draft,layerOffset:.zero,boneOffset:.zero)
        guard ids.count == contents.layers.count, draft.bones.count == project.bones.count + contents.bones.count else { throw Problem.invalid }
        let layers = Dictionary(uniqueKeysWithValues:zip(contents.layers.map(\.id),ids))
        let bones = Dictionary(uniqueKeysWithValues:zip(contents.bones.map(\.id),draft.bones.dropFirst(project.bones.count).map(\.id)))
        var group = Layer(name:alias,kind:.group,order:project.maxOrder + 10,pivot:center,
                          bounds:Rect(center:center,size:center*2),tags:[LinkedScene.stackTag,"animuse:branch-transform"])
        let delta = Vec2(project.canvasWidth/2,project.canvasHeight/2) - center + offset
        if delta.x != 0 { group.anim.x.setKey(time:0,value:delta.x) }
        if delta.y != 0 { group.anim.y.setKey(time:0,value:delta.y) }
        if mirrored { group.anim.scaleX.setKey(time:0,value:-1) }
        // Keep original draw slots inside this independent visual stack. Never
        // convert a rest-space bound layer into a second animated translation.
        var paintNames = Names(project.layers.flatMap { ($0.art?.shapes ?? []).compactMap { $0.paintStyle?.name } })
        var paints = [PaintStyle:String]()
        for (j,original) in contents.layers.enumerated() {
            let i = project.layers.count + j
            var copy = draft.layers[i]
            copy.name = layerNames.next(prefix + original.name)
            copy.order = original.order
            copy.anim = original.anim
            if copy.parentID == nil { copy.parentID = group.id; group.childIDs.append(copy.id) }
            if var art = copy.art {
                for k in art.shapes.indices {
                    guard var paint = art.shapes[k].paintStyle, !paint.name.isEmpty else { continue }
                    let local = paints[paint] ?? paintNames.next(prefix + paint.name)
                    paints[paint] = local
                    paint.name = local; art.shapes[k].paintStyle = paint
                }
                copy.art = art
            }
            guard copy.rigDriverIDs == original.rigDriverIDs.compactMap({ bones[$0] }),
                  copy.boundBoneIDs.count == original.boundBoneIDs.count,
                  copy.maskStencils.count == original.maskStencils.count else { throw Problem.invalid }
            draft.layers[i] = copy
        }
        guard group.childIDs.count == 1 else { throw Problem.invalid }
        draft.layers.append(group)
        for i in project.bones.count..<draft.bones.count { draft.bones[i].name = boneNames.next(prefix + draft.bones[i].name) }
        var rigNames = Names(project.rigSetList.map(\.name)), controlNames = Names(project.smartBoneList.map(\.name))
        for var control in controls {
            guard let driver = bones[control.boneID] else { throw Problem.invalid }
            control.id = UUID(); control.name = controlNames.next(prefix + control.name); control.boneID = driver
            for i in control.targets.indices {
                let t = control.targets[i]
                guard let dest = (t.kind == .boneRotation ? bones : layers)[t.targetID] else { throw Problem.invalid }
                control.targets[i].targetID = dest
            }
            draft.smartBones = draft.smartBoneList + [control]
        }
        for var rig in sets {
            guard let first = bones[rig.initialRootID], rig.rootIDs.allSatisfy({ bones[$0] != nil }) else { throw Problem.invalid }
            rig.id = UUID(); rig.name = rigNames.next(prefix + rig.name)
            rig.rootIDs = rig.rootIDs.compactMap { bones[$0] }; rig.initialRootID = first
            for i in rig.switches.indices {
                guard let root = bones[rig.switches[i].rootID] else { throw Problem.invalid }
                rig.switches[i].id = UUID(); rig.switches[i].rootID = root
            }
            draft.rigSets = draft.rigSetList + [rig]
        }
        var actionNames = Names(project.actionList.map(\.name) + project.actionInstanceList.map(\.name))
        for (clips,placements) in libraries {
            var clipMap = [UUID:UUID]()
            for var c in clips {
                let id = UUID()
                guard clipMap.updateValue(id,forKey:c.id) == nil else { throw Problem.invalid }
                c.id = id; c.name = actionNames.next(prefix + c.name)
                c.layers = try Dictionary(uniqueKeysWithValues:c.layers.map { pair -> (UUID,LayerAnimation) in
                    guard let dest = layers[pair.key] else { throw Problem.invalid }; return (dest,pair.value)
                })
                c.bones = try Dictionary(uniqueKeysWithValues:c.bones.map { pair -> (UUID,BoneAnimation) in
                    guard let dest = bones[pair.key] else { throw Problem.invalid }; return (dest,pair.value)
                })
                draft.actions = draft.actionList + [c]
            }
            for var item in placements {
                guard let dest = clipMap[item.clipID] else { throw Problem.invalid }
                item.id = UUID(); item.clipID = dest; item.name = actionNames.next(prefix + item.name)
                draft.actionInstances = draft.actionInstanceList + [item]
            }
        }
        try ProjectFile.validate(draft)
        try StudioMotionAsset.verifyCopies(contents.layers,map:layers,in:draft)
        if !registeredPainterOrder.isEmpty {
            let expected=registeredPainterOrder.compactMap{layers[$0]},members=Set(expected)
            guard expected.count==registeredPainterOrder.count,draft.sortedLayers.filter({members.contains($0.id)}).map(\.id)==expected else {throw StudioMotionAsset.Fault.loss}
        }
        project = draft
        return group.id
    }

    /// A real scene transform, applied after the original local animation and
    /// bone deformation. This reflects raster pixels, gradients, masks and
    /// Bézier handles together without rewriting any of their keyframes.
    @discardableResult
    static func mirror(_ id:UUID,in p:inout Project) throws -> UUID {
        guard let i = p.layerIndex(id), p.layers[i].parentID == nil, p.layers.count < 16384 else { throw Problem.root }
        let scope = try LinkedScenes.sourceScope(p,root:id)
        for l in p.layers where !scope.layerIDs.contains(l.id) {
            guard !l.maskStencils.contains(where:{ scope.layerIDs.contains($0.source) }),
                  l.pathFollow.map({ !scope.layerIDs.contains($0.guide) }) ?? true,
                  l.jointPatch.map({ !scope.layerIDs.contains($0.source) }) ?? true else { throw Problem.outside }
        }
        var draft = p
        let item = p.layers[i], center = Vec2(p.canvasWidth/2,p.canvasHeight/2)
        var names = Names(p.layers.map(\.name))
        var group = Layer(name:names.next(item.name + "·水平镜像"),kind:.group,order:item.order,childIDs:[id],
                          pivot:center,bounds:Rect(center:center,size:center*2),tags:[LinkedScene.stackTag,"animuse:branch-transform"])
        group.anim.scaleX.setKey(time:0,value:-1)
        draft.layers[i].parentID = group.id
        draft.layers.append(group)
        try ProjectFile.validate(draft)
        p = draft
        return group.id
    }
}

// Bounded, locally registered key art. It is not a rig receipt, planner input or image plate.
struct StudioMotionAsset:Codable {
    enum Role:String,Codable {case actor,background}
    enum Fault:String,LocalizedError {
        case source="需要本任务已经发布的纯矢量原画；不使用手工画布、图片或音轨。"
        case loss="复制会丢失原画的层级、绘制顺序、笔迹或蒙版连接，未应用。"
        case conflict="部件身份、原色或笔迹结构不一致，不能安全回填；当前动画未更改。"
        var errorDescription:String? {rawValue}
    }
    struct Header:Codable,Equatable,Identifiable {let id:UUID,origin:UUID,role:Role,title:String,document:String,task:UUID}
    let header:Header,project:Project,root:UUID
    static let slot="art-slot:",edition="art-edition:",owner="art-family:"
    static let tag="animuse:registered-art"
    static func tagID(_ layer:Layer,_ prefix:String)->UUID? {
        let tags=layer.tags.filter{$0.hasPrefix(prefix)}
        guard tags.count==1 else{return nil};return UUID(uuidString:String(tags[0].dropFirst(prefix.count)))
    }
    static func build(_ src:Project,header:Header,semantic:[UUID:String])throws->Self {
        guard !src.layers.isEmpty,src.layers.count<=1024,src.assets.isEmpty,src.bones.isEmpty,
              src.transparentBackground,src.audio==nil,src.audioArrangement==nil,src.linkedSceneList.isEmpty,
              src.layers.allSatisfy({($0.kind == .vector || $0.kind == .group) && !$0.tags.contains(tag)}),
              semantic.keys.allSatisfy({src.layer($0) != nil}),!semantic.isEmpty else {throw Fault.source}
        try ProjectFile.validate(src)
        let rest=src.sortedLayers.filter{$0.kind == .vector}.map(\.id)
        var p=src
        let bb=Rect(minX:0,minY:0,maxX:p.canvasWidth,maxY:p.canvasHeight)
        var wrap=Layer(name:"原画分层",kind:.group,order:p.maxOrder+1,pivot:bb.center,bounds:bb,
                       tags:[LinkedScene.stackTag,"animuse:branch-transform",tag])
        for i in p.layers.indices {
            let id=p.layers[i].id
            p.layers[i].tags += [slot+id.uuidString,edition+header.id.uuidString,owner+header.origin.uuidString]
            if let key=semantic[id] {p.layers[i].tags.append("art-semantic:"+key)}
            if p.layers[i].parentID==nil {wrap.childIDs.append(id);p.layers[i].parentID=wrap.id}
        }
        p.layers.append(wrap)
        guard rest==p.sortedLayers.filter({$0.kind == .vector}).map(\.id) else {throw Fault.loss}
        try ProjectFile.validate(p)
        return .init(header:header,project:p,root:wrap.id)
    }
    /// Also called on the director's SECOND transfer. Check actual remapped mask references,
    /// art and surface following; matching layer counts alone cannot prove a lossless copy.
    static func verifyCopies(_ old:[Layer],map:[UUID:UUID],in result:Project)throws {
        for l in old where tagID(l,slot) != nil {
            guard let id=map[l.id],let new=result.layer(id),new.art==l.art,new.visible==l.visible,
                  new.followsMaterialSurface==l.followsMaterialSurface,new.kind==l.kind,
                  tagID(new,slot)==tagID(l,slot),tagID(new,edition)==tagID(l,edition),tagID(new,owner)==tagID(l,owner),
                  l.childIDs.count==new.childIDs.count,l.childIDs.compactMap({map[$0]})==new.childIDs,
                  l.parentID.flatMap({map[$0]}).map({$0==new.parentID}) != false else {throw Fault.loss}
            let mapped=try l.maskStencils.map{item -> MaskStencil in
                guard let target=map[item.source] else {throw Fault.loss};var n=item;n.source=target;return n
            }
            guard mapped==new.maskStencils else {throw Fault.loss}
        }
    }
    func paste(into host:inout Project,name:String,background:Bool=false)throws->UUID {
        guard project.layer(root)?.tags.contains(Self.tag)==true else {throw Fault.source}
        var candidate=host
        let id=try LayerTransfer(root,from:project).paste(into:&candidate,as:name)
        guard let pos=candidate.layerIndex(id) else {throw Fault.loss}
        let instance=Set(candidate.descendants(ofLayer:id))
        let expected=project.sortedLayers.filter{$0.kind == .vector}.map(\.id)
        let copied=candidate.sortedLayers.filter{instance.contains($0.id) && $0.kind == .vector}.compactMap{Self.tagID($0,Self.slot)}
        guard expected==copied else {throw Fault.loss}
        if background {
            let scale=max(host.canvasWidth/project.canvasWidth,host.canvasHeight/project.canvasHeight)
            guard scale.isFinite,scale>0,scale<=64 else {throw Fault.loss}
            candidate.layers[pos].anim.scaleX.setKey(time:0,value:scale)
            candidate.layers[pos].anim.scaleY.setKey(time:0,value:scale)
        }
        try ProjectFile.validate(candidate);host=candidate;return id
    }
    /// A deliberate, one-leaf paint-only merge. No API guesses at correspondence for a new
    /// SVG import, changed topology or a replaced rig. Never replace the animation's layer.
    func retint(from prior:Self,leaf:UUID,in host:inout Project)throws {
        guard header.id != prior.header.id,header.origin==prior.header.origin,header.role==prior.header.role,
              let i=host.layerIndex(leaf),let slot=Self.tagID(host.layers[i],Self.slot),
              Self.tagID(host.layers[i],Self.edition)==prior.header.id,Self.tagID(host.layers[i],Self.owner)==header.origin,
              !host.paintReadOnlyLayers.contains(leaf),
              let left=prior.project.layer(slot),let right=project.layer(slot),left.kind == .vector,right.kind == .vector,
              left.maskStencils==right.maskStencils,left.followsMaterialSurface==right.followsMaterialSurface,
              left.order==right.order,left.pivot==right.pivot,left.visible==right.visible,left.bounds==right.bounds,
              (left.parentID==prior.root ? nil:left.parentID)==(right.parentID==root ? nil:right.parentID),
              left.maskStencils.count==host.layers[i].maskStencils.count,
              let old=left.art,let new=right.art,var dst=host.layers[i].art,
              (1...256).contains(old.shapes.count),old.shapes.count==new.shapes.count,old.shapes.count==dst.shapes.count else {throw Fault.conflict}
        func instance(_ l:Layer)->UUID? {
            var next=l.parentID,seen=Set<UUID>()
            while let id=next,seen.insert(id).inserted,let p=host.layer(id) {
                if p.tags.contains(Self.tag) {return id};next=p.parentID
            };return nil
        }
        guard let branch=instance(host.layers[i]) else {throw Fault.conflict}
        for (source,applied) in zip(left.maskStencils,host.layers[i].maskStencils) {
            guard let mask=host.layer(applied.source),instance(mask)==branch,Self.tagID(mask,Self.slot)==source.source,
                  Self.tagID(mask,Self.owner)==header.origin,let a=prior.project.layer(source.source),let b=project.layer(source.source),
                  a.art==b.art,mask.art==a.art else {throw Fault.conflict}
            var remapped=source;remapped.source=applied.source
            guard remapped==applied else {throw Fault.conflict}
        }
        var changed=false
        for j in old.shapes.indices {
            let a=old.shapes[j],b=new.shapes[j]
            var check=dst.shapes[j];check.pointRig=a.pointRig;check.pointJunctions=a.pointJunctions;check.hiddenAnchors=a.hiddenAnchors
            guard check==a else {throw Fault.conflict}
            guard a != b else {continue}
            guard !old.shapes.indices.contains(where:{$0 != j && old.shapes[$0].commands==a.commands}),
                  a.gradient==nil,a.paintStyle==nil,a.styleLinks==nil,a.pointColors==nil,a.ink==nil,a.motionShade==nil,
                  (a.strokeHex==nil)==(b.strokeHex==nil),HexColor.parse(a.fillHex).a==HexColor.parse(b.fillHex).a,
                  a.strokeHex.map({HexColor.parse($0).a})==b.strokeHex.map({HexColor.parse($0).a}) else {throw Fault.conflict}
            var candidate=a;candidate.fillHex=b.fillHex;candidate.strokeHex=b.strokeHex
            guard candidate==b else {throw Fault.conflict}
            dst.shapes[j].fillHex=b.fillHex;dst.shapes[j].strokeHex=b.strokeHex;changed=true
        }
        guard changed else {throw Fault.conflict}
        var next=host;next.layers[i].art=dst
        next.layers[i].tags.removeAll{$0.hasPrefix(Self.edition)}
        next.layers[i].tags.append(Self.edition+header.id.uuidString)
        try ProjectFile.validate(next);host=next
    }
}
