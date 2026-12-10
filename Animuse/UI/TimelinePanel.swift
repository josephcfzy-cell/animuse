import SwiftUI

struct TimelinePanel: View {
    @EnvironmentObject var vm: AppModel

    enum Row: Hashable, Identifiable {
        case bone(UUID, BoneProperty), layer(UUID, LayerProperty), switchLayer(UUID), cameraZoom
        var id: String {
            switch self {
            case .bone(let id, let p): return "b-\(id.uuidString)-\(p.rawValue)"
            case .layer(let id, let p): return "l-\(id.uuidString)-\(p.rawValue)"
            case .switchLayer(let id): return "s-\(id.uuidString)"
            case .cameraZoom: return "camera"
            }
        }
    }
    struct KeySel: Hashable { var row: Row; var keyID: UUID }
    @State private var selected: KeySel?
    @State private var draggingKey = false
    @State private var scrubbing = false
    @State private var rulerDragging = false
    @State private var grabbedFlag = false
    @State private var showCurve = false
    @State private var dragOrigins: [(row: Row, keys: [Keyframe])] = []
    @State private var dragStartX: CGFloat = 0

    var rows: [Row] {
        var out: [Row] = []
        for b in vm.project.orderedBones {
            for p in BoneProperty.allCases where !b.anim[p].isEmpty { out.append(.bone(b.id, p)) }
        }
        for l in vm.project.layers {
            for p in LayerProperty.allCases where !l.anim[p].isEmpty { out.append(.layer(l.id, p)) }
            if l.kind == .switchLayer, !l.anim.switchIndex.isEmpty { out.append(.switchLayer(l.id)) }
        }
        if !vm.project.camera.zoom.isEmpty { out.append(.cameraZoom) }
        if case .bone(let id) = vm.selection, vm.project.bone(id) != nil, !out.contains(.bone(id, .rotation)) {
            out.append(.bone(id, .rotation))
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            transport
            GeometryReader { geo in
                let labelW: CGFloat = 112
                let pps: CGFloat = max(6, (geo.size.width - labelW - 8) / CGFloat(max(0.25, vm.project.duration)))
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("轨道").font(.caption2).foregroundStyle(Theme.secondary).frame(width: labelW, height: 22, alignment: .leading).padding(.leading, 8)
                        ruler(pps: Double(pps))
                    }
                    Divider2()
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(rows) { row in
                                HStack(spacing: 0) {
                                    label(row).frame(width: labelW).frame(height: 26)
                                    track(row, pps: Double(pps)).frame(height: 26)
                                }
                                Divider2()
                            }
                            if let wave = vm.waveform, !wave.isEmpty {
                                HStack(spacing: 0) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "waveform").font(.caption2).foregroundStyle(Theme.green)
                                        Text(vm.project.audio?.displayName ?? "audio").font(.caption2).foregroundStyle(Theme.text).lineLimit(1)
                                    }
                                    .frame(width: labelW).padding(.leading, 8)
                                    WaveformStrip(wave: wave, playhead: vm.currentTime / max(0.01, vm.project.duration)).frame(height: 26)
                                }
                                Divider2()
                            }
                            if rows.isEmpty {
                                Text("还没有关键帧。拖动骨骼或滑块，或让 AI 生成动作。")
                                    .font(.caption).foregroundStyle(Theme.secondary).padding()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Transport

    private var transport: some View {
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 12) {
            Button { vm.scrub(to: 0) } label: { Image(systemName: "backward.end") }
            Button { vm.stepFrames(-1) } label: { Image(systemName: "backward.frame") }
            Button { vm.togglePlay() } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 30)
            }
            Button { vm.stepFrames(1) } label: { Image(systemName: "forward.frame") }
            Toggle(isOn: $vm.project.loop) { Image(systemName: "repeat") }
                .toggleStyle(.button).tint(vm.project.loop ? Theme.accent : Theme.secondary)
                .onChange(of: vm.project.loop) { _, _ in vm.changed() }
            Text(vm.frameLabel).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary)
            Spacer(minLength: 4)
            Stepper(String(format: "%.1fs", vm.project.duration),
                    value: Binding(get: { vm.project.duration }, set: { v in vm.mutate { $0.duration = max(0.5, (v * 10).rounded() / 10) } }),
                    in: 0.5...120, step: 0.5)
                .font(.caption)
            Button { vm.addMarkerAtPlayhead() } label: { Image(systemName: "flag") }
                .foregroundStyle(vm.project.markersList.contains { abs($0.time - vm.currentTime) < 1.0 / 30 } ? Theme.accent : Theme.text)
            if vm.selectedMarker != nil {
                Button(role: .destructive) { vm.deleteSelectedMarker() } label: { Image(systemName: "flag.slash") }
            }
            Picker("fps", selection: Binding(get: { vm.project.fps }, set: { v in vm.mutate { $0.fps = v } })) {
                Text("24").tag(24); Text("30").tag(30); Text("60").tag(60)
            }
            .pickerStyle(.menu).fixedSize()
            if let sel = selected, let k = keys(sel.row).first(where: { $0.id == sel.keyID }) {
                selectedKeyBar(sel, key: k)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(minHeight: 40)
        }
    }

    /// Every selected keyframe across rows (the primary selection is always included).
    private func selectedEntries() -> [(row: Row, key: Keyframe)] {
        var out: [(Row, Keyframe)] = []
        for row in rows {
            let ks = keys(row)
            for k in ks where vm.selectedKeys.contains(row.id + "/" + k.id.uuidString) { out.append((row, k)) }
        }
        if let sel = selected, !out.contains(where: { $0.0 == sel.row && $0.1.id == sel.keyID }),
           let k = keys(sel.row).first(where: { $0.id == sel.keyID }) { out.append((sel.row, k)) }
        return out
    }

    private func forEachSelected(_ body: (Row, Keyframe, inout Track) -> Void) {
        let entries = selectedEntries()
        guard !entries.isEmpty else { return }
        let grouped = Dictionary(grouping: entries, by: { $0.0.id })
        for (_, group) in grouped {
            let row = group[0].0
            editTrack(row) { track in
                for (_, k) in group { body(row, k, &track) }
            }
        }
    }

    private func isSwitchRow(_ row: Row) -> Bool {
        if case .switchLayer = row { return true }
        return false
    }

    private func selectKey(_ row: Row, _ key: Keyframe, extend: Bool) {
        let ref = row.id + "/" + key.id.uuidString
        if extend {
            if vm.selectedKeys.contains(ref) { vm.selectedKeys.remove(ref) } else { vm.selectedKeys.insert(ref) }
        } else {
            vm.selectedKeys = [ref]
        }
        selected = KeySel(row: row, keyID: key.id)
    }

    private func moveSelected(by dt: Double) {
        guard !dragOrigins.isEmpty else { return }
        let dur = vm.project.duration
        vm.mutate(label: "移动关键帧") { p in
            for origin in dragOrigins {
                applyToTrack(origin.row, in: &p) { track in
                    for k in origin.keys {
                        track.remove(id: k.id)
                        let nt = max(0, min(dur, k.time + dt))
                        track.keys.append(Keyframe(id: k.id, time: nt, value: k.value, easing: k.easing, cp1: k.cp1, cp2: k.cp2))
                    }
                    track.keys.sort { $0.time < $1.time }
                }
            }
        }
    }

    private func selectedKeyBar(_ sel: KeySel, key: Keyframe) -> some View {
        let count = max(1, selectedEntries().count)
        return HStack(spacing: 6) {
            Text(count > 1 ? "\(count) 个关键帧" : String(format: "关键帧 %.2fs", key.time)).font(.caption.monospacedDigit()).foregroundStyle(Theme.accent)
            Picker("", selection: Binding(get: { key.easing }, set: { e in forEachSelected { _, k, track in track.update(id: k.id, easing: e) } })) {
                ForEach(Easing.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu).fixedSize()
            Menu {
                Button("无") { editTrack(sel.row) { $0.modifier = nil } }
                Button("往复 (Oscillate)") { editTrack(sel.row) { $0.modifier = .oscillate } }
                Button("弹跳 (Bounce)") { editTrack(sel.row) { $0.modifier = .bounce(decay: 0.5) } }
                Button("随机 (Noise)") { editTrack(sel.row) { $0.modifier = .noise(amplitude: 2, seed: 7) } }
                Button("平滑 (Smooth)") { editTrack(sel.row) { $0.modifier = .smooth } }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .disabled(isSwitchRow(sel.row))
            if key.easing == .bezier {
                Button { showCurve = true } label: { Image(systemName: "waveform.path.ecg") }
                    .sheet(isPresented: $showCurve) {
                        VStack(spacing: 12) {
                            Text("缓动曲线").font(.headline)
                            CurveEditor(cp1: key.cp1 ?? Vec2(0.42, 0), cp2: key.cp2 ?? Vec2(0.58, 1),
                                        others: keys(sel.row).filter { $0.id != key.id && $0.easing == .bezier }.compactMap { k in k.cp1.map { ($0, k.cp2 ?? Vec2(0.58, 1)) } }) { cp1, cp2 in
                                editTrack(sel.row) { track in
                                    track.update(id: key.id, easing: .bezier)
                                    track.update(id: key.id, cp1: cp1, cp2: cp2)
                                }
                            }
                            Button("完成") { showCurve = false }
                        }
                        .padding()
                        .preferredColorScheme(.dark)
                        .presentationDetents([.height(420)])
                    }
            }
            Button { nudgeSelected(frames: -1) } label: { Image(systemName: "chevron.left") }
            Button { nudgeSelected(frames: 1) } label: { Image(systemName: "chevron.right") }
            Button(role: .destructive) {
                forEachSelected { _, k, track in track.remove(id: k.id) }
                vm.selectedKeys = []
                selected = nil
            } label: { Image(systemName: "trash") }
        }
    }

    private func nudgeSelected(frames: Int) {
        let dt = Double(frames) / Double(max(1, vm.project.fps))
        let entries = selectedEntries()
        vm.mutate(label: "微移关键帧") { p in
            let dur = p.duration
            for (row, k) in entries { applyToTrack(row, in: &p) { $0.retime(id: k.id, to: max(0, min(dur, k.time + dt))) } }
        }
    }

    // MARK: Track helpers

    private func keys(_ row: Row) -> [Keyframe] {
        let p = vm.project
        switch row {
        case .bone(let id, let prop): return p.bone(id)?[prop].keys ?? []
        case .layer(let id, let prop): return p.layer(id)?[prop].keys ?? []
        case .switchLayer(let id): return p.layer(id)?.anim.switchIndex.keys ?? []
        case .cameraZoom: return p.camera.zoom.keys
        }
    }

    private func editTrack(_ row: Row, _ edit: (inout Track) -> Void) {
        vm.mutate { p in applyToTrack(row, in: &p, edit) }
    }

    private func applyToTrack(_ row: Row, in p: inout Project, _ edit: (inout Track) -> Void) {
        switch row {
            case .bone(let id, let prop):
                if let i = p.boneIndex(id) { edit(&p.bones[i].anim[prop]) }
            case .layer(let id, let prop):
                if let i = p.layerIndex(id) { edit(&p.layers[i].anim[prop]) }
            case .switchLayer(let id):
                if let i = p.layerIndex(id) { edit(&p.layers[i].anim.switchIndex) }
            case .cameraZoom:
                edit(&p.camera.zoom)
            }
    }

    private func nudge(_ row: Row, key: Keyframe, frames: Int) {
        let dt = Double(frames) / Double(max(1, vm.project.fps))
        editTrack(row) { track in
            track.remove(id: key.id)
            track.setKey(time: max(0, min(vm.project.duration, key.time + dt)), value: key.value, easing: key.easing)
        }
        if let k = keys(row).first(where: { abs($0.time - (key.time + dt)) < 1e-6 }) {
            selected = KeySel(row: row, keyID: k.id)
        }
    }

    private func rowTitle(_ row: Row) -> (String, String) {
        let p = vm.project
        switch row {
        case .bone(let id, let prop): return (p.bone(id)?.name ?? "bone", prop.title)
        case .layer(let id, let prop): return (p.layer(id)?.name ?? "layer", prop.title)
        case .switchLayer(let id): return (p.layer(id)?.name ?? "switch", "切换")
        case .cameraZoom: return ("camera", "zoom")
        }
    }

    // MARK: Views

    private func label(_ row: Row) -> some View {
        let t = rowTitle(row)
        return HStack(spacing: 4) {
            Text(t.0).font(.caption2).foregroundStyle(Theme.text).lineLimit(1)
            Text(t.1).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .padding(.leading, 8)
    }

    private func ruler(pps: Double) -> some View {
        Canvas { ctx, size in
            let step = niceStep(pps: pps)
            var t = 0.0
            while t <= vm.project.duration + 1e-9 {
                let x = t * pps
                ctx.draw(Text(String(format: "%.1f", t)).font(.system(size: 9)).foregroundColor(Theme.secondary), at: CGPoint(x: x + 2, y: 6))
                var p = Path()
                p.move(to: CGPoint(x: x, y: 13)); p.addLine(to: CGPoint(x: x, y: 20))
                ctx.stroke(p, with: .color(Theme.secondary.opacity(0.6)), lineWidth: 1)
                t += step
            }
            for m in vm.project.sortedMarkers {
                let x = m.time * pps
                let sel = m.id == vm.selectedMarker
                var pole = Path(); pole.move(to: CGPoint(x: x, y: 2)); pole.addLine(to: CGPoint(x: x, y: 20))
                ctx.stroke(pole, with: .color(Color(hexString: m.colorHex)), lineWidth: sel ? 2 : 1.2)
                var flag = Path(); flag.move(to: CGPoint(x: x, y: 2)); flag.addLine(to: CGPoint(x: x + 9, y: 5)); flag.addLine(to: CGPoint(x: x, y: 8)); flag.closeSubpath()
                ctx.fill(flag, with: .color(Color(hexString: m.colorHex)))
                if pps > 60 { ctx.draw(Text(m.name).font(.system(size: 8)).foregroundColor(Theme.secondary), at: CGPoint(x: x + 2, y: 27)) }
            }
            let px = vm.currentTime * pps
            var ph = Path()
            ph.move(to: CGPoint(x: px, y: 0)); ph.addLine(to: CGPoint(x: px, y: size.height))
            ctx.stroke(ph, with: .color(Theme.red), lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !rulerDragging {
                    rulerDragging = true
                    if let m = vm.project.sortedMarkers.min(by: { abs($0.time * pps - v.location.x) < abs($1.time * pps - v.location.x) }), abs(m.time * pps - v.location.x) <= 8 {
                        vm.selectedMarker = m.id
                        vm.scrub(to: m.time)
                        grabbedFlag = true
                        return
                    }
                }
                if !grabbedFlag { vm.scrub(to: v.location.x / pps) }
            }
            .onEnded { _ in rulerDragging = false; grabbedFlag = false })
    }

    private func niceStep(pps: Double) -> Double {
        for s in [0.1, 0.2, 0.25, 0.5, 1, 2, 5, 10, 20] where s * pps >= 44 { return s }
        return 60
    }

    private func track(_ row: Row, pps: Double) -> some View {
        let ks = keys(row)
        return Canvas { ctx, size in
            ctx.fill(Path(CGRect(x: 0, y: 3, width: size.width, height: size.height - 6)), with: .color(Theme.card))
            for k in ks {
                let x = k.time * pps
                let sel = vm.selectedKeys.contains(row.id + "/" + k.id.uuidString) || (selected?.row == row && selected?.keyID == k.id)
                let r = CGRect(x: CGFloat(x) - 4, y: size.height / 2 - 4, width: 8, height: 8)
                ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(sel ? Theme.accent : Theme.text))
            }
            let px = vm.currentTime * pps
            var ph = Path()
            ph.move(to: CGPoint(x: px, y: 0)); ph.addLine(to: CGPoint(x: px, y: size.height))
            ctx.stroke(ph, with: .color(Theme.red.opacity(0.8)), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let t = v.location.x / pps
                    if !scrubbing {
                        scrubbing = true
                        dragStartX = v.startLocation.x
                        if let k = ks.min(by: { abs($0.time - t) < abs($1.time - t) }), abs(k.time - t) * pps <= 9 {
                            let ref = row.id + "/" + k.id.uuidString
                            if vm.selectedKeys.contains(ref) {
                                selected = KeySel(row: row, keyID: k.id)
                            } else {
                                selectKey(row, k, extend: false)
                            }
                            draggingKey = true
                            dragOrigins = Dictionary(grouping: selectedEntries(), by: { $0.0.id }).map { group in (group.value[0].0, group.value.map { $0.1 }) }
                        } else {
                            draggingKey = false
                            dragOrigins = []
                            selected = nil
                            vm.selectedKeys = []
                        }
                    }
                    if draggingKey {
                        moveSelected(by: Double(v.location.x - dragStartX) / pps)
                    } else {
                        vm.scrub(to: t)
                    }
                }
                .onEnded { _ in scrubbing = false; draggingKey = false; dragOrigins = [] }
        )
    }
}

struct WaveformStrip: View {
    var wave: [Float]
    var playhead: Double
    var body: some View {
        Canvas { ctx, size in
            let n = wave.count
            guard n > 0 else { return }
            let barW = size.width / CGFloat(n)
            ctx.fill(Path(CGRect(x: 0, y: 3, width: size.width, height: size.height - 6)), with: .color(Theme.card))
            for (i, v) in wave.enumerated() {
                let h = max(1.5, CGFloat(v) * (size.height - 8))
                let x = CGFloat(i) * barW + barW * 0.15
                ctx.fill(Path(CGRect(x: x, y: (size.height - h) / 2, width: max(1, barW * 0.7), height: h)), with: .color(Theme.green.opacity(0.85)))
            }
            let px = CGFloat(max(0, min(1, playhead))) * size.width
            ctx.fill(Path(CGRect(x: px, y: 0, width: 1.5, height: size.height)), with: .color(Theme.red.opacity(0.8)))
        }
    }
}

extension Bone {
    subscript(_ key: BoneProperty) -> Track { anim[key] }
}
extension Layer {
    subscript(_ key: LayerProperty) -> Track { anim[key] }
}
