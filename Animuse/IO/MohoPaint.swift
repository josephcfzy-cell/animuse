import Foundation
import CoreFoundation

/// v1041 official course data (Kusi) uses a UUID, not the older name.
/// Implement only the witnessed primary slot. An explicit local width
/// always wins. Do not guess newer/dual selectors or brush definitions.
extension MohoReader {
    static func styleFlag(_ value:Any?, _ expected:Bool) -> Bool {
        guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return false }
        return n.boolValue == expected
    }

    static func primaryWidthOwner(_ raw:Obj, localOverride:Bool = false) -> UUID? {
        guard styleFlag(raw["has_outline"],true), let local = raw["style"] as? Obj,
              styleFlag(local["define_line_width"],localOverride),
              let selector = raw["inherited_style_uuid"] as? String, let id = UUID(uuidString:selector),
              raw.allSatisfy({ key,value in
                  !key.hasPrefix("inherited_style") || key == "inherited_style_uuid" || value as? String == ""
              }) else { return nil }
        return id
    }

    static func primaryWidthStyle(_ record:Obj, height:Double) -> SharedStyle? {
        guard record["type"] as? String == "Style",
              let uuid = record["uuid"] as? String, let id = UUID(uuidString:uuid),
              let name = record["name"] as? String, SharedStyle.validName(name),
              styleFlag(record["define_line_width"],true),
              let n = record["line_width"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              (0...2).contains(n.doubleValue),
              (0.01...512).contains(n.doubleValue*height) else { return nil }
        return SharedStyle(mohoWidth:id,name:name,width:n.doubleValue*height)
    }
}


/// The exchange stores a uniform color as a *pair* of matching paint stops
/// so it stays editable with the same inspector and AI paint commands. A
/// genuine non-uniform gradient never passes this check.
extension MohoReader {
    static func uniformPaint(_ hex: String) -> Gradient {
        Gradient(stops:[.init(offset:0,hex:hex),.init(offset:1,hex:hex)],
                 start:Vec2(0,0.5), end:Vec2(1,0.5))
    }

    struct ColorSeries {
        var r, g, b, a: Series
        init(_ raw: Obj) throws {
            guard let colors = raw["val"] as? [Obj], !colors.isEmpty else { throw Problem.malformed }
            r = try Series(raw,"r",limit:1.001)
            g = try Series(raw,"g",limit:1.001)
            b = try Series(raw,"b",limit:1.001)
            if colors.allSatisfy({ $0["a"] == nil }) { a = try Series(nil,fallback:1) }
            else { a = try Series(raw,"a",limit:1.001) }
        }
        func color(_ t: Int) -> String {
            HexColor.format(r:r.at(t),g:g.at(t),b:b.at(t),a:a.at(t))
        }
    }

    func readFill(_ raw: Obj, into shape: inout VectorShape, share name: String?) throws {
        guard let pairs = raw["val"] as? [Obj], pairs.count > 1 || name != nil else { return }
        let c = try ColorSeries(raw)
        // A setup swatch followed by a single first-frame override is
        // visually constant throughout playback. Keep the editable flat
        // color: manufacturing a gradient changes antialiasing and SVG
        // coverage even when both of its stops have identical RGB values.
        if name == nil, c.r.frames == [0,first] {
            shape.fillHex = c.color(first)
            return
        }
        let base = Self.uniformPaint(c.color(0))
        var times = Set<Int>()
        if c.r.frames.count > 1 {
            c.r.addFrames(&times, first, last)
            times.insert(first)
        }
        guard times.count <= 512 else {
            notes.insert("纯色轨超过本地 512 键限制，仅保留首帧。")
            shape.fillHex = c.color(first); return
        }
        keysLeft -= times.count
        guard keysLeft >= 0 else { throw Problem.limit }
        let keys = times.sorted().map { PaintKey(time:seconds($0),gradient:Self.uniformPaint(c.color($0))) }
        var style = PaintStyle(name:name ?? "",base:base,keys:keys)
        if !style.name.isEmpty {
            if let existing = importedPaint[style.name], existing != style {
                notes.insert("同名共享样式不一致，已转为独立颜色轨。"); style.name = ""
            } else { importedPaint[style.name] = style }
        }
        shape.fillHex = c.color(first)
        shape.gradient = base
        shape.paintStyle = style
        if !keys.isEmpty { notes.insert("纯色动画保留为双同色标的可编辑样式，帧间 RGBA 线性近似。") }
    }
}

extension MohoWriter {
    func writeFill(_ shape: VectorShape) throws -> Obj {
        let solid = MohoPreflight.isSolidPaint(shape)
        let base = solid ? shape.gradient?.fromHex ?? shape.fillHex : shape.fillHex
        func value(_ hex: String) -> Obj {
            let c = HexColor.parse(hex)
            return ["r": c.r, "g": c.g, "b": c.b, "a": max(0, min(1, c.a * shape.opacity))]
        }
        guard solid, let paint = shape.paintStyle, !paint.keys.isEmpty else { return fixed("Color",value(base)) }
        var frames = Set([0,1])
        for k in paint.keys { frames.insert(try frame(k.time)) }
        samplesLeft -= frames.count
        guard samplesLeft >= 0 else { throw Problem.limit }
        let times = frames.sorted()
        return channel("Color",times,times.map { value($0 == 0 ? base : paint.sample(at:seconds($0)).fromHex) })
    }
}
