import SwiftUI

struct GeometryPresetSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let document: UUID
    let revision: Int

    @State private var kind: GeometryPreset.Kind = .rectangle
    @State private var name = ""
    @State private var x: Double
    @State private var y: Double
    @State private var width: Double = 220
    @State private var height: Double = 140
    @State private var fill = "#FFB85C"
    @State private var stroke = "#221B2D"
    @State private var strokeWidth: Double = 4
    @State private var count: Int = 5
    @State private var detail: Double = 0.45
    @State private var lockAspect = false
    @State private var outline = true
    @State private var warning: String?

    init(project: Project, document: UUID, revision: Int) {
        self.document = document
        self.revision = revision
        _x = State(initialValue: project.canvasWidth / 2)
        _y = State(initialValue: project.canvasHeight / 2)
    }

    private var spec: GeometryPreset.Spec {
        .init(kind: kind, name: name, center: Vec2(x, y), width: width, height: lockAspect ? width : height,
              fillHex: fill, strokeHex: (outline || kind.isOpen) ? stroke : nil,
              strokeWidth: strokeWidth, count: count, detail: detail)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本形状") {
                    Picker("形状", selection: $kind) {
                        ForEach(GeometryPreset.Kind.allCases) { choice in Text(choice.title).tag(choice) }
                    }.accessibilityIdentifier("geometry.kind")
                    TextField("图层名称（可选）", text: $name)
                        .accessibilityIdentifier("geometry.name")
                    preview
                }
                Section("尺寸与位置 · 像素") {
                    number("中心 X", $x)
                    number("中心 Y", $y)
                    number("宽度", $width)
                    Toggle("等宽高", isOn: $lockAspect)
                    if !lockAspect { number("高度", $height) }
                    if let range = kind.countRange {
                        Stepper("\(kind == .spiral ? "圈数" : "边数／尖角")：\(count)", value: $count, in: range)
                    }
                    if kind == .star || kind == .arrow {
                        number(kind == .star ? "内半径比例" : "箭杆比例", $detail)
                    }
                }
                Section("外观") {
                    if !kind.isOpen {
                        TextField("填色 · #RRGGBB", text: $fill).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        Toggle("描边", isOn: $outline)
                    }
                    if kind.isOpen || outline {
                        TextField("描边 · #RRGGBB", text: $stroke).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        number("笔宽", $strokeWidth)
                    }
                }
                if let warning {
                    Text(warning).foregroundStyle(.red).accessibilityIdentifier("geometry.error")
                }
            }
            .navigationTitle("可编辑几何形状")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: kind) { _, selected in
                if let range = selected.countRange { count = max(range.lowerBound, min(range.upperBound, count)) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("插入") { commit() }.accessibilityIdentifier("geometry.insert")
                }
            }
        }
    }

    private func number(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            TextField(title, value: value, format: .number)
                .monospacedDigit().multilineTextAlignment(.trailing)
        }
    }

    private func commit() {
        do {
            try vm.insertGeometry(spec, epoch: document, revision: revision)
            dismiss()
        } catch {
            warning = error.localizedDescription
        }
    }

    private var preview: some View {
        Canvas { context, size in
            guard let art = try? GeometryPreset.art(spec), let shape = art.shapes.first else { return }
            let scale = min(Double(size.width) / art.bounds.width, Double(size.height) / art.bounds.height) * 0.88
            let center = art.bounds.center
            func position(_ v: Vec2) -> CGPoint {
                CGPoint(x: (v.x - center.x) * scale + Double(size.width) / 2,
                        y: (v.y - center.y) * scale + Double(size.height) / 2)
            }
            func color(_ hex: String) -> Color {
                let rgba = HexColor.parse(hex)
                return Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
            }
            var path = Path()
            for cmd in shape.commands {
                switch cmd {
                case .move(let p): path.move(to: position(p))
                case .line(let p): path.addLine(to: position(p))
                case .quad(let cp, let p): path.addQuadCurve(to: position(p), control: position(cp))
                case .cubic(let a, let b, let p): path.addCurve(to: position(p), control1: position(a), control2: position(b))
                case .close: path.closeSubpath()
                }
            }
            if !kind.isOpen { context.fill(path, with: .color(color(shape.fillHex))) }
            if let hex = shape.strokeHex {
                context.stroke(path, with: .color(color(hex)), lineWidth: CGFloat(shape.strokeWidth * scale))
            }
        }
        .frame(height: 126)
        .background(Color.gray.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("几何形状预览")
    }
}
