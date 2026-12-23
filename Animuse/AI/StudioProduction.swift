import Foundation

/// These editor operations work on the project value, never on a URL, a live
/// editor object or a model-generated track. All enter the normal StudioReview.
enum StudioProduction {
    static let edits = StudioProfessional.edits + ["x_sheet", "copy_sheet", "expose_drawing", "liquid_shape", "liquid_polygon", "liquid_path", "track_motion", "liquid_move", "channel_mute", "key_label"]
    static let instructions = """
    \(StudioProfessional.instructions)
    \(StudioDesk.instructions)
    \(StudioFileDesk.instructions)
    \(StudioRenderPlan.instructions)
    \(StudioMedia.instructions)
    Native production edits: always preview; start=0 except timed liquid_move keys, clearFirst=false, repeatCount=1. Use existing exact targets. Never mix with app effects.
    - x_sheet: target up to 32 comma-separated drawing track names. shape hold|blank|duplicate|insert|delete|reverse|twos|threes. from=absolute FIRST FRAME (0-based), to=COUNT (not end or seconds), both required. Does not stretch audio.
    - copy_sheet: target tracks, from and to as in x_sheet, switchTo=destination start frame as a string. Copies exposure timing; drawings remain linked.
    - expose_drawing: target ONE drawing track, switchTo=its existing zero-based drawing index as a string; from and to as in x_sheet. Never guess drawing/shape indices.
    - liquid_shape: target vector layer, from=zero-based shape index (required), shape normal|add|subtract|intersect|blend|clip|clip_ink; clip_ink keeps authored pressure, stroke, and fill inside the base without drawing the cut edge. Use only for explicit 裁剪保留笔触 or 保留笔触裁剪. value optional seam radius 0..128px for add/subtract/intersect/blend only. hint hollow only on normal base.
    - liquid_polygon: append a closed operand on a target vector without point keys. shape add|subtract|intersect|blend|clip, color #RRGGBB, text="10,10 20,10 15,20" (3..128 local x,y pairs), value radius as above. Clip paints the operand inside the base.
    - liquid_path: append a compound Bezier operand to an existing vector layer without point keys. shape add|subtract|intersect|blend|clip|clip_ink. text uses explicit absolute local commands separated by spaces: M10,10 L80,10 Q90,10,90,20 C90,40,30,60,10,30 Z; multiple closed contours, reverse inner winding for holes. 2..256 commands. color #RRGGBB or #RRGGBBAA, value seam radius as above. Only clip_ink accepts color2 pen color and size 0.0001..512; for open pen paths set color=#00000000. No external resources or SVG markup. start=0. Reinspect shape indices afterward.
    - liquid_move: target vector layer, from=shape index, moveX/moveY in local pixels, scaleX=uniform scale. shape key and start=relative seconds to key the whole operand; shape source edits unkeyed source geometry at start 0. For existing blend/add/subtract/intersect only: shape radius with value (blend 1..128, others 0..128) at start, ease linear|easeIn|easeOut|easeInOut. Explicit deletion only: removeRadius at start deletes one key; clearRadius at 0 removes all radius keys. Reinspect indices after a mode change: clip and intersect move above constructive operands.
    - channel_mute: shape bone|layer|camera, target exact name (camera for camera), switchTo scalar channel rotation|x|y|scaleX|scaleY|opacity|zoom|focus, layer switchIndex (drawing switch or cel; mute holds setup child including referenced animation), or active 3D camera channels yaw|pitch|roll|orbitYaw|orbitPitch|dolly|fov, hint mute|unmute. Requires authored keys or placed switch animation.
    - key_label: same shape/target/switchTo, from=absolute seconds of an existing key, hint red|orange|green|blue|violet|cadetBlue|coral|pink|tan|turquoise|yellow|clear. Color metadata only. Never round to a nearby key.
    - track_motion: standalone, target=unbound static layer; switchTo=existing imported sequence. from,to=user's first normalized x,y (strictly inside image; origin top left). Never guess or omit anchors. One point bakes position; for a pair include second as moveX,moveY and bake rotation + uniform scale too. For 3..\(MotionTracking.markerLimit) use only 多点跟踪 / 多点贴附 / 多点稳像: text=remaining space-separated x,y pairs, e.g. 0.6,0.8 0.4,0.7. shape follow (default), pin (attach pivot) or stabilize (inverse, target=switchTo); pin/stabilize only on request. value=0 strict; only for explicit 遮挡补间最多N张 set value=N (1..8 integer exposures per gap; estimates orange). Only with explicit 剔除单点 and 4..\(MotionTracking.markerLimit) anchors set hint rejectOne (at most one unique outlier per exposure). Only with final 范围A到B帧 set side="frames:A:B" (inclusive zero-based PROJECT frames, 2..43200 ticks and 2..180 visible exposures). Require exact names, explicit shape, points at A; restore outside. Only for 半径4/12+自动 immediately before 范围 append "|r:4/12+auto" to side, one entry per anchor in order: template/search integers 4..9/10..24 analysis pixels or auto, at least one explicit pair. Only with explicit 重选第F帧 X,Y before 范围 append "|s:F:X:Y" after radii. Strict single anchor only; restart the same landmark at exposure F strictly inside, with another exposure for validation. Never substitute, enlarge or retry.
    - inspect_stage: read-only, standalone; shape \(StudioDiscovery.inspectionNames.joined(separator:"|")). For layer use target name. For bucket use target vector layer and explicit x,y local seed only. Never mix inspection with edits or imports.
    - For a requested local frame check use inspect_stage shape=picture_qc, explicit integer from/to (inclusive, zero-based, <=360 frames). target empty for numbered shot markers, "none" for no cuts, or ascending comma-separated first frames of new shots. No file or pixel payload. Requires a local tap. picture_result is local readback. QC14 hints, when explicitly shared, are measurements for review, not proof of intent or verified errors.
    - export: standalone for sequences. shape exr|png, target srgb (default) or p3, EXR also acescg|rec2020|gamma (srgb means linear Rec.709; gamma only for explicit nonlinear sRGB), PNG also untagged. text allComps ONLY for all saved layer comps, text range or rangeComps for explicit 范围0到12帧 suffix with required from and to inclusive frame endpoints, hint float32 only for EXR full float; EXR switchTo zip (default)|zips|none|piz|pxr24|b44 ONLY when explicitly requested (PXR24 lossy for FLOAT, B44 lossy for HALF); EXR side backplate ONLY for explicitly requested linear floating point backplate (not gamma): human picks a local EXR, no paths; PNG hint png16 for 16-bit sequences, hint still for a single transparent PNG at the playhead (not allComps). Human must confirm before rendering. import shape exr asks user to select one local file.
    """

    static let modes = ["保持":"hold", "空白":"blank", "复制":"duplicate", "插入":"insert", "删除":"delete",
                        "倒序":"reverse", "反转":"reverse", "拍二":"twos", "拍三":"threes"]
    static let operations = ["正常":"normal", "合并":"add", "相加":"add", "融合":"blend", "相减":"subtract",
                             "减去":"subtract", "相交":"intersect", "裁剪":"clip", "剪裁":"clip", "镂空":"normal",
                             "裁剪保留笔触":"clip_ink", "保留笔触裁剪":"clip_ink"]

    static func valid(_ a: ActionSpec) -> Bool {
        if StudioProfessional.edits.contains(a.preset) { return StudioProfessional.valid(a) }
        if a.preset == "liquid_path" {
            guard let op = LiquidOperation(rawValue:a.shape),op != .normal,
                  StudioSuite.validName(a.target), (0...128).contains(a.value),
                  a.value == 0 || [.add,.subtract,.intersect,.blend].contains(op),
                  VectorBucket.srgb(a.color,alpha:true),
                  a.color2.isEmpty ? a.size == 0 : (op == .clipInk && VectorBucket.srgb(a.color2,alpha:true) && (0.0001...512).contains(a.size)),
                  Layer.liquidPathCommands(a.text,allowOpen:op == .clipInk && !a.color2.isEmpty && HexColor.parse(a.color).a == 0) != nil else { return false }
            var only = ActionSpec()
            only.preset = a.preset; only.target = a.target; only.shape = a.shape
            only.text = a.text; only.color = a.color; only.color2 = a.color2; only.size = a.size; only.value = a.value
            return a == only
        }
        let timed = a.preset == "liquid_move" && ["key","radius","removeRadius"].contains(a.shape)
        guard (timed ? (0...600).contains(a.start) : a.start == 0), a.repeatCount == 1, !a.target.isEmpty, a.svg.isEmpty,
              a.target.utf8.count <= (["x_sheet", "copy_sheet"].contains(a.preset) ? 4096 : 512),
              a.switchTo.utf8.count <= 512, a.hint.utf8.count <= 32,
              a.text.utf8.count <= (a.preset == "liquid_polygon" ? 4096 : (a.preset == "track_motion" ? 960 : 0)),
              !a.target.contains("://"), !a.switchTo.contains("://"),
              a.from.isFinite, a.to.isFinite, a.value.isFinite else { return false }
        switch a.preset {
        case "x_sheet", "copy_sheet", "expose_drawing":
            guard let start = Int(exactly: a.from), (0..<20_736_000).contains(start),
                  let n = Int(exactly: a.to), (1...4000).contains(n),
                  a.hint.isEmpty, a.value == 0 else { return false }
            if a.preset == "x_sheet" {
                return a.switchTo.isEmpty && CelExposure.SheetMode(rawValue: a.shape) != nil
            }
            guard let index = Int(a.switchTo), String(index) == a.switchTo, index >= 0, index < (a.preset == "copy_sheet" ? 20_736_000 : 500) else { return false }
            return a.shape.isEmpty
        case "liquid_shape", "liquid_polygon":
            guard LiquidOperation(rawValue: a.shape) != nil, a.to == 0, a.switchTo.isEmpty,
                  (0...128).contains(a.value), a.value == 0 || ["add", "subtract", "intersect", "blend"].contains(a.shape)
            else { return false }
            if a.preset == "liquid_shape" {
                return Int(exactly: a.from) != nil && (0...16383).contains(a.from) &&
                    (a.hint.isEmpty || (a.shape == "normal" && a.hint == "hollow"))
            }
            return !["normal","clip_ink"].contains(a.shape) && a.from == 0 && a.hint.isEmpty &&
                a.color.utf8.count == 7 && a.color.first == "#" && a.color.dropFirst().allSatisfy(\.isHexDigit)
        case "liquid_move":
            if ["radius","removeRadius","clearRadius"].contains(a.shape) {
                guard StudioSuite.integer(a.from,0...16383), StudioSuite.validName(a.target) else { return false }
                var c = ActionSpec()
                c.preset = a.preset; c.target = a.target; c.from = a.from; c.shape = a.shape; c.start = a.start
                if a.shape == "radius" {
                    guard (0...128).contains(a.value), ["linear","easeIn","easeOut","easeInOut"].contains(a.ease) else { return false }
                    c.value = a.value; c.ease = a.ease
                }
                return c == a
            }
            return ["source","key"].contains(a.shape) && a.switchTo.isEmpty && a.hint.isEmpty && a.value == 0 &&
                Int(exactly: a.from) != nil && (0...16383).contains(a.from) && a.to == 0 &&
                abs(a.moveX) <= 8192 && abs(a.moveY) <= 8192 && (0.01...100).contains(a.scaleX) && a.scaleY == 1 &&
                (a.moveX != 0 || a.moveY != 0 || a.scaleX != 1)
        case "channel_mute", "key_label":
            var clean = ActionSpec()
            clean.preset = a.preset; clean.target = a.target; clean.hint = a.hint
            clean.shape = a.shape; clean.switchTo = a.switchTo; clean.from = a.from
            guard clean == a, StudioSuite.validName(a.target) else { return false }
            switch a.shape {
            case "bone": guard BoneProperty(rawValue:a.switchTo) != nil else { return false }
            case "layer": guard LayerProperty(rawValue:a.switchTo) != nil || a.switchTo == "switchIndex" else { return false }
            case "camera": guard a.target == "camera", CameraProperty(rawValue:a.switchTo) != nil else { return false }
            default: return false
            }
            if a.preset == "channel_mute" { return a.from == 0 && ["mute","unmute"].contains(a.hint) }
            return (0...600).contains(a.from) && (Keyframe.EditorialLabel(rawValue: a.hint) != nil || a.hint == "clear")
        case "track_motion":
            let two = a.moveX != 0 || a.moveY != 0
            if two && !(a.moveX > 0 && a.moveX < 1 && a.moveY > 0 && a.moveY < 1 &&
                        (a.moveX != a.from || a.moveY != a.to)) { return false }
            guard let gap = Int(exactly:a.value), (0...MotionTracking.recoveryLimit).contains(gap) else { return false }
            var allowed = ActionSpec()
            allowed.preset = a.preset; allowed.target = a.target; allowed.switchTo = a.switchTo
            allowed.shape = a.shape; allowed.from = a.from; allowed.to = a.to
            guard let more = extras(a.text), more.isEmpty || two,
                  a.hint.isEmpty || (a.hint == "rejectOne" && more.count >= 2) else { return false }
            allowed.hint = a.hint
            if !a.side.isEmpty {
                guard trackingWindow(a) != nil, MotionTracking.Mode(rawValue:a.shape) != nil,
                      (a.target == a.switchTo) == (a.shape == "stabilize") else { return false }
                allowed.side = a.side
            }
            let seeds = [Vec2(a.from,a.to),Vec2(a.moveX,a.moveY)] + more
            guard Set(seeds).count == seeds.count else { return false }
            allowed.text = a.text
            allowed.moveX = a.moveX; allowed.moveY = a.moveY; allowed.value = a.value
            return allowed == a && !a.switchTo.isEmpty && ["", "follow", "pin", "stabilize"].contains(a.shape) &&
                a.from > 0 && a.from < 1 && a.to > 0 && a.to < 1
        default: return false
        }
    }

    private static func channel(_ a: ActionSpec, in p: Project) -> TimelineChannel? {
        switch a.shape {
        case "bone":
            guard let b = StudioActions.bone(a.target, in: p), let property = BoneProperty(rawValue: a.switchTo) else { return nil }
            return .bone(b.id, property)
        case "layer":
            if a.switchTo == "switchIndex" {
                guard let layer = StudioActions.exactLayer(a.target,in:p), layer.kind == .switchLayer else { return nil }
                let row = TimelineChannel.switchLayer(layer.id)
                guard TimelineEditing.drawingChannel(row, track:layer.anim.switchIndex,in:p)
                    || (layer.anim.switchIndex.isMuted && a.preset == "channel_mute" && a.hint == "unmute")
                else { return nil }
                return row
            }
            guard let l = StudioActions.layer(a.target, in: p), let property = LayerProperty(rawValue: a.switchTo) else { return nil }
            return .layer(l.id, property)
        case "camera":
            guard a.target == "camera", let property = CameraProperty(rawValue: a.switchTo) else { return nil }
            return .camera(property)
        default: return nil
        }
    }

    private static func points(_ text: String) -> [Vec2]? {
        let pairs = text.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard (3...128).contains(pairs.count) else { return nil }
        var result: [Vec2] = []
        for pair in pairs {
            let parts = pair.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "," || $0 == "，" })
            guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]),
                  abs(x) <= 65536, abs(y) <= 65536 else { return nil }
            result.append(Vec2(x,y))
        }
        guard Set(result).count >= 3 else { return nil }
        return result
    }

    static func apply(_ a: ActionSpec, at t: Double, in p: inout Project) -> (end: Double, status: String) {
        if StudioProfessional.edits.contains(a.preset) { return StudioProfessional.apply(a, at: t, in: &p) }
        guard valid(a) else { return (t, "bad production arguments") }
        switch a.preset {
        case "x_sheet", "copy_sheet", "expose_drawing":
            let names = a.target.components(separatedBy: CharacterSet(charactersIn: ",，、"))
            guard let start = Int(exactly: a.from), let count = Int(exactly: a.to), (1...32).contains(names.count),
                  p.fps > 0 else { return (t, "bad sheet edit") }
            let roots = names.compactMap { StudioActions.layer($0, in: p) }
            guard Set(roots.map(\.id)).count == names.count, roots.allSatisfy(CelExposure.isTrack) else {
                return (t, "bad sheet target")
            }
            do {
                if a.preset == "copy_sheet", let dst = Int(a.switchTo) {
                    let copy = try CelExposure.copySheet(rootIDs: roots.map(\.id), startFrame: start, count: count, in: p)
                    try CelExposure.pasteSheet(copy, startFrame: dst, in: &p)
                    return (min(p.duration, Double(dst + count - 1) / p.frameRate), "sheet copy")
                } else if a.preset == "x_sheet", let mode = CelExposure.SheetMode(rawValue: a.shape) {
                    try CelExposure.editSheet(rootIDs: roots.map(\.id), startFrame: start, count: count, mode: mode, in: &p)
                } else {
                    guard roots.count == 1, let root = roots.first, let idx = Int(a.switchTo),
                          root.childIDs.indices.contains(idx) else { return (t, "bad sheet drawing") }
                    try CelExposure.exposeDrawing(rootID: root.id, drawingID: root.childIDs[idx], startFrame: start, count: count, in: &p)
                }
                return (min(p.duration, Double(start + count - 1) / p.frameRate), "sheet \(roots.count) × \(count)")
            } catch { return (t, "bad sheet edit") }

        case "liquid_shape", "liquid_polygon", "liquid_path":
            guard let l = StudioActions.exactLayer(a.target, in: p), l.kind == .vector, let i = p.layerIndex(l.id),
                  !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
                  !p.linkedSceneList.contains(where: { $0.layers.values.contains(l.id) }), p.layer(l.parentID)?.meshStage == nil,
                  let mode = LiquidOperation(rawValue: a.shape) else { return (t, "bad liquid target") }
            do {
                if a.preset == "liquid_shape" {
                    guard let index = Int(exactly: a.from), l.art?.shapes.indices.contains(index) == true else {
                        return (t, "bad liquid target")
                    }
                    let newIndex = try ShapeStackEdit.configure(layerID: l.id, at: index, operation: mode,
                                                                rounding: a.value, hollow: a.hint == "hollow", in: &p)
                    if newIndex != index { return (t, "新编号 " + String(newIndex)) }
                } else if a.preset == "liquid_path" {
                    var draft = p
                    try draft.layers[i].appendLiquidPath(a.text,fill:a.color,stroke:a.color2.isEmpty ? nil : a.color2,
                                                          width:a.size,operation:mode,rounding:a.value)
                    try ProjectFile.validate(draft)
                    p = draft
                } else {
                    guard let points = points(a.text), !l.hasPointKeys else { return (t, "bad liquid polygon") }
                    try p.layers[i].appendLiquidShape(points: points, fillHex: a.color, operation: mode, rounding: a.value)
                }
                return (t, "liquid " + mode.rawValue)
            } catch { return (t, "bad liquid geometry") }

        case "liquid_move":
            guard let l = StudioActions.exactLayer(a.target, in: p), l.kind == .vector, let i = p.layerIndex(l.id),
                  !p.linkedSceneList.contains(where: { $0.layers.values.contains(l.id) }), p.layer(l.parentID)?.meshStage == nil,
                  let index = Int(exactly: a.from), l.art?.shapes.indices.contains(index) == true,
                  !l.tags.contains(where: { $0.hasPrefix("animuse:linked:") }),
                  a.shape == "source" || (0...p.duration).contains(t) else { return (t, "bad liquid target") }
            do {
                if a.shape == "radius" {
                    try p.layers[i].keyLiquidRadius(at: index, radius: a.value, time: t, easing: Easing.from(a.ease))
                    return (t, "liquid radius key")
                }
                if a.shape == "removeRadius" || a.shape == "clearRadius" {
                    try p.layers[i].removeLiquidRadius(at: index, time: a.shape == "clearRadius" ? nil : t)
                    return (t, "removed liquid radius")
                }
                try p.layers[i].moveLiquidShape(at: index, by: Vec2(a.moveX, a.moveY),
                                                 scale: a.scaleX, time: a.shape == "key" ? t : nil)
                return (t, "liquid move")
            } catch { return (t, "bad liquid geometry") }

        case "channel_mute", "key_label":
            guard let row = channel(a, in: p), let track = row.track(in: p) else { return (t, "bad animation channel") }
            do {
                if a.preset == "channel_mute" {
                    guard try TimelineEditing.setMuted(a.hint == "mute", for: row, in: &p) else { return (t, "bad unchanged channel") }
                    return (t, "channel " + a.hint)
                }
                guard a.from <= p.duration, let key = track.key(at: a.from, tolerance: TimelineEditing.epsilon) else {
                    return (t, "bad editorial label")
                }
                let keys: Set<TimelineKey> = [.init(row: row, keyID: key.id)]
                guard try TimelineEditing.label(Keyframe.EditorialLabel(rawValue: a.hint), keys: keys, in: &p)
                else { return (t, "bad unchanged channel") }
                return (a.from, "key " + a.hint)
            } catch { return (t, "bad animation channel") }

        case "track_motion":
            let selection = trackingSelection(a)
            let window = selection?.window
            func resolve(_ name:String) -> Layer? {
                window == nil ? StudioActions.layer(name,in:p) : StudioActions.exactLayer(name,in:p)
            }
            guard let layer = resolve(a.target),
                  let source = resolve(a.switchTo), MotionTracking.isSequence(source),
                  let mode = MotionTracking.Mode(rawValue: a.shape.isEmpty ? "follow" : a.shape),
                  (layer.id == source.id) == (mode == .stabilize) else { return (t, "bad tracking source") }
            do {
                guard let gap = Int(exactly:a.value), let more = extras(a.text) else { return (t, "bad tracking limit") }
                let trial = try MotionTracking.prepare(sourceID:source.id, targetID:layer.id,
                                                       seed:Vec2(a.from,a.to), mode:mode,
                                                       secondSeed:a.moveX == 0 ? nil : Vec2(a.moveX,a.moveY),
                                                       maxGap:gap, extraSeeds:more, rejectOne:a.hint == "rejectOne",
                                                       window:window, radii:selection?.radii ?? [],
                                                       reseed:selection?.reseed, in:p)
                guard trial.samples.count >= 2, let last = trial.samples.last else { return (t, "bad tracking result") }
                p = trial.project
                var suffix = gap == 0 ? "" : " · " + trial.estimateReport
                if let reset = trial.reseed {
                    suffix += " · 第 \(reset.frame) 帧手动重选 (\(reset.uv.x), \(reset.uv.y)) · 紫色键，下一张已匹配"
                }
                if !trial.requestedRadii.isEmpty { suffix += " · " + trial.radiiReport }
                if !more.isEmpty {
                    if a.hint == "rejectOne" {
                        suffix += " · 排除单点的曝光 \(trial.samples.filter { $0.excluded != nil }.count) 张"
                    }
                    let worst = trial.samples.map(\.fitError).max() ?? 0
                    suffix += " · \(more.count+2) 点拟合 · 最大误差 " + String(format:"%.2f",worst) + " 分析像素"
                }
                if let window {
                    suffix += " · 每通道 \(trial.keyCount) 键（含保持与边界键），区间外恢复原位"
                    return (p.frameClock.seconds(window.last), "跟踪 \(trial.samples.count) 张曝光" + suffix)
                }
                return (min(p.duration,last.time), "跟踪得到 \(trial.samples.count) 张曝光的位移" + suffix)
            } catch let problem as MotionTracking.Problem where window != nil {
                return (t,"bad tracking window: " + problem.localizedDescription)
            } catch { return (t, "bad tracking result") }
        default: return (t, "bad production arguments")
        }
    }

    // Keep both endpoints in one canonical string: a missing start must
    // never decode as a user-selected frame zero on a partially filled wire.
    static let windowHelp = "请单独发送「运动跟踪 序列 0.25,0.48 到 星星 范围24到71帧」。在区间首帧选点，工程帧从 0 起，含首尾。可在范围前加“半径4/12”，双点示例“半径4/12+自动”。每点一项，模板/搜索为 4–9/10–24 分析像素。单点可在范围前加“重选第36帧 0.4,0.5”，在中间换图帧重新取样，不能同时补间。未修改工程。"
    static func trackingWindow(_ a:ActionSpec) -> MotionTracking.Window? {
        trackingSelection(a)?.window
    }

    /// The optional list is inseparable from the project-frame selection.
    /// An empty, truncated or mismatched entry must never fall back to defaults.
    static func trackingSelection(_ a:ActionSpec) -> (window:MotionTracking.Window,radii:[TrackingRadii?],reseed:MotionTracking.Reseed?)? {
        guard a.preset == "track_motion", a.side.utf8.count <= 192 else { return nil }
        var fields = a.side.split(separator:"|",omittingEmptySubsequences:false)
        var reseed:MotionTracking.Reseed?
        if let raw = fields.last, raw.hasPrefix("s:") {
            guard a.value == 0, a.moveX == 0, a.moveY == 0, a.text.isEmpty, a.hint.isEmpty,
                  let m = StudioPhrases.match(#"s:([1-9][0-9]{0,7}):((?:0)?\.[0-9]{1,12}):((?:0)?\.[0-9]{1,12})"#,String(raw)),
                  let f = Int(m[1]), let x = Double(m[2]), let y = Double(m[3]),
                  let point = MotionTracking.Reseed(frame:f,uv:Vec2(x,y)) else { return nil }
            reseed = point
            fields.removeLast()
        }
        guard fields.count == 1 || fields.count == 2 else { return nil }
        let parts = fields[0].split(separator:":", omittingEmptySubsequences:false)
        guard parts.count == 3, parts[0] == "frames", let first = Int(parts[1]), let last = Int(parts[2]),
              fields[0] == "frames:\(first):\(last)", let window = MotionTracking.Window(first:first,last:last)
        else { return nil }
        if let reseed, reseed.frame <= first || reseed.frame >= last { return nil }
        if fields.count == 1 { return (window,[],reseed) }
        guard fields[1].hasPrefix("r:"), let more = extras(a.text) else { return nil }
        let entries = fields[1].dropFirst(2).split(separator:"+",omittingEmptySubsequences:false)
        guard entries.count == (a.moveX == 0 ? 1 : 2) + more.count else { return nil }
        var requested = [TrackingRadii?]()
        for entry in entries {
            if entry == "auto" { requested.append(nil); continue }
            let pair = entry.split(separator:"/",omittingEmptySubsequences:false)
            guard pair.count == 2, let inner = Int(pair[0]), let outer = Int(pair[1]),
                  let spec = TrackingRadii(template:inner,search:outer), entry == spec.label else { return nil }
            requested.append(spec)
        }
        guard requested.contains(where:{ $0 != nil }) else { return nil }
        return (window,requested,reseed)
    }

    private static let trackingHeads = ["运动跟踪","运动追踪","跟踪贴附","追踪贴附","跟踪稳像","追踪稳像","运动稳像",
                                        "多点跟踪","多点贴附","多点稳像"]
    static func localWindow(_ text:String) -> Bool {
        trackingHeads.contains(where:text.hasPrefix) && claimsWindow(text)
    }
    static func claimsWindow(_ prompt:String) -> Bool {
        guard trackingHeads.contains(where:prompt.contains) else { return false }
        if prompt.contains("范围") || prompt.contains("区间") ||
            prompt.range(of:#"[0-9]\s*帧"#,options:.regularExpression) != nil { return true }
        // “半径” in a valid layer name is not a tracking option.
        return (prompt.contains("半径") || prompt.contains("重选")) && StudioPhrases.tracking(prompt) == nil
    }
    static func windowCommand(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 2048 else { return nil }
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。.!！")))
        guard let m = StudioPhrases.match(#"([^;；\r\n]+?)\s+范围\s*([0-9]{1,8})\s*(?:到|至)\s*([0-9]{1,8})\s*帧"#, text),
              let first = Int(m[2]), let last = Int(m[3]), let range = MotionTracking.Window(first:first,last:last)
        else { return nil }
        var body = m[1], suffix = "", reset = ""
        if body.contains("重选") && StudioPhrases.tracking(body) == nil {
            guard let pick = StudioPhrases.match(#"(.+?)\s+重选第([1-9][0-9]{0,7})帧\s+((?:0)?\.[0-9]{1,12})\s*[,，]\s*((?:0)?\.[0-9]{1,12})"#,body)
            else { return nil }
            body = pick[1]
            reset = "|s:\(pick[2]):\(pick[3]):\(pick[4])"
        }
        if body.contains("半径") && StudioPhrases.tracking(body) == nil {
            guard let radii = StudioPhrases.match(#"(.+?)\s+半径\s*([0-9/+自动]{1,159})"#,body) else { return nil }
            body = radii[1]
            suffix = "|r:" + radii[2].replacingOccurrences(of:"自动",with:"auto")
        }
        guard var a = StudioPhrases.tracking(body) else { return nil }
        a.side = "frames:\(range.first):\(range.last)" + suffix + reset
        return valid(a) ? a : nil
    }

    static func extras(_ text:String) -> [Vec2]? {
        if text.isEmpty { return [] }
        guard text.utf8.count <= 960 else { return nil }
        let parts = text.split(separator:" ",omittingEmptySubsequences:false)
        guard (1...(MotionTracking.markerLimit-2)).contains(parts.count) else { return nil }
        var result = [Vec2]()
        for part in parts {
            guard let m = StudioPhrases.match(#"((?:0)?\.\d{1,12}),((?:0)?\.\d{1,12})"#,String(part)),
                  let x = Double(m[1]), let y = Double(m[2]), x > 0, x < 1, y > 0, y < 1 else { return nil }
            result.append(Vec2(x,y))
        }
        return result
    }
    static func multiRequest(_ prompt:String) -> Bool {
        ["多点跟踪","多点贴附","多点稳像"].contains(where:prompt.contains)
    }
    static func multiCommand(_ prompt:String) -> ActionSpec? {
        let name = #"([\p{Han}A-Za-z0-9_.·#-]{1,80})"#
        let tail = #"(?:\s+遮挡补间最多\s*([1-8])\s*张)?(?:\s+(剔除单点))?"#
        let points = #"([0-9.,，+ ]{11,1024})"#
        let pattern = #"(多点跟踪|多点贴附|多点稳像)\s+"# + name + #"\s+"# + points + #"(?:\s*(?:到|至)\s*"# + name + #")?"# + tail
        guard let m = StudioPhrases.match(pattern,prompt), (m[1] == "多点稳像") == m[4].isEmpty else { return nil }
        let parts = m[3].replacingOccurrences(of:"，",with:",").split(separator:"+",omittingEmptySubsequences:false)
            .map { $0.trimmingCharacters(in:.whitespaces) }
        guard (3...MotionTracking.markerLimit).contains(parts.count), let first = extras(parts[0]), first.count == 1,
              let next = extras(parts[1]), next.count == 1,
              !parts.contains(where:{ $0.isEmpty || $0.contains(" ") }) else { return nil }
        var a = ActionSpec()
        a.preset = "track_motion"; a.switchTo = m[2]; a.target = m[4].isEmpty ? m[2] : m[4]
        a.shape = m[1] == "多点稳像" ? "stabilize" : (m[1] == "多点贴附" ? "pin" : "follow")
        a.from = first[0].x; a.to = first[0].y; a.moveX = next[0].x; a.moveY = next[0].y
        a.text = parts.dropFirst(2).joined(separator:" "); a.value = Double(m[5]) ?? 0
        if m[6] == "剔除单点" { a.hint = "rejectOne" }
        return valid(a) ? a : nil
    }

    /// Human-specified anchors only. Avoid a silent retry with a different point
    /// or a completely different edit after a low-confidence measurement.
    static func matchesSeed(_ a: ActionSpec, prompt: String) -> Bool {
        guard valid(a), prompt.utf8.count <= 8192 else { return false }
        if !a.side.isEmpty || claimsWindow(prompt) { return windowCommand(prompt) == a }
        if !a.text.isEmpty || multiRequest(prompt) {
            return !a.text.isEmpty && multiCommand(prompt) == a
        }
        let s = prompt.lowercased().replacingOccurrences(of: #"(?<=\d)\+(?=(?:0)?\.)"#, with: "+ ", options: .regularExpression)
        guard
              ["跟踪","追踪","track","稳像","stabiliz","stabilis"].contains(where: { s.contains($0) }),
              (a.shape == "pin") == ["贴附","锚定","pin to","pin "].contains(where: { s.contains($0) }),
              (a.shape == "stabilize") == ["稳像","稳定序列","stabiliz","stabilis"].contains(where: { s.contains($0) }),
              !["不要","别跟踪","不跟踪","无需","don't","do not"].contains(where: { s.contains($0) }),
              let re = try? NSRegularExpression(pattern: #"(?<![-+.\d])((?:0)?\.\d{1,12})\s*[,，]\s*((?:0)?\.\d{1,12})(?![.\d])"#)
        else { return false }
        // Enabling interpolation is a distinct request, never an implicit
        // fallback after a failed strict analysis. Bind names, mode and
        // anchors as well as the exact number of exposures to that request.
        if a.value != 0 || s.contains("遮挡补间") {
            guard let local = StudioPhrases.plan(prompt), local.actions.count == 1,
                  let expected = local.actions.first, expected.preset == "track_motion",
                  expected.value > 0 else { return false }
            var actual = a
            if actual.shape.isEmpty { actual.shape = "follow" }
            return actual == expected
        }
        let hits = re.matches(in: s, range: NSRange(s.startIndex..., in: s))
        let expected = a.moveX == 0 ? [Vec2(a.from, a.to)] : [Vec2(a.from, a.to), Vec2(a.moveX, a.moveY)]
        guard hits.count == expected.count else { return false }
        for (hit, point) in zip(hits, expected) {
            guard let x = Range(hit.range(at: 1), in: s), let y = Range(hit.range(at: 2), in: s),
                  Double(s[x]) == point.x, Double(s[y]) == point.y else { return false }
        }
        return true
    }

    static func detail(_ a: ActionSpec, fallback: String) -> String {
        if StudioProfessional.edits.contains(a.preset) { return StudioProfessional.detail(a, fallback: fallback) }
        switch a.preset {
        case "x_sheet", "copy_sheet", "expose_drawing":
            if a.preset == "copy_sheet" { return "第 \(Int(exactly: a.from) ?? 0) 帧起，共 \(Int(exactly: a.to) ?? 0) 帧 · 复制到第 \(a.switchTo) 帧，共用原稿" }
            let op = ["hold":"保持", "blank":"空白", "duplicate":"独立复制", "insert":"插入", "delete":"删除",
                      "reverse":"倒序", "twos":"拍二", "threes":"拍三"][a.shape] ?? "复用稿号 \(a.switchTo)"
            return "第 \(Int(exactly: a.from) ?? 0) 帧起，共 \(Int(exactly: a.to) ?? 0) 帧 · \(op)"
        case "liquid_path":
            return "复合路径 · \(a.shape) · \(a.color) · \(a.text.split(whereSeparator: { $0.isWhitespace }).count) 条命令"
        case "liquid_shape", "liquid_polygon":
            let mode = ["normal":"正常", "add":"合并", "subtract":"相减", "intersect":"相交", "blend":"融合", "clip":"裁剪", "clip_ink":"裁剪保留笔触"][a.shape] ?? ""
            let target = a.preset == "liquid_shape" ? "形状 \(Int(exactly: a.from) ?? 0)" : "\(a.color) · \(points(a.text)?.count ?? 0) 个顶点"
            let updated = fallback.hasPrefix("新编号 ") ? " · " + fallback : ""
            return target + " · " + mode + (a.hint == "hollow" ? " · 镂空" : "") + (a.value > 0 ? " · 圆角 \(a.value) px" : "") + updated
        case "liquid_move":
            let id = Int(exactly: a.from) ?? 0
            if a.shape == "radius" { return "形状 \(id) · 液态半径键 \(a.value) px · \(a.ease)" }
            if a.shape == "removeRadius" { return "形状 \(id) · 仅删除此刻的半径键" }
            if a.shape == "clearRadius" { return "形状 \(id) · 删除全部半径键并恢复基准半径" }
            let mode = a.shape == "key" ? "节点关键帧" : "源形状"
            return "形状 \(Int(exactly: a.from) ?? 0) · \(mode) · Δ(\(a.moveX), \(a.moveY)) · 缩放 \(a.scaleX)"
        case "channel_mute", "key_label":
            let subject = ["camera":"相机", "bone":"骨骼", "layer":"图层"][a.shape] ?? ""
            if a.preset == "key_label" {
                let label = Keyframe.EditorialLabel(rawValue: a.hint)?.title ?? "清除"
                return "\(subject) · \(a.switchTo) · \(a.from) 秒 · \(label)标签"
            }
            if a.switchTo == "switchIndex" {
                return a.hint == "mute" ? "换画静音 · 固定显示默认子层，保留原键和动作引用" : "恢复换画 · 重新启用原键和动作引用"
            }
            return "\(subject) · \(a.switchTo) · " + (a.hint == "mute" ? "静音（保留关键帧）" : "取消静音")
        case "track_motion":
            let mode = a.shape == "pin" ? "贴附" : a.shape == "stabilize" ? "稳像" : "跟随"
            let selection = trackingWindow(a).map { " · " + $0.label } ?? ""
            let second = a.moveX == 0 ? "" : " + (\(a.moveX), \(a.moveY)) · 含旋转和缩放"
            let gap = a.value > 0 ? " · 每段最多补间 \(Int(exactly:a.value) ?? 0) 张" : ""
            let title = mode + " · 序列「\(a.switchTo)」" + selection + " · 首帧点 (\(a.from), \(a.to))"
            return title + second + (a.text.isEmpty ? "" : " + " + a.text) + gap + " · " + fallback
        default: return fallback
        }
    }
}

extension PreparedPlan {
    /// Tracking, projection bake, bucket and rig edits can be CPU-heavy. Run off the
    /// editor actor and let the caller recheck the revision before presentation.
    static func prepareForEditor(_ plan: PlanSpec, project: Project, at start: Double) async -> PreparedPlan {
        await withCheckedContinuation { continuation in
            onBakeStack { continuation.resume(returning: PreparedPlan(plan, project: project, at: start)) }
        }
    }

    /// Synchronous bake for callers that may themselves sit on a small stack: Swift's
    /// cooperative threads get 512 KB and the iOS main thread 1 MB, and an unoptimised
    /// build of an IK or rig plan overflows both. Baking is pure computation, so the
    /// caller only waits for the result.
    static func baked(_ plan: PlanSpec, project: Project, at start: Double) -> PreparedPlan {
        let done = DispatchSemaphore(value: 0)
        let slot = BakeSlot()
        onBakeStack {
            slot.plan = PreparedPlan(plan, project: project, at: start)
            done.signal()
        }
        done.wait()
        return slot.plan!
    }

    /// Planning nests ActionApplier → StudioWork → StudioProduction → StudioProfessional,
    /// and the cooperative pool gives its threads a small stack: an unoptimised build
    /// overflows it there and the editor dies with SIGBUS on a chat. Bake on a thread
    /// with room for that chain, then hand the result back to the caller's executor.
    private static func onBakeStack(_ body: @escaping () -> Void) {
        let thread = Thread(block: body)
        thread.stackSize = 16 << 20
        thread.qualityOfService = .userInitiated
        thread.name = "Animuse.PlanBake"
        thread.start()
    }
}

private final class BakeSlot: @unchecked Sendable {
    var plan: PreparedPlan?
}
