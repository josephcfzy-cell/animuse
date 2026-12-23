import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if SOUND_MODULE
@testable import Animuse
#endif

// The real DiagLog persists under the user's document directory, which this
// host never touches; mirror the inert stand-in used by FilmAgentTests so
// Planner.swift's diagnostics hook compiles. (run.sh excludes DiagLog.swift.)
enum DiagLog {
    static func note(_ category:String,_ message:String) {}
    static func error(_ category:String,_ message:String) {}
    static func step(_ category:String,_ message:String) {}
    static func redacted(_ text:String) -> String { "" }
}

@main
enum SoundStage {
    typealias Mix = AudioArrangement
    typealias FP = FacePerformance
    static var checks = 0
    static func check(_ good:Bool, _ label:String = "", line:Int = #line) {
        precondition(good,"SoundStage \(line): \(label)"); checks += 1
    }
    static func reject(_ f:() throws -> Void, line:Int = #line) {
        do { try f(); fatalError("Unexpected success \(line)") } catch { checks += 1 }
    }
    static let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    static func url(_ file:String) -> URL { folder.appendingPathComponent(file) }

    static func commit(_ prompt:String, in p:Project) async throws -> Project {
        let plan = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:p))
        let tx = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
        let epoch = UUID()
        guard let review = StudioReview(tx,original:p,epoch:epoch,revision:2,request:prompt,at:0,inChat:true,wasPlaying:false)
        else { fatalError("No proposal: \(prompt) / \(plan.reply) / \(tx.report.items.map(\.status))") }
        check(StudioReview.required(plan,explicit:false) && tx.effects.isEmpty)
        var h = History()
        check(review.accept(current:p,time:0,epoch:epoch,revision:3,history:&h) == nil)
        let result = review.accept(current:p,time:0,epoch:epoch,revision:2,history:&h)!
        check(result != p && result == review.proposed)
        check(h.undo(current:result,time:0)?.0 == p)
        check(h.redo(current:p,time:0)?.0 == result)
        let data = try JSONEncoder().encode(result)
        let reopened = try ProjectFile.decode(data)
        check(reopened == result)
        return reopened
    }

    static func procedural(_ p:Project) throws -> AudioMixEngine.Output {
        try AudioMixEngine.render(p.audioArrangement!,duration:p.duration) { _,_,_ in
            fatalError("a synthesized source tried to open a file")
        }
    }
    static func energy(_ x:[Float], _ range:Range<Int>, channel:Int) -> Double {
        var sum = 0.0
        for i in range { let d = Double(x[i*2+channel]); sum += d*d }
        return sqrt(sum / Double(range.count))
    }

    static func score() async throws {
        var p = Project(name:"潮汐 · 48kHz 立体声")
        try p.setFrameRate(numerator:30_000,denominator:1001)
        p.duration = p.frameClock.seconds(240)
        let choices = ["柔音琴","弦乐","低频脉冲","雨幕","海潮"]
        let lengths = [240,210,120,80,240], offsets = [0,30,90,160,0]
        let gains = [0.93,0.8,0.62,0.41,0.54], pans = [-0.1,0.16,0.0,-0.18,0.22]
        var commands = [String]()
        for i in choices.indices {
            commands.append("配乐片段 \(choices[i]) \(offsets[i])帧起 \(lengths[i])帧 速度84 根音57 增益\(gains[i]) 声像\(pans[i]) 避让0.75")
        }
        let prompt = commands.joined(separator:"；")
        try Data(prompt.utf8).write(to:url("sound-command.txt"))
        p = try await commit(prompt,in:p)
        let mix = p.audioArrangement!
        check(mix.fileClips.isEmpty && mix.clips.count == 5 && mix.needsRender)
        let dry = try procedural(p)
        check(dry.frames == 384384 && dry.samples.allSatisfy { $0.isFinite && abs($0) <= 0.981 })
        check(energy(dry.samples,0..<dry.frames,channel:0) > 0.02)
        check(energy(dry.samples,0..<dry.frames,channel:1) > 0.02)
        try dry.write(to:url("Tide.wav"))
        for (i,item) in mix.clips.enumerated() {
            let offset = Int((p.frameClock.seconds(offsets[i])*48000).rounded())
            let end = Int((p.frameClock.seconds(offsets[i]+lengths[i])*48000).rounded())
            check(offset + item.score!.frames == end,"adjacent sample edges")
            var stem = p
            stem.audioArrangement = .init(clips:[item])
            let samples = try procedural(stem).samples
            check(samples[..<(2*offset)].allSatisfy { $0 == 0 })
            check(samples[(2*end)...].allSatisfy { $0 == 0 })
            check(energy(samples,offset..<end,channel:1) > 0.002)
            // A random seek into every voice must reproduce its original
            // phase/noise in an independently generated block.
            var cut = item
            cut.start = 0; cut.fadeIn = 0; cut.fadeOut = 0; cut.trimIn = 0.307; cut.length = 0.72
            stem.audioArrangement = .init(clips:[cut])
            stem.duration = 0.72
            let window = try procedural(stem).samples
            let a = 2*(offset+14736)
            check(window.elementsEqual(samples[a..<(a+window.count)]),"absolute sample seek \(i)")
            var bad = item
            bad.score?.frames = 0
            reject { try Mix(clips:[bad]).validate() }
            bad = item; bad.score = nil
            reject { try Mix(clips:[bad]).validate() }
            bad = item; bad.source.fileName = "foreign.wav"
            reject { try Mix(clips:[bad]).validate() }
        }
        let pack = url("Tide.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let data = try Data(contentsOf:pack)
        let staged = try ProjectPack.stageAudio(data,in:folder)
        check(staged.files.isEmpty && staged.project == p)
        check(try procedural(staged.project).samples == dry.samples)
        let track = AudioTrack(fileName:"Tide.wav",displayName:"潮汐",duration:dry.duration)
        try AudioMixEngine.publish(track,mix:mix,to:&p)
        check(p.audioArrangement?.isPublished(in:p) == true)
        reject { try ProjectPack.save(p,audioURL:nil,to:pack) }
        check(try Data(contentsOf:pack) == data,"a missing master cannot replace a good package")
        try ProjectPack.save(p,audioURL:url("Tide.wav"),to:url("Tide-Printed.animuse-pack"))
        let packed = try Data(contentsOf:url("Tide-Printed.animuse-pack"))
        let reopened = try ProjectPack.stageAudio(packed,in:folder)
        check(reopened.files.count == 1 && reopened.project.audioArrangement?.isPublished(in:reopened.project) == true)
        check(try procedural(reopened.project).samples == dry.samples)
        for f in reopened.files { try FileManager.default.removeItem(at:f) }
        var editing = p
        try Mix.edit(&editing,clipIndex:1,gain:0.3,pan:-1)
        check(editing.audio == p.audio && editing.audioArrangement?.needsRender == true)
        check(try procedural(editing).samples != dry.samples)
        var ripple = Project(name:"插帧")
        ripple.fps = 24; ripple.duration = 3
        ripple = try await commit("配乐片段 柔音琴 0帧起 72帧 速度84 根音57 增益1 声像0 避让0；台词草稿 系统 48帧「还在。」",in:ripple)
        let a = try procedural(ripple)
        let original = ripple
        reject { _ = try TimelineRipple.apply(atFrame:47,frames:-3,in:&ripple) }
        check(ripple == original)
        let report = try TimelineRipple.apply(atFrame:24,frames:12,in:&ripple)
        check(report.splits == 1 && ripple.voiceCues?.first?.at == 2.5)
        let b = try procedural(ripple)
        check(b.samples[..<96000].elementsEqual(a.samples[..<96000]))
        check(b.samples[96000..<144000].allSatisfy { $0 == 0 })
        check(b.samples[144000...].elementsEqual(a.samples[96000...]))
        print("PASS score: Chinese prompt → reviewed transaction → five editable stems → 384384 stereo frames at 48 kHz; seeks, ripple, pack and publication")
    }

    static func duck() throws {
        let voice = AudioTrack(fileName:"voice.wav",displayName:"tone",duration:0.5)
        let speech = Mix.Clip(source:voice,start:0.5,pan:-1)
        let source = Mix.Score(kind:.surf,bpm:78,root:48,frames:96000,duck:0.8)
        let bed = source.makeClip(start:0,gain:0.8,pan:1)
        let clean = try AudioMixEngine.render(.init(clips:[bed]),duration:2) { _,_,_ in fatalError() }
        func render(_ clips:[Mix.Clip]) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(.init(clips:clips),duration:2) { track,r,append in
                check(track == voice && r == 0..<24000)
                try append([Float](repeating:0.16,count:r.count*2))
            }
        }
        let mix = try render([speech,bed])
        check(try render([bed,speech]).samples == mix.samples)
        for window in [0..<18000,25200..<45000,70000..<93000] {
            let ratio = energy(mix.samples,window,channel:1)/energy(clean.samples,window,channel:1)
            check(abs(ratio - (window.lowerBound == 25200 ? 0.2 : 1)) < 0.00001)
        }
        check(mix.samples[48000] == 0.16 && mix.samples[47998] == 0)
        var independent = source.makeClip(start:0,gain:0.8,pan:1); independent.score?.duck = 0
        let two = try render([independent,bed])
        let expected = clean.samples.map { $0 * 2 }
        check(two.samples == expected,"a prior unducked stem must never become the detector")
        print("PASS sidechain: 80% reduction on active voice; no duck before/after; reorder-independent file sidechain; generated stems do not duck each other")
    }

    static func performance() async throws {
        var p = Project(name:"独立控制轴")
        try p.setFrameRate(numerator:24000,denominator:1001)
        p.duration = 4
        let mic = Bone(name:"下颌",head:Vec2(15,30),length:40)
        let pad = Bone(name:"云台",head:Vec2(70,40),length:20)
        let cue = Bone(name:"提示",head:Vec2(80,10),length:10)
        p.bones = [mic,pad,cue]
        var motion = BoneAnimation()
        motion.rotation.setKey(time:0,value:18,easing:.linear)
        motion.rotation.setKey(time:0.25,value:0,easing:.linear)
        let act = ActionClip(name:"点头",duration:0.25,bones:[cue.id:motion],layers:[:])
        try p.storeAction(act)
        p = try await commit("信号映射 音量 下颌 角度0到45 灵敏度1 平滑0 阈值-60；信号映射 右杆纵 云台 角度-30到30 灵敏度1 平滑0 阈值0.1 按键RB 动作点头",in:p)
        let micRoute = try FP.boundRoute(p.microphoneDial!,in:p)
        let padRoute = try FP.boundRoute(p.controllerDial!,in:p)
        check(micRoute.microphoneGate == -60 && micRoute.dial == mic.id)
        check(padRoute.dial == pad.id && padRoute.dialInput == .rightY && padRoute.buttonSource == .RB)
        var bad = p
        bad.bones.removeAll { $0.id == mic.id }
        bad.bones.append(Bone(name:"下颌",length:50))
        reject { _ = try FP.boundRoute(bad.microphoneDial!,in:bad) }
        bad = p; bad.microphoneDial?.threshold = -110
        reject { try ProjectFile.validate(bad) }
        bad = p; bad.controllerDial?.button = nil
        reject { try ProjectFile.validate(bad) }
        var packet = FP.Controller(leftX:-1,leftY:1,rightX:0.05,rightY:-0.55,leftTrigger:0,rightTrigger:1,pressed:[.RB])
        for (input,expected) in zip(Mix.Dial.Input.allCases.dropFirst(),[0.0,1.0,0.5,0.25,0,1]) {
            var mapping = p.controllerDial!
            mapping.input = input
            let route = try FP.boundRoute(mapping,in:p)
            let v = try packet.signal(route)
            check(abs(route.drive(v)-expected) < 0.000001,input.rawValue)
            check(v.jaw == 1 && v.trigger)
        }
        for button in Mix.Dial.Button.allCases {
            var mapping = p.controllerDial!
            mapping.button = button
            let route = try FP.boundRoute(mapping,in:p)
            packet.pressed = [button]
            check(try packet.signal(route).trigger)
            packet.pressed = []
            check(try !packet.signal(route).trigger)
        }
        packet.leftX = .infinity
        reject { _ = try packet.signal(padRoute) }
        packet.leftX = 0
        var levelTake = FP.Recorder(route:micRoute), padTake = FP.Recorder(route:padRoute)
        for i in 0...48 {
            let t = p.frameClock.seconds(i)
            packet.rightY = i < 8 ? -1 : i < 30 ? 1 : 0
            packet.pressed = (6...11).contains(i) || (24...28).contains(i) ? [.RB] : [.X]
            let v = try packet.signal(padRoute)
            try padTake.append(v,at:t)
            let rms = (12...21).contains(i) ? 0.55 : 0.0001
            try levelTake.append(.envelope(rms:rms,gateDB:micRoute.microphoneGate),at:t)
        }
        let a = try FP.prepare(in:p,recording:levelTake,start:0,name:"音量测试")
        let b = try FP.prepare(in:a.project,recording:padTake,start:0,name:"手柄测试")
        let pg = b.project
        let angles = pg.actionList.last!.bones[pad.id]!.rotation.keys
        check(angles.count == 49 && angles[0].value == -30 && angles[11].value == 30 && angles[31].value == 0)
        check(pg.actionList[1].bones[mic.id]?.rotation.keys[15].value == 45)
        check(b.triggers == 2)
        let triggers = pg.actionInstanceList.filter { $0.clipID == act.id }.map(\.start)
        check(triggers == [p.frameClock.seconds(6),p.frameClock.seconds(24)])
        try ProjectPack.save(pg,audioURL:nil,to:url("Dial-Rehearsal.animuse-pack"))
        let saved = try ProjectPack.load(Data(contentsOf:url("Dial-Rehearsal.animuse-pack"))).0
        check(saved == pg)
        for i in 0...48 {
            check(angles[i].time == p.frameClock.seconds(i))
            check(angles[i].value == (i < 8 ? -30 : i < 30 ? 30 : 0))
        }
        print("PASS performance: 6 axis choices, 6 action buttons, independent gate, 2 rising edges, 49 exact 24000/1001 keys per bone; synthetic source only")
    }

    static func voice() async throws {
        var p = Project(name:"录音棚")
        p.fps = 24
        p = try await commit("台词草稿 系统 12帧「这是测试。」；台词草稿 小米 42帧「第二句。」",in:p)
        let config = UUID(), epoch = UUID()
        var calls = 0
        defer { for name in ["local-fixture.wav","remote-fixture.wav"] { try? FileManager.default.removeItem(at:url(name)) } }
        for item in p.voiceCues! {
            let approval = VoiceCueApproval(line:item,epoch:epoch,revision:2,configuration:config,preset:"冰糖")
            try approval.check(p,epoch:epoch,revision:2,configuration:config,voice:"冰糖")
            reject { try approval.check(p,epoch:UUID(),revision:2,configuration:config,voice:"冰糖") }
            reject { try approval.check(p,epoch:epoch,revision:3,configuration:config,voice:"冰糖") }
            if approval.remote {
                reject { try approval.check(p,epoch:epoch,revision:2,configuration:UUID(),voice:"冰糖") }
                reject { try approval.check(p,epoch:epoch,revision:2,configuration:config,voice:"苏打") }
            }
            let origin = url("tone-reference.wav")
            let tone: [Float] = (0..<12000).map { Float(0.22*sin(2 * Double.pi * 500 * Double($0)/24000)) }
            try VoiceSamples.writeWAV(origin,samples:tone,sampleRate:24000)
            defer { try? FileManager.default.removeItem(at:origin) }
            let payload = try Data(contentsOf:origin).base64EncodedString()
            let file = try await approval.prepare(duration:p.duration) { text,rate in
                check(text == "这是测试。" && rate == 48000 && !approval.remote)
                return VoiceSamples.resample(tone,from:24000,to:rate)
            } remoteSynthesis: { text,rate in
                calls += 1
                check(text == "第二句。" && rate == 48000 && approval.remote)
                return try await MiMoTTS.synthesize(text:text,apiKey:"fixture",voice:approval.preset,sampleRate:rate) { request in
                    let body = String(decoding:request.httpBody ?? Data(),as:UTF8.self)
                    guard body.contains("第二句。"), !body.contains("这是测试。"), body.contains("冰糖"),
                          request.value(forHTTPHeaderField:"api-key") == "fixture", let endpoint = request.url,
                          endpoint.host == "api.xiaomimimo.com" else { throw VoiceCueApproval.Failure.changed }
                    let data = try JSONSerialization.data(withJSONObject:["choices":[["finish_reason":"stop","message":["audio":["data":payload]]]]])
                    return (data,HTTPURLResponse(url:endpoint,statusCode:200,httpVersion:nil,headerFields:nil)!)
                }
            }
            defer { try? FileManager.default.removeItem(at:file) }
            check(VoiceSamples.readWAV(file,sampleRate:48000)?.count == 24000)
            var mix = p.audioArrangement ?? Mix()
            let name = approval.remote ? "remote-fixture.wav" : "local-fixture.wav"
            let dest = url(name)
            try Data(contentsOf:file).write(to:dest)
            mix.clips.append(.init(source:.init(fileName:name,displayName:"",duration:0.5),start:item.at))
            p = try approval.installing(mix,in:p)
            reject { _ = try approval.installing(mix,in:p) }
            check(p.audio == nil && !p.audioArrangement!.isPublished(in:p))
        }
        check(calls == 1 && p.voiceCues == nil && p.audioArrangement?.clips.count == 2)
        let out = try AudioMixEngine.render(p.audioArrangement!,duration:p.duration) { file,range,append in
            let mono = VoiceSamples.readWAV(url(file.fileName),sampleRate:48000)!
            try append(mono[range].flatMap { [$0,$0] })
        }
        check(energy(out.samples,0..<24000,channel:0) == 0)
        check(energy(out.samples,24000..<48000,channel:0) > 0.1)
        check(energy(out.samples,48000..<84000,channel:0) == 0)
        check(energy(out.samples,84000..<108000,channel:0) > 0.1)
        check(energy(out.samples,108000..<192000,channel:0) == 0)
        let line = Mix.Line(voice:.system,at:0,text:"拒绝截断")
        let test = VoiceCueApproval(line:line,epoch:epoch,revision:1,configuration:config,preset:"冰糖")
        for invalid: [Float] in [[],[Float](repeating:0,count:9000),[Float](repeating:0.1,count:48001),[Float](repeating:.nan,count:5000)] {
            do {
                _ = try await test.prepare(duration:1,system:{_,_ in invalid},remoteSynthesis:{_,_ in fatalError()})
                fatalError("Speaker accepted bad output")
            } catch { checks += 1 }
        }
        print("PASS narration: queued scripts → one local fixture + one simulated MiMo transport through real TTS request, decoder, 24→48k conversion → 2 independent stems; stale approvals and damaged/oversize samples rejected")
    }

    static func automation() async throws {
        var p = Project(name:"逐采样自动化")
        p.fps = 24; p.duration = 2
        p = try await commit("配乐片段 柔音琴 0帧起 48帧 速度84 根音57 增益0.9 声像0 避让0",in:p)
        let dry = try procedural(p)
        let track = AudioTrack(fileName:"unshared-master.wav",displayName:"PRIVATE",duration:p.duration)
        try AudioMixEngine.publish(track,mix:p.audioArrangement!,to:&p)
        let before = p
        let prompt = "混音片段1 增益键 0秒 0.3 平滑；混音片段1 增益键 1.75秒 1 线性；混音片段1 声像键 0秒 -1 保持；混音片段1 声像键 48001采样 1 保持"
        let edited = try await commit(prompt,in:before)
        check(before.audioArrangement!.isPublished(in:before) && edited.audio == before.audio && edited.audioArrangement!.needsRender)
        let rendered = try procedural(edited)
        check(rendered.samples != dry.samples)
        check(energy(rendered.samples,0..<48001,channel:1) == 0 && energy(rendered.samples,48001..<96000,channel:0) == 0)
        check(energy(rendered.samples,0..<48001,channel:0) > 0.01 && energy(rendered.samples,48001..<96000,channel:1) > 0.01)
        try rendered.write(to:url("Automation.wav"))
        let inspect = StudioDiscovery.localPlan("检查混音片段1 声像键 第1页")!.actions[0]
        let response = StudioDiscovery.answer(inspect,in:edited)
        check(response.contains("48001 采样") && response.contains("保持") && !response.contains("PRIVATE") && !response.contains("unshared-master"))
        let context = PlannerContext(project:edited)
        let brief = StudioDeviceBrief.make(prompt:prompt,context:context)!
        check(brief.instructions.contains("mix_key:") && brief.instructions.contains("mix_clear:"))
        let details = StudioDiscovery.namedHints(for:prompt,in:edited).joined()
        check(details.contains("mix_key slot=1") && details.contains("48001=1.0:hold") && !details.contains("unshared-master"))
        let moved = try await commit("混音片段1 移动声像键 48001采样到1秒；混音片段1 删除增益键 1.75秒",in:edited)
        let c = moved.audioArrangement!.clips[0].automation!
        check(c.pan.map(\.sample) == [0,48000] && c.gain.count == 1)
        let cleared = try await commit("混音片段1 清空增益键；混音片段1 清空声像键",in:moved)
        check(cleared.audioArrangement!.clips[0].automation == nil && cleared.audio == track && cleared.audioArrangement!.needsRender)
        check(try procedural(cleared).samples == dry.samples)
        for text in [
            "混音片段1 增益键 1秒 0.2；混音片段1 移动声像键 48001采样到0秒",
            "混音片段1 声像键 96001采样 -1","混音片段1 增益键 0.1采样 0.5",
            "混音片段2 删除增益键 0秒","混音片段1 声像键 1秒 1.0001",
            "混音片段1 删除增益键 1秒","混音片段1 增益键 0秒 0.3 平滑",
            "混音片段1 增益键 0秒 1；导出 MP4","不要混音片段1 清空增益键"
        ] {
            let plan = try await BuiltInPlannerService().plan(prompt:text,context:context)
            let tx = await PreparedPlan.prepareForEditor(plan,project:edited,at:0)
            check(tx.effects.isEmpty && (tx.editedProject == nil || tx.editedProject == edited),"unsafe change: "+text)
        }
        var shifted = edited
        try TimelineRipple.apply(atFrame:22,frames:7,in:&shifted)
        let remixed = try procedural(shifted)
        check(remixed.samples[..<88000].elementsEqual(rendered.samples[..<88000]))
        check(remixed.samples[88000..<116000].allSatisfy { $0 == 0 })
        check(remixed.samples[116000...].elementsEqual(rendered.samples[88000...]))
        print("PASS S04 Chinese planner → automation review/undo/redo, private readback, sample 48001 pan hard cut, smooth gain, native synth, exact ripple, 9 refusal paths")
    }

    static func main() async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try await automation()
        try await score()
        try duck()
        try await performance()
        try await voice()
        print("PASS \(checks) sound-stage assertions. No real microphone, controller, Apple speech or external API was used.")
    }
}
