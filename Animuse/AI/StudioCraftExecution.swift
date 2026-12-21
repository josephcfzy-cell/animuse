import Foundation

extension StudioCraft {
    /// A dense wire format is shared with Foundation Models. Decode only the
    /// fields owned by this contract, then compare with the original. This
    /// rejects unrelated transforms, secondary targets, script/file payloads,
    /// partial numbers and silent coercions before touching an editor.
    /// The wire accepts typed channel sets or a bounded list of key:value
    /// fields. No external path, arbitrary payload, implicit numeric default,
    /// source brush key or procedural expression is allowed in either form.
    static func styleChannels(_ text: String) -> Set<StyleChannel>? {
        let tokens = text.split(separator:",",omittingEmptySubsequences:false)
        let values = Set(tokens.compactMap { StyleChannel(rawValue:String($0)) })
        guard !values.isEmpty, values.count == tokens.count else { return nil }
        return values
    }
    static func styleValues(_ text: String) -> StyleValues? {
        func number(_ token: Substring) -> Double? {
            guard (1...20).contains(token.utf8.count), token.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }),
                  let value = Double(token), value.isFinite else { return nil }
            return value
        }
        var result = StyleValues(), seen = Set<StyleChannel>()
        for pair in text.split(separator:" ",omittingEmptySubsequences:false) {
            let sides = pair.split(separator:":",omittingEmptySubsequences:false)
            guard sides.count == 2, let key = StyleChannel(rawValue:String(sides[0])), seen.insert(key).inserted else { return nil }
            let value = sides[1]
            switch key {
            case .fill: result.fill = String(value)
            case .stroke: result.stroke = String(value)
            case .width:
                guard let width = number(value) else { return nil }
                result.width = width
            case .brush:
                let b = value.split(separator:",",omittingEmptySubsequences:false)
                guard b.count == 5, let jitter = number(b[0]), let w = number(b[1]), let c = number(b[2]),
                      let seed = Int(b[3]), String(seed) == b[3], let fps = number(b[4]) else { return nil }
                var brush = StyleBrush()
                brush.jitter = jitter; brush.widthNoise = w; brush.colorNoise = c
                brush.seed = seed; brush.fps = fps
                result.brush = brush
            }
        }
        guard (try? result.validate()) != nil else { return nil }
        return result
    }

    /// Missing text is the legacy layer-wide command. A malformed address
    /// must never broaden a request to the entire drawing.
    static func paintScope(_ text: String) -> SmartPaintScope? {
        guard text.utf8.count <= 20 else { return nil }
        let pieces = text.split(separator:"/",omittingEmptySubsequences:false)
        func index(_ token: Substring, _ prefix: String) -> Int? {
            guard token.hasPrefix(prefix), let i = Int(token.dropFirst(prefix.count)),
                  i >= 0, prefix + String(i) == token else { return nil }
            return i
        }
        guard (1...2).contains(pieces.count), let shape = index(pieces[0],"shape:") else { return nil }
        if pieces.count == 1 { return SmartPaintScope(shape:shape) }
        guard let stop = index(pieces[1],"stop:") else { return nil }
        return SmartPaintScope(shape:shape,stop:stop)
    }

    private struct Arguments {
        var points = [Int]()
        var deltas = [Vec2]()
        var gradient: Gradient?
        var mode: SubjectCameraCue.Mode?
        var names = [String]()
        var property: SmartProperty?
        var scope: SmartPaintScope?
        var easing: Easing = .easeInOut

        private static func number(_ s: Substring) -> Double? {
            guard !s.isEmpty, s.utf8.count <= 24, s.utf8.allSatisfy({ (48...57).contains($0) || [43,45,46].contains($0) }),
                  let n = Double(s), n.isFinite else { return nil }
            return n
        }

        private mutating func corrections(_ text: String) -> Bool {
            let words = text.split(separator:" ")
            guard (1...512).contains(words.count) else { return false }
            var used = Set<Int>()
            for word in words {
                let v = word.split(omittingEmptySubsequences:false) { $0 == "," || $0 == "，" }
                guard v.count == 3, let index = Int(v[0]), (0..<4096).contains(index),
                      used.insert(index).inserted, let x = Self.number(v[1]), let y = Self.number(v[2]),
                      abs(x) <= 16_384, abs(y) <= 16_384 else { return false }
                points.append(index); deltas.append(Vec2(x,y))
            }
            return true
        }

        private static func ramp(_ a: ActionSpec) -> Gradient? {
            let words = a.text.split(separator:" ")
            guard (2...32).contains(words.count), a.shape == "linear" || a.shape == "radial",
                  a.shape == "radial" || a.size == 0 else { return nil }
            var values = [GradientStop]()
            for word in words {
                let parts = word.split(omittingEmptySubsequences:false) { $0 == ":" || $0 == "：" }
                guard parts.count == 2, let offset = number(parts[0]),
                      StudioSuite.color(String(parts[1]),alpha:true) else { return nil }
                values.append(GradientStop(offset:offset,hex:String(parts[1])))
            }
            let radial = a.shape == "radial"
            let g = Gradient(stops:values,start:Vec2(a.x,a.y),end:Vec2(a.moveX,a.moveY),radial:radial,radius:radial ? a.size : nil)
            guard (try? PaintStyle.check(g)) != nil else { return nil }
            return g
        }

        private static func scalar(_ a: ActionSpec) -> Bool {
            switch a.shape {
            case "x","y","z","dx","dy","dz": return abs(a.value) <= 20
            case "sx","sy","sz": return a.from >= 0 && (0.01...10).contains(a.value)
            case "yaw","pitch","roll": return abs(a.value) <= 360
            case "spin": return abs(a.value) <= 1440
            case "uvx", "uvy": return a.from >= 0 && abs(a.value) <= 64
            case "uscale", "vscale": return a.from >= 0 && (0.01...32).contains(a.value)
            case "uvturn": return a.from >= 0 && abs(a.value) <= 360
            case "opacity": return a.from >= 0 && (0...1).contains(a.value)
            case "tile","blend": return a.from >= 0 && (a.value == 0 || a.value == 1)
            case "near": return a.from == -1 && (0.01...10).contains(a.value)
            case "far": return a.from == -1 && (0.02...100).contains(a.value)
            case "focal": return a.from == -1 && (0.1...5).contains(a.value)
            default: return false // In particular, "remove" is not a scalar channel.
            }
        }

        init?(_ op: StudioCraft, _ a: ActionSpec) {
            guard a.preset == op.rawValue, StudioSuite.validName(a.target),
                  a.switchTo.utf8.count <= 4096, a.text.utf8.count <= 32768 else { return nil }
            var c = ActionSpec()
            c.preset = op.rawValue; c.target = a.target
            let validTime = 0.0...86400.0
            if [.shape,.capture,.channel,.driver].contains(op) {
                guard let e = Easing(rawValue:a.ease), [.linear,.easeIn,.easeOut,.easeInOut].contains(e) else { return nil }
                easing = e; c.ease = a.ease
            }
            switch op {
            case .lens:
                guard a.target == "camera", (18...200).contains(a.from), (1.2...22).contains(a.to), (16...70).contains(a.value) else { return nil }
                c.from = a.from; c.to = a.to; c.value = a.value
                if a.shape == "pupil" {
                    guard let blades = Int(exactly:a.x), CineIris(blades:blades,angle:a.rotate,squeeze:a.y).valid
                    else { return nil }
                    c.shape = a.shape; c.x = a.x; c.rotate = a.rotate; c.y = a.y
                } else if !a.shape.isEmpty { return nil }
            case .legacy:
                guard a.target == "camera" else { return nil }
            case .subject,.removeSubject:
                guard a.target == "camera", validTime.contains(a.from), validTime.contains(a.to), a.from < a.to else { return nil }
                c.from = a.from; c.to = a.to
                if op == .subject {
                    names = StudioSuite.names(a.switchTo)
                    guard let m = SubjectCameraCue.Mode(rawValue:a.shape), (1...8).contains(names.count),
                          names.allSatisfy(StudioSuite.validName), Set(names.map(TargetResolver.normalize)).count == names.count,
                          (0.02...0.4).contains(a.size), (0...0.5).contains(a.x), (0...0.5).contains(a.y),
                          (0...0.8).contains(a.value), a.hint.isEmpty || SubjectCameraCue.Motion(rawValue:a.hint) != nil else { return nil }
                    c.hint = a.hint
                    mode = m; c.shape = a.shape; c.switchTo = a.switchTo
                    c.size = a.size; c.x = a.x; c.y = a.y; c.value = a.value
                }
            case .ripple:
                guard a.target == "timeline", StudioSuite.integer(a.from,0...20_736_000),
                      StudioSuite.integer(a.value,-144000...144000), a.value != 0 else { return nil }
                c.from = a.from; c.value = a.value
            case .addMesh:
                guard StudioSuite.validName(a.switchTo) else { return nil }
                c.switchTo = a.switchTo
            case .changeMesh:
                guard StudioSuite.integer(a.from,-1...15), Self.scalar(a) else { return nil }
                c.from = a.from; c.shape = a.shape; c.value = a.value
            case .removeMesh,.tintMesh,.map,.unmap:
                guard StudioSuite.integer(a.from,(op == .removeMesh ? 1 : 0)...15) else { return nil }
                c.from = a.from
                if op == .tintMesh {
                    guard StudioSuite.color(a.color) else { return nil }
                    c.color = a.color
                } else if op == .map {
                    guard StudioSuite.validName(a.switchTo) else { return nil }
                    c.switchTo = a.switchTo
                }
            case .vertex,.removeVertex:
                guard StudioSuite.integer(a.from,0...15), StudioSuite.integer(a.to,0...8191), StudioSuite.integer(a.value,0...47) else { return nil }
                c.from = a.from; c.to = a.to; c.value = a.value
                if op == .vertex {
                    guard abs(a.x) <= 20, abs(a.y) <= 20, abs(a.moveX) <= 20 else { return nil }
                    c.x = a.x; c.y = a.y; c.moveX = a.moveX
                }
            case .record:
                guard ["new","existing"].contains(a.shape), StudioSuite.validName(a.switchTo),
                      (0.01...180).contains(abs(a.rotate)), a.shape != "new" || Bone.validControlLabel(a.switchTo) else { return nil }
                c.shape = a.shape; c.switchTo = a.switchTo; c.rotate = a.rotate
            case .driver:
                guard validTime.contains(a.from) else { return nil }
                if a.text == "turn:key" {
                    guard abs(a.rotate) > 180, abs(a.rotate) <= 3600 else { return nil }
                    c.text = a.text
                } else if !(abs(a.rotate) <= 180) { return nil }
                c.from = a.from; c.rotate = a.rotate
            case .shape,.capture,.removeShape,.channel,.removeChannel:
                guard StudioSuite.validName(a.switchTo), (0.01...180).contains(abs(a.rotate)) else { return nil }
                c.switchTo = a.switchTo; c.rotate = a.rotate
                if op == .shape || op == .capture {
                    guard (0...2).contains(a.value) else { return nil }
                    c.value = a.value; c.text = a.text
                    if op == .capture {
                        guard StudioSuite.validName(a.text), validTime.contains(a.from) else { return nil }
                        c.from = a.from
                    } else if !corrections(a.text) { return nil }
                } else if op == .channel || op == .removeChannel {
                    guard let key = SmartProperty(rawValue:a.shape), !key.isCamera || a.target == "camera" else { return nil }
                    c.shape = a.shape; property = key
                    if StudioCraft.turnMode(a) != nil {
                        guard key.supportsFullTurn, a.rotate == 180, a.value == 0, easing == .linear else { return nil }
                        c.text = a.text
                    } else if !a.text.isEmpty {
                        guard let address = StudioCraft.paintScope(a.text), address.valid(for:key) else { return nil }
                        scope = address
                        c.text = a.text
                    }
                    if op == .channel {
                        guard key != .layerVisibility || easing == .linear else { return nil }
                        guard key == .layerSwitch ? StudioSuite.integer(a.value,-65535...65535) : key.accepts(a.value,layer:nil) else { return nil }
                        c.value = a.value
                    }
                }
            case .styleNew,.styleUpdate,.styleRename,.styleDelete:
                guard SharedStyle.validName(a.target) else { return nil }
                if op == .styleNew || op == .styleUpdate {
                    guard a.text.utf8.count <= 256, StudioCraft.styleValues(a.text) != nil else { return nil }
                    c.text = a.text
                } else if op == .styleRename {
                    guard SharedStyle.validName(a.switchTo) else { return nil }
                    c.switchTo = a.switchTo
                }
            case .styleCapture,.styleLink,.styleDetach:
                guard StudioSuite.integer(a.from,0...16383), a.text.utf8.count <= 30,
                      StudioCraft.styleChannels(a.text) != nil else { return nil }
                c.from = a.from; c.text = a.text
                if op != .styleDetach {
                    guard SharedStyle.validName(a.switchTo) else { return nil }
                    c.switchTo = a.switchTo
                }
                if op == .styleCapture {
                    guard ["single","matches"].contains(a.shape) else { return nil }
                    c.shape = a.shape
                }
            case .paintEdge:
                guard let mode = PaintEdgeEdit.Mode(rawValue:a.shape),
                      StudioSuite.integer(a.from,0...16383), StudioSuite.integer(a.to,0...31),
                      (0...1).contains(a.value), validTime.contains(a.x), mode == .key || a.x == 0,
                      StudioSuite.validName(a.switchTo), (try? PaintStyle.checkedName(a.switchTo)) == a.switchTo
                else { return nil }
                c.from = a.from; c.to = a.to; c.value = a.value; c.x = a.x
                c.shape = a.shape; c.switchTo = a.switchTo
            case .paint,.key,.link,.detach,.removeKey,.clearPaint:
                guard StudioSuite.integer(a.from,0...16383) else { return nil }
                c.from = a.from
                if op == .link || op == .paint || op == .key {
                    guard StudioSuite.validName(a.switchTo), (try? PaintStyle.checkedName(a.switchTo)) == a.switchTo else { return nil }
                    c.switchTo = a.switchTo
                }
                if op == .paint || op == .key {
                    guard let ramp = Self.ramp(a) else { return nil }
                    gradient = ramp; c.shape = a.shape; c.text = a.text
                    c.x = a.x; c.y = a.y; c.moveX = a.moveX; c.moveY = a.moveY; c.size = a.size
                }
                if op == .key || op == .removeKey {
                    guard validTime.contains(a.to) else { return nil }
                    c.to = a.to
                }
            }
            guard c == a else { return nil }
        }
    }

    func valid(_ a: ActionSpec) -> Bool { Arguments(self,a) != nil }

    func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end:Double, status:String) {
        guard let args = Arguments(self,a), t.isFinite, t >= 0, t <= p.duration else { return (t,"bad studio arguments") }
        let bad = "bad " + rawValue
        guard prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        let layer = StudioActions.exactLayer(a.target,in:p)
        var result = "ok"
        do {
            switch self {
            case .lens:
                if a.shape == "pupil" {
                    try PhotographicDepthEdit.setLens(focal:a.from,aperture:a.to,sensor:a.value,
                        iris:CineIris(blades:Int(a.x),angle:a.rotate,squeeze:a.y),in:&draft)
                    result = "有限光圈参数已保存；没有渲染"
                } else {
                    try PhotographicDepthEdit.apply(.lens(focalMM:a.from,fNumber:a.to,sensorMM:a.value),in:&draft)
                }
            case .legacy:
                try PhotographicDepthEdit.apply(.legacy,in:&draft)
            case .subject:
                let ids = args.names.compactMap { StudioActions.exactLayer($0,in:p)?.id }
                guard let mode = args.mode, ids.count == args.names.count, Set(ids).count == ids.count else { return (t,"no unique layer") }
                let id = try SubjectCameraEdit.apply(.set(id:nil,targets:ids,start:a.from,end:a.to,mode:mode,
                                                          margin:a.size,lookAhead:a.x,smooth:a.y,blend:a.value,motion:SubjectCameraCue.Motion(rawValue:a.hint)),in:&draft)
                guard let saved = draft.camera.subjectCues?.first(where: { $0.id == id }) else { return (t,bad) }
                let label = p.camera.subjectCues?.contains { $0.id == id } == true ? "更新" : "新增"
                let optics = p.isPerspectiveCamera ? "透视" : (p.camera.multiplane?.enabled == true ? "多平面" : "平面")
                result = "\(label) \(saved.start)–\(saved.end)s · \(optics) · \(saved.motion?.title ?? "平稳")"
            case .removeSubject:
                let fps = max(1,p.frameRate)
                let start = (a.from * fps).rounded()/fps, end = (a.to * fps).rounded()/fps
                guard a.to <= p.duration + 1e-9, let cue = p.camera.subjectCues?.first(where: {
                    abs($0.start - start) < 1e-9 && abs($0.end - end) < 1e-9
                }) else { return (t,bad) }
                try SubjectCameraEdit.apply(.remove(id:cue.id),in:&draft)
                result = "\(cue.start)–\(cue.end)s"
            case .ripple:
                let report = try TimelineRipple.apply(atFrame:Int(a.from),frames:Int(a.value),in:&draft)
                result = report.summary
            case .addMesh,.changeMesh,.tintMesh,.removeMesh,.map,.unmap,.vertex,.removeVertex:
                guard let layer, let mesh = layer.meshStage else { return (t,bad) }
                let id = layer.id, i = Int(a.from)
                switch self {
                case .addMesh,.map:
                    guard let source = StudioActions.exactLayer(a.switchTo,in:p), !p.linkedSceneList.contains(where: { $0.layers.values.contains(source.id) }) else { return (t,"no unique layer") }
                    if self == .addMesh { try MeshStage.addObject(id:id,source:source.id,in:&draft) }
                    else { try MeshStage.mapQuad(id:id,object:i,source:source.id,in:&draft) }
                case .unmap:
                    guard try mesh.hasSurface(i) else { return (t,bad) }
                    try MeshStage.mapQuad(id:id,object:i,source:nil,in:&draft)
                case .removeMesh:
                    try MeshStage.editScene(id:id,object:i,channel:"remove",value:1,in:&draft)
                case .changeMesh:
                    guard try mesh.sceneValue(object:i,channel:a.shape) != a.value else { return (t,"bad unchanged edit") }
                    try MeshStage.editScene(id:id,object:i,channel:a.shape,value:a.value,in:&draft)
                case .tintMesh:
                    guard try mesh.objectColor(i).caseInsensitiveCompare(a.color) != .orderedSame else { return (t,"bad unchanged edit") }
                    try MeshStage.tintObject(id:id,object:i,color:a.color,in:&draft)
                case .vertex,.removeVertex:
                    let offset: MeshStage.Point? = self == .vertex ? .init(a.x,a.y,a.moveX) : nil
                    try MeshStage.keyVertex(id:id,object:i,vertex:Int(a.to),frame:Int(a.value),offset:offset,in:&draft)
                default: return (t,bad)
                }
                guard let updated = draft.layer(id)?.meshStage, updated != mesh else { return (t,"bad unchanged edit") }
                result = String(updated.objectCount)
            case .record:
                let sources = p.actionList.filter { $0.name.caseInsensitiveCompare(a.target) == .orderedSame }
                guard sources.count == 1, let source = sources.first else { return (t,bad) }
                let destination: SmartActionTake.Driver
                if a.shape == "new" { destination = .create(a.switchTo) }
                else {
                    guard let bone = StudioActions.exactBone(a.switchTo,in:p) else { return (t,"no unique driver") }
                    destination = .existing(bone.id)
                }
                do {
                    let recording = try draft.recordSmartAction(source.id, on:destination, angle:a.rotate)
                    result = recording.summary
                } catch { return (t,bad + ": " + error.localizedDescription) }
            case .driver:
                guard let bone = StudioActions.exactBone(a.target,in:p) else { return (t,"no unique bone") }
                if a.text == "turn:key" && !draft.hasSmartFullTurn(bone.id) { return (t,bad + ": 请先为该驱动骨开启整圈通道。") }
                try draft.keySmartDriver(driver:bone.id,angle:a.rotate,time:a.from,easing:args.easing)
            case .shape,.capture,.removeShape,.channel,.removeChannel:
                guard let driver = StudioActions.exactBone(a.switchTo,in:p) else { return (t,"no unique driver") }
                if let property = args.property {
                    let id: UUID?
                    if property.isCamera { id = nil }
                    else if property.isBone {
                        guard let bone = StudioActions.exactBone(a.target,in:p) else { return (t,"no unique bone") }
                        id = bone.id
                    } else {
                        guard let layer else { return (t,"no unique layer") }
                        id = layer.id
                    }
                    if let enabled = Self.turnMode(a), let id {
                        try draft.setSmartFullTurn(target:id,driver:driver.id,property:property,enabled:enabled)
                    } else if self == .removeChannel {
                        try draft.removeSmartChannel(target:id,driver:driver.id,property:property,angle:a.rotate,scope:args.scope)
                    } else {
                        if let reason = property.optic?.issue(p.camera.multiplane) {
                            return (t,bad + ": " + reason.localizedDescription)
                        }
                        try draft.setSmartChannel(target:id,driver:driver.id,property:property,angle:a.rotate,delta:a.value,easing:args.easing,scope:args.scope)
                        if property.optic != nil && p.layers.contains(where:{ $0.meshStage?.projectRadius != nil }) {
                            result = "工程镜头网格需重采样"
                        }
                    }
                } else {
                    guard let id = layer?.id else { return (t,"no unique layer") }
                    if self == .capture {
                        guard let src = StudioActions.exactLayer(a.text,in:p),
                              !p.linkedSceneList.contains(where: { $0.layers.values.contains(src.id) }) else { return (t,"no unique layer") }
                        try draft.setSmartShape(layerID:id,driver:driver.id,angle:a.rotate,source:src.id,time:a.from,strength:a.value,easing:args.easing)
                    } else if self == .shape {
                        try draft.setSmartShape(layerID:id,driver:driver.id,angle:a.rotate,indices:args.points,deltas:args.deltas,strength:a.value,easing:args.easing)
                    } else {
                        try draft.removeSmartShape(layerID:id,driver:driver.id,angle:a.rotate)
                    }
                }
            case .styleNew,.styleUpdate,.styleRename,.styleDelete,.styleCapture,.styleLink,.styleDetach:
                let change: StyleBook.Edit
                if self == .styleNew, let v = Self.styleValues(a.text) {
                    change = .new(a.target,v)
                } else if [.styleCapture,.styleLink,.styleDetach].contains(self) {
                    guard let layer, let channels = Self.styleChannels(a.text) else { return (t,bad) }
                    let n = Int(a.from)
                    if self == .styleCapture { change = .capture(layer.id,n,a.switchTo,channels,matching:a.shape == "matches") }
                    else if self == .styleDetach { change = .detach(layer.id,n,channels) }
                    else {
                        guard let style = p.sharedStyles.first(where:{ $0.name == a.switchTo }) else { return (t,bad) }
                        change = .link(layer.id,n,style.id,channels)
                    }
                } else {
                    guard let style = p.sharedStyles.first(where:{ $0.name == a.target }) else { return (t,bad) }
                    if self == .styleRename { change = .rename(style.id,a.switchTo) }
                    else if self == .styleDelete { change = .delete(style.id) }
                    else if self == .styleUpdate, let v = Self.styleValues(a.text) { change = .update(style.id,v) }
                    else { return (t,bad) }
                }
                result = try StyleBook.apply(change,in:&draft).summary
            case .paintEdge:
                let index = Int(a.from)
                guard let layer, let art = layer.art, art.shapes.indices.contains(index),
                      let style = art.shapes[index].paintStyle, style.name == a.switchTo,
                      let mode = PaintEdgeEdit.Mode(rawValue:a.shape), a.x <= p.duration else { return (t,bad) }
                let ramp = try PaintEdgeEdit.proposal(mode,style:style,index:Int(a.to),value:a.value,time:a.x)
                try draft.setPaintStyle(layerID:layer.id,shape:index,name:style.name,gradient:ramp,
                                        time:mode == .key ? a.x : nil)
                result = String(draft.paintUseCount(style.name))
            case .paint,.key,.link,.detach,.removeKey,.clearPaint:
                guard let id = layer?.id, let art = layer?.art, art.shapes.indices.contains(Int(a.from)) else { return (t,bad) }
                let i = Int(a.from), original = art.shapes[Int(a.from)].paintStyle
                if let g = args.gradient {
                    guard self != .key || original?.name == a.switchTo else { return (t,bad) }
                    try draft.setPaintStyle(layerID:id,shape:i,name:a.switchTo,gradient:g,time:self == .key ? a.to : nil)
                } else if self == .link { try draft.linkPaintStyle(layerID:id,shape:i,name:a.switchTo) }
                else if self == .detach { try draft.detachPaintStyle(layerID:id,shape:i) }
                else if self == .clearPaint { try draft.clearPaintStyle(layerID:id,shape:i) }
                else {
                    guard a.to <= p.duration else { return (t,bad) }
                    try draft.removePaintKey(layerID:id,shape:i,time:a.to)
                }
                let name = self == .removeKey ? original?.name ?? "" : a.switchTo
                result = String(max(1,draft.paintUseCount(name)))
            }
        } catch SmartDialError.fullTurn {
            return (t,bad + ": " + SmartDialError.fullTurn.localizedDescription)
        } catch SmartDialError.paintAddress {
            return (t,bad + ": " + SmartDialError.paintAddress.localizedDescription)
        } catch {
            if [.lens,.legacy].contains(self), error is CompositeMaskGraph.Problem {
                return (t,bad + ": " + error.localizedDescription)
            }
            return (t,bad)
        }
        guard draft != p else { return (t,"bad unchanged edit") }
        p = draft
        // Never let the old playhead re-extend a shortened timeline.
        return (min(t,p.duration),result)
    }
}
