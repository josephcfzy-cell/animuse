import SwiftUI

/// A device-local appearance choice, independent of document colors.
enum AnimuseAppearance: String, CaseIterable, Identifiable {
    static let storageKey = "animuse.appearance"
    case dark, light, system

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dark: return "深色"
        case .light: return "浅色"
        case .system: return "跟随系统"
        }
    }
    var symbol: String {
        switch self {
        case .dark: return "moon.fill"
        case .light: return "sun.max"
        case .system: return "circle.lefthalf.filled"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

/// Presentation boundaries inherit the actual window appearance, never set a
/// competing preferredColorScheme. This also keeps UIKit-backed control tint
/// in sync when switching from an explicit appearance to the system.
private struct AnimuseAppearanceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.tint(Theme.controlTint(colorScheme))
    }
}

/// The window is the only owner of the override. .unspecified explicitly
/// restores the scene's system appearance, including live system changes.
/// Do not infer the system scheme from an already overridden SwiftUI view.
private struct AnimuseWindowAppearance: UIViewRepresentable {
    let appearance: AnimuseAppearance

    final class Probe: UIView {
        var desired: UIUserInterfaceStyle = .unspecified

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            guard let window, window.overrideUserInterfaceStyle != desired else { return }
            window.overrideUserInterfaceStyle = desired
        }
    }

    func makeUIView(context: Context) -> Probe {
        let view = Probe(frame: .zero)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        switch appearance {
        case .system: view.desired = .unspecified
        case .light: view.desired = .light
        case .dark: view.desired = .dark
        }
        view.apply()
    }
}

private struct AnimuseWindowAppearanceModifier: ViewModifier {
    @AppStorage(AnimuseAppearance.storageKey) private var appearance = AnimuseAppearance.system

    func body(content: Content) -> some View {
        content.background {
            AnimuseWindowAppearance(appearance: appearance)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

enum Theme {
    // Dynamic UIColor providers resolve against each window's own traits.
    // Never gray out project artwork, swatches or technical color overlays.
    private static func uiRGB(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func adaptive(dark: UInt32, light: UInt32) -> Color {
        let darkColor = uiRGB(dark), lightColor = uiRGB(light)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }

    static let background = adaptive(dark: 0x090909, light: 0xF4F4F4)
    static let panel = adaptive(dark: 0x141414, light: 0xEAEAEA)
    static let card = adaptive(dark: 0x202020, light: 0xFFFFFF)
    static let cardHighlight = adaptive(dark: 0x303030, light: 0xDCDCDC)
    static let accent = adaptive(dark: 0xF4F4F4, light: 0x171717)
    static let onAccent = adaptive(dark: 0x111111, light: 0xFFFFFF)

    /// Native UIKit-backed controls can resolve a dynamic UIColor against a
    /// different presentation trait. Give tint a concrete color for this view.
    static func controlTint(_ scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? 0xF4F4F4 : 0x171717)
    }
    static let blue = adaptive(dark: 0xD2D2D2, light: 0x3F3F3F)
    static let green = adaptive(dark: 0xE5E5E5, light: 0x303030)
    static let red = adaptive(dark: 0xFF6961, light: 0xB42318)
    static let purple = adaptive(dark: 0xC4C4C4, light: 0x525252)
    static let text = adaptive(dark: 0xF5F5F5, light: 0x141414)
    static let secondary = adaptive(dark: 0xB3B3B3, light: 0x626262)
    static let stroke = text.opacity(0.15)
    static let playhead = accent
    static let checkerBase = adaptive(dark: 0x333333, light: 0xDADADA)
    static let checkerHighlight = adaptive(dark: 0x424242, light: 0xEEEEEE)

    static let workspaceBackdrop = LinearGradient(
        colors: [adaptive(dark: 0x1C1C1C, light: 0xFFFFFF), background,
                 adaptive(dark: 0x101010, light: 0xEAEAEA)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let panelBackdrop = LinearGradient(
        colors: [adaptive(dark: 0x1E1E1E, light: 0xFFFFFF), panel],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let glassRim = LinearGradient(
        colors: [adaptive(dark: 0xFFFFFF, light: 0xFFFFFF).opacity(0.72),
                 text.opacity(0.07), text.opacity(0.17)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    // Data-only live tint remains neutral and legible in both modes.
    static func monochromeAccent(_ hex: String, scheme: ColorScheme? = nil) -> Color {
        let c = HexColor.parse(hex)
        let luminance = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        let darkLevel = max(0.72, min(1.0, luminance))
        let lightLevel = max(0.06, min(0.28, 1 - luminance))
        let darkRGB = UInt32((darkLevel * 255).rounded()) * 0x010101
        let lightRGB = UInt32((lightLevel * 255).rounded()) * 0x010101
        if let scheme { return Color(hex: scheme == .dark ? darkRGB : lightRGB) }
        return adaptive(dark: darkRGB, light: lightRGB)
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
            .overlay(shape.strokeBorder(Theme.text.opacity(contrast == .increased ? 0.52 : 0.18)))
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
    func animuseAppearance() -> some View { modifier(AnimuseAppearanceModifier()) }
    func animuseWindowAppearance() -> some View { modifier(AnimuseWindowAppearanceModifier()) }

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
            .foregroundStyle(selected ? Theme.onAccent : Theme.text)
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
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.checkerBase))
            var highlights = Path()
            var offset: CGFloat = 0
            for y in stride(from: CGFloat.zero, to: size.height, by: tile) {
                for x in stride(from: offset, to: size.width, by: tile * 2) {
                    highlights.addRect(CGRect(x: x, y: y, width: tile, height: tile))
                }
                offset = tile - offset
            }
            ctx.fill(highlights, with: .color(Theme.checkerHighlight))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
