import Foundation

/// Offline Chinese phrases and structured model responses use the same
/// validation, typed operations and project changes as the precision panel.
/// Time is an explicit absolute second, not relative to a changing edit origin.
enum StudioInk: String, CaseIterable, StudioOperation {
    case morph = "vector_morph", weld = "vector_weld"
    case junction = "vector_junction", release = "vector_release", visibility = "vector_visibility"
    case draw = "vector_draw", move = "vector_move", split = "vector_split"
    case delete = "vector_delete", curve = "vector_curve", magnet = "vector_magnet"

    var title:String {
        switch self {
        case .morph: return "轮廓补间"
        case .weld: return "焊接笔画"
        case .junction: return "联动锚点"
        case .release: return "解除锚点联动"
        case .visibility: return "锚点显隐"
        case .draw: return "手绘路径"
        case .move: return "精调节点"
        case .split: return "细分线段"
        case .delete: return "删除锚点"
        case .curve: return "节点曲率"
        case .magnet: return "连续磁笔"
        }
    }
    private static let source = "target exact layer, from=shape and to=command indices zero-based (count M,Z). "
    private static let moment = "shape base with moveX=0 or key with moveX=absolute seconds (required). "
    var spec:String {
        switch self {
        case .morph: return "target layer from=shape, switchTo reference layer to=shape (both zero-based). shape key, moveX=absolute second. Match local contours, same count and closure, including unequal knots. hint auto|forward|reverse, value 0 or reference seam index for manual single closed path. Keeps target paint, leaves reference alone."
        case .weld: return "Only exact 焊接笔画. target layer from/to=adjacent open stroke indices (zero-based), hint endStart|endEnd|startStart|startEnd; same index closes with endStart. value 0..512 px max gap per key incl rest. Same opaque stroke, no fill. Merges across keys, reindexes."
        case .junction: return Self.source + "Only exact 联动锚点. First anchor drives a persistent junction. x=other shape, y=other command (integer indices, not coordinates). value=gap tolerance px 0..512, checked at rest and every key. 2..32 distinct open strokes, interior knots allowed. Existing groups merge."
        case .release: return Self.source + "Only exact 解除锚点联动. Detach this branch without moving geometry or removing keys."
        case .visibility: return Self.source + "hint hide|show. Editor anchor and its handles only. Does not affect ink, fill, animation or rendered pixels. Use ink_edge for stroke segments."
        case .draw: return "target layer; switchTo new|append. shape smoothClosed|smoothOpen|lineClosed|lineOpen. text='20,60 50,10 90,70' local x,y pairs, value simplification px 0..1024, color optional fill (closed only), color2 optional stroke, hex #RRGGBB[AA]; size pen width 0.01..512 or 0 without stroke. Must be visible."
        case .move: return Self.source + Self.moment + "x,y local destination; side anchor|controlIn|controlOut (cubic c2 or c1 on the named segment), hint free|aligned|mirrored; anchors require free."
        case .split: return Self.source + "value t strictly between 0 and 1; exact split also on existing keys. Compatible indexed ink and signed smart shape stops migrate on ordinary affine geometry including single rigid bone binding. Unsupported mixed skin/overlay pins/shared junctions fail closed. Subsequent commands reindex. Use inspect_vector_pose to verify geometry."
        case .delete: return Self.source + "Only on exact 删除锚点. Affects rest and all point keys. Subsequent commands reindex."
        case .curve: return Self.source + Self.moment + "value 0 peak..1 round. Elevates adjacent lines and quads to editable cubics across keys."
        case .magnet: return Self.moment + "target layer; from=zero-based shape (-1 for existing warp cage, key only). hint push|restore (restore toward frame zero, key >0 only), side smooth|linear|circular|constant, size radius 0.1..100000, value strength (0,1], text='10,30 90,40' continuous local x,y pairs. Exact 选点磁笔 alone: hint pushSelected|restoreSelected, switchTo='0,2' (1..16 ascending visible unlinked anchor commands; no cage, Z or repeated seam pair)."
        }
    }
    var requiredNumbers:[ActionSpec.CodingKeys] {
        switch self {
        case .morph: return [.from,.to,.moveX,.value]
        case .weld: return [.from,.to,.value]
        case .junction: return [.from,.to,.x,.y,.value]
        case .release,.visibility: return [.from,.to]
        case .draw: return [.size,.value]
        case .move: return [.from,.to,.moveX,.x,.y]
        case .split: return [.from,.to,.value]
        case .delete: return [.from,.to]
        case .curve: return [.from,.to,.moveX,.value]
        case .magnet: return [.from,.moveX,.size,.value]
        }
    }
    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool {
        self == .delete || self == .weld || self == .junction || self == .release || Self.isSelectedMagnet(a)
    }
    static func isSelectedMagnet(_ a:ActionSpec) -> Bool {
        a.preset == Self.magnet.rawValue && (!a.switchTo.isEmpty || a.hint == "pushSelected" || a.hint == "restoreSelected")
    }
    private static func selectedAnchors(_ raw:String) -> [Int]? {
        guard raw.utf8.count <= 79 else { return nil }
        let items = raw.split(separator:",",omittingEmptySubsequences:false)
        guard (1...VectorAuthoring.magnetLimit).contains(items.count) else { return nil }
        var result = [Int]()
        for token in items {
            guard let n = Int(token), String(n) == String(token), n > (result.last ?? -1), n <= 8191 else { return nil }
            result.append(n)
        }
        return result
    }
    func prerequisite(in p:Project) -> String? {
        if self == .draw { return nil }
        let exists = p.layers.contains { layer in
            (layer.kind == .vector && layer.art?.isEmpty == false) ||
            (self == .magnet && layer.warpCage != nil)
        }
        return exists ? nil : "needs_vector"
    }

    /// No partial parsing. A malformed point must invalidate the stroke,
    /// rather than inadvertently connecting the two neighbouring samples.
    private static func samples(_ text:String) -> [Vec2]? {
        guard text.utf8.count <= 8192, text.utf8.allSatisfy({
            (48...57).contains($0) || [32,43,44,45,46].contains($0)
        }) else { return nil }
        let pairs = text.split(separator:" ",omittingEmptySubsequences:false)
        guard (2...1024).contains(pairs.count) else { return nil }
        var result = [Vec2]()
        for pair in pairs {
            let xy = pair.split(separator:",",omittingEmptySubsequences:false)
            guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]),
                  VectorPointAnimation.valid(Vec2(x,y)) else { return nil }
            result.append(Vec2(x,y))
        }
        return result
    }

    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target) else { return false }
        var c = ActionSpec()
        c.preset = rawValue; c.target = a.target
        if self != .draw {
            guard StudioSuite.integer(a.from, (self == .magnet ? -1 : 0)...2047) else { return false }
            c.from = a.from
            if self != .magnet {
                guard StudioSuite.integer(a.to,0...8191) else { return false }
                c.to = a.to
            }
            if self == .move || self == .morph || self == .curve || self == .magnet {
                guard (a.shape == "base" && a.moveX == 0) ||
                        (a.shape == "key" && (0...600).contains(a.moveX)) else { return false }
                c.shape = a.shape; c.moveX = a.moveX
            }
        }
        switch self {
        case .morph:
            guard a.shape == "key", StudioSuite.validName(a.switchTo), a.to <= 2047,
                  VectorAuthoring.Direction(rawValue:a.hint) != nil, StudioSuite.integer(a.value,0...1364),
                  a.hint != "auto" || a.value == 0,
                  a.target != a.switchTo || a.from != a.to else { return false }
            c.switchTo = a.switchTo; c.value = a.value; c.hint = a.hint
        case .junction:
            guard StudioSuite.integer(a.x,0...2047), StudioSuite.integer(a.y,0...8191),
                  a.from != a.x, (0...512).contains(a.value) else { return false }
            c.x = a.x; c.y = a.y; c.value = a.value
        case .release: break
        case .visibility:
            guard a.hint == "hide" || a.hint == "show" else { return false }
            c.hint = a.hint
        case .weld:
            guard a.to <= 2047, abs(a.from-a.to) <= 1, (0...512).contains(a.value),
                  VectorAuthoring.Ends(rawValue:a.hint) != nil,
                  a.from != a.to || a.hint == "endStart" else { return false }
            c.value = a.value; c.hint = a.hint
        case .draw:
            guard ["new","append"].contains(a.switchTo),
                  ["lineOpen","smoothOpen","lineClosed","smoothClosed"].contains(a.shape),
                  a.switchTo != "new" || (a.target.count <= 80 && UUID(uuidString:a.target) == nil),
                  let points = Self.samples(a.text),
                  (try? VectorAuthoring.stroke(points:points, smooth:a.shape.hasPrefix("smooth"),
                    tolerance:a.value,closed:a.shape.hasSuffix("Closed"),fill:a.color.isEmpty ? nil : a.color,
                    stroke:a.color2.isEmpty ? nil : a.color2,width:a.size)) != nil else { return false }
            c.switchTo = a.switchTo; c.shape = a.shape; c.size = a.size; c.value = a.value
            c.color = a.color; c.color2 = a.color2; c.text = a.text
        case .move:
            guard PointRef.Role(rawValue:a.side) != nil, VectorAuthoring.Link(rawValue:a.hint) != nil,
                  a.side != "anchor" || a.hint == "free",
                  (a.to != 0 || a.side == "anchor"), VectorPointAnimation.valid(Vec2(a.x,a.y)) else { return false }
            c.side = a.side; c.hint = a.hint; c.x = a.x; c.y = a.y
        case .split:
            guard a.to > 0, a.value > 0, a.value < 1 else { return false }
            c.value = a.value
        case .delete: break
        case .curve:
            guard (0...1).contains(a.value) else { return false }
            c.value = a.value
        case .magnet:
            if Self.isSelectedMagnet(a) {
                guard a.from >= 0, ["pushSelected","restoreSelected"].contains(a.hint),
                      Self.selectedAnchors(a.switchTo) != nil else { return false }
                c.switchTo = a.switchTo
            } else if !["push","restore"].contains(a.hint) { return false }
            let restore = a.hint == "restore" || a.hint == "restoreSelected"
            guard let f = VectorAuthoring.Falloff(rawValue:a.side),
                  a.from != -1 || a.shape == "key",
                  !restore || (a.shape == "key" && a.moveX > 1e-7),
                  let points = Self.samples(a.text),
                  (try? VectorAuthoring.Brush(points,radius:a.size,strength:a.value,
                                               restore:restore,falloff:f)) != nil else { return false }
            c.hint = a.hint; c.side = a.side; c.size = a.size; c.value = a.value; c.text = a.text
        }
        return c == a
    }

    func apply(_ a:ActionSpec, at t:Double, in p:inout Project) -> (end:Double,status:String) {
        let bad = "bad " + rawValue
        guard valid(a), t.isFinite, t >= 0, t <= p.duration, a.moveX <= p.duration,
              prerequisite(in:p) == nil else { return (t,bad) }
        var draft = p
        let result:String
        do {
            if self == .draw {
                guard let points = Self.samples(a.text) else { return (t,bad) }
                let id:UUID?
                if a.switchTo == "new" {
                    guard !p.layers.contains(where:{ TargetResolver.normalize($0.name) == TargetResolver.normalize(a.target) })
                    else { return (t,bad) }
                    id = nil
                } else {
                    guard let layer = StudioActions.exactLayer(a.target,in:p) else { return (t,bad) }
                    id = layer.id
                }
                let created = try VectorAuthoring.draw(name:a.target,points:points,smooth:a.shape.hasPrefix("smooth"),
                    tolerance:a.value,closed:a.shape.hasSuffix("Closed"),fill:a.color.isEmpty ? nil : a.color,
                    stroke:a.color2.isEmpty ? nil : a.color2,width:a.size,appendTo:id,in:&draft)
                guard let art = draft.layer(created)?.art else { return (t,bad) }
                let mode = (id == nil ? "新建" : "追加") + (a.shape.hasPrefix("smooth") ? "平滑" : "折线")
                let fill = a.color.isEmpty ? "无" : a.color, stroke = a.color2.isEmpty ? "无" : a.color2
                result = "\(mode) · \(a.shape.hasSuffix("Closed") ? "闭合" : "开放") · 形状 \(art.shapes.count-1) · \(points.count) 采样 · 抽稀 \(a.value) · 填色 \(fill) · 描边 \(stroke) 宽 \(a.size)\n\(a.text)"
            } else {
                guard let layer = StudioActions.exactLayer(a.target,in:p) else { return (t,bad) }
                let shape = Int(a.from), cmd = Int(a.to)
                let op:VectorAuthoring.Operation
                let intent:String
                switch self {
                case .morph:
                    guard let ref = StudioActions.exactLayer(a.switchTo,in:p),
                          let direction = VectorAuthoring.Direction(rawValue:a.hint) else { return (t,bad) }
                    op = .morph(reference:ref.id,shape:cmd,direction:direction,seam:Int(a.value))
                    let seam = direction == .auto ? "自动起点" : "起点 \(Int(a.value))"
                    intent = "以「\(a.switchTo)」形状 \(cmd) 同刻局部轮廓打帧 · \(direction.title) · \(seam)；同步重建所有节点帧，保留原样式与参考稿"
                case .junction:
                    let other = Int(a.x), anchor = Int(a.y)
                    op = .junction(command:cmd,other:other,anchor:anchor,tolerance:a.value)
                    let peers = layer.art?.shapes.indices.contains(other) == true
                        ? layer.art?.shapes[other].pointJunctions?[anchor] : nil
                    let count = peers.flatMap { layer.art?.junctionMembers($0).count } ?? 1
                    intent = "固定命令 \(cmd)，将 \(other):\(anchor) 所在的 \(count) 笔吸附至此 · 容差 \(a.value) px · 保留各自笔色与方向，后续拖动联动"
                case .release:
                    op = .release(command:cmd)
                    intent = "命令 \(cmd) 从共享锚点分离 · 原坐标与动画不变"
                case .visibility:
                    op = .visibility(command:cmd,hidden:a.hint == "hide")
                    intent = (a.hint == "hide" ? "隐藏" : "恢复") + "命令 \(cmd) 的锚点及所属手柄 · 仅点工具，成片不变"
                case .weld:
                    guard let ends = VectorAuthoring.Ends(rawValue:a.hint) else { return (t,bad) }
                    op = .weld(other:cmd,ends:ends,tolerance:a.value)
                    let result = shape == cmd ? "闭合自身" : "合并为形状 \(min(shape,cmd))，后续形状编号改变"
                    intent = "与形状 \(cmd) \(ends.title) · 中点焊接，容差 \(a.value) px · \(result)"
                case .move:
                    guard let role = PointRef.Role(rawValue:a.side), let link = VectorAuthoring.Link(rawValue:a.hint)
                    else { return (t,bad) }
                    op = .move(command:cmd,role:role,target:Vec2(a.x,a.y),link:link)
                    let item = role == .anchor ? "锚点" : (role == .controlIn ? "入柄" : "出柄")
                    intent = "命令 \(cmd) \(item) · \(link.title) → \(a.x),\(a.y)"
                case .curve:
                    op = .curvature(command:cmd,amount:a.value)
                    intent = "命令 \(cmd) 曲率 \(a.value)，相邻线段按需转三次曲线"
                case .split:
                    op = .split(command:cmd,t:a.value)
                    intent = "位置 t=\(a.value) 细分命令 \(cmd)，后续命令编号改变"
                case .delete:
                    op = .delete(command:cmd)
                    intent = "删除命令 \(cmd) 的锚点，后续命令编号改变"
                case .magnet:
                    guard let samples = Self.samples(a.text), let f = VectorAuthoring.Falloff(rawValue:a.side)
                    else { return (t,bad) }
                    let restore = a.hint == "restore" || a.hint == "restoreSelected"
                    let selected = Self.selectedAnchors(a.switchTo)
                    guard !Self.isSelectedMagnet(a) || selected != nil else { return (t,bad) }
                    op = .magnet(samples:samples,radius:a.size,strength:a.value,restore:restore,falloff:f,anchors:selected)
                    let scope = selected == nil ? "" : "仅锚点 \(a.switchTo) 及其控制柄 · "
                    intent = scope + "\(restore ? "恢复至第零帧" : "推动") · \(f.title) · 半径 \(a.size) 强度 \(a.value)\n\(a.text)"
                case .draw: return (t,bad)
                }
                let count = try VectorAuthoring.apply(layerID:layer.id,shape:shape,operation:op,time:a.moveX,
                                                       keyed:a.shape == "key",in:&draft)
                guard count > 0 else { return (t,bad) }
                let moment = a.shape == "key" ? "\(a.moveX)秒" : (a.shape == "base" ? "基准" : "基准及全部节点帧")
                var text = (shape == -1 ? "变形网格" : "形状 \(shape)") + " · \(moment) · " + intent
                if Self.isSelectedMagnet(a) {
                    guard let anchors = Self.selectedAnchors(a.switchTo), let after = draft.layer(layer.id) else { return (t,bad) }
                    let measured = try VectorAuthoring.magnetReport(anchors,shape:shape,time:a.moveX,before:layer,after:after)
                    text += "\n局部坐标（含重复闭合点）\n" + measured
                }
                result = text
            }
            guard draft != p else { return (t,bad) }
            try ProjectFile.validate(draft)
        } catch { return (t,bad) }
        p = draft
        return (t,result)
    }
    func detail(_ a:ActionSpec, result:String) -> String { result }
}

extension StudioInk {
    static let examples = """
    手绘路径 墨迹 新建 平滑 闭合 填色#9DDCCD 描边#23465A 宽3 抽稀0 坐标 45,96 100,40 176,90 104,135
    手绘路径 墨迹 追加 折线 开放 填色- 描边#B34829 宽4 抽稀1 坐标 70,92 101,81 130,95
    细分线段 墨迹 形状0 命令3 比例0.5；删除锚点 墨迹 形状0 命令3
    精调节点 墨迹 形状0 命令1 入柄 镜像 到78,37 基准；节点曲率 墨迹 形状0 命令2 强度0 1秒
    连续磁笔 墨迹 形状0 推动 平滑 半径35 强度1 1秒 坐标 100,40 100,64
    连续磁笔 墨迹 形状0 恢复 圆形 半径32 强度1 2秒 坐标 40,64 160,64
    选点磁笔 墨迹 形状0 锚点0,2 推动 等强 半径500 强度1 1秒 坐标 45,96 61,112
    选点磁笔 墨迹 形状0 锚点2 恢复 等强 半径500 强度0.5 1秒 坐标 45,96 61,112
    轮廓补间 墨迹 形状0 参考 花瓣 形状0 自动 起点0 1秒
    焊接笔画 枝条 形状0 尾接头 形状1 容差8
    联动锚点 树冠 形状0 命令1 接 形状1 命令0 容差8
    解除锚点联动 树冠 形状1 命令0
    锚点显隐 树冠 形状0 命令1 隐藏；锚点显隐 树冠 形状1 命令0 显示
    连续磁笔 海报 网格 推动 线性 半径60 强度0.4 1秒 坐标 100,50 110,55
    """
    static func matchesVocabulary(_ s:String) -> Bool {
        s.contains("选点磁笔") || allCases.contains { s.contains($0.title) || s.contains($0.rawValue) }
    }
    static let selectedHelp = "请单独发送「选点磁笔 墨迹 形状0 锚点0,2 恢复 平滑 半径100 强度0.5 1秒 坐标 45,96 45,116」。按命令编号递增列出 1–16 个可见、未联动锚点，重复闭合点只列一端。"
    static func selectedCommand(_ prompt:String) -> ActionSpec? {
        guard prompt.utf8.count <= 2048, prompt.rangeOfCharacter(from:CharacterSet(charactersIn:";；\r\n")) == nil else { return nil }
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"。！!")))
        let pattern = #"选点磁笔\s+([^/\\;；]{1,160}?)\s+形状\s*([0-9]{1,4})\s+锚点\s*([0-9,，]{1,79})\s+((?:推动|恢复)\s+.+)"#
        guard let m = StudioPhrases.match(pattern,text), let shape = Double(m[2]),
              var a = command("连续磁笔 \(m[1]) 形状\(m[2]) \(m[4])"),
              a.target == m[1], a.from == shape else { return nil }
        a.hint += "Selected"
        a.switchTo = m[3].replacingOccurrences(of:"，",with:",")
        return Self.magnet.valid(a) ? a : nil
    }
    static func command(_ s:String) -> ActionSpec? {
        guard let kind = allCases.first(where:{ s.hasPrefix($0.title) }) else { return nil }
        let target = kind.title + #"\s+([^/\\;；]{1,160}?)\s+"#
        let n = #"([+-]?[0-9]{1,7}(?:\.[0-9]{1,9})?)"#
        let slot = target + #"形状\s*([0-9]{1,4})\s+命令\s*([0-9]{1,4})"#
        let clock = #"\s+(?:基准|"# + n + #"\s*秒)"#
        let trace = #"\s+坐标\s+([0-9.,，+ -]{3,2048})"#
        let hex = #"(-|#[0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?)"#
        var a = ActionSpec()
        a.preset = kind.rawValue
        func num(_ value:String) -> Double { Double(value) ?? .nan }
        func moment(_ value:String) {
            a.shape = value.isEmpty ? "base" : "key"
            a.moveX = value.isEmpty ? 0 : num(value)
        }
        func address(_ m:[String]) {
            a.target = m[1]; a.from = num(m[2]); a.to = num(m[3])
        }
        func points(_ raw:String) -> String {
            raw.replacingOccurrences(of:"，",with:",").split(separator:" ").joined(separator:" ")
        }
        switch kind {
        case .morph:
            let match = target + #"形状\s*([0-9]{1,4})\s+参考\s+([^/\\;；]{1,160}?)\s+形状\s*([0-9]{1,4})\s+"#
            guard let m = StudioPhrases.match(match + #"(自动|顺向|反向)\s+起点\s*([0-9]{1,4})\s+"# + n + #"\s*秒"#,s),
                  let direction = VectorAuthoring.Direction.allCases.first(where:{ $0.title == m[5] }) else { return nil }
            a.target = m[1]; a.from = num(m[2]); a.switchTo = m[3]; a.to = num(m[4])
            a.hint = direction.rawValue; a.value = num(m[6]); moment(m[7])
        case .junction:
            let peer = #"\s+接\s+形状\s*([0-9]{1,4})\s+命令\s*([0-9]{1,4})\s+容差\s*"#
            guard let m = StudioPhrases.match(slot + peer + n,s) else { return nil }
            address(m); a.x = num(m[4]); a.y = num(m[5]); a.value = num(m[6])
        case .release:
            guard let m = StudioPhrases.match(slot,s) else { return nil }
            address(m)
        case .visibility:
            guard let m = StudioPhrases.match(slot + #"\s+(隐藏|显示)"#,s) else { return nil }
            address(m); a.hint = m[4] == "隐藏" ? "hide" : "show"
        case .weld:
            let ends = #"形状\s*([0-9]{1,4})\s+(尾接头|尾接尾|头接头|头接尾)\s+形状\s*([0-9]{1,4})\s+容差\s*"#
            guard let m = StudioPhrases.match(target + ends + n,s),
                  let pair = VectorAuthoring.Ends.allCases.first(where:{ $0.title == m[3] }) else { return nil }
            a.target = m[1]; a.from = num(m[2]); a.hint = pair.rawValue; a.to = num(m[4]); a.value = num(m[5])
        case .draw:
            let style = #"(新建|追加)\s+(平滑|折线)\s+(闭合|开放)\s+填色\s*"# + hex + #"\s+描边\s*"# + hex
            guard let m = StudioPhrases.match(target + style + #"\s+宽\s*"# + n + #"\s+抽稀\s*"# + n + trace,s)
            else { return nil }
            a.target = m[1]; a.switchTo = m[2] == "新建" ? "new" : "append"
            a.shape = (m[3] == "平滑" ? "smooth" : "line") + (m[4] == "闭合" ? "Closed" : "Open")
            a.color = m[5] == "-" ? "" : m[5]; a.color2 = m[6] == "-" ? "" : m[6]
            a.size = num(m[7]); a.value = num(m[8]); a.text = points(m[9])
        case .move:
            let role = #"\s+(锚点|入柄|出柄)\s+(独立|对齐|镜像)\s+到\s*"#
            guard let m = StudioPhrases.match(slot + role + n + #"\s*[,，]\s*"# + n + clock,s),
                  let link = VectorAuthoring.Link.allCases.first(where: { $0.title == m[5] }) else { return nil }
            address(m); a.side = m[4] == "锚点" ? "anchor" : (m[4] == "入柄" ? "controlIn" : "controlOut")
            a.hint = link.rawValue; a.x = num(m[6]); a.y = num(m[7]); moment(m[8])
        case .split:
            guard let m = StudioPhrases.match(slot + #"\s+比例\s*"# + n,s) else { return nil }
            address(m); a.value = num(m[4])
        case .delete:
            guard let m = StudioPhrases.match(slot,s) else { return nil }
            address(m)
        case .curve:
            guard let m = StudioPhrases.match(slot + #"\s+强度\s*"# + n + clock,s) else { return nil }
            address(m); a.value = num(m[4]); moment(m[5])
        case .magnet:
            let mode = #"(?:形状\s*([0-9]{1,4})|网格)\s+(推动|恢复)\s+(平滑|线性|圆形|等强)\s+半径\s*"#
            guard let m = StudioPhrases.match(target + mode + n + #"\s+强度\s*"# + n + clock + trace,s),
                  let falloff = VectorAuthoring.Falloff.allCases.first(where:{ $0.title == m[4] })
            else { return nil }
            a.target = m[1]; a.from = m[2].isEmpty ? -1 : num(m[2])
            a.hint = m[3] == "推动" ? "push" : "restore"; a.side = falloff.rawValue
            a.size = num(m[5]); a.value = num(m[6]); moment(m[7]); a.text = points(m[8])
        }
        return kind.valid(a) ? a : nil
    }
}

extension StudioInk {
    /// Bounded coordinate readback lets the planner address an existing
    /// handle rather than guessing its position from an anchor count.
    private static func number(_ x:Double) -> String {
        if let i = Int(exactly:x) { return String(i) }
        return String(format:"%.4f",locale:Locale(identifier:"en_US_POSIX"),x)
    }
    private static func point(_ p:Vec2) -> String { "\(number(p.x)),\(number(p.y))" }
    private static func coordinates(_ l:Layer,at t:Double,shapes:Int,commands:Int) -> [String] {
        guard t.isFinite else { return [] }
        var lines = [String]()
        if let art = l.vectorArt(at:t,samplingPaint:false) {
            for (index,s) in art.shapes.prefix(shapes).enumerated() {
                let parts = s.commands.prefix(commands).enumerated().map { i,c -> String in
                    switch c {
                    case .move(let q): return "\(i)M \(point(q))"
                    case .line(let q): return "\(i)L \(point(q))"
                    case .quad(let a,let q): return "\(i)Q \(point(q)) in=\(point(a))"
                    case .cubic(let a,let b,let q): return "\(i)C \(point(q)) out=\(point(a)) in=\(point(b))"
                    case .close: return "\(i)Z"
                    }
                }
                var text = "形状\(index): " + parts.joined(separator:" · ") + (s.commands.count > commands ? " …" : "")
                if let hidden = s.hiddenAnchors { text += " · 面板隐藏锚点 \(hidden.prefix(16))" }
                if let slots = s.pointJunctions {
                    let pairs = slots.keys.sorted().prefix(16).map { "\($0)→J\(slots[$0] ?? 0)" }
                    text += " · 联动 " + pairs.joined(separator:",")
                }
                lines.append(text)
            }
            if art.shapes.count > shapes { lines.append("另有 \(art.shapes.count-shapes) 个形状未列出") }
        }
        if let cage = l.warpCage, let key = cage.sample(at:t) {
            let pins = key.controls.prefix(commands).enumerated().map { "\($0):\(point($1))" }
            lines.append("网格(-1) " + pins.joined(separator:" ") + (key.controls.count > commands ? " …" : ""))
        }
        return lines
    }
    static func readback(_ l:Layer,at t:Double) -> String {
        let lines = coordinates(l,at:t,shapes:4,commands:8)
        guard !lines.isEmpty else { return "" }
        let times = l.pointAnimation?.keys ?? []
        let clock = times.prefix(12).map { number($0.time) }.joined(separator:",")
        let keys = times.isEmpty ? "" : " · 节点帧 \(clock)" + (times.count > 12 ? " …" : "")
        return "\n局部坐标 @\(number(t))秒（出柄 out、入柄 in）\(keys)\n" + lines.joined(separator:"\n")
    }
    static func context(_ p:Project,at t:Double) -> [String] {
        let candidates = p.layers.filter { $0.kind == .vector || $0.warpCage != nil }
        func priority(_ l:Layer) -> Bool { l.hasPointKeys || l.tags.contains("stroke") || l.warpCage != nil }
        let ranked = candidates.filter(priority) + candidates.filter { !priority($0) }
        return ranked.prefix(3).compactMap { layer in
            let lines = coordinates(layer,at:t,shapes:1,commands:5)
            guard !lines.isEmpty else { return nil }
            return "vector_local_s=\(number(t)) layer=\(StudioDiscovery.label(layer.name)) " + lines.joined(separator:" ")
        }
    }
}


struct StudioWeightTransfer: StudioOperation {
    static let id = "weight_transfer"
    static let help = "请写「迁移权重 从 旧袖口 到 新袖口」，明确两个本机图层。"
    let rawValue = Self.id
    let title = "迁移权重"
    let spec = "Only on explicit 迁移权重 从 SOURCE 到 TARGET. target is the exact destination vector layer name or UUID; switchTo is the exact painted source layer name or UUID. Omit text on the same smooth skeleton. For explicitly mapped different rigs set text to comma-separated exact source=destination bone names, one entry per source bone. All mapped rest bones must align by a common resize, rotation and translation. Independent horizontal and vertical scale factors need two nonparallel rest bones. No shear or reflection. The destination may contain extra bones. Interpolate painted skin weights in bind space over the overlapping mesh area. Static, no keys, no implicit source or destination."
    let requiredNumbers: [ActionSpec.CodingKeys] = []

    func timed(_ mode:String) -> Bool { false }
    func requiresExactRequest(_ a:ActionSpec) -> Bool { true }
    func prerequisite(in p:Project) -> String? {
        p.layers.contains { $0.kind == .vector && $0.bindingMode == .smooth && $0.weightOverrides?.isEmpty == false }
            ? nil : "needs_painted_smooth_vector_layer"
    }

    private static func names(_ value:String) -> [(String,String)]? {
        let fields = value.split(separator:",",omittingEmptySubsequences:false)
        guard (2...60).contains(fields.count) else { return nil }
        var pairs = [(String,String)]()
        for field in fields {
            let pair = field.components(separatedBy:"=").map { $0.trimmingCharacters(in:.whitespaces) }
            guard pair.count == 2,pair.allSatisfy(StudioSuite.validName) else { return nil }
            pairs.append((pair[0],pair[1]))
        }
        return pairs
    }

    func valid(_ a:ActionSpec) -> Bool {
        guard a.preset == rawValue, StudioSuite.validName(a.target), StudioSuite.validName(a.switchTo),
              TargetResolver.normalize(a.target) != TargetResolver.normalize(a.switchTo),
              a.text.isEmpty || Self.names(a.text) != nil else { return false }
        var expected = ActionSpec()
        expected.preset = rawValue
        expected.target = a.target
        expected.switchTo = a.switchTo
        expected.text = a.text
        return expected == a
    }

    func apply(_ a:ActionSpec,at t:Double,in p:inout Project) -> (end:Double,status:String) {
        guard valid(a),let source = StudioActions.exactLayer(a.switchTo,in:p),
              let target = StudioActions.exactLayer(a.target,in:p) else { return (t,"bad weight transfer") }
        var mapping: [UUID:UUID]?
        if let names = Self.names(a.text) {
            var resolved = [UUID:UUID]()
            for (from,to) in names {
                guard let a = StudioActions.exactBone(from,in:p),let b = StudioActions.exactBone(to,in:p),
                      resolved.updateValue(b.id,forKey:a.id) == nil else { return (t,"bad weight transfer") }
            }
            mapping = resolved
        }
        do {
            let count = try p.transferSkinPaint(from:source.id,to:target.id,boneMap:mapping)
            return (t,"「\(source.name)」→「\(target.name)」迁移 \(count) 个顶点")
        } catch { return (t,"bad weight transfer: "+error.localizedDescription) }
    }

    func detail(_ a:ActionSpec,result:String) -> String { result }

    static func claims(_ source:String) -> Bool {
        source.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("迁移权重")
    }

    static func command(_ source:String) -> ActionSpec? {
        let name = #"([^;；/\r\n]{1,96}?)"#
        let phrase = #"迁移权重\s+从\s+"# + name + #"\s+到\s+"# + name
        let text = source.trimmingCharacters(in:.whitespacesAndNewlines)
        let split = text.range(of:#"\s+骨骼映射\s+"#,options:.regularExpression)
        let body = split.map { String(text[..<$0.lowerBound]) } ?? text
        guard let words = StudioPhrases.match(phrase,body) else { return nil }
        var action = ActionSpec()
        action.preset = id
        action.target = words[2].trimmingCharacters(in:.whitespaces)
        action.switchTo = words[1].trimmingCharacters(in:.whitespaces)
        if let split {
            action.text = text[split.upperBound...].replacingOccurrences(of:"，",with:",")
            guard names(action.text) != nil else { return nil }
        }
        return Self().valid(action) ? action : nil
    }
}
