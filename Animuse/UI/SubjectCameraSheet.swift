import SwiftUI

struct SubjectCameraSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var editing:UUID?
    @State private var chosen=Set<UUID>()
    @State private var mode=SubjectCameraCue.Mode.frame
    @State private var motion=SubjectCameraCue.Motion.steady
    @State private var a=""
    @State private var b=""
    @State private var margin="0.15"
    @State private var look="0.08"
    @State private var smooth="0.12"
    @State private var blend="0.18"
    @State private var status=""
    @State private var epoch:UUID?
    private var windows:[SubjectCameraCue] { vm.project.camera.subjectCues ?? [] }

    var body: some View {
        NavigationStack {
            Form {
                if vm.project.camera.multiplane?.enabled == true {
                    Section("分层取景") {
                        Text(vm.project.isPerspectiveCamera
                             ? "按当前透视、环绕与镜头视角取景。主体平面侧对或处于镜后、无法求出安全机位时保留原机位。"
                             : "按各层实际距离与透视强度取景。近景放大、远景缩小，保留原拉焦与景深。")
                        if windows.contains(where:{ $0.tracksDepth != true }) {
                            Text("旧版平面时段保持暂停。选择时段并重新保存即可启用分层取景。").foregroundStyle(.orange)
                        }
                    }
                }
                Section("已有跟随时段") {
                    ForEach(windows) { cue in
                        Button(String(format:"%.2f – %.2f 秒 · ",cue.start,cue.end)+cue.mode.title+(cue.tracksDepth == true ? "" : "（旧版）")) { load(cue) }
                            .accessibilityIdentifier("subjectCamera.editCue")
                    }
                    Button("新建跟随时段") { reset() }
                }
                Section("选择主体") {
                    ForEach(vm.project.sortedLayers.filter { ($0.isRenderable && $0.kind != .particle) || $0.isContainer }) { layer in
                        Toggle(layer.name,isOn:Binding(get:{ chosen.contains(layer.id) },set:{
                            if $0 && chosen.count < 8 { chosen.insert(layer.id) } else { chosen.remove(layer.id) }
                        }))
                    }
                }
                Section("跟随参数") {
                    Picker("方式",selection:$mode) { ForEach(SubjectCameraCue.Mode.allCases) { Text($0.title).tag($0) } }
                    Picker("机感",selection:$motion) { ForEach(SubjectCameraCue.Motion.allCases) { Text($0.title).tag($0) } }
                        .accessibilityIdentifier("subjectCamera.motion")
                    value("起点（秒）",$a);value("终点（秒）",$b)
                    value("留边（比例）",$margin);value("提前看（秒）",$look)
                    value("平滑取样（秒）",$smooth);value("渐入渐出（秒）",$blend)
                }
                if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.orange) }
                Section {
                    Button("保存镜头跟随") { save() }
                        .disabled(chosen.isEmpty)
                        .accessibilityIdentifier("subjectCamera.save")
                    if let editing {
                        Button("移除此时段",role:.destructive) {
                            do { try vm.editSubjectCamera(.remove(id:editing));reset() }
                            catch { status=error.localizedDescription }
                        }
                    }
                } footer: { Text("以当前实际画稿包围范围自动构图。原有机位关键帧继续作为基础。为防丢失画面，跟随只在设置的时段和有效主体存在时生效。") }
            }.navigationTitle("主体跟随")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
                .onAppear { epoch=vm.documentEpoch;reset() }
                .onChange(of:vm.documentEpoch) { _,_ in dismiss() }
        }
    }

    private func value(_ name:String,_ draft:Binding<String>)->some View {
        HStack { Text(name);TextField(name,text:draft).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation) }
    }
    private func load(_ c:SubjectCameraCue) {
        editing=c.id;chosen=Set(c.targets);mode=c.mode;motion=c.motion ?? .steady
        a=String(c.start);b=String(c.end);margin=String(c.margin);look=String(c.lookAhead);smooth=String(c.smooth);blend=String(c.blend);status=""
    }
    private func reset() {
        editing=nil;chosen=[];motion = .steady
        if let id=vm.selectedLayer?.id { chosen.insert(id) }
        let t=min(max(0,vm.currentTime),max(0,vm.project.duration-0.1))
        a=String(t);b=String(min(vm.project.duration,t+2));status=""
    }
    private func save() {
        guard epoch==vm.documentEpoch else { dismiss();return }
        func number(_ s:String)->Double? { Double(s.replacingOccurrences(of:",",with:".")) }
        guard let a=number(a),let b=number(b),let m=number(margin),let l=number(look),let s=number(smooth),let f=number(blend)
        else { status="请填入有效数字。";return }
        let targets=vm.project.layers.filter{ chosen.contains($0.id) }.map(\.id)
        do {
            let id=try vm.editSubjectCamera(.set(id:editing,targets:targets,start:a,end:b,mode:mode,margin:m,lookAhead:l,smooth:s,blend:f,motion:motion))
            if let cue=windows.first(where:{ $0.id==id }) { load(cue) }
            status="已保存，可以关闭面板并播放查看。"
        } catch { status=error.localizedDescription }
    }
}
