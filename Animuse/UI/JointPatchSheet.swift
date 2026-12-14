import SwiftUI
import UIKit

struct JointPatchSheet: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss

    let layerID: UUID
    @State private var epoch: UUID?
    @State private var bone: UUID?
    @State private var source: UUID?
    @State private var above: UUID?
    @State private var name = "关节缝补"
    @State private var dx = "0", dy = "0", radius = "14", color = "#FFE6A5"
    @State private var error = ""
    @State private var liveFill = true
    @State private var before = false
    @State private var time = 0.0
    @State private var revision: Int?
    @State private var image: UIImage?
    @State private var sampleNote = ""
    @State private var painter = ReviewPainter()
    private struct Sample: Equatable {
        let name, dx, dy, radius, color: String
        let bone, source, above: UUID?
        let live, before: Bool
        let time: Double
        let revision: Int
    }
    private var sample: Sample {
        Sample(name:name,dx:dx,dy:dy,radius:radius,color:color,bone:bone,source:source,above:above,
               live:liveFill,before:before,time:time,revision:vm.revision)
    }
    @State private var confirmDelete = false
    private var layer: Layer? { vm.project.layer(layerID) }
    private var editing: JointPatchSpec? { layer?.jointPatch }

    var body: some View {
        NavigationStack {
            Form {
                preview
                Section {
                    if editing == nil { TextField("缝补层名称", text: $name) }
                    Picker("填充来源", selection:$source) {
                        ForEach(vm.project.sortedLayers.filter { $0.kind == .vector && $0.jointPatch == nil }) { l in
                            Text(l.name).tag(Optional(l.id))
                        }
                    }.accessibilityIdentifier("layers.patch.source")
                    Picker("跟随骨骼", selection:$bone) {
                        Text("请选择").tag(nil as UUID?)
                        ForEach(vm.project.orderedBones) { b in Text(b.name).tag(Optional(b.id)) }
                    }
                    Picker("放在此层上方",selection:$above) {
                        Text(editing == nil ? "最上方" : "保持原顺序").tag(nil as UUID?)
                        ForEach(vm.project.sortedLayers.filter {
                            $0.isRenderable && $0.parentID == nil && $0.id != source && $0.jointPatch == nil && $0.stageLane == nil
                        }) { l in Text(l.name).tag(Optional(l.id)) }
                    }.accessibilityIdentifier("layers.patch.above")
                    .onChange(of:source) { _, value in if value == above { above = nil } }
                } header: { Text("矢量源") } footer: {
                    Text(liveFill ? "圆窗随关节移动，逐帧复制源层的填色、渐变和形变，不复制描边。" :
                         "只在源层轮廓内画固定颜色。原画改色时，补片不会跟着变化。")
                }
                Section("缝补范围") {
                    field("沿骨偏移", text: $dx)
                    field("垂直偏移", text: $dy)
                    field("半径（像素）", text: $radius)
                    Picker("补片填色",selection:$liveFill) {
                        Text("跟随源填充").tag(true)
                        Text("固定颜色").tag(false)
                    }.pickerStyle(.segmented).accessibilityIdentifier("layers.patch.paint")
                    if !liveFill {
                        TextField("色号 #RRGGBB", text: $color).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(.red).font(.footnote) }
                }
                Button(editing == nil ? "创建缝补层" : "保存缝补") { save() }
                    .disabled(bone == nil || layer == nil)
                    .accessibilityIdentifier("layers.patch.save")
                if editing != nil {
                    Button("删除缝补层", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("关节缝补")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .confirmationDialog("删除这个缝补层？不会改变原画。", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) { commit(.remove(id: layerID)) }
            }
            .onAppear {
                epoch = vm.documentEpoch
                revision = vm.revision
                time = min(max(0,vm.currentTime),vm.project.duration)
                if let spec = editing {
                    source = spec.source
                    bone = spec.bone
                    liveFill = spec.liveFill == true
                    dx = String(spec.offset.x); dy = String(spec.offset.y)
                    radius = String(spec.radius); color = spec.color
                } else if let layer {
                    source = layer.id
                    bone = layer.boundBoneIDs.first ?? vm.project.bones.first?.id
                    liveFill = JointFill.supports(layer)
                    color = JointPatch.preferredColor(layer) ?? color
                }
            }
            .onChange(of: vm.documentEpoch) { _, _ in dismiss() }
        }
    }

    private var preview: some View {
        Section {
            Picker("对照", selection:$before) {
                Text("原画面").tag(true)
                Text("预演结果").tag(false)
            }.pickerStyle(.segmented)
            ZStack {
                Checkerboard()
                if let image {
                    Image(uiImage:image).resizable().scaledToFit().accessibilityLabel(before ? "原画面" : "关节缝补预演")
                } else if !sampleNote.isEmpty {
                    Text(sampleNote).font(.footnote).padding(8).background(.regularMaterial)
                } else { ProgressView() }
            }
            .frame(height:174)
            .clipShape(RoundedRectangle(cornerRadius:12))
            .task(id:sample) {
                let key = sample
                image = nil
                sampleNote = ""
                do {
                    try await Task.sleep(nanoseconds:160_000_000)
                    var draft = vm.project
                    if !key.before { try JointPatch.apply(edit(),in:&draft) }
                    let bytes = await painter.image(draft,at:min(key.time,draft.duration))
                    guard !Task.isCancelled, sample == key else { return }
                    image = bytes.flatMap { UIImage(data:$0) }
                    if image == nil { sampleNote = "无法渲染此帧，原工程尚未改动。" }
                } catch {
                    guard !Task.isCancelled, sample == key else { return }
                    sampleNote = error.localizedDescription
                }
            }
            HStack {
                Slider(value:$time,in:0...max(0.01,vm.project.duration)).accessibilityLabel("预演时间")
                Text(String(format:"%.2f 秒",time)).font(.caption.monospacedDigit())
            }
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(title, text: text).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
        }
    }

    private func save() {
        do { commit(try edit()) }
        catch { self.error = error.localizedDescription }
    }

    private func edit() throws -> JointPatch.Edit {
        guard let x = Double(dx.replacingOccurrences(of: ",", with: ".")),
              let y = Double(dy.replacingOccurrences(of: ",", with: ".")),
              let r = Double(radius.replacingOccurrences(of: ",", with: ".")), let bone, let source else {
            throw JointPatch.Problem.input
        }
        let offset = Vec2(x, y)
        let paint = liveFill ? "" : color
        if editing != nil { return .adjust(id:layerID,offset:offset,radius:r,color:paint,liveFill:liveFill,above:above,source:source,bone:bone) }
        return .create(name:name,source:source,bone:bone,offset:offset,radius:r,color:paint,liveFill:liveFill,above:above)
    }

    private func commit(_ edit: JointPatch.Edit) {
        guard epoch == vm.documentEpoch else { dismiss(); return }
        guard revision == vm.revision else { error = "工程已变动，请关闭并重新打开缝补。"; return }
        do { _ = try vm.editJointPatch(edit); dismiss() } catch { self.error = error.localizedDescription }
    }
}
