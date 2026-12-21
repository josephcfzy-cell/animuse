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

// Keep every picture and replace one audible source with its original J/L
// geometry/timing. Verify full PCM plus an independent window read with
// source offsets, not a file-level alias or an edited picture source.
let priorChecks = assertions
let blueEnd = try FilmMaster.soundCapacity(2,in:again)
var soundOnly = again
try soundOnly.masterReplaceSound(at:0,source:2,start:17,limit:blueEnd)
var unchangedFrameEdit = soundOnly
unchangedFrameEdit.filmMaster?.cuts[0].soundTake = nil
check(unchangedFrameEdit == again,"only requested sound address")
let newAudio = try plan(soundOnly)
check(newAudio.spec == edit.spec && newAudio.audioSources == [0,2])
check(newAudio.cues[0].source == 2 && newAudio.cues[0].offset == newAudio.spec.samples(17))
let n = try FilmMasterMedia.mix(newAudio,pcm:pcm,to:url("SoundRetake.wav"))
let wav = try data("SoundRetake.wav")
let endOfTail = edit.spec.samples(26)
check(n == samples && wav.prefix(44) == afterMix.prefix(44))
check(wav[44..<(44+endOfTail*4)] != afterMix[44..<(44+endOfTail*4)])
check(wav.suffix((n-endOfTail)*4) == afterMix.suffix((n-endOfTail)*4),"all out-of-cut-and-tail samples match")
for f in 0..<75 {
    let a = newAudio.master.index(at:f)!, b = edit.master.index(at:f)!
    check(a.source == b.source && a.frame == b.frame && a.cut == b.cut,"all picture frames preserved")
}
let window = (edit.spec.samples(18)+9)..<(edit.spec.samples(64)-25)
let relevant = newAudio.cues.filter { $0.begin < window.upperBound && $0.end > window.lowerBound }
var sliced = [Int:FilmMasterMedia.PCMSpan]()
for id in Set(relevant.map { $0.source }) {
    let file = try Data(contentsOf:pcm[id]!)
    let low = max(0,relevant.filter { $0.source == id }.map { max(window.lowerBound,$0.begin)+$0.offset }.min()!)
    let high = min(file.count/4,relevant.filter { $0.source == id }.map { min(window.upperBound,$0.end)+$0.offset }.max()!)
    let path = url("window-"+String(id)+".s16")
    try file[(low*4)..<(high*4)].write(to:path)
    sliced[id] = .init(file:path,start:low)
}
check(try FilmMasterMedia.mixWindow(newAudio,pcm:sliced,samples:window,to:url("SoundAudition.wav")) == window.count)
check(try data("SoundAudition.wav").dropFirst(44) == wav[(44+window.lowerBound*4)..<(44+window.upperBound*4)],
      "bounded audition is exact full mix excerpt across J/L and two sources")
var both = retake
try both.masterReplaceSound(at:0,source:2,start:17,limit:blueEnd)
check(both.filmMaster?.cuts[0].pictureSource == retake.filmMaster?.cuts[0].pictureSource)
var shortCandidate = soundOnly
try shortCandidate.masterReplaceSound(at:0,source:2,start:17,limit:43)
reject { try shortCandidate.masterTrim(at:0,start:5,count:22) }
reject { try shortCandidate.masterSound(at:0,gain:0.4,lead:0,tail:5,fadeIn:0,fadeOut:0) }
var noRoom = soundOnly
reject { try noRoom.masterReplaceSound(at:1,source:2,start:2,limit:blueEnd) } // J needs 3 frames.
reject { try noRoom.masterReplaceSound(at:0,source:2,start:39,limit:blueEnd) } // picture duration + L exceeds extent.
reject { try noRoom.masterReplaceSound(at:0,source:1,start:17,limit:blueEnd) } // silent candidate.
reject { try noRoom.masterReplaceSound(at:0,source:2,start:17,limit:blueEnd) } // no change.
reject { try noRoom.masterReplaceSound(at:0,source:2,start:Int.max,limit:blueEnd) }
check(noRoom == soundOnly,"insufficient or silent take is atomic")
try noRoom.masterReplaceSound(at:0,source:0,start:4,limit:try FilmMaster.soundCapacity(0,in:again))
check(noRoom == again,"exact original address restores fallback")
var shifted = soundOnly
try shifted.masterSplit(at:0,offset:12)
check(shifted.filmMaster?.cuts[1].soundStart == 29 && shifted.filmMaster?.cuts[1].tail == 4)
let shiftPlan = try plan(shifted)
try FilmMasterMedia.mix(shiftPlan,pcm:pcm,to:url("SoundRetakeSplit.wav"))
check(try data("SoundRetakeSplit.wav") == wav,"split preserves the alternate audio at the same phase")
var use = host
try FilmMasterMedia.add(green,to:&use)
try FilmMasterMedia.add(blue,to:&use)
try use.masterInsert(source:0,start:4,count:22,at:0,scene:"Sound")
try use.masterReplaceSound(at:0,source:2,start:17,limit:blueEnd)
reject { try use.masterDropSource(2) }
try use.masterDropSource(1)
check(use.filmMaster?.cuts[0].soundSource == 1 && use.filmMaster?.cuts[0].pictureSource == 0)
reject { try FilmMasterMedia.add(green,to:&use,replacing:1) }
var corruptSound = use
corruptSound.filmMaster?.cuts[0].soundTake?.offset = Int.min
reject { _ = try ProjectFile.decode(JSONEncoder().encode(corruptSound)) }
try ProjectPack.save(soundOnly,audioURL:url("cue.wav"),to:url("SoundRetake.animuse-pack"))
check(try ProjectPack.load(data("SoundRetake.animuse-pack")).0 == soundOnly)
print("PASS sound-only take: \(assertions-priorChecks) checks; exact bounded audition window, J/L, source capacity, unchanged picture placement, pack")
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

do {
    let oldAssert = assertions
    var master = again
    // Both adjacent ranges have existing independent takes. These offsets
    // are not authored by the rolling edit and must remain byte-identical.
    try master.masterReplacePicture(at:2,source:0,start:38)
    let red = try FilmMaster.soundCapacity(0,in:master)
    try master.masterReplaceSound(at:3,source:0,start:38,limit:red)
    try master.masterSound(at:3,gain:0.50,lead:2,tail:3,fadeIn:2,fadeOut:3)
    let initial = master
    try master.masterRoll(after:2,by:4)
    let old = initial.filmMaster!, next = master.filmMaster!
    check(old.frames == next.frames && next.cuts.map(\.count) == [22,9,14,14,16])
    check(next.cuts[2].pictureTake == old.cuts[2].pictureTake &&
          next.cuts[3].soundTake == old.cuts[3].soundTake && next.cuts[3].soundStart == 42)
    var rebuilt = master
    try rebuilt.masterRoll(after:2,by:-4)
    check(rebuilt == initial, "rolling back restores exact candidate data")
    for frame in 0..<next.frames {
        let a = old.index(at:frame)!, b = next.index(at:frame)!
        if (41..<45).contains(frame) {
            check(b.cut == 2 && b.source == 0 && b.frame == 38+frame-31,"old left continues")
        } else {
            check(a.cut == b.cut && a.source == b.source && a.frame == b.frame,"unmoved pictures and phase")
        }
    }
    let after = try plan(master), before = try plan(initial)
    check(after.spec == before.spec && before.audioSources == after.audioSources)
    check(after.cues.map(\.offset) == before.cues.map(\.offset),"both clocks retain their distinct absolute A/V phases")
    try FilmMasterMedia.mix(after,pcm:pcm,to:url("Roll.wav"))
    try FilmMasterMedia.mix(before,pcm:pcm,to:url("PreRoll.wav"))
    let original = try data("PreRoll.wav"), new = try data("Roll.wav")
    let early = 44+after.spec.samples(39)*4, late = 44+after.spec.samples(50)*4
    check(original.prefix(early) == new.prefix(early) && original.suffix(original.count-late) == new.suffix(new.count-late) &&
          original[early..<late] != new[early..<late],"only moved J/L fade neighborhood may differ")
    reject { try master.masterRoll(after:2,by:0) }
    reject { try master.masterRoll(after:2,by:14) }
    reject { try master.masterRoll(after:2,by:-14) }
    reject { try master.masterRoll(after:4,by:1) }
    reject { try master.masterRoll(after:-1,by:1) }
    var limited = initial
    try limited.masterReplacePicture(at:2,source:0,start:53)
    let pictureShort = limited
    reject { try limited.masterRoll(after:2,by:4) }
    check(limited == pictureShort,"picture exhaustion atomic")
    limited = initial
    try limited.masterReplaceSound(at:2,source:0,start:48,limit:64)
    let soundShort = limited
    reject { try limited.masterRoll(after:2,by:4) }
    check(limited == soundShort,"picture fits, preserved L handle exhausts alternate audio")
    try ProjectPack.save(initial,audioURL:url("cue.wav"),to:url("PreRoll.animuse-pack"))
    try ProjectPack.save(master,audioURL:url("cue.wav"),to:url("Roll.animuse-pack"))
    check(try ProjectPack.load(data("Roll.animuse-pack")).0 == master)
    print("PASS rolling cut: \(assertions-oldAssert) checks; exact A/V takes and phase, two-sided handles, inverse and archive.")
}

do {
    let beforeChecks = assertions
    var master = again
    let red = try FilmMaster.soundCapacity(0,in:master)
    try master.masterReplacePicture(at:2,source:0,start:38)
    try master.masterReplaceSound(at:2,source:0,start:37,limit:red)
    try master.masterReplaceSound(at:3,source:0,start:38,limit:red)
    try master.masterSound(at:3,gain:0.50,lead:2,tail:3,fadeIn:2,fadeOut:3)
    let initial = master, old = master.filmMaster!
    try master.masterSlide(at:2,by:4)
    let new = master.filmMaster!
    check(new.frames == old.frames && new.cuts.map(\.count) == [22,13,10,14,16])
    check(new.cuts[2] == old.cuts[2] && new.sources == old.sources,"whole chosen A/V take, not two new takes")
    check(new.cuts[3].soundStart == 42 && new.cuts[3].pictureStart == 12)
    for frame in 0..<new.frames {
        let a = old.index(at:frame)!, b = new.index(at:frame)!
        switch frame {
        case 31..<35: check(b.cut == 1 && b.source == 2 && b.frame == 11+frame-22,"left take extends")
        case 35..<45: check(b.cut == 2 && b.source == 0 && b.frame == 38+frame-35,"exact whole middle take follows")
        default: check(a.cut == b.cut && a.source == b.source && a.frame == b.frame,"neighbor stays phase-locked")
        }
    }
    var back = master
    try back.masterSlide(at:2,by:-4)
    check(back == initial,"exact inverse including the two overrides")
    let after = try plan(master), before = try plan(initial)
    check(after.spec == before.spec && after.audioSources == before.audioSources)
    check(after.cues.enumerated().allSatisfy { i,c in
        i == 2 ? c.offset == after.spec.samples(2) : c.offset == before.cues[i].offset
    },"only the middle audio clock follows the new placement")
    try FilmMasterMedia.mix(after,pcm:pcm,to:url("Slide.wav"))
    try FilmMasterMedia.mix(before,pcm:pcm,to:url("PreSlide.wav"))
    let a = try data("PreSlide.wav"), b = try data("Slide.wav")
    let lo = 44+after.spec.samples(31)*4, hi = 44+after.spec.samples(50)*4
    check(a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
          a[lo..<hi] != b[lo..<hi],"sound outside the three-cut change and handles is identical")
    reject { try master.masterSlide(at:0,by:1) }
    reject { try master.masterSlide(at:4,by:-1) }
    reject { try master.masterSlide(at:2,by:0) }
    reject { try master.masterSlide(at:2,by:14) }
    reject { try master.masterSlide(at:2,by:-13) }
    var pictureShort = initial
    try pictureShort.masterReplacePicture(at:1,source:0,start:53)
    let withoutExtraPicture = pictureShort
    reject { try pictureShort.masterSlide(at:2,by:4) }
    check(pictureShort == withoutExtraPicture)
    var audioShort = initial
    try audioShort.masterReplaceSound(at:1,source:0,start:55,limit:64)
    let withoutExtraSound = audioShort
    reject { try audioShort.masterSlide(at:2,by:4) }
    check(audioShort == withoutExtraSound)
    try ProjectPack.save(master,audioURL:url("cue.wav"),to:url("Slide.animuse-pack"))
    check(try ProjectPack.load(data("Slide.animuse-pack")).0 == master)
    print("PASS three-cut slide: \(assertions-beforeChecks) checks; unchanged middle take, compensating neighbors, guarded A/V range, inverse, archive.")
}

do {
    let beforeChecks = assertions
    var master = again
    try master.masterReplacePicture(at:2,source:0,start:38)
    try master.masterReplaceSound(at:2,source:0,start:37,limit:try FilmMaster.soundCapacity(0,in:master))
    try master.masterSound(at:2,gain:0.42,lead:2,tail:5,fadeIn:2,fadeOut:5)
    let initial = master, old = master.filmMaster!
    let valid = try master.masterSlipRange(at:2)
    check(valid == -20...7,"base in-point and alternate L handle are limiting")
    for invalid in [0,8,-21,Int.min,Int.max] { reject { try master.masterSlip(at:2,by:invalid) } }
    reject { try master.masterSlip(at:-1,by:4) }; reject { try master.masterSlip(at:5,by:1) }
    check(master == initial,"all refusals atomic")
    for amount in valid where amount != 0 {
        var copy = initial
        try copy.masterSlip(at:2,by:amount)
        var expected = initial; expected.filmMaster!.cuts[2].start += amount
        check(copy == expected,"only source clock may change")
        try copy.masterSlip(at:2,by:-amount)
        check(copy == initial,"exact inverse")
    }
    var short = initial
    try short.masterReplacePicture(at:2,source:0,start:53)
    reject { try short.masterSlip(at:2,by:2) }
    try short.masterReplaceSound(at:2,source:0,start:3,limit:64)
    reject { try short.masterSlip(at:2,by:-2) }
    try master.masterSlip(at:2,by:4)
    let new = master.filmMaster!
    check(new.cuts[2].pictureStart == 42 && new.cuts[2].soundStart == 41 && new.frames == old.frames)
    for frame in 0..<new.frames {
        let a = old.index(at:frame)!, b = new.index(at:frame)!
        check(a.cut == b.cut && a.source == b.source && b.frame == a.frame+(a.cut == 2 ? 4 : 0))
    }
    let after = try plan(master), before = try plan(initial)
    check(after.spec == before.spec && after.audioSources == before.audioSources)
    check(after.cues.enumerated().allSatisfy { i,c in
        i == 2 ? c.offset == after.spec.samples(10) : c.offset == before.cues[i].offset
    },"selected sound advances exactly once")
    try FilmMasterMedia.mix(after,pcm:pcm,to:url("Slip.wav"))
    try FilmMasterMedia.mix(before,pcm:pcm,to:url("PreSlip.wav"))
    let a = try data("PreSlip.wav"), b = try data("Slip.wav")
    let lo = 44+after.spec.samples(29)*4, hi = 44+after.spec.samples(46)*4
    check(a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
          a[lo..<hi] != b[lo..<hi],"PCM changed only within selected J/L span")
    try ProjectPack.save(master,audioURL:url("cue.wav"),to:url("Slip.animuse-pack"))
    check(try ProjectPack.load(data("Slip.animuse-pack")).0 == master)
    print("PASS linked slip: \(assertions-beforeChecks) checks; common source limits, every inverse, alternate A/V, fixed J/L and archive.")
}

do {
    let beforeChecks = assertions
    let original = again
    var draft = original
    try draft.masterExtract(36..<52)
    let a = original.filmMaster!, b = draft.filmMaster!
    check(b.frames == 59 && b.cuts.map(\.count) == [22,9,5,7,16] && b.sources == a.sources)
    check(a.cuts[0] == b.cuts[0] && a.cuts[1] == b.cuts[1] && a.cuts[4] == b.cuts[4])
    check(b.cuts[2].tail == 0 && b.cuts[2].fadeOut == 0 && b.cuts[3].start == 19)
    for frame in 0..<59 {
        let old = a.index(at:frame < 36 ? frame : frame+16)!, next = b.index(at:frame)!
        check(old.cut == next.cut && old.source == next.source && old.frame == next.frame)
    }
    for range in [0..<75,41..<52,36..<45,43..<52,0..<0,74..<76] {
        var untouched = original
        reject { try untouched.masterExtract(range) }
        check(untouched == original,"reject partial fade or J/L crossing atomically")
    }
    try ProjectPack.save(draft,audioURL:url("cue.wav"),to:url("Extract.animuse-pack"))
    check(try ProjectPack.load(data("Extract.animuse-pack")).0 == draft)
    try FilmMasterMedia.mix(plan(draft),pcm:pcm,to:url("Extract.wav"))
    print("PASS master extract: \(assertions-beforeChecks) checks; exact preserved phase, real A/V and rejected unsafe cut points.")
}

do {
    let begin = assertions
    var revised = again
    try revised.masterOverwrite(36..<52,source:2,start:44)
    let old = again.filmMaster!, new = revised.filmMaster!
    check(new.frames == 75 && new.cuts.map(\.count) == [22,9,5,16,7,16] && new.sources == old.sources)
    let insert = new.cuts[3]
    check(insert.pictureStart == 44 && insert.soundStart == 44 && insert.soundSource == 2 &&
          insert.pictureSource == 2 && insert.soundTake?.limit == 64 &&
          insert.lead == 0 && insert.tail == 0 && insert.fadeIn == 0 && insert.fadeOut == 0)
    for frame in 0..<75 {
        let a = old.index(at:frame)!, b = new.index(at:frame)!
        if (36..<52).contains(frame) { check(b.source == 2 && b.frame == 44+frame-36) }
        else { check(a.source == b.source && a.frame == b.frame) }
    }
    for test in [(36..<52,1,44),(36..<52,2,49),(41..<52,2,33),(36..<45,2,33),((-1)..<33,2,10)] {
        var previous = again
        reject { try previous.masterOverwrite(test.0,source:test.1,start:test.2) }
        check(previous == again)
    }
    let unchanged = revised
    reject { try revised.masterOverwrite(36..<52,source:2,start:44) }
    check(revised == unchanged)
    try ProjectPack.save(revised,audioURL:url("cue.wav"),to:url("Overwrite.animuse-pack"))
    check(try ProjectPack.load(data("Overwrite.animuse-pack")).0 == revised)
    try FilmMasterMedia.mix(plan(revised),pcm:pcm,to:url("Overwrite.wav"))
    let before = try data("Mixed.wav"), after = try data("Overwrite.wav"), spec = try plan(revised).spec
    let lo = 44+spec.samples(36)*4, hi = 44+spec.samples(52)*4
    check(before.count == after.count && before.prefix(lo) == after.prefix(lo) &&
          before.suffix(before.count-hi) == after.suffix(after.count-hi) && before[lo..<hi] != after[lo..<hi])
    print("PASS master overwrite: \(assertions-begin) checks; linked exact A/V at identical length, safe source capacity and edges.")
}

do {
    let begin = assertions
    var staged = again
    try staged.masterRelocate(36..<52,before:75)
    let old = again.filmMaster!, m = staged.filmMaster!
    check(m.frames == 75 && m.cuts.map(\.count) == [22,9,5,7,16,5,11] && m.sources == old.sources)
    check(m.cuts[5].soundStart == 25 && m.cuts[5].tail == 5 && m.cuts[5].fadeOut == 5 &&
          m.cuts[6].pictureStart == 8 && m.cuts[4] == old.cuts[4],"intact internal L-cut and final survivor")
    for frame in 0..<75 {
        let prior = (36..<59).contains(frame) ? frame+16 : frame >= 59 ? frame-23 : frame
        let a = old.index(at:prior)!, b = m.index(at:frame)!
        check(a.source == b.source && a.frame == b.frame)
    }
    for (range,at) in [(36..<52,36),(36..<52,52),(36..<52,41),(36..<52,22),(36..<52,76),
                      (36..<45,75),(41..<52,75),(0..<75,75),(0..<0,9)] {
        var untouched = again
        reject { try untouched.masterRelocate(range,before:at) }
        check(untouched == again,"no side effects on any unsafe seam")
    }
    try ProjectPack.save(staged,audioURL:url("cue.wav"),to:url("Relocate.animuse-pack"))
    check(try ProjectPack.load(data("Relocate.animuse-pack")).0 == staged)
    try FilmMasterMedia.mix(plan(staged),pcm:pcm,to:url("Relocate.wav"))
    let original = try data("Mixed.wav"), moved = try data("Relocate.wav")
    let untouched = 44+(try plan(staged)).spec.samples(36)*4
    check(original.count == moved.count && original.prefix(untouched) == moved.prefix(untouched) &&
          original != moved,"same length, retained prefix unchanged")
    print("PASS master relocate: \(assertions-begin) checks; real ordered source phases, interior L-cut and exact atomic protection.")
}

do {
    let begin = assertions
    var staged = again
    try staged.masterInsertSpan(before:36,source:2,range:44..<60)
    let old = again.filmMaster!, m = staged.filmMaster!
    check(m.frames == 91 && m.cuts.map(\.count) == [22,9,5,16,5,18,16] && m.sources == old.sources)
    check(m.cuts[3].pictureStart == 44 && m.cuts[3].soundStart == 44 && m.cuts[3].soundTake?.limit == 64 &&
          m.cuts[4].tail == 5 && m.cuts[4].fadeOut == 5 && m.cuts[6] == old.cuts[4])
    for frame in 0..<91 {
        let b = m.index(at:frame)!
        if (36..<52).contains(frame) {
            check(b.source == 2 && b.frame == 44+frame-36)
        } else {
            let a = old.index(at:frame < 36 ? frame : frame-16)!
            check(a.source == b.source && a.frame == b.frame,"every original frame retained")
        }
    }
    for (anchor,source,range) in [(36,1,44..<60),(36,2,49..<65),(41,2,44..<60),(22,2,44..<60),
                                   (76,2,44..<60),(-1,2,44..<60),(36,2,60..<60)] {
        var unchanged = again
        reject { try unchanged.masterInsertSpan(before:anchor,source:source,range:range) }
        check(unchanged == again,"atomic refusal of invalid splice or short source")
    }
    try ProjectPack.save(staged,audioURL:url("cue.wav"),to:url("InsertSpan.animuse-pack"))
    check(try ProjectPack.load(data("InsertSpan.animuse-pack")).0 == staged)
    let rendered = try plan(staged)
    try FilmMasterMedia.mix(rendered,pcm:pcm,to:url("InsertSpan.wav"))
    let first = 44+rendered.spec.samples(36)*4
    let a = try data("Mixed.wav"), b = try data("InsertSpan.wav")
    check(b.count == 44+rendered.spec.samples(91)*4 && a[44..<first] == b[44..<first],"old prefix audio unchanged")
    print("PASS master insert span: \(assertions-begin) checks; exact linked source range, old prefix and shifted suffix, archived.")
}

do {
    let begin = assertions
    var draft = again
    try draft.masterLift(36..<52)
    let old = again.filmMaster!, m = draft.filmMaster!
    check(m.frames == 75 && m.cuts.map(\.count) == [22,9,5,16,7,16] && m.sources.dropLast().elementsEqual(old.sources))
    let asset = m.sources.last!, gap = m.cuts[3]
    check(try FilmMaster.liftGap(in:again) == FilmMaster.liftGap(in:again))
    check(FilmMaster.isLiftGap(asset,in:draft) && !asset.hasAudio && .zero == gap.gain &&
          gap.start == 0 && gap.lead == 0 && gap.tail == 0 && gap.fadeIn == 0 && gap.fadeOut == 0)
    for frame in 0..<75 {
        let a = old.index(at:frame)!, b = m.index(at:frame)!
        if (36..<52).contains(frame) { check(b.source == 3 && b.frame == frame-36) }
        else { check(a.source == b.source && a.frame == b.frame) }
    }
    let exact = draft
    reject { try draft.masterLift(36..<52) }
    reject { try FilmMasterMedia.add(green,to:&draft,replacing:3) }
    reject { try draft.masterDropSource(3) }
    check(draft == exact)
    var againGap = draft
    try againGap.masterLift(9..<10)
    check(againGap.filmMaster?.sources.count == 3 && againGap.filmMaster?.sources.last == asset)
    for range in [41..<52,36..<45,43..<52,0..<0,74..<76] {
        var unchanged = again
        reject { try unchanged.masterLift(range) }
        check(unchanged == again)
    }
    try ProjectPack.save(draft,audioURL:url("cue.wav"),to:url("Lift.animuse-pack"))
    check(try ProjectPack.load(data("Lift.animuse-pack")).0 == draft)
    let final = try plan(draft)
    try FilmMasterMedia.mix(final,pcm:pcm,to:url("Lift.wav"))
    let a = try data("Mixed.wav"), b = try data("Lift.wav")
    let lo = 44+final.spec.samples(36)*4, hi = 44+final.spec.samples(52)*4
    check(a.count == b.count && a.prefix(lo) == b.prefix(lo) && a.suffix(a.count-hi) == b.suffix(b.count-hi) &&
          b[lo..<hi].allSatisfy { $0 == 0 })
    print("PASS master lift: \(assertions-begin) checks; immutable reusable black source, unchanged outside, all selected audio silent.")
}

do {
    let begin = assertions, ranges = [7..<13,36..<52]
    var draft = again
    try draft.masterLift(ranges)
    let old = again.filmMaster!, new = draft.filmMaster!
    check(new.frames == old.frames && new.sources.count == old.sources.count+1 &&
          new.sources.dropLast().elementsEqual(old.sources))
    for frame in 0..<75 {
        let a = old.index(at:frame)!, b = new.index(at:frame)!
        if let r = ranges.first(where:{ $0.contains(frame) }) {
            check(b.source == 3 && b.frame == frame-r.lowerBound)
        } else { check(a.source == b.source && a.frame == b.frame) }
    }
    let black = new.cuts.filter { $0.source == 3 }
    check(black.count == 2 && black.allSatisfy { $0.gain == 0 && $0.lead == 0 && $0.tail == 0 })
    for pair in [[7..<13,41..<52],[36..<52,7..<13],[7..<13,13..<18],[7..<13,10..<15],
                 [7..<13,74..<76],[7..<13,16..<17,36..<52]] {
        var unchanged = again
        reject { try unchanged.masterLift(pair) }
        check(unchanged == again,"failed second range cannot leave first staged")
    }
    let vm = AppModel()
    vm.project = again
    try vm.commitFilmMaster(draft.filmMaster,epoch:vm.documentEpoch,revision:0)
    check(vm.project == draft && vm.history.undoStack.count == 1)
    check(vm.history.undo(current:vm.project,time:0)!.0 == again,"one native undo restores both")
    try ProjectPack.save(draft,audioURL:url("cue.wav"),to:url("LiftPair.animuse-pack"))
    check(try ProjectPack.load(data("LiftPair.animuse-pack")).0 == draft)
    let final = try plan(draft)
    try FilmMasterMedia.mix(final,pcm:pcm,to:url("LiftPair.wav"))
    let a = try data("Mixed.wav"), b = try data("LiftPair.wav"),
        zones = ranges.map { (44+final.spec.samples($0.lowerBound)*4)..<(44+final.spec.samples($0.upperBound)*4) }
    check(a.count == b.count && a[..<zones[0].lowerBound] == b[..<zones[0].lowerBound] &&
          a[zones[0].upperBound..<zones[1].lowerBound] == b[zones[0].upperBound..<zones[1].lowerBound] &&
          a[zones[1].upperBound...] == b[zones[1].upperBound...] &&
          zones.allSatisfy { r in b[r].allSatisfy { $0 == 0 } })
    print("PASS master lift pair: \(assertions-begin) checks; one native commit/undo, shared black source, both PCM gaps, immutable outside.")
}

do {
    // The legacy writer must emit the same local records, CRCs, directory
    // and footer after sharing those encoders with in-memory project leaves.
    let date = Calendar(identifier:.gregorian).date(from:DateComponents(year:2000,month:1,day:2,hour:3,minute:4,second:6))!
    let blob = Data((0..<257).map { UInt8($0 % 251) })
    let source = url("known-stream.bin")
    try blob.write(to:source)
    let zip = try ZipWriter(url:url("LegacyZipFixture.zip"))
    try zip.add(name:"drawing.txt",data:Data("Animuse 测试".utf8),date:date)
    try zip.add(name:"stream.bin",streaming:source,date:date)
    try zip.finish()
    let entries = try ZipReader.read(data("LegacyZipFixture.zip"))
    check(entries.count == 2 && entries[0].data == Data("Animuse 测试".utf8) && entries[1].data == blob)
}
