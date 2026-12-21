import Foundation

let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
var checks = 0
func check(_ value:Bool,_ label:String,line:Int = #line) {
    precondition(value,"line \(line): \(label)"); checks += 1
}
func rejects(_ expected:ProResSoundtrack.Problem,_ action:() throws -> Void) {
    do { try action(); fatalError("Accepted invalid input: \(expected)") }
    catch { check(error.localizedDescription == expected.localizedDescription,"\(error) vs \(expected)") }
}
func u32(_ data:Data,_ offset:Int) -> Int {
    (0..<4).reduce(0) { $0 | (Int(data[offset+$1]) << (8*$1)) }
}
func s16(_ data:Data,_ offset:Int) -> Int16 {
    Int16(bitPattern:UInt16(data[offset]) | (UInt16(data[offset+1]) << 8))
}

var p = Project(name:"透明有声电影")
p.duration = 1
p.canvasWidth = 64; p.canvasHeight = 48
let original = AudioTrack(fileName:"original.wav",displayName:"对话",duration:2)
let loud = AudioTrack(fileName:"loud.wav",displayName:"已静音的原轨",duration:2)
let published = AudioTrack(fileName:"mix-golden.wav",displayName:"实际已应用",duration:1)
rejects(.missing) { _ = try ProResSoundtrack.source(in:p) }
p.audio = original
check(try ProResSoundtrack.source(in:p) == original,"plain imported source")
var mix = AudioArrangement()
var voice = AudioArrangement.Clip(source:original,start:0.125)
voice.length = 0.25; voice.gain = 0.5; voice.pan = -0.4
voice.fadeIn = 0.025; voice.fadeOut = 0.025
var muted = AudioArrangement.Clip(source:loud,start:0)
muted.length = 1; muted.muted = true
mix.clips = [voice,muted]; mix.needsRender = true; p.audioArrangement = mix
rejects(.stale) { _ = try ProResSoundtrack.source(in:p) }
var filesRead = [String]()
let rendered = try AudioMixEngine.render(mix,duration:p.duration) { source, range, consume in
    filesRead.append(source.fileName)
    for start in stride(from:range.lowerBound,to:range.upperBound,by:997) {
        let samples = (start..<min(start+997,range.upperBound)).flatMap{ i -> [Float] in
            let t = Double(i) / 48_000
            return [Float(0.7*sin(2 * .pi * 523 * t)),Float(0.8*sin(2 * .pi * 331 * t))]
        }
        try consume(samples)
    }
}
check(filesRead == [original.fileName],"muted stem never read")
check(rendered.frames == 48_000 && rendered.scale == 1,"mix preserves samples and quiet gain")
try AudioMixEngine.publish(published,mix:mix,to:&p)
check(try ProResSoundtrack.source(in:p) == published,"uses the printed mix")
check(p.audioArrangement?.clips == [voice,muted],"mix still editable")
let reopened = try ProjectFile.decode(JSONEncoder().encode(p))
let reopenedTrack = try ProResSoundtrack.source(in:reopened)
check(reopened == p && reopenedTrack == published,"source and stems after reopen")
var deleted = reopened
deleted.audioArrangement?.clips = []
deleted.audioArrangement?.needsRender = true
rejects(.stale) { _ = try ProResSoundtrack.source(in:deleted) }
check(deleted.audio == published, "must deny the stale file even when it physically exists")

var overload = AudioArrangement()
overload.clips = [AudioArrangement.Clip(source:original,gain:2),
                  AudioArrangement.Clip(source:original,gain:2,pan:-0.5)]
let limited = try AudioMixEngine.render(overload,duration:0.02) { _,range,consume in
    try consume(Array(repeating:0.9,count:2*range.count))
}
check(limited.peakBeforeLimit > 3 && limited.scale < 0.4, "linked peak reduction")
for i in stride(from:0,to:limited.samples.count,by:2) {
    let l = limited.samples[i], r = limited.samples[i+1]
    check(l <= 0.980001 && abs(l/r - 4/3) < 0.0001, "stereo ratio without clipping")
}


let master = dir.appendingPathComponent("published.wav")
try rendered.write(to:master)
let masterData = try Data(contentsOf:master)
let decoded = dir.appendingPathComponent("decoded.s16")
try masterData.dropFirst(44).write(to:decoded)
let short = dir.appendingPathComponent("short.s16")
try masterData.dropFirst(44).prefix(32_001*4).write(to:short)

let sample = 7200
let phase = Double(sample-6_000)/48_000
check(abs(Double(s16(masterData,44+4*sample))/32767-0.35*sin(2 * .pi * 523 * phase)) < 0.0001,"left, source from trimmed timeline")
check(abs(Double(s16(masterData,46+4*sample))/32767-0.24*sin(2 * .pi * 331 * phase)) < 0.0001,"right, distinct audio and pan")
check(masterData.dropFirst(44).prefix(6_000*4).allSatisfy { $0 == 0 },"lead silence")
check(masterData.dropFirst(44+18_000*4).allSatisfy { $0 == 0 },"trailing silence")

var report = [[String:Int]]()
for (name,n,d,frames,duration,shortened) in [
    ("integer37",37,1,22,0.59,false),
    ("rate120",120,1,120,1.0,false),
    ("ntsc24",24000,1001,17,0.692,false),
    ("ntsc30",30000,1001,23,0.759,true),
    ("ntsc60",60000,1001,44,0.728,false)
] {
    let frame = try FrameClock(numerator:n,denominator:d)
    let plan = try ProResSoundtrack(clock:frame,frames:frames,duration:duration)
    let file = dir.appendingPathComponent(name + ".wav")
    let input = shortened ? short : decoded
    try plan.write(decodedPCM:input,to:file)
    let wav = try Data(contentsOf:file)
    let count = frames*d*48000/n
    let audible = min(Int(48000*duration),count,shortened ? 32_001 : 48_000)
    check(count == plan.count && wav.count == 44+4*count,"sample extent")
    check(u32(wav,4) == wav.count-8 && u32(wav,20) == 0x00020001 &&
          u32(wav,24) == 48_000 && u32(wav,40) == 4*count,"canonical 48k stereo PCM")
    check(wav.subdata(in:44..<(44+4*audible)) == masterData.subdata(in:44..<(44+4*audible)),"published PCM unchanged")
    check(wav.dropFirst(44+4*audible).allSatisfy { $0 == 0 },"explicit pad")
    do { try plan.write(decodedPCM:input,to:file); fatalError("existing file replaced") }
    catch { check(try Data(contentsOf:file) == wav,"existing file untouched") }
    report.append(["num":n,"den":d,"frames":frames,"samples":count,"audible":audible])
}
rejects(.duration) { _ = try ProResSoundtrack(clock:p.frameClock,frames:Int.max,duration:1) }
rejects(.duration) { _ = try ProResSoundtrack(clock:p.frameClock,frames:2,duration:.nan) }
let bad = dir.appendingPathComponent("bad.s16"), badOut = dir.appendingPathComponent("bad.wav")
try Data([1,2,3]).write(to:bad)
rejects(.pcm) {
    let plan = try ProResSoundtrack(clock:p.frameClock,frames:30,duration:1)
    try plan.write(decodedPCM:bad,to:badOut)
}
check(!FileManager.default.fileExists(atPath:badOut.path),"no incomplete file")

for (command,sound) in [("导出有声 ProRes",true),("导出 ProRes 4444 带音频",true),
                         ("导出无声 ProRes",false),("导出 ProRes",false)] {
    guard let plan = StudioDiscovery.localPlan(command), let job = plan.actions.first else { fatalError(command) }
    check(plan.actions.count == 1 && StudioProRes.soundChoice(job) == sound && !plan.clearFirst,"review route")
    let draft = PreparedPlan(plan,project:p,at:0)
    check(draft.effects == [job] && draft.editedProject == nil && draft.failure == nil,"route has no mutation")
    check(StudioActions.checkedModelPlan(plan,prompt:"预览一下").actions.isEmpty,"can't invent an export")
    check(StudioActions.checkedModelPlan(plan,prompt:command).actions == plan.actions,"exact model route")
    let id = sound ? "output.prores" : "output.proressilent"
    let literal = "本机工具{\"tool\":\"\(id)\",\"request\":\"\(command)\"}"
    check(StudioDirectory.localRequest(literal)?.actions == plan.actions,"tool directory selection")
    var forged = job; forged.text = "/tmp/movie.mov"
    var bad = plan; bad.actions = [forged]
    check(PreparedPlan(bad,project:p,at:0).effects.isEmpty,"can't specify path")
}
for invalid in ["不要导出有声 ProRes","导出 ProRes 并删掉图层","导出有声 ProRes 到外部"] {
    check(StudioDiscovery.localPlan(invalid)?.actions.isEmpty == true,"reject implicit or combined intent")
}
try JSONSerialization.data(withJSONObject:report,options:.sortedKeys).write(to:dir.appendingPathComponent("clock.json"))
print("PASS \(checks) Swift checks: exact PCM, published mix, crop, pad, silence, refusal, local review")
