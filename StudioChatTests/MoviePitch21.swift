#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A draft has no published sound. Reopen the real ZIP, render from the
/// retained source (not from the staged audition), then publish separately.
enum PitchWitness21 {
    static func archive(_ p:Project,stem:StudioMovie.Stem,files:URL,proof:URL,name:String) throws -> Project {
        let root = proof.appendingPathComponent(name)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let draft = root.appendingPathComponent("edit.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:draft,sourceDirectory:files)
        let back = try ProjectPack.loadSources(Data(contentsOf:draft))
        guard back.project == p, back.audio == nil, back.sources.count == 1,
              back.sources[stem.name] == stem.wav,
              let mix = back.project.audioArrangement, mix.needsRender,
              let clip = mix.clips.first else { throw StudioMovie.Problem.conflict }
        let result = try AudioMixEngine.render(mix,duration:p.duration) { track,range,consume in
            guard let bytes = back.sources[track.fileName],
                  let data = VoiceSamples.decodeWAV(bytes,sampleRate:48_000,channels:2),
                  range == 0..<(data.count/2) else { throw StudioMovie.Problem.audio }
            try consume(data)
        }
        let master = root.appendingPathComponent("mix.wav")
        try result.write(to:master)
        let audio = try Data(contentsOf:master)
        let start = Int((clip.start*48_000).rounded()), n = clip.playbackFrames
        guard 44+4*(start+n) <= audio.count,
              audio.subdata(in:44+4*start..<44+4*(start+n)) == stem.audition.dropFirst(44)
        else { throw StudioMovie.Problem.audio }
        try stem.audition.write(to:root.appendingPathComponent("audition.wav"))
        var saved = back.project
        let track = AudioTrack(fileName:master.lastPathComponent,displayName:"保调",duration:result.duration)
        try AudioMixEngine.publish(track,mix:mix,to:&saved)
        let pack = root.appendingPathComponent("published.animuse-pack")
        try ProjectPack.save(saved,audioURL:master,to:pack,sourceDirectory:files)
        let loaded = try ProjectPack.loadSources(Data(contentsOf:pack))
        guard loaded.project == saved, loaded.audio == audio, loaded.sources == back.sources,
              loaded.project.audioArrangement?.isPublished(in:saved) == true else { throw StudioMovie.Problem.conflict }
        let html = HTMExport.encode(project:loaded.project,audio:audio,audioMime:"audio/wav",options:.init(fps:p.fps))
        try Data(html.utf8).write(to:root.appendingPathComponent("published.html"))
        return back.project
    }
}

extension StudioChatTests {
    static let pitchPrompts21:[(String,String,StudioMovie)] = [
        ("moviePitch","请导入保调电影，取第1到16帧，放到第3帧，正放80%",
         .init(mode:.moviePitch,slot:0,first:1,last:16,destination:3,percent:80)),
        ("videoPitch","请保调音画重剪1，取第2到13帧，放到第7帧，倒放150%",
         .init(mode:.videoPitch,slot:1,first:2,last:13,destination:7,percent:-150))
    ]

    @MainActor static func moviePitch21(_ p:Project,movie:URL,mismatch:URL,files:URL,
                                       proof:URL,session:URLSession) async throws {
        let base = total, failed = failures.count
        let commands = ["导入保调电影 源1到16帧 放到3帧 正放80%","保调音画重剪 1 源2到13帧 放到7帧 倒放150%"]
        try FileManager.default.createDirectory(at:proof,withIntermediateDirectories:true)
        let bytes = try Data(contentsOf:movie)
        try bytes.write(to:proof.appendingPathComponent("source.mov"))
        func count() throws -> Int { try FileManager.default.contentsOfDirectory(atPath:files.path).count }
        var input = p
        var previous:StudioMovie.Stem?
        for (i,(label,spoken,edit)) in pitchPrompts21.enumerated() {
            let name = i == 0 ? "forward" : "reverse"
            let expected = edit.action
            let local = try await builtin(spoken,input)
            let ctx = PlannerContext(project:input)
            let contract = StudioDeviceBrief.make(prompt:spoken,context:ctx)
            check(local.actions == [expected] && StudioInventory.manifest(input).contains(label) &&
                  contract?.instructions.contains(label) == true,"T06 pitch discoverable "+label)
            check(try await builtin(commands[i],input).actions == [expected],"T06 pitch exact edit "+label)
            let altered = spoken.replacingOccurrences(of:"导入保调电影",with:"导入有声电影").replacingOccurrences(of:"保调音画重剪",with:"音画重剪")
            for provider in [CloudProvider.openAI,.anthropic] {
                let model = CloudPlanner(baseURL:"https://example.invalid/media11-"+label+"/v1",apiKey:"fixture",
                                         model:"unit",provider:provider,session:session)
                let match = try await model.plan(prompt:spoken,context:ctx)
                let tx = PreparedPlan.baked(match, project: input, at: 0)
                check(match.actions == [expected] && tx.effects == [expected] && tx.editedProject == nil,
                      "T06 pitch mock \(provider) typed picker only "+label)
                let rejected = try await model.plan(prompt:altered,context:ctx)
                check(rejected.actions.isEmpty,"T06 pitch no mode substitution "+label)
            }
            for part in StudioMedia.required(label) {
                var object = try JSONSerialization.jsonObject(with:JSONEncoder().encode(expected)) as! [String:Any]
                object.removeValue(forKey:part.rawValue)
                let bad = String(decoding:try JSONSerialization.data(withJSONObject:[object]),as:UTF8.self)
                check((try? PlanParser.parse(bad)) == nil,"T06 pitch requires "+part.rawValue)
            }
            var forged = expected
            forged.text = "file:///tmp/attack.mov"
            check(StudioMedia.decode(forged) == nil,"T06 pitch no paths")
            forged = expected; forged.intensity = 200.5
            check(StudioMedia.decode(forged) == nil,"T06 pitch integer speed")
            for invalid in [commands[i]+"；然后保存","不要"+commands[i],commands[i]+" /tmp/source.mov"] {
                check(StudioMedia.checked(local,prompt:invalid).actions.isEmpty,"T06 pitch no broadening "+invalid)
            }
            for rate in [49,201,-201,0,Int.min] {
                let bad = StudioMovie(mode:edit.mode,slot:edit.slot,first:edit.first,last:edit.last,destination:0,percent:rate)
                check(!bad.valid,"T06 pitch range guard "+label)
            }
            let tooShort = StudioMovie(mode:edit.mode,slot:edit.slot,first:0,last:0,destination:0,percent:50)
            check((try? tooShort.schedule(in:input)) == nil,"T06 pitch minimum source interval")
            let vm = AppModel()
            vm.project = input; vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"
            func ask() async {
                if i == 0 { await vm.sendChat(commands[i]) }
                else { await vm.generateAnimation(commands[i],inChat:false) }
            }
            let initial = try count()
            await ask()
            guard let rejected = vm.pendingStudioHandoff else { check(false,"T06 pitch no candidate "+label); return }
            let cancel = try await vm.stageMedia(rejected,files:[movie])
            vm.finishStudioHandoff(rejected,confirm:false)
            check((try? vm.acceptMedia(rejected,review:cancel)) == nil && !vm.history.canUndo && vm.project == input,
                  "T06 pitch cancelled "+label)
            await ask()
            guard let ticket = vm.pendingStudioHandoff, case .media(let request) = ticket.kind,
                  request.movie == edit, request.needsPicker else { check(false,"T06 pitch no picker "+label); return }
            if i == 1 { check((try? await vm.stageMedia(ticket,files:[mismatch])) == nil,"T06 pitch wrong source refused") }
            let review = try await vm.stageMedia(ticket,files:[movie])
            vm.scrub(to:0.01)
            check((try? vm.acceptMedia(ticket,review:review)) == nil && vm.project == input,"T06 stale preview "+label)
            vm.scrub(to:0)
            check(try count() == initial && vm.lookupCount == 0 && review.summary.contains("保持音高"),"T06 no side effects "+label)
            try vm.acceptMedia(ticket,review:review)
            guard let stem = review.movieStem, let reel = StudioMovie.reels(in:vm.project).first,
                  let clip = vm.project.audioArrangement?.clips.first, let cut = reel.stageLane?.playback?.window
            else { check(false,"T06 pitch missing pair"); return }
            let expectedFrames = (i == 0 ? 20 : 8)*2002
            check(clip.sourceFrames == (i == 0 ? 16 : 12)*2002 && clip.stretchedSamples == expectedFrames &&
                  cut.sound == clip.id && cut.pitchFrames == expectedFrames && clip.start == p.frameClock.seconds(edit.destination),
                  "T06 paired source and playback clocks "+label)
            check(try count() == initial+1 && vm.project.audio == nil && vm.history.undoStack.count == 1,
                  "T06 one immutable file only after confirmation "+label)
            check(StudioReadback.lane(reel,in:vm.project)?.contains("pitch=preserve") == true &&
                  StudioMedia.inspect(vm.project).contains("保调 \(expectedFrames) 采样帧"),"T06 pitch observed "+label)
            let saved = try PitchWitness21.archive(vm.project,stem:stem,files:files,proof:proof,name:name)
            check(saved == vm.project,"T06 pitch confirmed and reopened "+label)
            if let old = previous {
                let original = try Data(contentsOf:files.appendingPathComponent(old.name))
                check(old.id == stem.id && old.name != stem.name && original == old.wav &&
                      input.assets == saved.assets && input.layer(reel.id)?.anim == reel.anim,"T06 preserves UID, samples and motion")
            }
            previous = stem
            vm.undo()
            let redone = vm.history.redo(current:vm.project,time:vm.currentTime)
            check(vm.project == input && redone?.0 == saved,"T06 one undo/redo "+label)
            var broken = saved
            broken.audioArrangement?.clips[0].stretchedSamples = expectedFrames-1
            check((try? ProjectFile.validate(broken)) == nil,"T06 reject broken pair certificate")
            broken = saved
            broken.audioArrangement?.clips[0].start = 0
            check((try? ProjectFile.validate(broken)) == nil,"T06 reject misaligned sound on reopen")
            broken = saved
            check((try? AudioArrangement.stretch(&broken,clipID:clip.id,untilFrame:nil)) == nil && broken == saved,
                  "T06 independent stretch blocked")
            var moved = saved
            try LayerSequencer.apply(.sync,layer:reel.id,frame:2,in:&moved)
            check(moved.audioArrangement?.clips.first?.start == p.frameClock.seconds(2) &&
                  moved.audioArrangement?.clips.first?.stretchedSamples == expectedFrames,"T06 pitch linked move")
            var removed = saved
            StageLanes.installMix(AudioArrangement(),in:&removed)
            try ProjectFile.validate(removed)
            check(removed.layer(reel.id)?.stageLane?.playback?.window?.pitchFrames == nil,"T06 removal releases certificate")
            input = saved
        }
        let old = pitchPrompts21[1].2
        let tape = StudioMovie(mode:.videoSync,slot:1,first:old.first,last:old.last,destination:old.destination,percent:old.percent)
        let ordinary = try await tape.stage(files:[movie],in:input)
        try ProjectFile.validate(ordinary.proposed)
        check(ordinary.proposed.audioArrangement?.clips.first?.stretchedSamples == nil &&
              ordinary.proposed.layers.allSatisfy { $0.stageLane?.playback?.window?.pitchFrames == nil } &&
              ordinary.stem?.audition != previous?.audition,"T06 same-speed change to tape is not a no-op")
        check(try Data(contentsOf:movie) == bytes,"T06 original movie preserved")
        if failed == failures.count {
            print("PASS T06 EDIT: moviePitch 80% forward + videoPitch 150% reverse, retained stereo, linked move, mode switch, one undo/redo.")
            print("PASS T06 REOPEN: two editable + two published packs read back, preview PCM equals re-render.")
            print("PASS T06 AI: \(total-base) combined checks, chat + advanced controller, two mock protocols each, cancellation/stale/source guards.")
        }
    }
}
#endif
