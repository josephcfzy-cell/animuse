import SwiftUI

enum Theme {
    // Neutral chrome only. Project artwork, swatches, editorial labels and
    // technical color overlays remain true to their original colors.
    static let background = Color(hex: 0x090909)
    static let panel = Color(hex: 0x141414)
    static let card = Color(hex: 0x202020)
    static let cardHighlight = Color(hex: 0x303030)
    static let accent = Color(hex: 0xF4F4F4)
    static let blue = Color(hex: 0xD2D2D2)
    static let green = Color(hex: 0xE5E5E5)
    static let red = Color(hex: 0xFF6961) // explicit destructive/error cue
    static let purple = Color(hex: 0xC4C4C4)
    static let text = Color(hex: 0xF5F5F5)
    static let secondary = Color(hex: 0xB3B3B3)
    static let stroke = Color.white.opacity(0.13)
    static let playhead = Color.white

    static let workspaceBackdrop = LinearGradient(
        colors: [Color(hex: 0x1C1C1C), background, Color(hex: 0x101010)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let panelBackdrop = LinearGradient(
        colors: [Color(hex: 0x1E1E1E), panel],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let glassRim = LinearGradient(
        colors: [.white.opacity(0.30), .white.opacity(0.07), .white.opacity(0.17)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    // Existing Live Config files are still valid. Convert only the interface
    // accent to neutral luminance; never transform colors in the project.
    static func monochromeAccent(_ hex: String) -> Color {
        let c = HexColor.parse(hex)
        let level = max(0.72, min(1.0, 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b))
        return Color(red: level, green: level, blue: level)
    }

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
                    .overlay(shape.fill(LinearGradient(
                        colors: [.white.opacity(0.065), .black.opacity(0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .overlay(shape.strokeBorder(Theme.glassRim, lineWidth: 1))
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
                .overlay {
                    if !opaque {
                        shape.strokeBorder(Theme.glassRim, lineWidth: 0.75)
                            .allowsHitTesting(false)
                    }
                }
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
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.panelBackdrop)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Theme.stroke, lineWidth: 1)
                    }
                    .allowsHitTesting(false)
            }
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
            .foregroundStyle(selected ? Color.black : Theme.text)
            .background(Capsule().fill(selected ? Theme.accent : Theme.card))
            .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: 1))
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
