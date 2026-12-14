import Foundation

enum MixerAutomationChecks {
    typealias Mix = AudioArrangement
    typealias Automation = Mix.Automation
    typealias Key = Automation.Key
    static let hz = AudioMixEngine.rate
    static var checked = 0

    static func verify(_ ok: Bool, _ name:String, line:Int = #line) {
        precondition(ok,"S04 \(line): \(name)")
        checked += 1
    }
    static func rejects(_ body:() throws -> Void, line:Int = #line) {
        do { try body(); fatalError("S04 unexpectedly accepted \(line)") }
        catch { checked += 1 }
    }

    static func run(folder:URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        func file(_ s:String) -> URL { folder.appendingPathComponent(s) }
        func secs(_ n:Int) -> Double { Double(n)/hz }
        func track(_ name:String,frames:Int,root:Double) throws -> AudioTrack {
            var samples = [Float]()
            for i in 0..<frames {
                let t = secs(i)
                let wave = 2*Double.pi*root*t
                let pulse = exp(-4.0*t.truncatingRemainder(dividingBy:0.5))
                samples.append(Float(0.27*pulse*sin(wave)+0.085*sin(wave*1.5)))
                samples.append(Float(0.21*pulse*sin(wave+0.15)+0.105*sin(wave*2)))
            }
            try VoiceSamples.writeWAV(file(name),samples:samples,sampleRate:hz,channels:2)
            return AudioTrack(fileName:name,displayName:"混音验证",duration:secs(frames))
        }
        let a = try track("lead.wav",frames:108000,root:392)
        let b = try track("bed.wav",frames:86000,root:196)
        let foreground = Mix.Clip(source:a,start:0.05,gain:0.7,pan:-0.35,trimIn:secs(3001),
                                   length:1.8,fadeIn:0.1,fadeOut:0.19)
        let background = Mix.Clip(source:b,start:0.62,gain:0.8,pan:0.2,trimIn:secs(123),
                                   length:1.6,fadeIn:0.02,fadeOut:0.4)
        var muted = foreground; muted.id = UUID(); muted.muted = true
        var mix = Mix(clips:[foreground,background,muted])
        var project = Project(name:"远近 · 双声道自动化")
        project.fps = 24; project.duration = 2
        project.audioArrangement = mix
        let plain = try JSONEncoder().encode(project)
        verify(!String(decoding:plain,as:UTF8.self).contains("\"automation\""),"legacy omission")
        verify(try ProjectFile.decode(plain) == project,"legacy reopen")
        // Intentionally out-of-order input, two neighboring single-sample jumps
        // and a key beyond the trimmed region (interpolation still depends on it).
        func put(_ clip:Mix.Clip,_ lane:Automation.Lane,_ at:Int,_ value:Double,_ curve:Automation.Curve) throws {
            try mix.automate(clipID:clip.id,lane:lane,edit:.set(.init(sample:at,value:value,curve:curve)))
        }
        try put(foreground,.gain,90000,0.32,.hold)
        try put(foreground,.gain,0,0.25,.smooth)
        try put(foreground,.gain,36001,1.45,.linear)
        try put(foreground,.pan,0,-1,.hold)
        try put(foreground,.pan,16001,1,.linear)
        try put(foreground,.pan,16002,-0.9,.smooth)
        try put(foreground,.pan,77003,0.95,.linear)
        try put(background,.pan,0,1,.smooth)
        try put(background,.pan,86000,-1,.hold)
        try put(background,.gain,123,0.85,.hold)
        try put(background,.gain,18001,0.35,.smooth)
        try put(background,.gain,54000,1.4,.hold)
        try put(muted,.gain,123,1.95,.hold)
        verify(mix.clips[0].automation!.gain.map(\.sample) == [0,36001,90000],"sorted")
        let expected = mix
        try put(foreground,.gain,36001,0.88,.hold)
        verify(mix.clips[0].automation!.gain.count == 3,"replace not append")
        try put(foreground,.gain,36001,1.45,.linear)
        try mix.automate(clipID:foreground.id,lane:.pan,edit:.move(from:16002,to:90000))
        try mix.automate(clipID:foreground.id,lane:.pan,edit:.move(from:90000,to:16002))
        verify(mix == expected,"move keeps interpolation")
        try mix.automate(clipID:muted.id,lane:.gain,edit:.clear)
        verify(mix.clips[2].automation == nil && mix.clips[0] == expected.clips[0],"clone independence")
        mix = expected
        for edit:Automation.Edit in [
            .set(.init(sample:-1,value:0.5,curve:.linear)),.set(.init(sample:108001,value:0.5,curve:.linear)),
            .set(.init(sample:100,value:.nan,curve:.linear)),.set(.init(sample:0,value:.infinity,curve:.smooth)),
            .set(.init(sample:999,value:2.01,curve:.linear)),.set(.init(sample:321,value:-0.01,curve:.linear)),
            .move(from:36001,to:0),.move(from:0,to:0),.move(from:0,to:.max),.move(from:404,to:2),.remove(-1)
        ] {
            rejects { try mix.automate(clipID:foreground.id,lane:.gain,edit:edit) }
            verify(mix == expected,"atomic invalid edit")
        }
        rejects { try mix.automate(clipID:UUID(),lane:.gain,edit:.clear) }
        rejects { try put(background,.pan,333,-1.01,.linear) }
        var cursor = Automation.Cursor(mix.clips[0].automation,lane:.pan)
        for (at,value) in [(16000,-1.0),(16001,1.0),(16002,-0.9),(88000,0.95),(321,-1.0)] {
            verify(cursor.value(at:at) == value,"pan seek \(at)")
        }
        var full = mix
        let capacity = (0..<Automation.maximumKeys).map { Key(sample:$0,value:0.1,curve:.linear) }
        full.clips[0].automation?.gain = capacity
        try full.validate()
        rejects { try full.automate(clipID:foreground.id,lane:.gain,edit:.set(.init(sample:42000,value:0.5,curve:.linear))) }
        verify(full.clips[0].automation?.gain == capacity,"key cap rollback")
        try full.automate(clipID:foreground.id,lane:.gain,edit:.move(from:999,to:4000))
        verify(full.clips[0].automation?.gain.last?.sample == 4000,"capacity still editable")
        var bad = project
        for list in [[],[capacity[1],capacity[0]],[capacity[1],capacity[1]],
                     [Key(sample:108001,value:1,curve:.linear)],[Key(sample:.min,value:1,curve:.linear)],
                     [Key(sample:2,value:2.1,curve:.linear)],capacity + [Key(sample:4000,value:1,curve:.linear)]] {
            bad.audioArrangement?.clips[0].automation = Automation(gain:list)
            rejects { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
        }

        func render(_ mix:Mix,from directory:URL,block:Int) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(mix,duration:2) { source,range,append in
                guard let pcm = VoiceSamples.readWAV(directory.appendingPathComponent(source.fileName),
                                                    sampleRate:hz,channels:2) else { throw Mix.Problem.decoding }
                for pos in stride(from:range.lowerBound,to:range.upperBound,by:block) {
                    try append(Array(pcm[(pos*2)..<(2*min(range.upperBound,pos+block))]))
                }
            }
        }
        let output = try render(mix,from:folder,block:173)
        verify(output.frames == 96000 && output.scale == 1,"full project and no unintended limit")
        verify(try render(mix,from:folder,block:48000).samples == output.samples,"decoder block independence")
        let original = try render(project.audioArrangement!,from:folder,block:4096)
        verify(original.samples != output.samples,"not metadata only")
        try original.write(to:file("Static.wav"))
        try output.write(to:file("Mix.wav"))
        let sound = AudioTrack(fileName:"Mix.wav",displayName:"混音",duration:2)
        project.audioArrangement = mix
        try AudioMixEngine.publish(sound,mix:mix,to:&project)
        let destination = file("Mix.animuse-pack")
        try ProjectPack.save(project,audioURL:file("Mix.wav"),to:destination,sourceDirectory:folder)
        let bytes = try Data(contentsOf:destination)
        let saved = try ProjectPack.loadSources(bytes)
        verify(saved.project == project && saved.sources.count == 2,"archive dedup and automation equality")
        let stagedFolder = file("staged")
        try FileManager.default.createDirectory(at:stagedFolder,withIntermediateDirectories:true)
        let restored = try ProjectPack.stageAudio(bytes,in:stagedFolder)
        let restoredMix = restored.project.audioArrangement!
        verify(restoredMix.isPublished(in:restored.project),"restored master")
        let rerender = try render(restoredMix,from:stagedFolder,block:997)
        try rerender.write(to:file("Again.wav"))
        let again = try Data(contentsOf:file("Again.wav"))
        verify(rerender.samples == output.samples && saved.audio == again,"byte identical after import")
        let published = project.audioArrangement!
        var next = published
        try next.automate(clipID:foreground.id,lane:.pan,edit:.remove(16001))
        project.audioArrangement = next
        verify(project.audio == sound && next.needsRender && !next.isPublished(in:project),"dirty draft preserves master")
        let pending = project
        let stale = AudioTrack(fileName:"stale.wav",displayName:"过期结果",duration:2)
        rejects { try AudioMixEngine.publish(stale,mix:published,to:&project) }
        verify(project == pending,"stale publication rollback")
        try ProjectPack.save(project,audioURL:file("Mix.wav"),to:file("Draft.animuse-pack"),sourceDirectory:folder)
        let draft = try ProjectPack.loadSources(Data(contentsOf:file("Draft.animuse-pack")))
        verify(draft.project == project && draft.audio == saved.audio,"dirty save and reopen")
        // Cancellation arrives after the decoder starts, before the first
        // consume call. No partial master may escape the render transaction.
        let done = DispatchSemaphore(value:0), copy = next
        Task.detached {
            do {
                _ = try AudioMixEngine.render(copy,duration:2) { _, range, consume in
                    withUnsafeCurrentTask { $0?.cancel() }
                    try consume([Float](repeating:0.25,count:range.count*2))
                }
                fatalError("cancelled mix returned output")
            } catch is CancellationError { done.signal() }
            catch { fatalError("wrong cancellation: \(error)") }
        }
        verify(done.wait(timeout:.now()+15) == .success,"in-flight cancellation")
        verify(project == pending && !FileManager.default.fileExists(atPath:file("stale.wav").path),"no cancelled write")
        var printSource = project
        printSource.audioArrangement = published
        print("PASS S04 \(checked) checks: 2 editable sources, 3 clips, 13 automation keys, 96000 stereo frames; malformed/limits, cancellation, stale master, dirty & published pack reopen")
        try runBuses(printSource,folder:folder)
    }
}

extension MixerAutomationChecks {
    /// Exercise the exact UUID-based transaction used by the inspector, not
    /// a second mixture implementation. Python then rebuilds all four WAVs
    /// from the archived inputs without invoking the Swift mixer.
    static func runBuses(_ source:Project,folder:URL) throws {
        let before = checked
        func file(_ name:String) -> URL { folder.appendingPathComponent(name) }
        let original = source.audioArrangement!
        var mix = original
        verify(original.isPublished(in:source) && mix.busList.isEmpty,"start from published channel mix")
        let legacy = String(decoding:try JSONEncoder().encode(source),as:UTF8.self)
        verify(!legacy.contains("\"buses\"") && !legacy.contains("\"busID\""),"legacy JSON unchanged")
        try mix.editBus(.create(slot:7,name:"近景"))
        try mix.editBus(.create(slot:2,name:"对白"))
        let one = mix.bus(slot:2)!.id, two = mix.bus(slot:7)!.id
        verify(mix.busList.map(\.slot) == [2,7] && mix.freeBusSlot == 1,"stable non-contiguous slots")
        var extra = mix.clips[0]
        extra.id = UUID(); extra.start = 0.21; extra.pan = 0.55; extra.gain = 0.48
        var direct = mix.clips[1]
        direct.id = UUID(); direct.start = 0.004; direct.gain = 0.32
        mix.clips += [extra,direct]
        for i in [0,1,2,3] {
            try mix.editBus(.route(clip:mix.clips[i].id,to:i == 1 ? two : one))
        }
        try mix.editBus(.update(one,.gain(0.77)))
        try mix.editBus(.update(one,.pan(-0.18)))
        try mix.editBus(.update(two,.rename("回音")))
        try mix.editBus(.update(two,.gain(0.89)))
        try mix.editBus(.update(two,.pan(0.38)))
        func key(_ id:UUID,_ lane:Automation.Lane,_ n:Int,_ v:Double,_ curve:Automation.Curve) throws {
            try mix.editBus(.update(id,.automate(lane,.set(Key(sample:n,value:v,curve:curve)))))
        }
        try key(one,.pan,0,-1,.hold)
        try key(one,.pan,24001,1,.linear)
        try key(one,.pan,24002,-0.31,.smooth)
        try key(one,.pan,96000,0.52,.linear)
        try key(one,.gain,0,0.25,.smooth)
        try key(one,.gain,55000,1.3,.linear)
        try key(one,.gain,88001,0.7,.hold)
        try key(two,.pan,30000,0.9,.smooth)
        try key(two,.pan,89999,-0.95,.linear)
        try key(two,.gain,0,1,.hold)
        try key(two,.gain,81001,0.48,.smooth)
        let clean = mix
        try mix.editBus(.update(two,.automate(.gain,.move(from:81001,to:77777))))
        try mix.editBus(.update(two,.automate(.gain,.remove(77777))))
        try mix.editBus(.update(two,.automate(.gain,.clear)))
        verify(mix.bus(id:two)?.automation?.gain.isEmpty == true &&
               mix.bus(id:two)?.automation?.pan == clean.bus(id:two)?.automation?.pan,"independent move/remove/clear")
        mix = clean
        try mix.editBus(.update(one,.remove))
        verify(mix.busList.map(\.slot) == [7] &&
               mix.clips.map(\.busID) == [nil,two,nil,nil,nil],"removal returns members to master without renumbering")
        verify(mix.clips[0] == original.clips[0] && mix.clips[2] == original.clips[2],"clip levels and curves survive")
        try mix.editBus(.create(slot:2,name:"重新分配"))
        verify(mix.bus(slot:2)?.id != one && mix.clips[0].busID == nil,"no alias after slot reuse")
        mix = clean
        for bad:Mix.BusEdit in [
            .create(slot:0,name:"空"),.create(slot:9,name:"过多"),.create(slot:7,name:"重复"),
            .create(slot:4,name:"对白"),.create(slot:8,name:"../bad"),.create(slot:3,name:"隐\u{202E}藏"),
            .update(one,.rename(String(repeating:"字",count:33))),.update(one,.rename(" ")),
            .route(clip:UUID(),to:one),.route(clip:extra.id,to:UUID()),.update(UUID(),.remove),
            .update(one,.pan(-1.01)),.update(one,.gain(.nan)),.update(one,.gain(2.01)),
            .update(one,.automate(.pan,.move(from:24001,to:24002))),
            .update(two,.automate(.pan,.set(Key(sample:5_760_001,value:0.5,curve:.linear))))
        ] {
            rejects { try mix.editBus(bad) }; verify(mix == clean,"atomic invalid bus transaction")
        }
        for slot in 1...8 where mix.bus(slot:slot) == nil { try mix.editBus(.create(slot:slot,name:"音轨\(slot)")) }
        verify(mix.freeBusSlot == nil && mix.busList.count == 8,"full bus limit")
        rejects { try mix.editBus(.create(slot:6,name:"无")) }
        try mix.editBus(.update(one,.pan(0.34)))
        verify(mix.bus(id:one)?.pan == 0.34,"editable at cap")
        var corrupt = clean
        corrupt.buses?[1].id = one
        rejects { try corrupt.validate() }
        corrupt = clean; corrupt.buses = nil
        rejects { _ = try AudioMixEngine.render(corrupt,duration:2) { _,_,_ in fatalError("read before validation") } }
        corrupt = clean; corrupt.buses?[0].slot = 7
        rejects { try corrupt.validate() }
        corrupt = clean; corrupt.buses?[0].automation?.pan[0].value = 2
        var broken = source; broken.audioArrangement = corrupt
        rejects { _ = try ProjectFile.decode(JSONEncoder().encode(broken)) }
        mix = clean
        var project = source, history = History()
        history.record(current:source,time:0,label:"混音总线",coalesce:0)
        project.audioArrangement = clean
        verify(project.audio == source.audio && mix.needsRender && !mix.isPublished(in:project),"edit preserves prior master")
        verify(history.undo(current:project,time:0)?.0 == source,"undo all bus edits")
        verify(history.redo(current:source,time:0)?.0 == project,"redo full graph")
        try ProjectPack.save(project,audioURL:file("Mix.wav"),to:file("SubmixDraft.animuse-pack"),sourceDirectory:folder)
        print("PASS S04 EDIT: 2 named buses, 5 clips, 11 project-sample keys, direct output, routing, limits, invalid graphs, undo/redo, source and old master retained")

        func render(_ input:Mix,from directory:URL,block:Int=431) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(input,duration:2) { source,range,append in
                guard let pcm = VoiceSamples.readWAV(directory.appendingPathComponent(source.fileName),
                                                    sampleRate:hz,channels:2) else { throw Mix.Problem.decoding }
                for pos in stride(from:range.lowerBound,to:range.upperBound,by:block) {
                    try append(Array(pcm[(pos*2)..<(2*min(range.upperBound,pos+block))]))
                }
            }
        }
        let master = try render(clean,from:folder)
        verify(master.frames == 96000 && master.scale == 1,"2s unscaled preview")
        try master.write(to:file("Submix.wav"))
        try mix.editBus(.update(one,.solo(true)))
        let solo = try render(mix,from:folder)
        try solo.write(to:file("SubmixSolo.wav"))
        try mix.editBus(.update(two,.solo(true)))
        let both = try render(mix,from:folder)
        try both.write(to:file("SubmixBoth.wav"))
        try mix.editBus(.update(one,.muted(true)))
        let muted = try render(mix,from:folder)
        try muted.write(to:file("SubmixMuted.wav"))
        verify(master.samples != both.samples && solo.samples != muted.samples,"solo suppresses direct, mute wins over solo")
        try mix.editBus(.update(two,.muted(true)))
        rejects { _ = try AudioMixEngine.render(mix,duration:2) { _,_,_ in fatalError("muted source read") } }
        let sound = AudioTrack(fileName:"Submix.wav",displayName:"回音 · 总线",duration:2)
        rejects { try AudioMixEngine.publish(sound,mix:mix,to:&project) }
        verify(project.audio == source.audio && project.audioArrangement == clean,"stale bus render cannot replace master")
        try AudioMixEngine.publish(sound,mix:clean,to:&project)
        let archive = file("Submix.animuse-pack")
        try ProjectPack.save(project,audioURL:file("Submix.wav"),to:archive,sourceDirectory:folder)
        let data = try Data(contentsOf:archive)
        let packed = try ProjectPack.loadSources(data)
        verify(packed.project == project && packed.sources.count == 2,"published bus pack")
        let restore = file("bus-restored")
        try FileManager.default.createDirectory(at:restore,withIntermediateDirectories:true)
        let restored = try ProjectPack.stageAudio(data,in:restore).project
        let recovered = restored.audioArrangement!
        verify(recovered.isPublished(in:restored) && recovered.busList == clean.busList &&
               recovered.clips.map(\.busID) == clean.clips.map(\.busID),"preserve IDs and routes on import")
        let rerender = try render(recovered,from:restore,block:1_011)
        verify(rerender.samples == master.samples,"identical stereo through remap and rechunk")
        try rerender.write(to:file("SubmixAgain.wav"))
        print("PASS S04 REOPEN: dirty and published packs, remapped source files, stable UUID routes, chunk sizes 431/1011, identical float rerender")
        try busPeaksAndDucking()
        print("PASS S04 OUTPUT: \(checked-before) submix checks, post-bus detector, sum before peak guard, multibus solo, mute precedence")
    }

    static func busPeaksAndDucking() throws {
        let track = AudioTrack(fileName:"fixture.wav",displayName:"测试",duration:0.1)
        let clip = Mix.Clip(source:track)
        var mix = Mix(clips:[clip,.init(source:track)])
        try mix.editBus(.create(slot:4,name:"sum"))
        let bus = mix.bus(slot:4)!.id
        for item in mix.clips { try mix.editBus(.route(clip:item.id,to:bus)) }
        func run(_ x: Mix) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(x,duration:0.1) { _,range,append in
                try append([Float](repeating:0.75,count:2*range.count))
            }
        }
        try mix.editBus(.update(bus,.gain(0.5)))
        let quiet = try run(mix)
        verify(quiet.peakBeforeLimit == 0.75 && quiet.scale == 1,"1.5 at internal bus, no clipping")
        try mix.editBus(.update(bus,.gain(2)))
        let loud = try run(mix)
        verify(loud.peakBeforeLimit == 3 && abs(loud.samples[0]-0.98)<0.000001,"linked peak guard after all channels")
        let score = Mix.Score(kind:.pulse,bpm:90,root:48,frames:4800,duck:1)
        let music = score.makeClip(start:0,gain:0.8,pan:-0.5)
        mix.clips.append(music)
        try mix.editBus(.update(bus,.muted(true)))
        let solo = try run(Mix(clips:[music]))
        verify(try run(mix).samples == solo.samples,"muted file bus cannot duck score")
        try mix.editBus(.update(bus,.muted(false)))
        try mix.editBus(.update(bus,.gain(0.0001)))
        var noDuck = mix; noDuck.clips[2].score?.duck = 0
        verify(try run(mix).samples == run(noDuck).samples,"detector hears post-bus gain")
        try mix.editBus(.update(bus,.gain(0.1)))
        try mix.editBus(.route(clip:music.id,to:bus))
        let combined = try run(mix)
        verify(combined.samples.allSatisfy { abs($0-0.15)<0.00001 },"shared-bus ducking ignores synthetic feedback")
        mix.clips[2].score?.duck = 0
        let open = try run(mix)
        verify(zip(open.samples,solo.samples).allSatisfy { abs($0-(0.15+$1*0.1)) < 0.00001 },"one fader applies to file and score")
    }
}

extension MixerAutomationChecks {
    static func runStretch(folder:URL) throws {
        let before = checked
        func file(_ name:String) -> URL { folder.appendingPathComponent(name) }
        var raw = [Float]()
        let rate = hz, start = 3001, sourceFrames = 48000
        for s in 0..<54000 {
            let y:Float = (start..<(start+sourceFrames)).contains(s)
                ? Float(0.35 + 0.25*sin(2*Double.pi*440*Double(s-start)/rate)) : -0.8
            raw += [y,-y] // Anti-phase stereo: mono alignment would see silence.
        }
        try VoiceSamples.writeWAV(file("StretchSource.wav"),samples:raw,sampleRate:rate,channels:2)
        let originalBytes = try Data(contentsOf:file("StretchSource.wav"))
        let source = AudioTrack(fileName:"StretchSource.wav",displayName:"原始音源",duration:54000/rate)
        var p = Project(name:"定时对白")
        try p.setFrameRate(numerator:30000,denominator:1001)
        p.duration = p.frameClock.seconds(90)
        let c = Mix.Clip(source:source,start:p.frameClock.seconds(4),trimIn:Double(start)/rate,length:1)
        var mix = Mix(clips:[c])
        try mix.editBus(.create(slot:1,name:"对白"))
        try mix.editBus(.route(clip:c.id,to:mix.bus(slot:1)!.id))
        for (tick,v) in [(start,0.0),(start+24000,1.0)] {
            try mix.automate(clipID:c.id,lane:.pan,edit:.set(.init(sample:tick,value:v,curve:.hold)))
        }
        p.audioArrangement = mix
        func render(_ shot:Project,_ block:Int,_ root:URL,_ maxTime:Double? = nil) throws -> AudioMixEngine.Output {
            try AudioMixEngine.render(shot.audioArrangement!,duration:maxTime ?? shot.duration) { track,range,append in
                guard let pcm = VoiceSamples.readWAV(root.appendingPathComponent(track.fileName),
                    sampleRate:rate,channels:2), range == (start..<(start+sourceFrames))
                else { throw Mix.Problem.decoding }
                for pos in stride(from:range.lowerBound,to:range.upperBound,by:block) {
                    try append(Array(pcm[(pos*2)..<(2*min(range.upperBound,pos+block))]))
                }
            }
        }
        let plain = try render(p,287,folder)
        try plain.write(to:file("StretchPlain.wav"))
        let master = AudioTrack(fileName:"StretchPlain.wav",displayName:"原主轨",duration:p.duration)
        try AudioMixEngine.publish(master,mix:mix,to:&p)
        let baseline = p, baselineBytes = try Data(contentsOf:file(master.fileName))
        let plainJSON = String(decoding:try JSONEncoder().encode(p),as:UTF8.self)
        verify(!plainJSON.contains("stretchedSamples"),"no legacy changes")
        var history = History()
        history.record(current:p,time:0,label:"fit",coalesce:0)
        try Mix.stretch(&p,clipID:c.id,untilFrame:43)
        let fit = p, expanded = p.audioArrangement!.clips[0]
        verify(expanded.stretchedSamples == 62463 && expanded.length == 1 && expanded.trimIn == c.trimIn,
               "clock round(end)-round(begin), original trim")
        verify(expanded.automation == mix.clips[0].automation && expanded.busID == mix.clips[0].busID,
               "source automation and routing untouched")
        verify(p.audio == master && p.audioArrangement!.needsRender,"original print unchanged")
        verify(history.undo(current:p,time:0)?.0 == baseline && history.redo(current:baseline,time:0)?.0 == fit,
               "one undo/redo")
        for bad in [Int.min,-1,0,4,8,80,91,Int.max,43] {
            rejects { try Mix.stretch(&p,clipID:c.id,untilFrame:bad) }
            verify(p == fit,"failed edit rollback")
        }
        rejects { try Mix.stretch(&p,clipID:UUID(),untilFrame:43) }
        rejects { try Mix.edit(&p,clipIndex:0,length:0.91) }
        rejects { try Mix.edit(&p,clipIndex:0,trimIn:0.0) }
        verify(p == fit,"unknown id and trim atomic")
        for n in [Int.min,-1,0,23999,48000,96001,Int.max] {
            var bad = fit; bad.audioArrangement?.clips[0].stretchedSamples = n
            rejects { _ = try ProjectFile.decode(JSONEncoder().encode(bad)) }
        }
        let draft = file("StretchDraft.animuse-pack")
        try ProjectPack.save(fit,audioURL:file(master.fileName),to:draft,sourceDirectory:folder)
        let saved = try ProjectPack.loadSources(Data(contentsOf:draft))
        verify(saved.project == fit && saved.audio == baselineBytes,"editable draft retains published audio")
        let long = try render(p,101,folder)
        verify(try render(p,13001,folder).samples == long.samples,"WSOLA invariant to reader block size")
        for truncated in [1,960,961,1499,31285,62462] {
            let cut = try render(p,4123,folder,Double(6406+truncated)/rate)
            verify(cut.samples == Array(long.samples.prefix(cut.samples.count)),"project end crops; never retimes")
        }
        try long.write(to:file("StretchLong.wav"))
        try AudioMixEngine.publish(.init(fileName:"StretchLong.wav",displayName:"保调",duration:p.duration),
                                    mix:p.audioArrangement!,to:&p)
        let published = file("StretchLong.animuse-pack")
        try ProjectPack.save(p,audioURL:file("StretchLong.wav"),to:published,sourceDirectory:folder)
        let restore = file("stretch-restored")
        try FileManager.default.createDirectory(at:restore,withIntermediateDirectories:true)
        let imported = try ProjectPack.stageAudio(Data(contentsOf:published),in:restore).project
        let reprint = try render(imported,811,restore)
        verify(imported.audioArrangement!.isPublished(in:imported) && reprint.samples == long.samples,
               "published pack remap + readback")
        try reprint.write(to:file("StretchAgain.wav"))
        try Mix.stretch(&p,clipID:c.id,untilFrame:23)
        verify(p.audioArrangement!.clips[0].stretchedSamples == 30431,"refit from original, not chained")
        let short = try render(p,513,folder)
        try short.write(to:file("StretchShort.wav"))
        try Mix.stretch(&p,clipID:c.id,untilFrame:nil)
        verify(try render(p,509,folder).samples == plain.samples,"reset bit-identical")
        verify(try Data(contentsOf:file("StretchSource.wav")) == originalBytes && Data(contentsOf:file(master.fileName)) == baselineBytes,
               "neither file overwritten")
        for fault in [0,1,2,3] {
            rejects {
                _ = try AudioMixEngine.render(fit.audioArrangement!,duration:fit.duration) { _,r,append in
                    var samples = [Float](repeating:0.2,count:2*r.count)
                    switch fault {
                    case 0: samples.removeLast(2)
                    case 1: samples.append(0)
                    case 2: samples[1] = .nan
                    default: samples.append(contentsOf:[0,0])
                    }
                    try append(samples)
                }
            }
        }
        for (a,b) in [(3840,7680),(3841,7681),(7680,3840),(9967,4984),(14400,28799),(10001,20000)] {
            var test = Mix.Clip(source:source,length:Double(a)/rate)
            test.stretchedSamples = b
            let result = try AudioMixEngine.render(.init(clips:[test]),duration:1) { _,r,append in
                try append([Float](repeating:0.3,count:2*r.count))
            }
            verify(result.samples.prefix(2*b).allSatisfy { abs($0-0.3)<0.00001 } &&
                   result.samples.dropFirst(2*b).allSatisfy { $0 == 0 },"WSOLA boundaries DC")
        }
        let score = Mix.Score(kind:.felt,bpm:88,root:58,frames:24000,duck:0)
        var synth = score.makeClip(start:0,gain:0.6,pan:0)
        synth.stretchedSamples = 31618
        let music = try AudioMixEngine.render(.init(clips:[synth]),duration:1) { _,_,_ in fatalError("read synthetic data") }
        verify(music.samples.contains(where:{ abs($0)>0.01 }) && music.samples.dropFirst(2*31618).allSatisfy { $0 == 0 },
               "synth uses same engine")
        print("PASS T06 STRETCH: \(checked-before) checks, 48000 → 62463 / 30431 frames, reset + undo, dirty and published packs, crop, corruption, synthetic stems")
    }
}
