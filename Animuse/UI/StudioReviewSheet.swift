import SwiftUI
import UIKit
@preconcurrency import AVFoundation

/// One presenter per window, independent of the currently expanded tools.
/// A late dismissal must not cancel a different, newly staged proposal.
struct StudioReviewPresenter: ViewModifier {
    @EnvironmentObject var vm: AppModel
    func body(content: Content) -> some View {
        let presentedID = vm.pendingStudioReview?.id
        content
            .modifier(StudioHandoffPresenter())
            .sheet(item: Binding<StudioReview?>(
                get: { vm.pendingStudioReview },
                set: { value in
                    if value == nil, let current = vm.pendingStudioReview, current.id == presentedID {
                        vm.finishStudioReview(current, apply: false)
                    }
                }
            )) { review in
                StudioReviewSheet(review: review).id(review.id).environmentObject(vm)
                    .interactiveDismissDisabled()
            }
            .onChange(of: vm.documentEpoch) { _, newEpoch in
                if let pending = vm.pendingStudioReview, pending.epoch != newEpoch { vm.pendingStudioReview = nil }
            }
    }
}

private struct StudioReviewSheet: View {
    @EnvironmentObject var vm: AppModel
    let review: StudioReview
    @State private var before = false
    @State private var time: Double
    @State private var frame: UIImage?
    @State private var failed = false
    @State private var sawNewTake = false
    @State private var seenLiftStarts = Set<Int>()
    @State private var verifiedLinkedAudio = false
    @State private var audition: Task<Void,Never>?
    @State private var player: AVAudioPlayer?
    @State private var soundIssue: String?
    @State private var renderingSound = false
    @State private var painter = ReviewPainter()

    init(review: StudioReview) {
        self.review = review
        _time = State(initialValue: review.initialTime)
    }

    private struct Sample: Equatable { let time: Double; let before: Bool }
    private var sample: Sample { Sample(time: time, before: before) }
    private var valid: Bool { review.matches(epoch: vm.documentEpoch, revision: vm.revision) }
    private var isMasterPicture: Bool { review.masterPictureRow != nil }
    private var isMasterSound: Bool { review.masterSoundRow != nil }
    private var isMasterRoll: Bool { review.masterRollPair != nil }
    private var isMasterSlide: Bool { review.masterSlideWindow != nil }
    private var isMasterLift: Bool { review.masterLiftRange != nil }
    private var isMasterInsertSpan: Bool { review.masterInsertedSpan != nil }
    private var isMasterRelocate: Bool { review.masterRelocateRanges != nil }
    private var isMasterOverwrite: Bool { review.masterOverwriteRange != nil }
    private var isMasterExtract: Bool { review.masterExtractRange != nil }
    private var isMasterSlip: Bool { review.masterSlipRow != nil }
    private var auditionTitle:String {
        if before { return "试听原声音" }
        if isMasterLift { return "试听留黑前后" }
        if isMasterInsertSpan { return "试听插入后" }
        if isMasterRelocate { return "试听移段后" }
        if isMasterOverwrite { return "试听覆盖后" }
        if isMasterExtract { return "试听接点" }
        if isMasterSlip { return "试听滑动素材后" }
        if isMasterSlide { return "试听滑移后" }
        return isMasterRoll ? "试听移动切点后" : "试听换声后"
    }
    private var masterPlayback: Bool { isMasterPicture || isMasterSound || isMasterRoll || isMasterSlide || isMasterSlip || isMasterExtract || isMasterOverwrite || isMasterRelocate || isMasterInsertSpan || isMasterLift }
    private var hasAudioReview: Bool { isMasterSound || isMasterRoll || isMasterSlide || isMasterSlip || isMasterExtract || isMasterOverwrite || isMasterRelocate || isMasterInsertSpan || isMasterLift }
    private var lastTime: Double {
        if masterPlayback, let m = (before ? review.original : review.proposed).filmMaster {
            return max(0.01,m.frameClock.seconds(max(0,m.frames-1)))
        }
        return max(0.01,review.proposed.duration)
    }

    private func stopAudition() {
        audition?.cancel(); audition = nil
        player?.stop(); player = nil
        renderingSound = false
    }
    private func playAudition() {
        stopAudition()
        soundIssue = nil
        let key = sample, project = before ? review.original : review.proposed
        let frame = Int((time*project.frameRate).rounded())
        renderingSound = true
        audition = Task {
            do {
                let data = try await NativeFilmMaster.audition(project:project,near:frame)
                guard !Task.isCancelled, sample == key, valid else { return }
                let next = try AVAudioPlayer(data:data)
                guard next.play() else { throw FilmMaster.Problem.mix }
                player = next; renderingSound = false
                if !key.before, (review.masterOverwriteRange ?? review.masterInsertedSpan)?.contains(frame) == true {
                    verifiedLinkedAudio = true
                }
            } catch {
                guard !Task.isCancelled, sample == key else { return }
                renderingSound = false
                soundIssue = "这段音频无法试听；请检查源音轨和所选位置。原工程未修改。"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("画面对照", selection: $before) {
                        Text("原工程").tag(true)
                        Text("预演结果").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if isMasterLift, let master = review.proposed.filmMaster {
                        let ranges = review.masterLiftRanges
                        Text("\(StudioMasterLift.summary(ranges))留黑并静音 · 片长仍为 \(master.frames) 帧")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterLift")
                        ForEach(Array(ranges.enumerated()),id:\.offset) { idx, slot in
                            HStack {
                                Button(ranges.count == 1 ? "到选段首帧" : "到第\(idx+1)段首帧") {
                                    time = master.frameClock.seconds(slot.lowerBound)
                                }
                                Button(ranges.count == 1 ? "到选段尾帧" : "到第\(idx+1)段尾帧") {
                                    time = master.frameClock.seconds(slot.upperBound-1)
                                }
                                if seenLiftStarts.contains(slot.lowerBound) {
                                    Image(systemName:"checkmark.circle").accessibilityLabel("已预览这段")
                                }
                            }
                        }
                    } else if let inserted = review.masterInsertedSpan,
                       let old = review.original.filmMaster, let new = review.proposed.filmMaster {
                        Text("原第 \(inserted.lowerBound) 帧前插入 \(inserted.count) 帧 · \(old.frames) → \(new.frames) 帧")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterInsertSpan")
                        let clock = new.frameClock
                        HStack {
                            Button("到原接点") {
                                time = clock.seconds(min(inserted.lowerBound,(before ? old.frames : new.frames)-1))
                            }
                            Button("到新段尾帧") {
                                time = clock.seconds(inserted.upperBound-1)
                            }.disabled(before)
                        }
                    } else if let move = review.masterRelocateRanges, let plan = (before ? review.original : review.proposed).filmMaster {
                        let here = before ? move.original : move.destination
                        Text("原帧 \(move.original.lowerBound)–\(move.original.upperBound-1) → \(move.destination.lowerBound)–\(move.destination.upperBound-1) · 总片长 \(plan.frames) 帧")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterRelocate")
                        HStack {
                            Button("看移段首帧") { time = plan.frameClock.seconds(here.lowerBound) }
                            Button("看移段尾帧") { time = plan.frameClock.seconds(here.upperBound-1) }
                        }
                    } else if let range = review.masterOverwriteRange, let plan = (before ? review.original : review.proposed).filmMaster {
                        Text("声画覆盖第 \(range.lowerBound)–\(range.upperBound-1) 帧，片长 \(plan.frames) 帧不变")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterOverwrite")
                        if !before, let location = plan.index(at:range.lowerBound) {
                            Text("源\(location.source)第\(location.frame)帧起 · 同步取用画面和已发布声音")
                                .font(.caption)
                        }
                        HStack {
                            Button("到首帧") { time = plan.frameClock.seconds(range.lowerBound) }
                            Button("到尾帧") { time = plan.frameClock.seconds(range.upperBound-1) }
                        }
                    } else if let range = review.masterExtractRange,
                       let old = review.original.filmMaster, let new = review.proposed.filmMaster {
                        Text("删除第 \(range.lowerBound)–\(range.upperBound-1) 帧 · \(old.frames) → \(new.frames) 帧")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterExtract")
                        HStack {
                            Button("看接点前") {
                                time = old.frameClock.seconds(max(0,range.lowerBound-1))
                            }.disabled(range.lowerBound == 0)
                            Button("看接点后") {
                                let frame = before ? range.upperBound : range.lowerBound
                                let validEnd = before ? old.frames : new.frames
                                time = old.frameClock.seconds(min(frame,validEnd-1))
                            }
                        }
                    } else if let row = review.masterSlipRow {
                        let source = before ? review.original : review.proposed
                        Text(verbatim:StudioMasterPicture.Row(row.shot,in:source)?.text ?? "镜头不可预览")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterSlip")
                        HStack {
                            Button("到首帧") { time = source.frameClock.seconds(row.start) }
                            Button("到尾帧") { time = source.frameClock.seconds(row.start+row.cut.count-1) }
                        }
                    } else if let slide = review.masterSlideWindow {
                        Text(verbatim:(before ? slide.before : slide.after).text)
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterSlide")
                        HStack {
                            Button("到左切点") {
                                time = review.proposed.frameClock.seconds(min(slide.before.middle.start,slide.after.middle.start))
                            }
                            Button("到右切点") {
                                time = review.proposed.frameClock.seconds(min(slide.before.right.start,slide.after.right.start))
                            }
                        }
                    } else if let pair = review.masterRollPair {
                        let edge = before ? pair.before : pair.after
                        Text(verbatim:edge.text).font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterRoll")
                    } else if let picked = review.masterPictureRow ?? review.masterSoundRow {
                        let source = before ? review.original : review.proposed
                        Text(verbatim:StudioMasterPicture.Row(picked.shot,in:source)?.text ?? "镜头不可预览")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("studioReview.masterPicture")
                    } else if review.plan.actions.contains(where: { StudioEditorial(rawValue:$0.preset)?.master == true }) {
                        let source = before ? review.original : review.proposed
                        Text("画面为当前源 0，不是拼接后的影片。请对照以下母时间轴，外部镜头不会在预演中被打开。")
                            .font(.footnote).foregroundStyle(.secondary)
                        DisclosureGroup("母时间轴 · \(source.filmMaster?.cuts.count ?? 0) 镜 / \(source.filmMaster?.frames ?? 0) 帧") {
                            Text(verbatim:source.masterSummary).font(.caption.monospacedDigit())
                                .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
                        }.accessibilityIdentifier("studioReview.master")
                    }
                    ZStack {
                        Checkerboard()
                        if let frame {
                            Image(uiImage: frame).resizable().scaledToFit()
                                .accessibilityLabel(before ? "原工程画面" : "修改后画面")
                        } else if failed {
                            Text("当前帧无法渲染，请核对下方操作。").padding(10).background(.regularMaterial)
                        } else { ProgressView() }
                    }
                    .frame(height: 237)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .task(id: sample) {
                        let key = sample
                        frame = nil
                        failed = false
                        do { try await Task.sleep(nanoseconds: 120_000_000) } catch { return }
                        let doc = key.before ? review.original : review.proposed
                        let amount = Int((key.time*doc.frameRate).rounded())
                        let number = min(max(0,(doc.filmMaster?.frames ?? 1)-1),amount)
                        let bytes:Data?
                        if masterPlayback {
                            bytes = await painter.masterImage(doc,frame:number,side:key.before)
                        } else {
                            bytes = await painter.image(doc, at:min(key.time,doc.duration))
                        }
                        guard !Task.isCancelled, sample == key else { return }
                        frame = bytes.flatMap { UIImage(data:$0) }
                        failed = frame == nil
                        if !key.before, !failed, let row = review.masterPictureRow ?? review.masterSlipRow,
                           (row.start..<(row.start+row.cut.count)).contains(number) {
                            sawNewTake = true
                        }
                        if !key.before, !failed, let pair = review.masterRollPair {
                            let a = pair.before.right.start, b = pair.after.right.start
                            if (min(a,b)..<max(a,b)).contains(number) { sawNewTake = true }
                        }
                        if !key.before, !failed, let lifted = review.masterLiftRanges.first(where:{ $0.contains(number) }) {
                            seenLiftStarts.insert(lifted.lowerBound)
                            sawNewTake = seenLiftStarts.count == review.masterLiftRanges.count
                        }
                        if !key.before, !failed, let moved = review.masterRelocateRanges, moved.destination.contains(number) {
                            sawNewTake = true
                        }
                        if !key.before, !failed, let range = review.masterOverwriteRange ?? review.masterInsertedSpan, range.contains(number) {
                            sawNewTake = true
                            if !verifiedLinkedAudio {
                                do {
                                    _ = try await NativeFilmMaster.audition(project:doc,near:number)
                                    guard !Task.isCancelled, sample == key, valid else { return }
                                    verifiedLinkedAudio = true
                                } catch {
                                    guard !Task.isCancelled, sample == key, valid else { return }
                                    soundIssue = "新声画段的音样不完整，无法应用。请检查已发布的音源。"
                                }
                            }
                        }
                        if !key.before, !failed, let range = review.masterExtractRange,
                           (range.lowerBound-1...range.lowerBound).contains(number) {
                            sawNewTake = true
                        }
                        if !key.before, !failed, let slide = review.masterSlideWindow {
                            let lo = min(slide.before.middle.start,slide.after.middle.start)
                            let hi = max(slide.before.right.start,slide.after.right.start)
                            if (lo..<hi).contains(number) { sawNewTake = true }
                        }
                    }
                    HStack {
                        Slider(value: $time, in: 0...lastTime)
                            .accessibilityLabel("预演时间")
                        Text(String(format: "%.2f 秒", time)).monospacedDigit().font(.caption)
                    }
                    if hasAudioReview {
                        HStack {
                            Button(auditionTitle) { playAudition() }
                                .disabled(renderingSound || !valid)
                                .accessibilityIdentifier("studioReview.soundPlay")
                            if renderingSound { ProgressView() }
                            if renderingSound || player != nil {
                                Button("停止") { stopAudition() }
                            }
                        }
                        Text(soundIssue ?? (isMasterLift ? "试听附近最多8秒。留黑区消音，保留区的声音及全片时长不变。"
                             : isMasterInsertSpan ? "试听附近最多8秒。插入区外的原声仍保留。"
                             : isMasterRelocate ? "试听附近最多8秒。保留段内原有先入、延出和淡化。"
                             : isMasterOverwrite ? "试听播放头附近最多8秒。覆盖区外的声音不变。"
                             : isMasterExtract ? "试听接点附近最多8秒。不自动裁掉保留段的跨镜或淡化声音。"
                             : (isMasterRoll || isMasterSlide || isMasterSlip) ? "试听播放头附近最多8秒，跨镜声音和淡入淡出长度不变。"
                             : "试听播放头附近最多8秒，包含跨镜声音和淡入淡出。画面不变。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !valid {
                        Label("工程已更改，请取消并重新预演。", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.red)
                    }
                    if review.plan.clearFirst {
                        Label("会先清空原动画关键帧", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.red)
                    }
                    Text(review.request).font(.headline)
                    ForEach(Array(review.summary.enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(idx + 1)").font(.caption.monospacedDigit()).foregroundStyle(Theme.accent)
                            Text(line).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .animuseGlass(cornerRadius: 15)
                    }
                    Text(hasAudioReview ? "试听不会改变工程、导出或替换源文件。应用后可一次撤销。"
                         : "仅预览画面，不播放或合成声音。应用后所有操作可一次撤销。")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }
            .onChange(of:before) { _,_ in if isMasterExtract || isMasterInsertSpan { time = min(time,lastTime) } }
            .onChange(of:sample) { _,_ in stopAudition(); soundIssue = nil }
            .onChange(of:valid) { _,ok in if !ok { stopAudition() } }
            .onDisappear { stopAudition() }
            .navigationTitle("预演改动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { vm.finishStudioReview(review, apply: false) }
                        .accessibilityIdentifier("studioReview.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") { vm.finishStudioReview(review, apply: true) }
                        .disabled(!valid || ((isMasterOverwrite || isMasterInsertSpan) && !verifiedLinkedAudio) ||
                                  ((isMasterPicture || isMasterRoll || isMasterSlide || isMasterSlip || isMasterExtract || isMasterOverwrite || isMasterRelocate || isMasterInsertSpan || isMasterLift) && !sawNewTake)).accessibilityIdentifier("studioReview.apply")
                }
            }
        }
    }
}

/// One isolated offscreen renderer. Neither the canvas nor the user's file
/// library is touched while scrubbing the preview.
actor ReviewPainter {
    private var renderer: Renderer?
    // The sheet owns an immutable before/after pair. Cache only the last
    // previewed source on each side; alternate scrubbing is bounded.
    private var masterCache: [Bool:(source:Int,project:Project)] = [:]
    func masterImage(_ host:Project, frame:Int, side:Bool) -> Data? {
        guard !Task.isCancelled, let m = host.filmMaster, let location = m.index(at:frame) else { return nil }
        if let cached = masterCache[side], cached.source == location.source {
            return image(cached.project,at:cached.project.frameClock.seconds(location.frame))
        }
        guard let found = try? FilmMaster.picture(project:host,frame:frame) else { return nil }
        masterCache[side] = (location.source,found.project)
        return image(found.project,at:found.time)
    }
    func image(_ project: Project, at time: Double) -> Data? {
        guard !Task.isCancelled else { return nil }
        guard project.canvasWidth.isFinite, project.canvasWidth >= 1, project.canvasHeight.isFinite,
              project.canvasHeight >= 1 else { return nil }
        if renderer == nil || renderer?.setupError != nil { renderer = Renderer.make() }
        guard let renderer, renderer.setupError == nil else { return nil }
        let scale = 640 / max(project.canvasWidth, project.canvasHeight)
        let w = max(1, Int((project.canvasWidth * scale).rounded()))
        let h = max(1, Int((project.canvasHeight * scale).rounded()))
        guard let mattes = try? CompositeMaskGraph.plan(project) else { return nil }
        if !mattes.order.isEmpty {
            // A hidden matte source's isolated children still need textures.
            // The shot window pins them without editing the review project.
            renderer.prepare(project:project,streamingShotAssets:true)
            guard !Task.isCancelled,
                  let pixels = renderer.renderBGRA(project:project,time:time,width:w,height:h) else { return nil }
            return Exporter.pngData(from:pixels,width:w,height:h)
        }
        let pose = Pose(project: project, time: time)
        var ids = Set<UUID>()
        for l in project.layers where pose.isVisible(l) {
            // Blank vector cels intentionally have no raster asset.
            if l.kind == .vector && l.art == nil && l.tags.contains(CelExposure.drawingTag) { continue }
            ids.insert(l.id)
            for m in l.maskStencils where pose.layerAt(m.source)?.isRenderable == true { ids.insert(m.source) }
        }
        var visible = project
        visible.layers.removeAll { $0.isRenderable && !ids.contains($0.id) }
        guard !Task.isCancelled else { return nil }
        renderer.prepare(project: visible)
        guard !Task.isCancelled, ids.allSatisfy({ renderer.cache.asset(for: $0) != nil }),
              let pixels = renderer.renderBGRA(project: project, time: time, width: w, height: h) else { return nil }
        return Exporter.pngData(from: pixels, width: w, height: h)
    }
}
