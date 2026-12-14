import Combine
import Foundation
import UIKit

/// Owns one document snapshot, one set of inputs and one bounded preview queue.
/// There is no call to open a device during init, bind, demo, review or commit.
@MainActor
final class PerformanceMonitor: ObservableObject {
    enum Phase { case idle, opening, live, recording, review, stale }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var image: UIImage?
    @Published private(set) var previewFailed = false
    @Published private(set) var message = ""
    @Published private(set) var videoProgress: (Int,Int)?
    @Published private(set) var reviewedVideo = false
    @Published private(set) var calibrated = false
    @Published private(set) var receiving = false
    @Published private(set) var level = 0.0
    @Published private(set) var elapsed = 0.0
    @Published private(set) var reviewTime = 0.0
    @Published private(set) var draft: FacePerformance.Draft?
    @Published var route = FacePerformance.Route()
    @Published var touch = FacePerformance.Signal()
    @Published var name = ""
    private(set) var base = Project()
    private(set) var start = 0.0
    private(set) var synthetic = false

    private var epoch: UUID?
    private var revision = 0
    private let inputs = PerformanceInputs()
    private var request: Task<Void, Never>?
    private var access: UUID?
    private var run: FacePerformance.Rehearsal?
    private var clockOrigin = 0.0
    private var lastRefresh = 0.0
    private var lastStatus = 0.0
    private let painter = PerformancePainter()
    private var painting: Task<Void, Never>?
    private var generation = UUID()
    private var pending: (Project, Double)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func bind(_ vm: AppModel) {
        guard epoch == nil else { return }
        vm.pause()
        base = vm.project
        start = vm.currentTime
        epoch = vm.documentEpoch
        revision = vm.revision
        select(PerformanceInputs.canTrackFace ? .face : .touch)
        let names = Set(base.actionList.map(\.name) + base.actionInstanceList.map(\.name))
        var number = 1
        while names.contains("表演 \(number)") { number += 1 }
        name = "表演 \(number)"
        paint(base, at: start)
    }

    func select(_ source: FacePerformance.Source) {
        guard phase == .idle else { return }
        message = ""
        let saved = source == .microphone ? base.microphoneDial : source == .pad ? base.controllerDial : nil
        if let saved {
            do { route = try FacePerformance.boundRoute(saved,in:base) }
            catch {
                route = .init(source:source)
                message = "已存映射的目标不可用。未自动改绑，请重新选择目标。"
            }
            return
        }
        route = .suggested(base, source: source)
        if source == .microphone { route.dialInput = .level; route.threshold = -48 }
        if source == .pad { route.dialInput = .rightTrigger; route.threshold = 0 }
    }

    func persistDial(in vm: AppModel, remove:Bool) -> Bool {
        guard phase == .idle, let epoch, vm.documentEpoch == epoch, vm.revision == revision, vm.project == base,
              route.source == .pad || route.source == .microphone else { message = FacePerformance.Issue.stale.localizedDescription; return false }
        let mic = route.source == .microphone
        var dial: AudioArrangement.Dial?
        if !remove {
            guard let id = route.dial else { message = "请先选择要绑定的控制骨。"; return false }
            let input = route.dialInput ?? (mic ? .level : .rightTrigger)
            let proposed = AudioArrangement.Dial(input:input,bone:id,minimum:route.dialMin,maximum:route.dialMax,
                gain:route.gain,smoothing:route.smoothing,threshold:mic ? route.microphoneGate : route.threshold,
                button:route.button == nil ? nil : route.buttonSource, action:route.button)
            do { _ = try FacePerformance.boundRoute(proposed,in:base) }
            catch { message = error.localizedDescription; return false }
            dial = proposed
        }
        vm.mutate(label:remove ? "移除表演映射" : "保存表演映射",coalesce:0) {
            if mic { $0.microphoneDial = dial } else { $0.controllerDial = dial }
        }
        self.epoch = nil
        close()
        return true
    }

    func invalidate(_ vm: AppModel) {
        guard let epoch, epoch != vm.documentEpoch || revision != vm.revision else { return }
        close()
        phase = .stale
        message = FacePerformance.Issue.stale.localizedDescription
    }

    /// No capture session: use only embedded PNGs already selected by the
    /// owner. A stale document, cancellation or dismissal cannot publish.
    func analyzeVideo(_ source: UUID) {
        guard phase == .idle, route.source == .face || route.source == .touch else { return }
        var selected = route
        selected.source = .face
        selected.button = nil
        let snapshot = base, title = name, offset = start
        do {
            try FacePerformance.preflight(in:snapshot,route:selected,start:offset,name:title)
            guard let layer = snapshot.layer(source), MotionTracking.isSequence(layer),
                  [selected.eyes,selected.mouth].compactMap({snapshot.layer($0)}).allSatisfy({ !MotionTracking.isSequence($0) })
            else { throw VideoFace.Issue.source }
        } catch { message = error.localizedDescription; return }
        message = ""
        synthetic = false
        reviewedVideo = false
        videoProgress = (0,0)
        phase = .opening
        let token = UUID()
        access = token
        let assignment = selected
        let notify: @Sendable (Int,Int) -> Void = { [weak self] index,count in
            Task { @MainActor [weak self] in
                guard let self, self.access == token, self.phase == .opening,
                      (self.videoProgress?.0 ?? 0) < index else { return }
                self.videoProgress = (index,count)
            }
        }
        request = Task { [weak self] in
            let analysis = Task.detached(priority:.userInitiated) {
                let input = try VideoFace.recording(snapshot,source:source,route:assignment,
                    detector:{ try VideoFace.detect($0,index:$1) },progress:notify)
                let draft = try FacePerformance.prepare(in:snapshot,recording:input,start:offset,name:title)
                try ProjectFile.validate(draft.project)
                return draft
            }
            do {
                let draft = try await withTaskCancellationHandler(operation:{ try await analysis.value },
                                                                  onCancel:{ analysis.cancel() })
                guard let self, self.access == token, !Task.isCancelled else { return }
                self.request = nil; self.access = nil; self.videoProgress = nil
                self.reviewedVideo = true
                self.present(draft)
            } catch {
                guard let self, self.access == token else { return }
                self.discard(error.localizedDescription)
            }
        }
    }

    func startInput() {
        guard phase == .idle else { return }
        do {
            try FacePerformance.preflight(in: base, route: route, start: start, name: name)
        } catch { message = error.localizedDescription; return }
        message = ""
        synthetic = false
        phase = .opening
        let token = UUID()
        access = token
        request = Task { [weak self] in
            guard let self, self.access == token else { return }
            do {
                try await self.inputs.open(self.route.source)
                guard self.access == token, !Task.isCancelled else { return }
                self.clockOrigin = self.now
                self.run = .init(route: self.route, now: self.clockOrigin)
                self.phase = .live
            } catch {
                guard self.access == token else { return }
                self.discard(error.localizedDescription)
            }
        }
    }

    func tick() {
        guard phase == .live || phase == .recording else { return }
        let time = now
        do {
            let signal = try inputs.next(touch: touch, route:route)
            guard try run?.receive(signal, at: time) == true else { finish(); return }
            guard let run else { return }
            if time - lastStatus >= 1.0/15.0 {
                receiving = run.ready
                calibrated = run.calibrated
                level = route.dial == nil ? run.value.jaw : route.drive(run.value)
                elapsed = run.elapsed
                lastStatus = time
            }
            // Only a fresh sample should move a frame. Dropping busy frames
            // never drops an input sample or creates an unbounded GPU queue.
            guard signal != nil, run.ready, painting == nil, time - lastRefresh >= 1.0/20.0 else { return }
            lastRefresh = time
            let playhead = start + (time - clockOrigin)
            let trigger = run.lastButton.map { start + ($0 - clockOrigin) }
            let project = try FacePerformance.live(in: base, route: route, signal: run.value,
                                                   at: playhead, activeButtonAt: trigger)
            paint(project, at: playhead)
        } catch { discard(error.localizedDescription) }
    }

    func calibrate() {
        guard phase == .live else { return }
        do {
            try run?.calibrate(at: now)
            calibrated = true
            message = ""
        } catch { message = error.localizedDescription }
    }

    func begin() {
        guard phase == .live else { return }
        do {
            clockOrigin = now
            try run?.begin(at: clockOrigin)
            phase = .recording
            message = ""
        } catch { message = error.localizedDescription }
    }

    func finish() {
        guard phase == .recording else { return }
        do {
            guard let recorder = try run?.complete(at: now) else { throw FacePerformance.Issue.noSignal }
            stopInput()
            try stage(recorder)
        } catch { discard(error.localizedDescription) }
    }

    func demo() {
        guard phase == .idle else { return }
        do {
            var recorder = FacePerformance.Recorder(route: route)
            for sample in FacePerformance.calibrationTake() {
                var signal = sample.value
                if route.source == .microphone {
                    signal = .envelope(rms:signal.jaw * 0.34, gateDB:route.microphoneGate)
                } else if route.source == .pad, route.dialInput != nil {
                    let pressed: Set<AudioArrangement.Dial.Button> = (0.4...0.55).contains(sample.time) ? [route.buttonSource] : []
                    let axes = FacePerformance.Controller(leftX:signal.horizontal,leftY:signal.vertical,rightX:signal.roll/40,
                        rightY:-signal.horizontal,leftTrigger:signal.blink,rightTrigger:signal.jaw,pressed:pressed)
                    signal = try axes.signal(route)
                }
                try recorder.append(signal, at: sample.time)
            }
            synthetic = true
            try stage(recorder)
        } catch { discard(error.localizedDescription) }
    }

    private func stage(_ recording: FacePerformance.Recorder) throws {
        let take = try FacePerformance.prepare(in: base, recording: recording, start: start, name: name)
        reviewedVideo = false
        present(take)
    }

    private func present(_ take: FacePerformance.Draft) {
        draft = take
        message = ""
        phase = .review
        clearPreview()
        seek(to: take.duration * 0.45)
    }

    func seek(to offset: Double) {
        guard let draft, phase == .review else { return }
        reviewTime = min(max(0, offset), draft.duration)
        paint(draft.project, at: draft.start + reviewTime)
    }

    func apply(to vm: AppModel) -> Bool {
        guard let epoch, let draft, phase == .review else { return false }
        do {
            try vm.commitPerformance(draft, epoch: epoch, revision: revision)
            self.epoch = nil
            close()
            return true
        } catch { message = error.localizedDescription; return false }
    }

    func interrupt(background: Bool) {
        // A system permission alert may temporarily make the scene inactive.
        guard phase == .live || phase == .recording || (phase == .opening && background) else { return }
        discard("已停止输入。未写入任何动作。")
    }

    private func stopInput() {
        access = nil
        request?.cancel(); request = nil
        videoProgress = nil
        reviewedVideo = false
        inputs.close()
        run = nil
        touch = .init()
        receiving = false
        calibrated = false
        level = 0
        elapsed = 0
    }

    func close() {
        stopInput()
        clearPreview()
        draft = nil
    }

    func discard(_ reason: String = "") {
        close()
        phase = .idle
        message = reason
        paint(base, at: start)
    }

    private func clearPreview() {
        generation = UUID()
        painting?.cancel(); painting = nil
        pending = nil
        image = nil
        previewFailed = false
    }

    private func paint(_ project: Project, at time: Double) {
        guard painting == nil else { pending = (project, time); return }
        let token = generation
        let painter = self.painter
        painting = Task { [weak self] in
            let bytes = await painter.frame(project, at: time)
            guard let self, !Task.isCancelled, self.generation == token else { return }
            self.painting = nil
            if let next = self.pending {
                self.pending = nil
                self.paint(next.0, at: next.1)
            } else {
                self.image = bytes.flatMap { UIImage(data: $0) }
                self.previewFailed = self.image == nil
            }
        }
    }
}

/// The asset tree is frozen for this sheet: only action channels change.
/// Prepare once, never build an entire second project on each sensor callback.
actor PerformancePainter {
    private var renderer: Renderer?
    func frame(_ p: Project, at time: Double) -> Data? {
        guard !Task.isCancelled, p.canvasWidth.isFinite, p.canvasHeight.isFinite,
              p.canvasWidth >= 1, p.canvasHeight >= 1, time.isFinite else { return nil }
        if renderer == nil {
            renderer = Renderer.make()
            if renderer?.setupError == nil { renderer?.prepare(project: p, streamingShotAssets: true) }
        }
        let scale = 512.0 / max(p.canvasWidth, p.canvasHeight)
        let width = max(1, Int((p.canvasWidth * scale).rounded()))
        let height = max(1, Int((p.canvasHeight * scale).rounded()))
        guard !Task.isCancelled, let renderer, renderer.setupError == nil,
              let bytes = renderer.renderBGRA(project: p, time: time, width: width, height: height),
              !Task.isCancelled else { return nil }
        return Exporter.pngData(from: bytes, width: width, height: height)
    }
}
