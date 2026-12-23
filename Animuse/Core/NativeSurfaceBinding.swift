import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Places trusted, locally generated material paint beside its *authored* editable surface.
/// The user/model supplies IDs, never mask geometry, insertion offsets or expanded material XML.
enum NativeSurfaceBinding {
    struct Invalid: LocalizedError {
        let reason: String
        init(_ message: String) { reason = message }
        var errorDescription: String? { reason }
    }
    private struct Field: CodingKey {
        let stringValue: String
        init?(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { return nil }
    }
    struct Binding: Codable, Equatable {
        let recipe, target: String
        enum CodingKeys: String, CodingKey { case recipe, target }
        init(recipe: String, target: String) { self.recipe = recipe; self.target = target }
        init(from decoder: Decoder) throws {
            let raw = try decoder.container(keyedBy: Field.self)
            guard Set(raw.allKeys.map(\.stringValue)) == ["recipe","target"] else {
                throw Invalid("材质绑定仅接受 recipe 与 target 两个 ID。")
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let r = try c.decode(String.self, forKey: .recipe), t = try c.decode(String.self, forKey: .target)
            guard NativeSurfaceBinding.key(r), NativeSurfaceBinding.key(t), r != t else {
                throw Invalid("材质绑定需要两个不同的合法 ID。")
            }
            self.init(recipe: r, target: t)
        }
    }

    static func clipID(for target: String) -> String { "native-surface-" + target }
    private static func key(_ x: String) -> Bool {
        let s = x.utf8
        return (1...40).contains(s.count) && s.first.map { (97...122).contains($0) } == true &&
            s.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }
    private static func opaqueRGB(_ x: String) -> Bool {
        let s = x.utf8
        return s.count == 7 && s.first == 35 && s.dropFirst().allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }

    /// Only neutral, opaque, solid fill silhouettes in absolute canvas space. Never approximate an
    /// independently transformed, stroked, translucent, clipped or multipart surface by a box.
    private static func silhouette(_ tag: String, _ a: [String:String]) throws -> (shape:String, commands:Int) {
        let common: Set<String> = ["id","data-name","data-role","fill","stroke","opacity","fill-opacity"]
        guard let fill = a["fill"], opaqueRGB(fill), a["stroke"] == nil || a["stroke"] == "none",
              ["opacity","fill-opacity"].allSatisfy({ a[$0].map { Double($0) == 1 } ?? true }) else {
            throw Invalid("绑定目标需使用不透明 #RRGGBB 实色填充且无描边。将轮廓线另置于后面的图层。")
        }
        let fields: [String]
        switch tag {
        case "path": fields = ["d"]
        case "polygon": fields = ["points"]
        case "rect": fields = ["x","y","width","height"]
        case "circle": fields = ["cx","cy","r"]
        case "ellipse": fields = ["cx","cy","rx","ry"]
        default: throw Invalid("绑定对象必须是单个有面积的直系矢量形状，而不是组、线、引用或资源。")
        }
        guard Set(a.keys).isSubset(of: common.union(fields)) else {
            throw Invalid("绑定对象不支持变换、蒙版、样式或圆角矩形。请用画布坐标的闭合 path 描述轮廓。")
        }
        // We keep actual authored path commands/control points, not a sampled polygon.
        if tag == "path" {
            guard let d = a["d"], d.utf8.count <= 32768, SVGScene.validMorph(d),
                  let last = d.trimmingCharacters(in:.whitespacesAndNewlines).last, last == "Z" || last == "z" else {
                throw Invalid("表面 path 必须是单一、显式闭合且可编辑的轮廓（不含 A 弧指令）。")
            }
        } else if tag == "polygon" {
            guard let p = a["points"], p.utf8.count <= 32768, let values = SVGScene.Motion.numbers(p),
                  (6...8192).contains(values.count), values.count.isMultiple(of: 2) else {
                throw Invalid("无效的多边形表面。")
            }
        } else {
            for field in fields {
                let positive = ["width","height","r","rx","ry"].contains(field)
                if let v = a[field] {
                    guard let n = SVGParser.finite(Double(v)), !positive || n > 0 else { throw Invalid("无效或退化的几何表面。") }
                } else if positive { throw Invalid("表面缺少必要尺寸。") }
            }
        }
        // Re-emit numeric geometry alone (never markup, identifiers, style or model URLs).
        var attrs = ""
        for field in fields {
            if let value = a[field] {
                guard !value.contains("\""), !value.contains("'"), !value.contains("&"),
                      !value.contains("<"), !value.contains(">") else { throw Invalid("无效的几何属性。") }
                attrs += " " + field + "=\"" + value + "\""
            }
        }
        let cmds = SVGParser.shapeCommands(tag:tag,attrs:attrs)
        guard (3...4096).contains(cmds.count), cmds.last == .close,
              cmds.filter({ if case .move = $0 { return true }; return false }).count == 1,
              cmds.filter({ $0 == .close }).count == 1,
              !VectorArt.computeBounds([VectorShape(fillHex:"#FFFFFF",commands:cmds)]).isEmpty,
              nonzeroArea(cmds) else { throw Invalid("只可绑定单一闭合且面积非零的表面。") }
        return ("<" + tag + attrs + "/>",cmds.count)
    }

    /// Exact signed area integral of line/quadratic/cubic polynomials (up to FP round-off).
    /// Express each segment relative to the first contour point to avoid cancellation for small marks far off-center.
    private static func nonzeroArea(_ cmds: [PathCommand]) -> Bool {
        func cross(_ a: Vec2, _ b: Vec2) -> Double { a.x*b.y - a.y*b.x }
        var origin = Vec2.zero, at = Vec2.zero, area = 0.0 // doubled area
        func integrate(_ q: [Vec2]) {
            for i in q.indices {
                for j in 1..<q.count where i != j { area += Double(j) * cross(q[i],q[j]) / Double(i+j) }
            }
        }
        for e in cmds {
            switch e {
            case .move(let p): origin=p; at = .zero
            case .line(let p):
                let b=p-origin; area += cross(at,b); at=b
            case .quad(let c,let p):
                let b=c-origin,d=p-origin
                integrate([at,(b-at)*2,at-b*2+d]); at=d
            case .cubic(let c1,let c2,let p):
                let b=c1-origin,c=c2-origin,d=p-origin
                integrate([at,(b-at)*3,(at-b*2+c)*3,d-c*3+b*3-at]); at=d
            case .close: break
            }
        }
        return area.isFinite && abs(area) > 0.0001
    }

    // XMLParser is authoritative for names, attributes, encoding, structure, and nesting. This
    // quote-aware byte index only maps its element events to exact source spans: no reserialization
    // of authored bodies, no regex insertion after the wrong closing tag or text in an attribute.
    private struct Token { let start, end: Int; let close, empty: Bool }
    private static func tokens(_ b: [UInt8]) throws -> [Token] {
        var out: [Token] = [], i = 0
        while i < b.count {
            guard b[i] == 60 else { i += 1; continue }
            let start = i; i += 1
            guard i < b.count, b[i] != 33, b[i] != 63 else { throw Invalid("原画不可包含声明或处理指令。") }
            let closing = b[i] == 47; var q: UInt8 = 0
            while i < b.count {
                let c = b[i]
                if q != 0 { if c == q { q = 0 } }
                else if c == 34 || c == 39 { q = c }
                else if c == 62 { break }
                else if c == 60 { throw Invalid("原画标记无效。") }
                i += 1
            }
            guard i < b.count, out.count < 8192 else { throw Invalid("原画标记或预算无效。") }
            out.append(.init(start:start,end:i+1,close:closing,empty:!closing && b[i-1] == 47)); i += 1
        }
        return out
    }
    private final class Reader: NSObject, XMLParserDelegate {
        let tags: [Token], targets: Set<String>
        var cursor = 0, stack: [(Token,String?)] = [], ids = Set<String>(), rootSeen = false
        var locations: [String:(end:Int,shape:String,commands:Int)] = [:], rootClose: Token?, failure: Error?
        init(_ ts: [Token], _ wanted: Set<String>) { tags=ts;targets=wanted }
        func parser(_ p: XMLParser, didStartElement tag: String, namespaceURI: String?, qualifiedName: String?,
                    attributes a: [String:String] = [:]) {
            do {
                guard cursor < tags.count, !tags[cursor].close, stack.count < 32, a.count <= 60 else { throw Invalid("无效的材质表面层级。") }
                if stack.isEmpty {
                    guard !rootSeen, tag == "g", Set(a.keys).isSubset(of:["id","data-name","data-role"]) else {
                        throw Invalid("绑定要求外层 g 只带 id/data-name/data-role。")
                    }
                    rootSeen=true
                } else if stack.last?.1 != nil { throw Invalid("材质目标不可含子元素。") }
                if let id=a["id"], !ids.insert(id).inserted { throw Invalid("同组的表面 ID 必须唯一。") }
                let binding=a["id"].flatMap{targets.contains($0) ? $0:nil}
                if let id=binding {
                    guard stack.count == 1 else {throw Invalid("绑定目标 "+id+" 必须是当前原画组的直接子形状。")}
                    let s=try NativeSurfaceBinding.silhouette(tag,a); locations[id]=(0,s.shape,s.commands)
                }
                stack.append((tags[cursor],binding));cursor+=1
            } catch { failure=error; p.abortParsing() }
        }
        func parser(_ p: XMLParser, didEndElement tag: String, namespaceURI: String?, qualifiedName: String?) {
            guard failure == nil else { return }
            guard let (start,id)=stack.popLast() else {failure=Invalid("原画结构不正确。");p.abortParsing();return}
            var last=start
            if !start.empty {
                guard cursor < tags.count, tags[cursor].close else {failure=Invalid("无法定位目标结束标记。");p.abortParsing();return}
                last=tags[cursor];cursor+=1
            }
            if let id, let match=locations[id] {locations[id]=(last.end,match.shape,match.commands)}
            if stack.isEmpty {rootClose=last}
        }
        func parser(_ p: XMLParser, foundCharacters text: String) {
            guard text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {failure=Invalid("原画不可包含嵌入文字。");p.abortParsing();return}
        }
    }

    /// 'marks' are trusted CONTENTS returned by the native, bounded paint expanders, never parsed
    /// from a client's expanded cache. Definitions returned here belong in a <defs> child of <svg>.
    /// Marks on one target retain recipe order. All previously and subsequently drawn siblings keep
    /// their byte content and z-order. Unbound marks retain their existing group-top behavior.
    static func paint(svg: String, marks: [(id:String,content:String)], bindings: [Binding]) throws -> (svg:String,definitions:String) {
        let limit=192*1024
        guard svg.utf8.count<=65536, marks.count<=8, bindings.count<=marks.count,
              !svg.contains("&"), !svg.utf8.contains(0) else { throw Invalid("材质绑定超过单组预算或含不支持的实体。") }
        let ids=Set(marks.map(\.id)), targets=Set(bindings.map(\.target)), assigned=Set(bindings.map(\.recipe))
        guard ids.count==marks.count, assigned.count==bindings.count, assigned.isSubset(of:ids),
              ids.isDisjoint(with:targets), ids.allSatisfy(key), targets.allSatisfy(key) else {
            throw Invalid("绑定的配方不存在、名称不合法、重复绑定或与表面重名。")
        }
        let raw=[UInt8](svg.utf8), reader=try Reader(tokens(raw),targets)
        let xml=XMLParser(data:Data(raw)); xml.shouldResolveExternalEntities=false; xml.delegate=reader
        let parsed=xml.parse()
        if let e=reader.failure {throw e}
        guard parsed, xml.parserError==nil, reader.stack.isEmpty, reader.cursor==reader.tags.count,
              let root=reader.rootClose, Set(reader.locations.keys)==targets else {
            throw Invalid("原画片段无效，或绑定的表面已删除/重命名。")
        }
        let clips=Set(targets.map(clipID(for:)))
        guard reader.ids.isDisjoint(with:ids), reader.ids.isDisjoint(with:clips), clips.isDisjoint(with:ids) else {
            throw Invalid("材质、内置蒙版和原画元素的 ID 不得冲突。")
        }
        let owner=Dictionary(uniqueKeysWithValues:bindings.map{($0.recipe,$0.target)})
        var perTarget=[String:String](), floating="", work=raw.count, maskWork=0
        for mark in marks {
            guard !mark.content.isEmpty, mark.content.utf8.count<=limit else { throw Invalid("原生材质为空或展开超限。") }
            work+=mark.content.utf8.count+mark.id.utf8.count+13
            guard work<=limit else { throw Invalid("单组材质展开超过 192 KiB。") }
            let wrap="<g id=\""+mark.id+"\">"+mark.content+"</g>"
            if let t=owner[mark.id], let surface=reader.locations[t] {
                // Each editable leaf may need a copy of its stencil during portable frame export.
                // Bounding original markup alone does not bound repeated evaluation of a large clip.
                // Count tag openings conservatively (including closing tags for nonempty elements).
                maskWork += surface.commands * mark.content.utf8.reduce(0) { $0 + ($1 == 60 ? 1 : 0) }
                guard maskWork<=131_072 else {throw Invalid("单组轮廓复杂度乘材质图层数过高。请简化轮廓或减少细节。")}
                perTarget[t,default:""]+=wrap
            } else {floating+=wrap}
        }
        // Stable definition order independent of Dictionary order or the input binding list order.
        let sorted=targets.sorted{reader.locations[$0]!.end<reader.locations[$1]!.end}
        var defs="", insertions=[(Int,String)]()
        for target in sorted {
            let (end,shape,_)=reader.locations[target]!, clip=clipID(for:target)
            let def="<clipPath id=\""+clip+"\" clipPathUnits=\"userSpaceOnUse\">"+shape+"</clipPath>"
            let pre="<g clip-path=\"url(#"+clip+")\">"
            work+=def.utf8.count+pre.utf8.count+4
            guard work<=limit else {throw Invalid("单组材质及轮廓超过 192 KiB。")}
            defs+=def; insertions.append((end,pre+(perTarget[target] ?? "")+"</g>"))
        }
        // Empty self-closing root is possible only for unbound legacy paint.
        if root.empty && !floating.isEmpty {
            let result=String(decoding:raw[..<(root.end-2)],as:UTF8.self)+">"+floating+"</g>"+String(decoding:raw[root.end...],as:UTF8.self)
            guard result.utf8.count+defs.utf8.count<=limit else {throw Invalid("单组材质展开超过 192 KiB。")}
            return (result,defs)
        }
        if !floating.isEmpty {insertions.append((root.start,floating))}
        var out="",last=0
        for (at,ink) in insertions {
            guard last<=at,at<=raw.count else {throw Invalid("材质插入顺序无效。")}
            out+=String(decoding:raw[last..<at],as:UTF8.self)+ink;last=at
        }
        out+=String(decoding:raw[last...],as:UTF8.self)
        guard out.utf8.count+defs.utf8.count<=limit else {throw Invalid("单组材质展开超过 192 KiB。")}
        return (out,defs)
    }
}
