@MainActor
func testPresenter(_ p: Project, _ folder: URL) async throws {
    func waitUntil(_ monitor: LiveCastMonitor, _ phase: LiveCastMonitor.Phase, line: Int = #line) async throws {
        for _ in 0..<500 {
            if monitor.phase == phase { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Monitor \(line) expected \(phase), got \(monitor.phase) \(monitor.message)")
    }
    let vm = AppModel()
    vm.project = p
    let board = LiveCastMonitor()
    board.bind(vm)
    expect(board.phase == .idle && PerformanceInputs.opened.isEmpty)
    // No bundled example (5c10e5e): a received packet plays on the actors of the
    // open document, bound by the default routes.
    board.read(folder.appendingPathComponent("TwoActors.cast.json"))
    try await waitUntil(board,.review)
    expect(board.draft?.clips.count == 2 && board.count == 2 && board.origin == "合演包 · 默认绑定回放")
    board.play(); board.tick()
    expect(board.playing && board.time.isFinite)
    board.mute(0); expect(board.muted == [0])
    board.reset(keepingPacket:true)
    expect(board.phase == .idle && board.packet != nil)
    board.rebind()
    try await waitUntil(board,.review)
    expect(board.draft?.clips.count == 2 && board.origin == "已重新绑定 · 合演包")
    board.reset()
    expect(board.phase == .idle && board.packet == nil)
    board.read(folder.appendingPathComponent("TwoActors.cast.json"))
    try await waitUntil(board,.review)
    expect(board.draft?.clips.count == 2 && !vm.history.canUndo && vm.project == p)
    board.reset()
    board.demo()
    try await waitUntil(board,.review)
    expect(PerformanceInputs.opened.isEmpty && board.draft?.frames == 48)
    let original = board.draft?.project
    board.open(retake:1)
    try await waitUntil(board,.live)
    expect(board.armed == [1] && PerformanceInputs.opened.isEmpty)
    board.interrupt(background:true)
    expect(board.phase == .review && board.draft?.project == original)
    board.reset()
    // A solo retake of actor two must not silently open controller one.
    let pads = PerformanceInputs.controllerRoster
    let second = ObjectIdentifier(pads[1])
    let padBoard = LiveCastMonitor()
    padBoard.bind(vm)
    padBoard.routes[0].source = .pad; padBoard.routes[1].source = .pad
    padBoard.demo(); try await waitUntil(padBoard,.review)
    let old = padBoard.draft?.project
    padBoard.open(retake:1); try await waitUntil(padBoard,.live)
    expect(PerformanceInputs.openedPads == [second])
    padBoard.cancel()
    PerformanceInputs.controllerRoster = [pads[1],pads[0]]
    padBoard.open(retake:1); try await waitUntil(padBoard,.live)
    expect(PerformanceInputs.openedPads == [second,second])
    padBoard.cancel()
    PerformanceInputs.controllerRoster = [pads[0],NSObject()]
    padBoard.open(retake:1); try await waitUntil(padBoard,.review)
    expect(PerformanceInputs.openedPads == [second,second] && PerformanceInputs.activeCount == 0)
    expect(padBoard.draft?.project == old && !vm.history.canUndo)
    padBoard.close(); PerformanceInputs.controllerRoster = pads
    PerformanceInputs.opened = []
    print("PASS pad retake: actor two, roster reorder, replacement refusal, no partial write (adapter doubles)")
    // Failure on the last adapter closes the already opened camera.
    board.routes[0].source = .face
    board.routes[1] = LiveCast.suggested(p,head:LiveCast.heads(in:p)[1],source:.microphone)
    PerformanceInputs.refuseMic = true
    board.open()
    try await waitUntil(board,.idle)
    expect(PerformanceInputs.opened == [.face,.microphone] && PerformanceInputs.activeCount == 0)
    PerformanceInputs.refuseMic = false
    PerformanceInputs.opened = []
    board.routes[1] = LiveCast.suggested(p,head:LiveCast.heads(in:p)[1],source:.face)
    board.open()
    try await waitUntil(board,.live)
    expect(PerformanceInputs.activeCount == 1 && PerformanceInputs.opened == [.face])
    board.tick()
    board.calibrate()
    try await Task.sleep(nanoseconds: 68_000_000)
    board.tick()
    expect(board.canRecord)
    board.record()
    expect(board.phase == .recording)
    board.interrupt(background:false)
    expect(board.phase == .idle && PerformanceInputs.activeCount == 0 && !vm.history.canUndo)
    board.demo()
    try await waitUntil(board,.review)
    vm.revision += 1
    board.invalidate(vm)
    expect(board.phase == .stale && !board.apply(vm) && vm.project == p)
    let commit = LiveCastMonitor()
    commit.bind(vm); commit.demo()
    try await waitUntil(commit,.review)
    expect(commit.apply(vm) && vm.history.canUndo && vm.project.actionList.count == 2)
    print("PASS production LiveCastMonitor: idle/demo/file privacy, calibration, one shared camera, retake cancellation, adapter failure cleanup, stale draft, commit. Host-only adapter doubles.")
}
try await testPresenter(p, dir)
