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
    static let secondary = Color.white.opacity(0.55)
    static let stroke = Color.white.opacity(0.08)

    static func bone(_ hex: String) -> Color {
        let c = HexColor.parse(hex)
        return Color(red: c.r, green: c.g, blue: c.b)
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
            let s: CGFloat = 12
            var x: CGFloat = 0
            var row = 0
            while x < size.width {
                var y: CGFloat = 0
                var col = 0
                while y < size.height {
                    let shade = (row + col) % 2 == 0
                    ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(Color(white: shade ? 0.26 : 0.20)))
                    y += s; col += 1
                }
                x += s; row += 1
            }
        }
        .allowsHitTesting(false)
    }
}
