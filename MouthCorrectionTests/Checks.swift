
var checks = 0
func verify(_ yes: Bool, _ message: String) {
    if !yes { fatalError(message) }
    checks += 1
}
func reject(_ message: String, _ task: () throws -> Void) {
    do { try task(); fatalError("expected rejection: " + message) }
    catch { checks += 1 }
}
func circle(_ color: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> VectorShape {
    let a = 0.55228475 * w, b = 0.55228475 * h
    return VectorShape(fillHex: color, commands: [
        .move(Vec2(x-w,y)),
        .cubic(c1:Vec2(x-w,y-b),c2:Vec2(x-a,y-h),to:Vec2(x,y-h)),
        .cubic(c1:Vec2(x+a,y-h),c2:Vec2(x+w,y-b),to:Vec2(x+w,y)),
        .cubic(c1:Vec2(x+w,y+b),c2:Vec2(x+a,y+h),to:Vec2(x,y+h)),
        .cubic(c1:Vec2(x-a,y+h),c2:Vec2(x-w,y+b),to:Vec2(x-w,y)), .close])
}

let input = URL(fileURLWithPath: CommandLine.arguments[1])
let out = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let pcm = VoiceSamples.readWAV(input, sampleRate: 44_100)!
let bytes = try Data(contentsOf: input)
var p = Project(name: "口型校正 · 阶梯测试音")
p.canvasWidth = 540
p.canvasHeight = 540
p.backgroundHex = "#0F2538"
try p.setFrameRate(numerator: 24_000, denominator: 1_001)
let clock = p.frameClock
p.duration = clock.seconds(48)
p.audio = AudioTrack(fileName: input.lastPathComponent, displayName: "阶梯测试音", duration: Double(pcm.count) / 44_100)
let ink = "#172138", pearl = "#F8FFF6", red = "#FA8B65"
var head = [circle("#203950",270,282,239,239),circle("#2B4C69",270,270,225,225),
            circle("#E47850",153,151,69,68),circle("#E47850",387,151,69,68),
            circle("#A2484F",153,151,45,44),circle("#A2484F",387,151,45,44),
            circle("#FAB475",270,278,177,171),circle("#FFCB89",270,262,165,151),
            circle("#FFDFB9",270,346,116,94)]
for x in [202.0,338.0] {
    head += [circle(ink,x,262,16,25),circle(pearl,x-5,252,4,6),circle(red,x == 202 ? 150 : 390,306,21,9)]
}
head += [circle(ink,270,302,24,16),circle("#505E78",264,295,8,4)]
let face = Layer(name: "小熊", kind: .vector, order: 1, art: VectorArt(shapes: head))
var root = Layer(name: "口型组", kind: .switchLayer, order: 2, tags: ["mouth"])
let names = ["mouth_closed","mouth_small","mouth_open","mouth_wide","mouth_smile"]
let parts = names.enumerated().map { i, name -> Layer in
    var shapes = [circle("#602B44",270,361,[31,13,26,33,43][i],[3,11,21,30,14][i])]
    if i >= 2 { shapes.append(circle("#FF8881",270,361 + [0,0,10,16,7][i],16,7)) }
    return Layer(name: name, kind: .vector, parentID: root.id, order: i + 3, art: VectorArt(shapes: shapes))
}
root.childIDs = parts.map(\.id)
p.layers = [face, root] + parts
let original = p
let app = AppModel()
app.project = p
typealias C = MouthCorrection.Command
func command(_ start: Int, _ n: Int, _ mode: MouthCorrection.Mode, _ text: String) -> C {
    C(layerID: root.id, startFrame: start, frameCount: n, mode: mode, text: text)
}
func pose(_ p: Project, _ f: Int) -> Int {
    let pose = Pose(project: p, time: p.frameClock.seconds(f))
    let visible = parts.indices.filter { pose.isVisible(parts[$0]) }
    verify(visible.count == 1 && pose.activeChild[root.id] == parts[visible[0]].id, "exactly one visible child F\(f)")
    return visible[0]
}
func values(_ p: Project) -> [Int] { (0..<48).map { pose(p, $0) } }
var waveform = AudioEnvelope(sampleCount: pcm.count, sampleRate: 44_100, fps: clock.rate)!
for (i, sample) in pcm.enumerated() {
    let v = Double(sample)
    waveform.add(power: v*v, at: i)
}
let rms = waveform.rms(smoothing: false)
let energy = try MouthCorrection.energy(rms: rms, startFrame: 0, frameCount: 48, gateDB: -42)
let expected = "000000111112222223333300000033333333333300000000"
verify(energy == expected, "44.1k rational frame oracle \(energy)")
verify(abs(rms[6] - 0.08 / sqrt(2.0)) < 0.0001 && abs(rms[28] - 0.40 / sqrt(2.0)) < 0.0002, "measured RMS")
let initial = command(0,48,.levels,energy)
let plan = try MouthCorrection.preview(initial, in: original)
verify(plan.changed == 28 && plan.original.allSatisfy { $0 == 0 }, "read-only plan")
let changed = try app.correctMouth(initial, epoch:app.documentEpoch, revision:0)
verify(changed == 28 && app.history.undoStack.count == 1 && app.revision == 1, "production AppModel commit")
p = app.project
let matches = values(p)
verify(matches.map(String.init).joined() == expected, "rendered holds equal independent PCM frame oracle")
let noChange = try app.correctMouth(initial, epoch:app.documentEpoch, revision:1)
verify(noChange == 0 && app.project == p && app.history.undoStack.count == 1, "no-op preserves key identities and history")
reject("stale revision") { try app.correctMouth(command(8,3,.silence,""), epoch:app.documentEpoch,revision:0) }
reject("stale document") { try app.correctMouth(command(8,3,.silence,""), epoch:UUID(),revision:1) }
verify(app.history.undo(current:p,time:0)?.0 == original, "undo returns exact pre-analysis project")
verify(app.history.redo(current:original,time:0)?.0 == p, "redo restores switch")
let saved = p
var pronunciation = command(0,48,.pinyin,"ba ma")
pronunciation.voiced = energy.map { $0 != "0" }
let phrase = try MouthCorrection.preview(pronunciation,in:p)
verify(phrase.proposed[6] == 0 && phrase.proposed[13] == 3 && phrase.proposed[22...27].allSatisfy { $0 == 0 }
       && phrase.proposed[28] == 0 && phrase.proposed[33] == 3, "silence gate for timed pinyin")
let chinese = try MouthCorrection.preview(command(0,8,.pinyin,"妈妈"),in:p)
verify(chinese.proposed == [0,0,3,3,0,0,3,3], "Mandarin transliteration")
let english = try MouthCorrection.preview(command(0,6,.english,"meet"),in:p)
verify(english.proposed == [0,0,0,1,1,1], "English closure and vowel")
let shifted = try MouthCorrection.preview(command(6,16,.shift,"-2"),in:p)
verify(shifted.proposed == Array(matches[8..<22])+[0,0], "advance and close tail")
let delayed = try MouthCorrection.preview(command(6,16,.shift,"2"),in:p)
verify(delayed.proposed == [0,0]+Array(matches[6..<20]), "delay and close head")
let k = p.layers[1].anim.switchIndex.keys.first(where: { $0.time == clock.seconds(11) })!
try MouthCorrection.apply(command(8,3,.variant,"mouth_smile"), in:&p)
verify(pose(p,8) == 4 && pose(p,10) == 4 && pose(p,11) == 2, "manual named variant and boundary restoration")
verify(p.layers[1].anim.switchIndex.keys.contains(k), "old end key identity")
try MouthCorrection.apply(command(12,3,.silence,""), in:&p)
verify(pose(p,11) == 2 && pose(p,14) == 0 && pose(p,15) == 2 && p.audio == saved.audio, "one patch never erases rest")
let modified = p
var remap = command(0,4,.levels,"0123")
remap.slots = [3,2,1,0]
try MouthCorrection.apply(remap,in:&p)
verify(Array(values(p)[0..<4]) == [3,2,1,0], "custom slot map")
p = modified
for c in [command(-1,1,.silence,""), command(48,1,.variant,"0"), command(1,0,.variant,"0"),
          command(Int.max,1,.variant,"0"), command(0,Int.max,.levels,""), command(0,2,.pinyin,"ba ma"),
          command(0,1,.levels,"5"),command(0,2,.levels,"2"),command(0,5,.shift,String(Int.min)),
          command(0,2,.english,"_"), command(0,2,.variant,"unknown"), command(0,1,.silence,"3")] {
    reject("invalid command") { try MouthCorrection.apply(c,in:&p) }
}
verify(p == modified, "atomic invalid requests")
p.layers[1].tags.append(CelExposure.rootTag)
reject("cel protected") { try MouthCorrection.apply(initial,in:&p) }
p = modified
p.layers[1].tags.append("animuse:linked:test")
reject("source protected") { try MouthCorrection.apply(initial,in:&p) }
p = modified
p.layers[1].anim.switchIndex.modifier = .smooth
reject("modified switch protected") { try MouthCorrection.apply(initial,in:&p) }
p = modified
let clip = ActionClip(name: "台词",duration:1,bones:[:],layers:[root.id:p.layers[1].anim])
p.actions = [clip]
p.actionInstances = [ActionInstance(clipID:clip.id,name:"引用",start:0,duration:1,weight:1,repeats:1)]
reject("actions protect the whole span") { try MouthCorrection.apply(initial,in:&p) }
p = saved
var second = root
second.id = UUID()
second.name = "另一角色"
p.layers.insert(second, at: 0)
try MouthCorrection.apply(command(5,4,.variant,"4"),in:&p)
verify(p.layers[0] == second && p.layer(root.id)!.anim.switchIndex.value(at:clock.seconds(6)) == 4, "target UUID, not first tagged actor")
p = saved
verify(MouthTrack.apply(levels:[3,3,3,3,3],clock:clock,to:&p,offset:clock.seconds(8)), "overlay crossing older take")
verify(pose(p,11) == 3 && pose(p,13) == 2, "no old keys leaking through overlay, restore correct end value")
verify(MouthTrack.apply(levels:[1,1],clock:clock,to:&p,offset:0,overlay:true), "overlay at frame zero")
verify(pose(p,0) == 1 && pose(p,2) == 0 && pose(p,13) == 2, "overlay at zero does not erase later dialogue")
let words = [Visemes.Word(text:"ba ma ma ma",start:0,duration:0.45),
             Visemes.Word(text:"ni",start:clock.seconds(1),duration:0.35),
             Visemes.Word(text:"hao",start:clock.seconds(44),duration:4)]
let synced = Visemes.keys(words:words,clock:clock,childCount:4,endTime:saved.duration)
verify(synced.first?.value == 3 && synced[1].time == clock.seconds(1) && synced[1].value == 1, "dense onset cannot overwrite next recognized word")
verify(synced.last?.time == saved.duration && synced.last?.value == 0 && zip(synced,synced.dropFirst()).allSatisfy { $0.time < $1.time }, "word cues bounded by shot")
for fps in [24_000,30_000,60_000] {
    let rate = Double(fps) / 1001
    var exact = AudioEnvelope(sampleCount:48_000*1001,sampleRate:48_000,fps:rate)!
    exact.add(power: 0.25, at: 48_000*1001/2)
    let buckets = exact.rms(smoothing:false)
    verify(buckets.count == fps && buckets[fps/2] == 0.5 && buckets[fps/2-1] == 0, "no drift after 500.5 seconds")
}
let pack = out.appendingPathComponent("VoiceGate.animuse-pack")
try ProjectPack.save(saved,audioURL:input,to:pack)
let (restored,audio,name) = try ProjectPack.load(Data(contentsOf: pack))
verify(audio == bytes && name == input.lastPathComponent, "WAV bytes survive package")
verify(restored == saved && values(restored) == matches, "all switch holds survive reopening")
let html = HTMExport.encode(project:restored,audio:audio,audioMime:"audio/wav",options:.init(fps:24))
verify(html.contains("data:audio/wav;base64,"+bytes.base64EncodedString()),"embedded WAV in HTML")
verify(html.contains("\"fpsNumerator\":24000,\"fpsDenominator\":1001") && html.contains("\"n\":49"), "HTML samples exact fractional holds")
try html.write(to:out.appendingPathComponent("VoiceGate.html"),atomically:true,encoding:.utf8)
let alternate = HTMExport.encode(project:restored,audio:nil,options:.init(fps:30))
verify(alternate.contains("\"fps\":30,\"n\":62") && !alternate.contains("\"fpsNumerator\":"), "different output fps remains deliberate")
print("PCM16: \(pcm.count) mono samples at 44100 Hz. RMS F6=\(rms[6]) F28=\(rms[28]); clock=\(clock.label).")
print("Holds: \(energy)")
print("PASS MouthCorrection: \(checks) assertions; waveform, phoneme, actor targeting, gate, overlap, undo, save/reopen, Pose and HTML.")
