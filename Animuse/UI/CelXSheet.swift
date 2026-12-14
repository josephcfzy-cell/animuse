import SwiftUI

/// Rows are real project frames. Columns are authored drawing tracks, not a
/// snapshot of a renderer (which could have a different playback frame rate).
struct CelXSheet: View {
    @EnvironmentObject private var vm: AppModel
    @State private var picked: Set<UUID>
    @State private var firstText: String
    @State private var countText = "1"
    @State private var anchor: Int
    @State private var extend = false
    @State private var page: Int
    @State private var mode = CelExposure.SheetMode.hold
    @State private var copy: CelExposure.SheetCopy?
    @State private var notice = ""
    @State private var showLibrary = false
    @State private var showHelp = false
    @FocusState private var entering: Bool
    private static let pageSize = 24

    init(project: Project, selected: UUID?, time: Double) {
        let last = max(0, CelExposure.sheetFrameCount(in: project) - 1)
        let t = time * project.frameRate
        let first = min(last, max(0, Int(exactly: t.rounded()) ?? 0))
        let id = selected ?? project.layers.first(where: CelExposure.isTrack)?.id
        _picked = State(initialValue: Set([id].compactMap { $0 }))
        _firstText = State(initialValue: String(first))
        _anchor = State(initialValue: first)
        _page = State(initialValue: first / Self.pageSize)
    }

    private var total: Int { CelExposure.sheetFrameCount(in: vm.project) }
    private var tracks: [Layer] {
        CelExposure.orderedTracks(in:vm.project)
    }
    private var chosen: [UUID] { tracks.map(\.id).filter { picked.contains($0) } }
    private var selection: Range<Int>? {
        guard let f = Int(firstText), let n = Int(countText),
              (1...4_000).contains(n), f >= 0, f <= total - n else { return nil }
        return f..<(f + n)
    }
    private var visibleRange: Range<Int> {
        let start = min(total, max(0, page) * Self.pageSize)
        return start..<min(total, start + Self.pageSize)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if tracks.isEmpty || total == 0 {
                    ContentUnavailableView("没有可编辑的画格轨", systemImage: "tablecells")
                } else {
                    if tracks.contains(where: { picked.contains($0.id) && $0.anim.switchIndex.isMuted }) {
                        Text("所选轨含已静音的换画通道。表中是原始曝光，恢复通道后才会播放。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    rangeEditor
                    pageControls
                    grid
                    DisclosureGroup("曝光表操作说明", isExpanded: $showHelp) {
                        Text("点列名可多选；点帧号保留选中列，点单格只选该列。开启“扩选”后再点另一帧，包含首尾。● 是切点，│ 是留格，空是未绘制，编号从 0 开始。复制和粘贴只引用原轨画稿。插入或删除只移动所选列的曝光，不移动声音、相机、画稿内部的逐点动画与变换。表格显示底层曝光，受动作引用驱动的范围不能编辑。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.padding(.horizontal).padding(.vertical, 8)
        }
        .navigationTitle("多轨曝光表")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if total > 0 && !tracks.isEmpty { actions }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { vm.undo(); notice = "" } label: {
                    Image(systemName: "arrow.uturn.backward").accessibilityLabel("撤销")
                }.disabled(!vm.history.canUndo).accessibilityIdentifier("xsheet.undo")
                Button { vm.redo(); notice = "" } label: {
                    Image(systemName: "arrow.uturn.forward").accessibilityLabel("重做")
                }.disabled(!vm.history.canRedo).accessibilityIdentifier("xsheet.redo")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("定位") { jump() }
            }
        }
        .onAppear { vm.pause() }
        .sheet(isPresented: $showLibrary) {
            if let id = chosen.first, let range = selection {
                CelDrawingShelf(root: id, range: range)
            }
        }
    }

    private var rangeEditor: some View {
        HStack(spacing: 6) {
            Text("起帧")
            TextField("起帧", text: $firstText)
                .accessibilityIdentifier("xsheet.first")
            Text("帧数")
            TextField("帧数", text: $countText)
                .accessibilityIdentifier("xsheet.count")
            Button("定位") { jump() }.disabled(selection == nil)
            Toggle("扩选", isOn: $extend)
                .toggleStyle(.button).accessibilityIdentifier("xsheet.extend")
                .onChange(of: extend) { _, enabled in
                    if enabled, let range = selection { anchor = range.lowerBound }
                }
        }
        .focused($entering)
        .font(.subheadline).monospacedDigit()
        .textFieldStyle(.roundedBorder)
        .keyboardType(.numberPad)
        .buttonStyle(.bordered)
    }

    private var pageControls: some View {
        HStack {
            Button { page -= 1 } label: {
                Image(systemName: "chevron.left").accessibilityLabel("上一页")
            }.disabled(page <= 0)
            Text("\(visibleRange.lowerBound)–\(visibleRange.upperBound - 1) / \(total) 帧")
                .font(.caption).monospacedDigit()
            Button { page += 1 } label: {
                Image(systemName: "chevron.right").accessibilityLabel("下一页")
            }.disabled(visibleRange.upperBound == total)
            Spacer()
            Button(chosen.count == tracks.count ? "清选" : "全选") {
                if tracks.count > 32 && picked.count != tracks.count {
                    notice = "一次最多选 32 轨，请点列名单选或多选。"
                } else {
                    picked = chosen.count == tracks.count ? [] : Set(tracks.map(\.id))
                    notice = ""
                }
            }.accessibilityIdentifier("xsheet.all")
        }.buttonStyle(.bordered)
    }

    private var grid: some View {
        let frames = visibleRange
        let span = selection
        let columns = tracks
        return HStack(alignment: .top, spacing: 2) {
            VStack(spacing: 2) {
                Text("帧").frame(width: 58, height: 44)
                ForEach(frames, id: \.self) { frame in
                    Button { select(frame) } label: {
                        Text(String(frame)).font(.caption.monospacedDigit())
                            .frame(width: 58, height: 38)
                            .background(Color.accentColor.opacity(span?.contains(frame) == true ? 0.23 : 0.05))
                            .contentShape(Rectangle())
                    }.accessibilityLabel("第 \(frame) 帧")
                        .accessibilityIdentifier("xsheet.row.\(frame)")
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 2) {
                    ForEach(columns) { track in
                        column(track, frames: frames, span: span)
                    }
                }
            }
        }.buttonStyle(.plain)
    }

    @ViewBuilder
    private func column(_ track: Layer, frames: Range<Int>, span: Range<Int>?) -> some View {
        let chosen = picked.contains(track.id)
        let cells = try? CelExposure.sheetCells(rootID: track.id, startFrame: frames.lowerBound,
                                                count: frames.count, in: vm.project)
        VStack(spacing: 2) {
            Button {
                if chosen { picked.remove(track.id) }
                else if picked.count < 32 { picked.insert(track.id) }
                else { notice = "一次最多选 32 轨。"; return }
                notice = ""
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    Text(track.name).lineLimit(1)
                }
                .font(.caption.weight(.semibold))
                .frame(width: 108, height: 44)
                .background(Color.accentColor.opacity(chosen ? 0.23 : 0.05))
            }.accessibilityLabel(track.name + (chosen ? "，已选" : "，未选"))
            if let cells {
                ForEach(cells) { cell in
                    let active = chosen && span?.contains(cell.frame) == true
                    Button {
                        select(cell.frame, id: track.id)
                    } label: {
                        HStack(spacing: 5) {
                            Text(cell.isCut ? "●" : "│").foregroundStyle(.secondary)
                            Text(String(cell.drawingIndex)).monospacedDigit()
                            if cell.blank { Text("空").font(.caption2).foregroundStyle(.secondary) }
                        }
                        .font(.subheadline)
                        .frame(width: 108, height: 38)
                        .background(active ? Color.accentColor.opacity(0.23)
                                    : Color.secondary.opacity(cell.frame.isMultiple(of: 2) ? 0.11 : 0.05))
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(track.name)，第 \(cell.frame) 帧，画稿 \(cell.drawingIndex)，\(cell.isCut ? "切点" : "留格")")
                }
            } else {
                Text("只读或非整帧").font(.caption).foregroundStyle(.secondary).frame(width: 108)
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let error = vm.toast, vm.toastIsError {
                Text(error).font(.caption).foregroundStyle(Theme.red)
            } else if selection == nil {
                Text("请选择片长内的 1 至 4,000 帧，起帧从 0 开始。").font(.caption).foregroundStyle(Theme.red)
            } else if !notice.isEmpty {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Picker("操作", selection: $mode) {
                    ForEach(CelExposure.SheetMode.allCases, id: \.self) { op in
                        Text(op.title).tag(op)
                    }
                }.pickerStyle(.menu).accessibilityIdentifier("xsheet.mode")
                Spacer()
                Button("应用到 \(chosen.count) 轨") { apply() }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("xsheet.apply")
                    .disabled(chosen.isEmpty || selection == nil)
            }
            Text(mode.detail).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("画稿库") { showLibrary = true }
                    .disabled(chosen.count != 1 || selection == nil).accessibilityIdentifier("xsheet.library")
                Button("复制选区") { capture() }
                    .disabled(chosen.isEmpty || selection == nil).accessibilityIdentifier("xsheet.copy")
                Button(copy.map { "粘贴 \($0.count) 帧" } ?? "粘贴") { paste() }
                    .disabled(copy == nil || selection == nil || Set(copy?.rootIDs ?? []) != Set(chosen))
                    .accessibilityIdentifier("xsheet.paste")
            }.buttonStyle(.bordered).font(.subheadline)
        }.padding(.horizontal).padding(.vertical, 8).background(.regularMaterial)
    }

    private func select(_ frame: Int, id: UUID? = nil) {
        entering = false
        let start = extend ? min(frame, anchor) : frame
        let length = extend ? abs(frame - anchor) + 1 : 1
        guard length <= 4_000 else { notice = "选区不能超过 4,000 帧。"; return }
        if let id {
            if extend {
                guard picked.contains(id) || picked.count < 32 else { notice = "一次最多选 32 轨。"; return }
                picked.insert(id)
            } else { picked = [id] }
            vm.selectLayer(id)
        }
        if !extend { anchor = frame }
        firstText = String(start)
        countText = String(length)
        notice = ""
        vm.scrub(to: Double(frame) / max(1,vm.project.frameRate))
    }

    private func jump() {
        entering = false
        guard let range = selection else { return }
        anchor = range.lowerBound
        page = anchor / Self.pageSize
        vm.scrub(to: Double(anchor) / max(1,vm.project.frameRate))
    }

    private func apply() {
        guard let range = selection else { return }
        entering = false
        notice = ""
        if vm.editCelSheet(roots: chosen, startFrame: range.lowerBound, count: range.count, mode: mode) {
            page = range.lowerBound / Self.pageSize
            notice = "\(mode.title)：第 \(range.lowerBound)–\(range.upperBound - 1) 帧。"
        }
    }

    private func capture() {
        guard let range = selection else { return }
        do {
            copy = try CelExposure.copySheet(rootIDs: chosen, startFrame: range.lowerBound,
                                              count: range.count, in: vm.project)
            notice = "已复制 \(range.count) 帧。保持原轨选中，在目标帧按粘贴。"
        } catch {
            copy = nil
            notice = error.localizedDescription
        }
    }

    private func paste() {
        guard let copy, let range = selection, Set(copy.rootIDs) == Set(chosen) else { return }
        if vm.pasteCelSheet(copy, startFrame: range.lowerBound) {
            countText = String(copy.count)
            notice = "已粘贴 \(copy.count) 帧，共享原画稿。"
        }
    }
}

private struct CelDrawingShelf: View {
    @EnvironmentObject private var vm: AppModel
    @Environment(\.dismiss) private var dismiss
    let root: UUID
    let range: Range<Int>
    @State private var unusedOnly = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        CelTransferView(handoff:nil,root:root,start:range.lowerBound,count:range.count)
                    } label: {
                        Label("从另一工程导入",systemImage:"square.and.arrow.down")
                    }.accessibilityIdentifier("xsheet.import")
                    Toggle("只看未曝光画稿", isOn: $unusedOnly)
                    Text("点画稿即可复用至第 \(range.lowerBound)–\(range.upperBound - 1) 帧。编号与 AI 调用一致，从 0 开始。计数仅统计本轨切点，不含动作引用。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error = vm.toast, vm.toastIsError { Text(error).foregroundStyle(Theme.red) }
                }
                if let rows = try? CelExposure.drawingLibrary(rootID: root, in: vm.project) {
                    ForEach(rows.filter { !unusedOnly || $0.uses == 0 }) { item in
                        Button {
                            if vm.placeCelDrawing(root: root, drawing: item.id,
                                                  startFrame: range.lowerBound, count: range.count) {
                                dismiss()
                            }
                        } label: {
                            HStack {
                                thumbnail(item.layer)
                                VStack(alignment: .leading) {
                                    Text("#\(item.index)  \(item.layer.name)").lineLimit(1)
                                    Text("\(item.uses) 个切点").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.accessibilityIdentifier("xsheet.art.\(item.index)")
                    }
                } else { Text("所选轨不是可编辑的本地画格轨。") }
            }
            .navigationTitle("画稿库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }

    @ViewBuilder
    private func thumbnail(_ layer: Layer) -> some View {
        let t = Double(range.lowerBound) / max(1,vm.project.frameRate)
        Group {
            if let art = layer.vectorArt(at: t), !art.isEmpty,
               let raster = VectorRasterizer.rasterize(art, scale: CGFloat(112 / max(1, max(art.bounds.width, art.bounds.height)))) {
                Image(decorative: raster.image, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: "square.dashed").accessibilityLabel("空白画稿")
            }
        }
        .frame(width: 56, height: 56)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}
