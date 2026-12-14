import SwiftUI
import UIKit

struct TraceAppearancePanel:View {
    @EnvironmentObject private var vm:AppModel
    @State private var side=TraceAppearance.Side.past
    @State private var color=Color(red:1,green:0.55,blue:0.55)
    @State private var opacity=0.3
    @State private var message=""
    private var saved:TraceAppearance.Style? {vm.project.traceAppearance?[side]}

    var body:some View {
        Section("过去与将来独立配色") {
            Picker("设置一侧",selection:$side) {ForEach(TraceAppearance.Side.allCases){Text($0.title).tag($0)}}
                .pickerStyle(.segmented).accessibilityIdentifier("trace.appearance.side")
            ColorPicker("参考色",selection:$color,supportsOpacity:false)
                .accessibilityIdentifier("trace.appearance.color")
            Slider(value:$opacity,in:0...1,step:0.01) {Text("不透明度")}
                .accessibilityIdentifier("trace.appearance.opacity")
            Text("不透明度 \(Int((opacity*100).rounded()))%")
                .font(.caption.monospacedDigit())
            HStack {
                Button("应用配色") {
                    var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
                    guard UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a) else {message="无法转换所选颜色。";return}
                    func q(_ c:CGFloat)->Int { Int((min(1,max(0,c))*255).rounded()) }
                    let hex=String(format:"#%02X%02X%02X",q(r),q(g),q(b))
                    set(.set(side:side,color:hex,opacity:opacity))
                }.buttonStyle(.borderless).accessibilityIdentifier("trace.appearance.apply")
                Spacer()
                Button("复位此侧颜色") {set(.reset(side:side))}
                    .buttonStyle(.borderless).disabled(saved==nil).accessibilityIdentifier("trace.appearance.reset")
            }
            if !message.isEmpty {Text(message).foregroundStyle(.orange)}
        }
        .onAppear {load()}
        .onChange(of:side) {_,_ in load()}
        .onChange(of:vm.project.traceAppearance) {_,_ in load()}
    }

    private func load() {
        let rgb=TraceAppearance.tint(vm.project.traceAppearance,side:side,defaultOpacity:vm.onionOpacity,distance:1)
        color=Color(red:Double(rgb.x),green:Double(rgb.y),blue:Double(rgb.z))
        opacity=Double(rgb.w)
        message=""
    }

    private func set(_ edit:TraceTintEdit.Edit) {
        do {try vm.setTraceTint(edit);message=""} catch {message=error.localizedDescription}
    }
}
