
// Optional real 24000/1001 fixtures from StudioChatTests/MovieClip.swift.
if let root = ProcessInfo.processInfo.environment["ANIMUSE_SEQUENCE_PAIRS"] {
    let before = checks
    let evidence = URL(fileURLWithPath:root,isDirectory:true)
    let out = URL(fileURLWithPath:ProcessInfo.processInfo.environment["ANIMUSE_CHANNEL_OUTPUT"]!,isDirectory:true)
    for name in ["sound-import","sound-reverse","published"] {
        let file = evidence.appendingPathComponent(name+".animuse-pack")
        let pack = try ProjectPack.loadSources(Data(contentsOf:file))
        let original = pack.project
        let video = original.layers.first { $0.stageLane?.kind == .video }!
        let proxy = original.layers.first { $0.stageLane?.kind == .audio }!
        let stem = original.audioArrangement!.clips.first!
        let clock = original.frameClock
        let first = name == "sound-import" ? 5 : 8
        let count = first == 5 ? 12 : 16
        let wanted = first == 5 ? 12 : 3
        let bytes = pack.sources[stem.source.fileName]!
        let sound = out.appendingPathComponent(stem.source.fileName)
        try bytes.write(to:sound,options:.atomic)
        let input = VoiceSamples.readWAV(sound,sampleRate:48_000,channels:2)!
        var p = original, history = History()
        history.record(current:p,time:0,label:"音画测试")
        let selected = name == "published" ? proxy : video
        try LayerSequencer.apply(.sync,layer:selected.id,frame:wanted,in:&p)
        expect(p.audioArrangement!.needsRender == true && p.audio == original.audio,"must republish master")
        expect(p.layer(video.id)!.anim == video.anim && p.layer(video.id)!.stageLane?.playback == video.stageLane?.playback &&
               p.assets == original.assets && p.layer(proxy.id)! == proxy,"no media or sample rewrites")
        expect(p.layer(video.id)!.stageLane!.span!.start == clock.seconds(wanted),"exact video start")
        var shifted = stem
        shifted.start = clock.seconds(wanted)
        expect(p.audioArrangement!.clips == [shifted],"only synchronized stem time moves")
        expect(history.undo(current:p,time:0)?.0 == original && history.redo(current:original,time:0)?.0 == p,"undo/redo exact")
        let mix = try AudioMixEngine.render(p.audioArrangement!,duration:p.duration) { track,range,accept in
            expect(track == stem.source && range == 0..<(count*2002),"same source frames")
            try accept(input)
        }
        expect(mix.frames == 26*2002,"same project length")
        let start = wanted*2002*2, end = start + input.count
        expect(mix.samples[..<start].allSatisfy({$0 == 0}) && mix.samples[end...].allSatisfy({$0 == 0}),"exact silence before and after")
        expect(Array(mix.samples[start..<end]) == input,"each stereo sample equals original")
        try mix.write(to:out.appendingPathComponent(name+"-mix.wav"))
        for f in 0..<26 {
            let pose = Pose(project:p,time:clock.seconds(f))
            let ordinal = f-wanted
            let expected = first == 5 ? ordinal : (9-ordinal/2)
            let visible = p.layers.filter { $0.kind == .image && pose.isVisible($0) }.compactMap(\.sourceSample)
            expect(visible == ((0..<count).contains(ordinal) ? [expected] : []),"exact frame index and range")
        }
        let master = pack.audioName.map { out.appendingPathComponent($0) }
        if let master, let data = pack.audio { try data.write(to:master,options:.atomic) }
        let dest = out.appendingPathComponent(name+"-moved.animuse-pack")
        try ProjectPack.save(p,audioURL:master,to:dest,sourceDirectory:out)
        let loaded = try ProjectPack.loadSources(Data(contentsOf:dest))
        expect(loaded.project == p && loaded.audio == pack.audio && loaded.sources == pack.sources,"reopen and preserve master+source bytes")
        if name == "sound-reverse" {
            let wave = out.appendingPathComponent("T11-master.wav")
            try mix.write(to:wave)
            let bytes = try Data(contentsOf:wave)
            var explicit = loaded.project
            let track = AudioTrack(fileName:wave.lastPathComponent,displayName:"音画测试",duration:mix.duration)
            try AudioMixEngine.publish(track,mix:explicit.audioArrangement!,to:&explicit)
            let url = out.appendingPathComponent("T11-finished.animuse-pack")
            try ProjectPack.save(explicit,audioURL:wave,to:url,sourceDirectory:out)
            let published = try ProjectPack.loadSources(Data(contentsOf:url))
            expect(published.project == explicit && published.audio == bytes && published.sources == loaded.sources,
                   "verify after independent republish")
            let html = HTMExport.encode(project:published.project,audio:bytes,audioMime:"audio/wav",
                                        options:.init(fps:explicit.fps,everySourceFrame:true))
            try Data(html.utf8).write(to:out.appendingPathComponent("T11-finished.html"))
        }
        for variant in 0...13 {
            var conflict = p
            switch variant {
            case 0: conflict.audioArrangement!.clips[0].start += 0.01
            case 1: conflict.audioArrangement!.clips[0].source.externalMedia = nil
            case 2: conflict.audioArrangement!.clips[0].length -= 0.01
            case 3: conflict.layers[conflict.layerIndex(proxy.id)!].tags.append("animuse:linked:test")
            case 4: conflict.layers.removeAll { $0.id == proxy.id }
            case 5: conflict.layers.removeAll { $0.id == video.id }
            case 9: conflict.layers[conflict.layerIndex(video.id)!].anim.switchIndex.keys[2].value = 0
            case 10: conflict.layers[conflict.layerIndex(video.id)!].anim.switchIndex.muted = true
            case 11: conflict.layers[conflict.layerIndex(video.id)!].anim.switchIndex.keys[5].time += 0.02
            case 12: conflict.layers[conflict.layerIndex(video.id)!].childIDs.removeLast()
            case 13: conflict.assets.removeAll()
            default: break
            }
            let old = conflict
            let kind:LayerSequencer.Command = variant == 7 ? .layer : (variant == 8 ? .tree : .sync)
            do {
                try LayerSequencer.apply(kind,layer:variant == 5 ? proxy.id : video.id,frame:variant == 6 ? 25 : first,in:&conflict)
                fatalError("should not detach or desync \(variant)")
            } catch { expect(conflict == old,"conflict rolls back") }
        }
        var alternate = p
        do { try StageLanes.apply(.range(layer:proxy.id,start:0,end:stem.length),in:&alternate)
             fatalError("manual proxy must not silently detach paired picture") }
        catch { expect(p == alternate,"proxy trim denied") }
        try AudioArrangement.edit(&alternate,clipIndex:0,gain:0.74,pan:-0.45,fadeIn:0.012,fadeOut:0.015)
        try alternate.audioArrangement!.automate(clipID:stem.id,lane:.pan,edit:.set(.init(sample:100,value:0.17,curve:.linear)))
        let setting = alternate.audioArrangement!.clips[0]
        let label = try LayerSequencer.apply(.sync,layer:proxy.id,frame:first,in:&alternate)
        var movedSetting = setting; movedSetting.start = clock.seconds(first)
        expect(alternate.audioArrangement!.clips[0] == movedSetting && label.contains(video.name),"automation, fade and balance preserved")
        expect(LayerSequencer.summary(proxy,in:alternate).contains("音画关联 · 待应用混音"),"readback knows pending publication")
        try LayerSequencer.apply(.sync,layer:proxy.id,frame:first,in:&p)
        var normalized = original; normalized.audioArrangement?.needsRender = true
        expect(p == normalized,"move back restores placement losslessly")
    }
    print("PASS T11 sync edit: 3 exact paired placements from picture or proxy; fades, automation, held source and mix dirty flag retained.")
    print("PASS T11 sync reopen: 3 editable ZIP projects retain the exact sources, master and video assets after the edit.")
    print("PASS T11 linked AV: \(checks-before) checks; import+reverse+published fixture, 78 frames and 88,088 exact 48 kHz stereo sample pairs, pack, undo, conflicts.")
}
