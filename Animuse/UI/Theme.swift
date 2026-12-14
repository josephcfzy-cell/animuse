import SwiftUI

enum Theme {
    static let background = Color(hex: 0x0E0E10)
    static let panel = Color(hex: 0x17171A)
    static let card = Color(hex: 0x222226)
    static let cardHighlight = Color(hex: 0x2C2C31)
    static let accent = Color(hex: 0xFF9F0A)
    static let blue = Color(hex: 0x5AC8FA)
    static let green = Color(hex: 0x30D158)
    static let red = Color(hex: 0xFF453A)
    static let purple = Color(hex: 0xBF5AF2)
    static let text = Color.white.opacity(0.92)
    static let secondary = Color.white.opacity(0.68)
    static let stroke = Color.white.opacity(0.08)

    static func bone(_ hex: String) -> Color {
        let c = HexColor.parse(hex)
        return Color(red: c.r, green: c.g, blue: c.b)
    }
}

// Keep the editor, keyboard focus and gestures alive as accessibility settings
// change. Only the background swaps materials, never the content subtree.
private struct AnimuseGlassSurface: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var opaque: Bool { reduceTransparency || contrast == .increased }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var solidBackground: some View {
        shape.fill(Theme.card)
            .overlay(shape.strokeBorder(Color.white.opacity(contrast == .increased ? 0.52 : 0.18)))
            .allowsHitTesting(false)
    }

    private func legacy(_ content: Content) -> some View {
        content.background {
            if opaque {
                solidBackground
            } else {
                shape.fill(Material.regular)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.14)))
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .background { if opaque { solidBackground } }
                .glassEffect(opaque ? .identity : .regular, in: shape)
        } else {
            legacy(content)
        }
        #else
        legacy(content)
        #endif
    }
}

extension View {
    /// Apply after sizing and padding. Use on control groups, not on the artwork.
    func animuseGlass(cornerRadius: CGFloat = 22) -> some View {
        modifier(AnimuseGlassSurface(cornerRadius: cornerRadius))
    }
}

struct AnimuseGlassGroup<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 6, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    @ViewBuilder
    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// One glass surface per strip. Selection also changes the outline, text
/// weight and VoiceOver trait, so it does not rely on color alone.
struct EditorChoiceLabel: View {
    let title: String
    let icon: String
    let selected: Bool
    let count: Int
    @ScaledMetric(relativeTo: .caption2) private var minimumWidth: CGFloat = 44

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.subheadline)
            Text(title).font(.caption2).lineLimit(1)
        }
        .fontWeight(selected ? .bold : .medium)
        .foregroundStyle(selected ? Theme.accent : Theme.text)
        .frame(minHeight: 44)
        .containerRelativeFrame(.horizontal) { length, _ in
            max(44, minimumWidth, floor(length / CGFloat(max(1, count))))
        }
        .background {
            if selected {
                let pill = RoundedRectangle(cornerRadius: 18, style: .continuous)
                pill.fill(Theme.accent.opacity(0.16))
                    .overlay(pill.strokeBorder(Theme.accent.opacity(0.6)))
                    .padding(1)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
    init(hexString: String) {
        let c = HexColor.parse(hexString)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return HexColor.format(r: Double(r), g: Double(g), b: Double(b), a: Double(a))
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }
}

struct Chip: View {
    var text: String
    var icon: String? = nil
    var selected = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.caption) }
                Text(text).font(.caption)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(selected ? Theme.accent.opacity(0.25) : Theme.card))
            .overlay(Capsule().stroke(selected ? Theme.accent : Theme.stroke, lineWidth: 1))
            .foregroundStyle(selected ? Theme.accent : Theme.text)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Label2: View {
    var text: String
    var body: some View {
        Text(text).font(.caption).foregroundStyle(Theme.secondary)
    }
}

struct Divider2: View {
    var body: some View { Rectangle().fill(Theme.stroke).frame(height: 1) }
}

struct Checkerboard: View {
    var body: some View {
        Canvas { ctx, size in
            // Two fills instead of a separate drawing operation per square.
            let tile: CGFloat = 12
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.20)))
            var highlights = Path()
            var offset: CGFloat = 0
            for y in stride(from: CGFloat.zero, to: size.height, by: tile) {
                for x in stride(from: offset, to: size.width, by: tile * 2) {
                    highlights.addRect(CGRect(x: x, y: y, width: tile, height: tile))
                }
                offset = tile - offset
            }
            ctx.fill(highlights, with: .color(Color(white: 0.26)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
