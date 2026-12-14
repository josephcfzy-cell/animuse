import Foundation

enum TraceTintEdit {
    enum Edit {
        case set(side:TraceAppearance.Side,color:String,opacity:Double)
        case reset(side:TraceAppearance.Side)
    }
    struct InvalidStyle:LocalizedError {
        var errorDescription:String? {"请使用 #RRGGBB 颜色和 0–100% 不透明度。"}
    }
    static func apply(_ edit:Edit,in p:inout Project)throws {
        var style=p.traceAppearance ?? TraceAppearance()
        switch edit {
        case let .set(side,color,opacity):
            let x=TraceAppearance.Style(color:color.uppercased(),opacity:opacity)
            guard x.valid else {throw InvalidStyle()}
            style[side]=x
        case let .reset(side):style[side]=nil
        }
        p.traceAppearance=(style.past==nil && style.future==nil) ? nil:style
    }
}

extension TraceAppearance {
    /// Portable specification consumed directly by the Metal editor's tint.
    /// Preserves the original legacy RGB factors when no override is set.
    static func tint(_ style:TraceAppearance?,side:Side,defaultOpacity:Double,distance:Int)->SIMD4<Float> {
        let original = side == .past ? SIMD3<Float>(1,0.55,0.55) : SIMD3<Float>(0.6,0.85,1)
        let fallback=defaultOpacity.isFinite ? max(0.05,min(1,defaultOpacity)) : 0.3
        let falloff:Double = distance == 1 ? 1:0.55
        guard let saved=style?[side],saved.valid else { return SIMD4(original,Float(fallback*falloff)) }
        let c=HexColor.parse(saved.color)
        return SIMD4(Float(c.r),Float(c.g),Float(c.b),Float(saved.opacity*falloff))
    }
}
