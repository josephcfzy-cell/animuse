import Combine
import Foundation
import UIKit

/// Multiple faces share one AR session, controllers are pinned by object
/// identity, and only armed slots own hardware. No AI or file importer may
/// activate this adapter. Close also revokes in-flight permission requests.
@MainActor
private final class CastInputs {
    private var bank: [Int: PerformanceInputs] = [:]
    private var camera: PerformanceInputs?
    private var indices: [Int] = []
    private var faces: [Int] = []
    private var token: UUID?

    // Keep the actual object alive between takes. A disconnected controller
    // cannot donate a reused object address to another actor. Never stored in a
    // project or packet; reset drops references, and close stops all polling.
    private var assignments = [Int: AnyObject]()
    func forgetAssignments() { assignments.removeAll() }

    func open(_ routes: [FacePerformance.Route], armed: [Int], retake: Bool) async throws {
        close()
        if !retake { forgetAssignments() }
        guard !armed.isEmpty, Set(armed).count == armed.count, armed.allSatisfy(routes.indices.contains)
        else { throw LiveCast.Issue.aborted }
        let current = UUID()
        token = current
        indices = armed
        faces = armed.filter { routes[$0].source == .face }
        let pads = armed.filter { routes[$0].source == .pad }
        let allPads = routes.indices.filter { routes[$0].source == .pad }
        let snapshot = pads.isEmpty ? [] : PerformanceInputs.controllerRoster
        var staged = assignments
        guard faces.count <= PerformanceInputs.faceCapacity else { throw PerformanceInputs.Failure.camera }
        guard pads.count <= PerformanceInputs.padCount else { throw PerformanceInputs.Failure.pad }
        func active() throws {
            guard token == current, !Task.isCancelled else { throw CancellationError() }
        }
        var claimed = Set<ObjectIdentifier>()
        for slot in pads {
            try active()
            let expected: AnyObject
            if let old = staged[slot] { expected = old }
            else {
                guard let ordinal = allPads.firstIndex(of: slot), snapshot.indices.contains(ordinal)
                else { throw PerformanceInputs.Failure.pad }
                expected = snapshot[ordinal]
            }
            guard let index = PerformanceInputs.controllerRoster.firstIndex(where: { $0 === expected })
            else { throw PerformanceInputs.Failure.pad }
            let input = PerformanceInputs()
            bank[slot] = input
            try await input.open(.pad, padIndex: index)
            guard let key = input.controllerID, key == ObjectIdentifier(expected), claimed.insert(key).inserted,
                  !staged.contains(where: { $0.key != slot && $0.value === expected })
            else { throw PerformanceInputs.Failure.pad }
            staged[slot] = expected
        }
        if !faces.isEmpty {
            try active()
            let input = PerformanceInputs()
            camera = input
            try await input.open(.face, faces: faces.count)
        }
        for slot in armed where routes[slot].source == .microphone {
            try active()
            let input = PerformanceInputs()
            bank[slot] = input
            try await input.open(.microphone)
        }
        try active()
        assignments = staged
    }

    func poll(_ touches: [FacePerformance.Signal]) throws -> [FacePerformance.Signal?] {
        let tracked = try camera?.nextFaces() ?? []
        guard token != nil, tracked.count == faces.count else { throw LiveCast.Issue.aborted }
        return try indices.map { slot in
            if let index = faces.firstIndex(of: slot) { return tracked[index] }
            if let input = bank[slot] { return try input.next(touch: .init()) }
            return touches[slot]
        }
    }

    func close() {
        token = nil
        camera?.close(); camera = nil
        bank.values.forEach { $0.close() }
        bank.removeAll(); faces.removeAll(); indices.removeAll()
    }
}

@MainActor
final class LiveCastMonitor: ObservableObject {
    typealias FP = FacePerformance
    enum Phase { case idle, opening, live, recording, processing, review, stale }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var draft: LiveCast.Draft?
    @Published private(set) var packet: LiveCast.Packet?
    @Published private(set) var armed: [Int] = []
    @Published private(set) var image: UIImage?
    @Published private(set) var renderFailure = false
    @Published private(set) var ready = false
    @Published private(set) var canRecord = false
    @Published private(set) var levels: [Double] = []
    @Published private(set) var time = 0.0
    @Published private(set) var playing = false
    @Published private(set) var muted: Set<Int> = []
    @Published private(set) var origin = ""
    @Published var message = ""
    @Published var name = ""
    @Published var count = 2
    @Published var routes = Array(repeating: FP.Route(source: .touch), count: 4)
    @Published var touches = Array(repeating: FP.Signal(), count: 4)
    private(set) var base = Project()
    private(set) var start = 0.0

    private var epoch: UUID?
    private var revision = 0
    private let devices = CastInputs()
    private var session: LiveCast.Session?
    private var background: Project?
    private var task: Task<Void, Never>?
    private var request = UUID()
    private var clockOrigin = 0.0, lastFrame = -1.0, lastStatus = -1.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var painter = PerformancePainter()
    private var painting: Task<Void, Never>?
    private var paintToken = UUID()
    private var pending: (Project, Double)?
    private var selected: [FP.Route] { Array(routes.prefix(count)) }

    func bind(_ vm: AppModel) {
        guard epoch == nil else { return }
        vm.pause()
        epoch = vm.documentEpoch; revision = vm.revision
        base = vm.project; start = vm.currentTime
        let heads = LiveCast.heads(in: base)
        count = min(4, max(2, heads.count))
        for (i, head) in heads.prefix(4).enumerated() { routes[i] = LiveCast.suggested(base, head: head) }
        let names = Set(base.actionList.map(\.name) + base.actionInstanceList.map(\.name))
        var index = 1
        while (1...4).contains(where: { names.contains("合演 \(index) · \($0)") }) { index += 1 }
        name = "合演 \(index)"
        paint(base, start)
    }

    func invalidate(_ vm: AppModel) {
        guard let epoch, epoch != vm.documentEpoch || revision != vm.revision else { return }
        close(); phase = .stale; message = FP.Issue.stale.localizedDescription
    }

    func open(retake index: Int? = nil) {
        guard index == nil ? phase == .idle : phase == .review else { return }
        do {
            if let index {
                guard let draft, draft.routes.indices.contains(index) else { throw LiveCast.Issue.retake }
                armed = [index]
                background = draft.preview(muting: [index])
            } else {
                try LiveCast.preflight(selected, in: base, start: start, name: name)
                armed = Array(0..<count); background = base
            }
        } catch { message = error.localizedDescription; return }
        let active = draft?.routes ?? selected
        let token = UUID()
        request = token
        playing = false; phase = .opening; message = ""
        clearPreview()
        task = Task { [weak self] in
            guard let self, self.request == token else { return }
            do {
                try await self.devices.open(active, armed: self.armed, retake: index != nil)
                guard self.request == token, !Task.isCancelled else { return }
                self.clockOrigin = self.now
                self.session = try LiveCast.Session(routes: self.armed.map { active[$0] }, now: self.clockOrigin)
                self.phase = .live
            } catch {
                if self.request == token { self.cancel(error.localizedDescription) }
            }
        }
    }

    func tick() {
        let clock = now
        if phase == .review, playing, let draft {
            guard clock - lastFrame >= 1.0 / 24.0, painting == nil else { return }
            lastFrame = clock
            seek((clock - clockOrigin).truncatingRemainder(dividingBy: draft.duration), pause: false)
            return
        }
        guard phase == .live || phase == .recording else { return }
        do {
            let signals = try devices.poll(touches)
            guard try session?.receive(signals, at: clock) == true else { finish(); return }
            guard let session else { return }
            if phase == .recording, let draft, session.elapsed >= max(0.1, draft.duration) {
                finish(); return
            }
            if clock - lastStatus > 1.0 / 15.0 {
                ready = session.ready; canRecord = session.canRecord
                levels = session.runs.map { $0.ready ? $0.value.jaw : -1 }
                time = session.elapsed
                lastStatus = clock
            }
            guard session.ready, let background, painting == nil, clock - lastFrame >= 1.0 / 20.0 else { return }
            lastFrame = clock
            let playhead = (draft?.start ?? start) + (phase == .recording ? clock - clockOrigin : 0)
            paint(try session.frame(in: background, at: playhead), playhead)
        } catch { cancel(error.localizedDescription) }
    }

    func calibrate() {
        guard phase == .live else { return }
        do { try session?.calibrate(at: now); message = "" }
        catch { message = error.localizedDescription }
    }

    func record() {
        guard phase == .live, session != nil else { return }
        do {
            clockOrigin = now
            try session?.begin(at: clockOrigin)
            phase = .recording; message = ""
        } catch { message = error.localizedDescription }
    }

    func finish() {
        guard phase == .recording, let session else { return }
        do {
            let recordings = try session.complete(at: now)
            let guide = draft, slot = armed[0], p = base, t = start, n = name
            stopInput()
            process(label: guide == nil ? "本机录制" : origin + " · 已补录") {
                if let guide { return try LiveCast.replace(slot, in: guide, recording: recordings[0]) }
                return try LiveCast.prepare(in: p, recordings: recordings, start: t, name: n)
            }
        } catch { cancel(error.localizedDescription) }
    }

    func demo() {
        guard phase == .idle else { return }
        let p = base, routes = selected, t = start, n = name
        process(label: "合成排练 · 未使用设备") {
            try LiveCast.rehearsal(in: p, routes: routes, start: t, name: n)
        }
    }

    private func process(label: String, work: @escaping @Sendable () throws -> LiveCast.Draft) {
        let token = UUID()
        request = token; phase = .processing; message = ""
        task = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { try work() }
            do {
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard let self, token == self.request, !Task.isCancelled else { return }
                self.review(result, label: label)
            } catch {
                if let self, token == self.request { self.cancel(error.localizedDescription) }
            }
        }
    }

    private func review(_ result: LiveCast.Draft, label: String) {
        clearPreview()
        draft = result; phase = .review; origin = label
        muted = []; playing = false
        seek(result.duration * 0.36)
    }

    func seek(_ offset: Double, pause: Bool = true) {
        guard phase == .review, let draft else { return }
        if pause { playing = false }
        time = min(draft.duration, max(0, offset))
        paint(draft.preview(muting: muted), draft.start + time)
    }

    func play() {
        guard phase == .review else { return }
        clockOrigin = now - time
        playing.toggle()
    }

    func mute(_ index: Int) {
        if !muted.insert(index).inserted { muted.remove(index) }
        seek(time, pause: false)
    }

    func read(_ url: URL) {
        guard phase == .idle else { return }
        let token = UUID()
        request = token; phase = .processing; message = ""
        task = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { try Self.readFile(url) }
            do {
                let packet = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard let self, token == self.request, !Task.isCancelled else { return }
                self.packet = packet; self.count = packet.lanes.count
                // No bundled avatars: a received performance plays on the actors of
                // the open document. Bind the default routes when it has enough heads.
                let heads = LiveCast.heads(in: self.base)
                if heads.count >= packet.lanes.count {
                    for (i, head) in heads.prefix(packet.lanes.count).enumerated() {
                        self.routes[i] = LiveCast.suggested(self.base, head: head)
                    }
                    let p = self.base, t = self.start, n = self.name
                    let routes = Array(self.routes.prefix(packet.lanes.count))
                    self.process(label: "合演包 · 默认绑定回放") {
                        try LiveCast.replay(packet, in: p, routes: routes, start: t, name: n)
                    }
                } else {
                    self.phase = .idle
                    self.message = "合演包已载入，含 \(packet.lanes.count) 路表演。当前工程只有 \(heads.count) 位带头部骨骼的演员；准备好 \(packet.lanes.count) 位后点「重新绑定」。"
                }
            } catch {
                if let self, token == self.request { self.cancel(error.localizedDescription) }
            }
        }
    }

    nonisolated private static func readFile(_ url: URL) throws -> LiveCast.Packet {
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) <= LiveCast.maxBytes
        else { throw LiveCast.Issue.packet }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= LiveCast.maxBytes {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(65536, LiveCast.maxBytes + 1 - data.count)),
                  !chunk.isEmpty else { break }
            data.append(chunk)
        }
        let packet = try LiveCast.decode(data)
        try Task.checkCancellation()
        return packet
    }

    func rebind() {
        guard phase == .idle, let packet else { return }
        let p = base, routes = selected, t = start, n = name
        process(label: "已重新绑定 · 合演包") {
            try LiveCast.replay(packet, in: p, routes: routes, start: t, name: n)
        }
    }

    func apply(_ vm: AppModel) -> Bool {
        guard let epoch, let draft, phase == .review else { return false }
        do {
            try vm.commitCast(draft, epoch: epoch, revision: revision)
            self.epoch = nil; close()
            return true
        } catch { message = error.localizedDescription; return false }
    }

    func interrupt(background: Bool) {
        playing = false
        if phase == .recording || phase == .live || (phase == .opening && background) {
            cancel("输入已停止，未写入。")
        }
    }

    func cancel(_ reason: String = "") {
        stopInput(); clearPreview()
        message = reason
        if let draft { review(draft, label: origin) }
        else { devices.forgetAssignments(); phase = .idle; paint(base, start) }
    }

    func reset(keepingPacket: Bool = false) {
        devices.forgetAssignments()
        draft = nil
        if !keepingPacket { packet = nil }
        cancel()
    }

    func close() {
        devices.forgetAssignments()
        stopInput(); clearPreview()
        draft = nil; packet = nil
    }

    private func stopInput() {
        request = UUID()
        task?.cancel(); task = nil
        devices.close(); session = nil; background = nil
        armed = []; levels = []
        touches = Array(repeating: FP.Signal(), count: 4)
        ready = false; canRecord = false; playing = false; time = 0
    }

    private func clearPreview() {
        paintToken = UUID()
        painting?.cancel(); painting = nil; pending = nil
        image = nil; renderFailure = false
    }

    private func paint(_ p: Project, _ t: Double) {
        guard painting == nil else { pending = (p, t); return }
        let token = paintToken, painter = self.painter
        painting = Task { [weak self] in
            let data = await painter.frame(p, at: t)
            guard let self, !Task.isCancelled, self.paintToken == token else { return }
            self.painting = nil
            if let next = self.pending {
                self.pending = nil; self.paint(next.0, next.1)
            } else {
                self.image = data.flatMap { UIImage(data: $0) }
                self.renderFailure = self.image == nil
            }
        }
    }
}
