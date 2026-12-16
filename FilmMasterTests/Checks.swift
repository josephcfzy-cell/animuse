var assertions = 0
func check(_ result:Bool, _ message:String = #function, line:Int = #line) {
    precondition(result,"\(line): \(message)")
    assertions += 1
}
func reject(_ body:() throws->Void, line:Int = #line) {
    do { try body(); fatalError("Expected rejection at line \(line)") } catch { assertions += 1 }
}
let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
func url(_ leaf:String) -> URL { root.appendingPathComponent(leaf) }
func data(_ leaf:String) throws -> Data { try Data(contentsOf:url(leaf)) }
let (host,voice,_) = try ProjectPack.load(data("shot-0.animuse-pack"))
try voice!.write(to:url("cue.wav"),options:.withoutOverwriting)
var p = host
let green = try data("shot-1.animuse-pack"), blue = try data("shot-2.animuse-pack")
let a = try FilmMasterMedia.add(green,to:&p)
let b = try FilmMasterMedia.add(blue,to:&p)
check(a == 1 && b == 2)
try p.masterInsert(source:0,start:4,count:22,at:0,scene:"岬角")
try p.masterInsert(source:1,start:8,count:18,at:1,scene:"转场")
try p.masterInsert(source:2,start:17,count:20,at:2,scene:"蓝调")
try p.masterTrim(at:2,start:11,count:19)
try p.masterMove(from:2,to:1)
try p.masterScene(at:2,scene:"岬角")
try p.masterSound(at:0,gain:0.65,lead:0,tail:4,fadeIn:3,fadeOut:7)
try p.masterSound(at:1,gain:0.42,lead:3,tail:5,fadeIn:7,fadeOut:5)
try p.masterDuplicate(at:0,to:3)
try p.masterTrim(at:3,start:34,count:16)
try p.masterSound(at:3,gain:0.75,lead:2,tail:0,fadeIn:3,fadeOut:2)
check(p.filmMaster!.frames == 75)
check(p.filmMaster!.cuts.map(\.source) == [0,2,1,0])
let pristine = p
try p.masterSplit(at:1,offset:9)
check(p.filmMaster!.cuts.count == 5)
check(p.filmMaster!.cuts[1].lead == 3 && p.filmMaster!.cuts[1].fadeOut == 0)
check(p.filmMaster!.cuts[2].tail == 5 && p.filmMaster!.cuts[2].fadeIn == 0)
for i in 0..<75 {
    let x = p.filmMaster!.index(at:i)!, y = pristine.filmMaster!.index(at:i)!
    check(x.source == y.source && x.frame == y.frame)
}
check(p.filmMaster!.index(at:-1) == nil && p.filmMaster!.index(at:75) == nil)
let stable = p
reject { try p.masterSound(at:0,gain:Double.nan,lead:0,tail:0,fadeIn:0,fadeOut:0) }
reject { try p.masterSound(at:0,gain:1,lead:Int.max,tail:0,fadeIn:0,fadeOut:0) }
reject { try p.masterSound(at:0,gain:1,lead:0,tail:0,fadeIn:12,fadeOut:11) }
reject { try p.masterInsert(source:Int.max,start:0,count:1,at:1,scene:"invalid") }
reject { try p.masterInsert(source:0,start:0,count:Int.max,at:1,scene:"invalid") }
reject { try p.masterTrim(at:1,start:Int.min,count:2) }
reject { try p.masterTrim(at:0,start:61,count:3) }
reject { try p.masterSplit(at:0,offset:1) }
reject { try p.masterScene(at:0,scene:"unsafe\nline") }
reject { try p.masterScene(at:0,scene:String(repeating:"A",count:51)) }
reject { try p.masterDropSource(1) }
reject { try p.masterRemove(at:-1) }
reject { try p.masterMove(from:0,to:0) }
reject { try p.masterDuplicate(at:0,to:99) }
reject { try FilmMasterMedia.add(Data([1,2]),to:&p) }
reject { try FilmMasterMedia.add(data("short.animuse-pack"),to:&p,replacing:2) }
reject { try FilmMasterMedia.add(data("wrong.animuse-pack"),to:&p) }
reject { try FilmMasterMedia.add(data("stale.animuse-pack"),to:&p) }
check(p == stable)
var cleanup = p
try cleanup.masterRemove(at:3)
try cleanup.masterDropSource(1)
check(cleanup.filmMaster!.sources.count == 1 && cleanup.filmMaster!.cuts.map(\.source) == [0,1,1,0])
try cleanup.masterRemove(at:0)
check(cleanup.filmMaster!.cuts[0].lead == 3)
let vm = AppModel()
vm.project = host
let epoch = vm.documentEpoch
reject { try vm.commitFilmMaster(p.filmMaster,epoch:UUID(),revision:0) }
check(vm.history.undoStack.isEmpty)
try vm.commitFilmMaster(p.filmMaster,epoch:epoch,revision:0)
reject { try vm.commitFilmMaster(nil,epoch:epoch,revision:0) }
check(vm.history.undoStack.count == 1 && vm.project == stable)
let restored = vm.history.undo(current:vm.project,time:0)!.0
check(restored == host); vm.project = restored
vm.project = vm.history.redo(current:vm.project,time:0)!.0
check(vm.project == stable)
let library = DocumentLibrary(directory:url("documents"))
let handle = DocumentLibrary.draft(name:"Scene")
try library.save(vm.project,to:handle)
let reopened = try library.open(id:handle.id).0
check(reopened == stable)
try ProjectPack.save(reopened,audioURL:url("cue.wav"),to:url("Master.animuse-pack"))
try ProjectPack.save(pristine,audioURL:url("cue.wav"),to:url("BeforeSplit.animuse-pack"))
let again = try ProjectPack.load(data("Master.animuse-pack")).0
check(again == stable && again.filmMaster!.index(at:31)?.frame == 20)
check(again.masterSummary.contains("镜5") && !again.masterSummary.contains("cue.wav"))
reject { try FilmMasterMedia.add(data("Master.animuse-pack"),to:&p) }
let settings = BatchRenderSettings()
func plan(_ project: Project) throws -> FilmMasterMedia.Plan {
    try .init(project:project,currentAudio:url("cue.wav"),scratch:root,settings:settings)
}
var longEdit = host
let repeated = try FilmMasterMedia.add(green,to:&longEdit)
try longEdit.editFilmMaster { m in
    m.sources = Array(repeating:m.sources[0],count:64)
    m.cuts = (0..<2048).map { i in
        FilmMaster.Cut(source:i % 2 == 0 ? repeated : 64,start:i % 10,count:2,scene:"段落\(i/16)")
    }
}
let reopenedMaster = try ProjectFile.decode(JSONEncoder().encode(longEdit))
let longPlan = try plan(reopenedMaster)
check(longPlan.shots.count == 2 && longPlan.spec.frames == 4096,"resolve only referenced sources")
for index in 0..<4096 {
    let point = longPlan.master.index(at:index)
    check(point?.cut == index/2 && point?.source == (index/2 % 2 == 0 ? 1 : 64) &&
          point?.frame == (index/2 % 10 + index%2),"timeline after reload")
}
reject { try longEdit.masterDuplicate(at:2047,to:2048) }
reject { try FilmMasterMedia.add(green,to:&longEdit) }
check(longEdit == reopenedMaster,"master limit rejection is atomic")
let edit = try plan(again)
let original = try plan(pristine)
check(edit.spec.frames == 75 && edit.spec.fps == 29 && edit.audioSources == [0,2])
let pcm = [0:url("zero.s16"),2:url("two.s16")]
let samples = try FilmMasterMedia.mix(edit,pcm:pcm,to:url("Mixed.wav"))
try FilmMasterMedia.mix(original,pcm:pcm,to:url("PreSplit.wav"))
let beforeMix = try data("PreSplit.wav"), afterMix = try data("Mixed.wav")
check(beforeMix == afterMix && beforeMix.count == 44 + 4*samples)
reject { try FilmMasterMedia.mix(edit,pcm:pcm,to:url("Mixed.wav")) }
reject { try FilmMasterMedia.mix(edit,pcm:[:],to:url("bad.wav")) }
// Compare an alternate with different picture AND audio, but retain the
// original source on the sound path, including both J/L boundary overlaps.
let baseChecks = assertions
var retake = again
try retake.masterReplacePicture(at:0,source:2,start:17)
var compare = retake; compare.filmMaster?.cuts[0].pictureTake = nil
check(compare == again,"only picture override changed")
let retakePlan = try plan(retake)
check(retakePlan.spec == edit.spec && retakePlan.audioSources == [0,2])
try FilmMasterMedia.mix(retakePlan,pcm:pcm,to:url("Retake.wav"))
check(try data("Retake.wav") == afterMix,"full mix byte identical")
for frame in 0..<75 {
    let location = retake.filmMaster!.index(at:frame)!
    if frame < 22 {
        check(location.cut == 0 && location.source == 2 && location.frame == frame+17)
        let view = try FilmMaster.picture(project:retake,frame:frame)
        check(view.project == retakePlan.shots[2]?.picture && view.time == view.project.frameClock.seconds(frame+17))
    } else {
        let old = again.filmMaster!.index(at:frame)!
        check(location.cut == old.cut && location.source == old.source && location.frame == old.frame)
    }
}
var trimmed = retake
try trimmed.masterTrim(at:0,start:5,count:21)
check(trimmed.filmMaster?.cuts[0].pictureStart == 18)
try trimmed.masterDuplicate(at:0,to:0)
check(trimmed.filmMaster?.cuts[0] == trimmed.filmMaster?.cuts[1])
var chopped = retake
try chopped.masterSplit(at:0,offset:12)
check(chopped.filmMaster?.cuts[1].pictureSource == 2 && chopped.filmMaster?.cuts[1].pictureStart == 29)
let choppedPlan = try plan(chopped)
try FilmMasterMedia.mix(choppedPlan,pcm:pcm,to:url("RetakeSplit.wav"))
check(try data("RetakeSplit.wav") == afterMix,"overridden picture split preserved audio samples")
var blocked = retake
reject { try blocked.masterReplacePicture(at:0,source:2,start:62) }
reject { try blocked.masterReplacePicture(at:0,source:2,start:Int.max) }
reject { try blocked.masterReplacePicture(at:0,source:3,start:0) }
reject { try blocked.masterReplacePicture(at:0,source:2,start:17) }
reject { try blocked.masterTrim(at:0,start:52,count:10) }
check(blocked == retake)
try blocked.masterReplacePicture(at:0,source:0,start:4)
check(blocked == again,"re-enter original picture address restores legacy EDL")
var onlyAsPicture = host
try FilmMasterMedia.add(green,to:&onlyAsPicture)
try FilmMasterMedia.add(blue,to:&onlyAsPicture)
try onlyAsPicture.masterInsert(source:0,start:4,count:22,at:0,scene:"岬角")
try onlyAsPicture.masterReplacePicture(at:0,source:2,start:1)
reject { try onlyAsPicture.masterDropSource(2) }
reject { try FilmMasterMedia.add(data("short.animuse-pack"),to:&onlyAsPicture,replacing:2) }
try onlyAsPicture.masterDropSource(1)
check(onlyAsPicture.filmMaster?.cuts[0].pictureSource == 1 && onlyAsPicture.filmMaster?.cuts[0].source == 0)
var corruptTake = retake
corruptTake.filmMaster?.cuts[0].pictureTake?.offset = Int.max
reject { _ = try ProjectFile.decode(JSONEncoder().encode(corruptTake)) }
reject { _ = try FilmMaster.picture(project:retake,frame:75) }
try ProjectPack.save(retake,audioURL:url("cue.wav"),to:url("Retake.animuse-pack"))
check(try ProjectPack.load(data("Retake.animuse-pack")).0 == retake,"archive preserves both source addresses")
print("PASS picture-only take: \(assertions-baseChecks) checks, J/L, original PCM, source retention, trim, split and pack")
var bad = p; bad.filmMaster!.cuts[0].source = Int.min
reject { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
bad = p; bad.fps = 30
reject { _ = try plan(bad) }
bad = p; bad.duration = 0.1
reject { _ = try plan(bad) }
bad = p; bad.filmMaster!.sources[1] = .init(name:"corrupt",frames:64,hasAudio:true,pack:Data([1,2]))
reject { _ = try plan(bad) }
try ProjectPack.save(bad,audioURL:url("cue.wav"),to:url("BadMaster.animuse-pack"))
var long = host
long.fps = 59; long.duration = 3600
try long.masterInsert(source:0,start:0,count:59*3600,at:0,scene:"60 minutes")
try long.masterSplit(at:0,offset:37)
let hour = try plan(long)
check(hour.spec.frames == 212400 && hour.cues.last!.end == 172800000)
reject { try long.masterInsert(source:0,start:0,count:1,at:2,scene:"over") }
for rate in 1...60 {
    var test = host
    test.fps = rate; test.duration = 3600
    for i in 0..<37 { try test.masterInsert(source:0,start:500+i,count:2+i,at:i,scene:"A") }
    let m = try plan(test)
    var cursor = 0
    for c in m.cues { check(c.begin == cursor); cursor = c.end }
    check(cursor == FilmMasterMedia.samples(m.spec.frames,fps:rate))
}
print("PASS master EDL: \(assertions) assertions; \(samples) frames of stereo PCM; pre/post split samples byte-identical; reopen+undo OK")
var sceneMove = p
try sceneMove.masterMoveScene(at:2,direction:-1)
check(sceneMove.filmMaster!.cuts.map(\.source) == [2,2,0,1,0])
check(try sceneMove.filmMaster!.sceneBounds(at:0) == 0..<2)
reject { try sceneMove.masterMoveScene(at:1,direction:-1) }
reject { try sceneMove.masterMoveScene(at:2,direction:0) }
print("PASS contiguous scene move: \(assertions) total checks")
if ProcessInfo.processInfo.environment["MASTER_STRESS"] == "1" {
    // A structurally valid source archive exactly at the embedded-source cap.
    // Whitespace in the JSON avoids depending on platform image/audio codecs.
    var source = Project(name:"Full-size snapshot")
    source.canvasWidth = host.canvasWidth; source.canvasHeight = host.canvasHeight
    source.fps = host.fps; source.duration = host.duration
    let name = "project.json"
    let size = FilmMaster.byteLimit - 30 - 46 - 22 - 2*name.utf8.count
    let stressSource = url("cap.animuse-pack"), stressOuter = url("cap-outer.animuse-pack")
    defer {
        try? FileManager.default.removeItem(at:stressSource)
        try? FileManager.default.removeItem(at:stressOuter)
    }
    do {
        var padded = try JSONEncoder().encode(source)
        padded.append(Data(repeating:0x20,count:size-padded.count))
        let writer = try ZipWriter(url:stressSource)
        try writer.add(name:name,data:padded)
        try writer.finish()
    }
    var outer = source
    do {
        let bytes = try Data(contentsOf:stressSource)
        check(bytes.count == FilmMaster.byteLimit)
        try FilmMasterMedia.add(bytes,to:&outer)
        try outer.masterInsert(source:1,start:7,count:13,at:0,scene:"Capacity")
        reject { try FilmMasterMedia.add(green,to:&outer) }
        try ProjectPack.save(outer,audioURL:nil,to:stressOuter)
    }
    let bytes = try Data(contentsOf:stressOuter)
    let copy = try ProjectPack.load(bytes).0
    check(copy == outer)
    let full = try plan(copy)
    check(full.spec.frames == 13 && full.shots[1]?.picture == source)
    print("PASS exact \(FilmMaster.byteLimit)-byte shot; \(bytes.count)-byte complete outer pack; nested media decode and reopen; over-budget second shot rejected")
}
