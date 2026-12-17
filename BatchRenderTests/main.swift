import Foundation

/// Deterministic injectable encoder double. Bytes are temporary receipts, not
/// videos; native media validation has a separate AVFoundation smoke test.
private actor Probe: BatchRenderWorker {
    private var activities = 0
    private var peak = 0
    private var order: [String] = []
    private var options: [BatchRenderSettings] = []
    private var relays: [@Sendable (Double) -> Void] = []
    private var once = true
    private var released = false

    func release() { released = true }
    func stale(_ index: Int) { relays[index](0.99) }
    func report() -> ([String], Int, [BatchRenderSettings]) { (order, peak, options) }
    func render(_ request: BatchRenderRequest, to url: URL,
                progress: @escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        activities += 1
        defer { activities -= 1 }
        peak = max(peak, activities)
        relays.append(progress)
        progress(0.4)
        progress(0.12)
        progress(.nan)
        progress(.infinity)
        switch request {
        case .document(let id, let settings):
            order.append(id)
            options.append(settings)
            if id != "missing" { try Data((id == "empty" ? "" : id).utf8).write(to: url) }
            if id == "failOnce", once { once = false; throw BatchRenderProblem.invalidSource }
            if id == "hold" {
                while !released {
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
            }
            if id == "symbolic" {
                try FileManager.default.removeItem(at: url)
                try FileManager.default.createSymbolicLink(at: url, withDestinationURL: url.deletingLastPathComponent())
            }
            let fps = id == "other" ? 25 : 24
            return BatchMovieSpec(width: settings.halfSize ? 480 : 960, height: settings.halfSize ? 270 : 540,
                                  fps: fps, frames: 2 * fps, hasAudio: id != "mute" && settings.includeAudio)
        case .reel(let edit):
            order.append("reel")
            let names = try edit.cuts.map { try String(contentsOf: $0.movie.url, encoding: .utf8) }
            let markers = edit.cuts.map { String($0.startFrame) }
            let receipt = names.joined(separator: "/") + "@" + markers.joined(separator: ",")
            try Data(receipt.utf8).write(to: url)
            if names.first == "badReel" {
                return BatchMovieSpec(width: 960, height: 540, fps: 24, frames: 1, hasAudio: false)
            }
            return edit.result
        }
    }
}

/// Separate counters distinguish rejection *before* rendering from an
/// incompatible reel discovered only after writing every individual job.
private actor GridProbe: BatchGridChecking {
    private var checks = [String](), writes = [String]()
    func report() -> ([String],[String]) { (checks,writes) }
    private func spec(_ id:String, _ settings:BatchRenderSettings) -> BatchMovieSpec {
        let scale = (id == "double" ? 2 : 1) * (settings.halfSize ? 1 : 2)
        return BatchMovieSpec(width:160 * scale,height:90 * scale,fps:30,frames:30,
                              hasAudio:settings.includeAudio,frameRateDenominator:id == "ntsc" ? 1001 : nil)
    }
    func plannedSpec(id:String,settings:BatchRenderSettings) async throws -> BatchMovieSpec {
        checks.append(id)
        if id == "stale" && settings.includeAudio { throw BatchRenderProblem.staleAudio }
        return spec(id,settings)
    }
    func render(_ request:BatchRenderRequest,to url:URL,
                progress:@escaping @Sendable (Double) -> Void) async throws -> BatchMovieSpec {
        let output:BatchMovieSpec
        switch request {
        case .document(let id,let settings):
            writes.append(id)
            output = spec(id == "drift" ? "double" : id,settings)
        case .reel(let plan):
            writes.append("joined")
            output = plan.result
        }
        try Data("grid probe".utf8).write(to:url)
        return output
    }
}

@main struct BatchTests {
    private static let fm = FileManager.default
    private static func movie(_ frames: Int = 30, fps: Int = 24, width: Int = 960, audio: Bool = true) -> BatchMovie {
        let spec = BatchMovieSpec(width: width, height: 540, fps: fps, frames: frames, hasAudio: audio)
        return BatchMovie(url: URL(fileURLWithPath: "/unused"), spec: spec)
    }
    private static func mustFail(_ inputs: [BatchMovie]) {
        do { _ = try BatchReelPlan(inputs); preconditionFailure("invalid edit accepted") } catch {}
    }
    private static func planTests() throws {
        mustFail([])
        mustFail([movie()])
        mustFail([movie(), movie(width: 962)])
        mustFail([movie(), movie(fps: 25)])
        mustFail([movie(), movie(width: 961)])
        mustFail([movie(), movie(0)])
        mustFail([movie(fps: 0), movie(fps: 0)])
        mustFail([movie(width: Int.max), movie()])
        mustFail([movie(Int.max), movie()])
        mustFail([movie(1), movie(24 * 3600)])
        let full = try BatchReelPlan([movie(24 * 3600 - 1), movie(1)])
        precondition(full.result.frames == 24 * 3600)
        let mix = try BatchReelPlan([movie(31, audio: false), movie(47), movie(3, audio: false), movie(97)])
        precondition(mix.cuts.map(\.startFrame) == [0, 31, 78, 81])
        precondition(mix.result.hasAudio && mix.result.frames == 178)
        let mute = try BatchReelPlan([movie(13, audio: false), movie(19, audio: false)])
        precondition(!mute.result.hasAudio && mute.result.frames == 32)
        print("PASS frame-exact edit list, mixed silence, size/rate/duration/overflow gates")
    }
    @MainActor private static func wait(_ test: @MainActor () -> Bool) async throws {
        for _ in 0..<2000 {
            if test() { return }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        preconditionFailure("queue timeout")
    }
    private static func done(_ job: BatchJob) -> BatchMovie {
        guard case .completed(let movie) = job.state, job.progress == 1 else {
            preconditionFailure("job not finished: \(job)")
        }
        return movie
    }
    private static func failed(_ job: BatchJob) -> String {
        guard case .failed(let reason) = job.state else { preconditionFailure("error was hidden: \(job)") }
        return reason
    }
    private static func files(_ root: URL) throws -> [String] {
        let list = try fm.contentsOfDirectory(atPath: root.path)
        precondition(!list.contains { $0.hasPrefix(".render-") }, "partial files leaked")
        return list
    }

    @MainActor private static func queueTests(_ folder: URL) async throws {
        let worker = Probe()
        let queue = BatchRenderQueue(directory: folder, worker: worker)
        for bad in ["", ".", "..", "../test", "a\\b", "a\0b"] {
            precondition(!queue.addDocument(id: bad, title: "bad"))
        }
        for _ in 0..<BatchRenderQueue.maximumJobs {
            precondition(queue.addDocument(id: "same", title: "same"))
        }
        precondition(!queue.hasRoom && !queue.canAssemble && !queue.addDocument(id: "extra", title: "extra"))
        queue.clear()
        let title = "../../:\n" + String(repeating: "青💧", count: 500)
        for id in ["mute", "failOnce", "first"] { precondition(queue.addDocument(id: id, title: title)) }
        let end = queue.jobs[2].id
        queue.move(end, by: -1)
        queue.move(end, by: -1)
        precondition(queue.jobs.first?.id == end)
        precondition(queue.appendReel(title: "../:"))
        let frozen = queue.jobs
        queue.move(end, by: 1)
        queue.remove(end)
        precondition(!queue.addDocument(id: "ignored", title: "ignored") && queue.jobs == frozen)
        queue.start(settings: BatchRenderSettings())
        try await wait { !queue.isRunning }
        let first = done(queue.jobs[0]), second = done(queue.jobs[1])
        precondition(first.spec.hasAudio && !second.spec.hasAudio)
        precondition(!failed(queue.jobs[2]).isEmpty && failed(queue.jobs[3]).contains("第 3 段"))
        let firstRun = await worker.report()
        precondition(firstRun.0 == ["first", "mute", "failOnce"] && firstRun.1 == 1)
        let earlier = try files(folder)
        precondition(earlier.count == 2 && Set(earlier).count == 2)
        precondition(earlier.allSatisfy { $0.hasPrefix("Animuse-") && $0.hasSuffix(".mp4") &&
            !$0.contains("..") && !$0.contains(":") && $0.utf8.count < 200 })
        queue.retry(queue.jobs[0].id)
        queue.retry(queue.jobs[2].id)
        queue.retry(queue.jobs[3].id)
        queue.start(settings: BatchRenderSettings())
        try await wait { !queue.isRunning }
        let assembled = done(queue.jobs[3])
        let receipt = try String(contentsOf: assembled.url, encoding: .utf8)
        precondition(receipt == "first/mute/failOnce@0,48,96" && assembled.spec.frames == 144)
        precondition(assembled.spec.hasAudio && done(queue.jobs[0]) == first && done(queue.jobs[1]) == second)
        let nextRun = await worker.report()
        precondition(nextRun.0 == ["first", "mute", "failOnce", "failOnce", "reel"])
        queue.prepareAgain()
        precondition(queue.jobs == frozen)
        let draft = BatchRenderSettings(includeAudio: false, halfSize: true)
        queue.start(settings: draft)
        try await wait { !queue.isRunning }
        let replay = done(queue.jobs[3])
        precondition(replay.spec.width == 480 && !replay.spec.hasAudio && replay.url != assembled.url)
        let last = await worker.report()
        precondition(last.1 == 1 && last.2.suffix(3).allSatisfy { $0 == draft })
        queue.remove(queue.jobs[3].id)
        queue.remove(end)
        precondition(queue.jobs.count == 2)
        queue.clear()
        let outputs = try files(folder)
        precondition(outputs.count == 8 && Set(earlier).isSubset(of: Set(outputs)))
        print("PASS serial queue, frozen order, failure+retry, dependency blocking, unique outputs, re-run settings")
    }

    @MainActor private static func cancellation(_ folder: URL) async throws {
        let worker = Probe(), draft = BatchRenderSettings()
        let queue = BatchRenderQueue(directory: folder, worker: worker)
        for id in ["hold", "skip", "later"] { precondition(queue.addDocument(id: id, title: id)) }
        queue.start(settings: draft)
        try await wait { queue.jobs[0].progress == 0.4 }
        let jobs = queue.jobs
        queue.prepareAgain()
        queue.clear()
        queue.remove(jobs[0].id)
        queue.move(jobs[0].id, by: 1)
        queue.start(settings: BatchRenderSettings(includeAudio: false, halfSize: true))
        precondition(!queue.canStart && !queue.addDocument(id: "x", title: "x") && queue.jobs == jobs)
        queue.cancel(jobs[1].id)
        queue.cancel(jobs[0].id)
        precondition(queue.jobs[0].state == .cancelling && queue.jobs[1].state == .cancelled)
        try await wait { !queue.isRunning }
        precondition(queue.jobs[0].state == .cancelled && done(queue.jobs[2]).spec.width == 960)
        let report = await worker.report()
        precondition(report.0 == ["hold", "later"] && report.1 == 1)
        queue.retry(jobs[0].id)
        queue.retry(jobs[1].id)
        queue.start(settings: draft)
        try await wait { queue.jobs[0].progress == 0.4 }
        await worker.stale(0)
        try await Task.sleep(nanoseconds: 10_000_000)
        precondition(queue.jobs[0].progress == 0.4)
        queue.cancelAll()
        try await wait { !queue.isRunning }
        precondition(queue.jobs[0].state == .cancelled && queue.jobs[1].state == .cancelled)
        let partial = try files(folder)
        precondition(partial.count == 1)
        await worker.release()
        queue.prepareAgain()
        queue.start(settings: draft)
        try await wait { !queue.isRunning }
        let complete = try files(folder)
        precondition(complete.count == 4)
        print("PASS skip, mid-job cancellation, background stop, stale progress isolation, no orphan partials")
    }

    @MainActor private static func rejected(_ folder: URL) async throws {
        let worker = Probe(), queue = BatchRenderQueue(directory: folder, worker: worker)
        for id in ["empty", "missing", "symbolic", "valid"] { precondition(queue.addDocument(id: id, title: "job")) }
        queue.start(settings: BatchRenderSettings())
        try await wait { !queue.isRunning }
        for job in queue.jobs.prefix(3) { _ = failed(job) }
        _ = done(queue.jobs[3])
        let first = try files(folder)
        precondition(first.count == 1)
        for id in ["other", "badReel"] {
            queue.clear()
            for name in [id, "valid"] { precondition(queue.addDocument(id: name, title: "clip")) }
            precondition(queue.appendReel(title: "reel"))
            queue.start(settings: BatchRenderSettings())
            try await wait { !queue.isRunning }
            _ = failed(queue.jobs[2])
            _ = done(queue.jobs[0])
            _ = done(queue.jobs[1])
        }
        let final = try files(folder)
        precondition(final.count == 5)
        print("PASS empty/missing/symlink outputs refused; incompatible & short reels do not replace clips")
    }

    @MainActor private static func perItem(_ root: URL) async throws {
        let journal = root.appendingPathComponent("queue.json"), folder = root.appendingPathComponent("clips")
        let proxy = BatchItemOptions(halfSize:true,muted:true)
        let full = BatchItemOptions(halfSize:false)
        let audio = BatchRenderSettings(includeAudio:true,halfSize:true,segmentSeconds:5)
        let silent = BatchRenderSettings(includeAudio:false,halfSize:true,segmentSeconds:5)
        let worker = GridProbe()
        let queue = BatchRenderQueue(directory:folder,worker:worker,checkpoint:journal,keepCompleted:true)
        for _ in 0..<2 { precondition(queue.addDocument(id:"same",title:"Same")) }
        let first = queue.jobs[0].id, second = queue.jobs[1].id
        precondition(queue.setItemOptions(proxy,for:first) && queue.setItemOptions(full,for:second))
        queue.move(second,by:-1)
        precondition(queue.jobs.map(\.itemOptions) == [full,proxy])
        precondition(queue.appendReel(title:"Joined"))
        precondition(!queue.setItemOptions(proxy,for:queue.jobs[2].id))
        var calls = 0
        queue.start(settings:audio) { calls += 1 }
        precondition(queue.checkingGrid && !queue.setItemOptions(full,for:first))
        try await wait { !queue.isRunning }
        let failure = await worker.report()
        precondition(failure.0 == ["same","same"] && failure.1.isEmpty && calls == 1)
        precondition(queue.jobs.allSatisfy { failed($0).contains("合片预检") } && !fm.fileExists(atPath:folder.path))
        precondition(failed(queue.jobs[0]).contains("第 2 段为 160×90") && failed(queue.jobs[0]).contains("第 1 段为 320×180"))
        let saved = try BatchCheckpoint.read(journal)
        precondition(saved.version == 2 && saved.rows.map(\.itemOptions) == [full,proxy,nil])
        let cli = BatchRenderQueue(directory:folder,worker:worker)
        do { try await cli.restore(from:journal,settings:audio); preconditionFailure("v2 as uniform") } catch {}
        let resumed = BatchRenderQueue(directory:folder,worker:worker,keepCompleted:true)
        try await resumed.restore(from:journal)
        precondition(resumed.jobs.map(\.id) == queue.jobs.map(\.id) && !resumed.isRunning)
        resumed.remove(resumed.jobs[2].id)
        resumed.start(settings:resumed.settings)
        try await wait { !resumed.isRunning }
        let master = done(resumed.jobs[0]), copy = done(resumed.jobs[1])
        precondition(master.spec.width == 320 && master.spec.hasAudio && copy.spec.width == 160 && !copy.spec.hasAudio)
        precondition(!resumed.setItemOptions(proxy,for:second) && master.url != copy.url)
        resumed.prepareAgain()
        precondition(resumed.jobs.map(\.itemOptions) == [full,proxy])
        resumed.start(settings:silent)
        try await wait { !resumed.isRunning }
        precondition(resumed.jobs.allSatisfy { !done($0).spec.hasAudio })
        let completed = try BatchCheckpoint.read(journal)
        let bytes = try JSONEncoder().encode(completed)
        for n in 0...2 {
            var json = try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
            var rows = json["rows"] as! [[String:Any]]
            if n == 0 { json["version"] = 1 }
            if n == 1 { rows[0].removeValue(forKey:"itemOptions") }
            if n == 2 {
                var movie = rows[1]["movie"] as! [String:Any]
                var spec = movie["spec"] as! [String:Any]
                spec["hasAudio"] = true; movie["spec"] = spec; rows[1]["movie"] = movie
            }
            json["rows"] = rows
            try JSONSerialization.data(withJSONObject:json).write(to:journal)
            do { _ = try BatchCheckpoint.read(journal); preconditionFailure("invalid row overrides") } catch {}
        }
        resumed.clear()
        precondition(fm.fileExists(atPath:master.url.path) && fm.fileExists(atPath:copy.url.path))

        // Different canvases can match; retained movies must neither be
        // reread from their sources nor be imported into a muted reel.
        let joined = GridProbe()
        let mix = BatchRenderQueue(directory:folder,worker:joined)
        for id in ["double","normal"] { precondition(mix.addDocument(id:id,title:id)) }
        precondition(mix.setItemOptions(proxy,for:mix.jobs[0].id))
        precondition(mix.setItemOptions(full,for:mix.jobs[1].id))
        precondition(mix.appendReel(title:"Join"))
        mix.start(settings:audio)
        try await wait { !mix.isRunning }
        let movie = done(mix.jobs[2])
        precondition(movie.spec.frames == 60 && movie.spec.width == 320 && movie.spec.hasAudio)
        precondition(!done(mix.jobs[0]).spec.hasAudio && done(mix.jobs[1]).spec.hasAudio)
        mix.redoDocument(mix.jobs[0].id)
        mix.start(settings:silent)
        try await wait { !mix.isRunning }
        let blocked = await joined.report()
        precondition(blocked.0 == ["double","normal","double"] && blocked.1 == ["double","normal","joined"])
        precondition(failed(mix.jobs[2]).contains("仍带声音") && fm.fileExists(atPath:movie.url.path))
        mix.retryUnfinished()
        mix.start(settings:audio)
        mix.cancelAll()
        try await wait { !mix.isRunning }
        precondition(!mix.checkingGrid && mix.jobs[0].state == .cancelled && mix.jobs[2].state == .cancelled)
        mix.retryUnfinished()
        mix.start(settings:audio)
        try await wait { !mix.isRunning }
        precondition(done(mix.jobs[2]).url != movie.url && mix.jobs[0].itemOptions == proxy)

        for bad in ["stale","ntsc","drift"] {
            let probe = GridProbe()
            let test = BatchRenderQueue(directory:folder,worker:probe)
            for id in ["normal",bad] { precondition(test.addDocument(id:id,title:id)) }
            precondition(test.appendReel(title:"No"))
            test.start(settings:audio)
            try await wait { !test.isRunning }
            let results = await probe.report()
            precondition(results.1 == (bad == "drift" ? ["normal","drift"] : []))
            precondition(test.jobs[1].canRetry && test.jobs[2].canRetry)
            if bad == "stale" {
                test.retryUnfinished()
                precondition(test.setItemOptions(.init(muted:true),for:test.jobs[1].id))
                test.start(settings:audio)
                try await wait { !test.isRunning }
                precondition(!done(test.jobs[1]).spec.hasAudio && done(test.jobs[2]).spec.hasAudio)
            }
        }
        print("PASS per-occurrence scale/mute, v2 recovery, no premature writes, retained audio, clock drift and cancellation")
    }

    @MainActor private static func recovery(_ folder: URL) async throws {
        let journal = folder.appendingPathComponent("Journal")
        let movies = folder.appendingPathComponent("Movies")
        let shelf = BatchRecoveryShelf(root: journal)
        let worker = Probe()
        let draft = BatchRenderSettings(includeAudio: false, halfSize: true)
        var original: BatchRenderQueue? = shelf.makeQueue(directory: movies, worker: worker)
        for id in ["first", "hold", "later"] { precondition(original!.addDocument(id: id, title: id)) }
        precondition(original!.appendReel(title: "hard cuts"))
        original!.start(settings: draft)
        try await wait { original!.jobs[1].progress == 0.4 }
        let first = done(original!.jobs[0])
        let ownerIDs = original!.jobs.map(\.id)
        let active = await shelf.available()
        precondition(active.isEmpty, "another window must not take over an active journal")
        original!.cancelAll()
        try await wait { !original!.isRunning }
        original!.retryUnfinished()
        precondition(original!.jobs.dropFirst().allSatisfy { $0.state == .pending })
        original = nil
        let available = await shelf.available()
        precondition(available.count == 1 && available[0].count == 4 && available[0].completed == 1)
        let second = shelf.makeQueue(directory: movies, worker: worker)
        try await shelf.restore(available[0], to: second)
        let competing = shelf.makeQueue(directory: movies, worker: worker)
        do { try await shelf.restore(available[0], to: competing); preconditionFailure("double claim") } catch {}
        let before = await worker.report()
        precondition(before.0 == ["first","hold"] && !second.isRunning && second.canStart)
        precondition(second.settings == draft && second.jobs.map(\.id) == ownerIDs)
        precondition(done(second.jobs[0]) == first)
        await worker.release()
        second.start(settings: second.settings)
        try await wait { !second.isRunning }
        let final = done(second.jobs[3])
        let finished = await worker.report()
        precondition(final.spec.frames == 144 && finished.0 == ["first","hold","hold","later","reel"])
        let left = try fm.contentsOfDirectory(atPath: journal.path)
        precondition(left.isEmpty, "completed native journal should be retired")
        // Requeueing one changed source invalidates its reel, never the other two clips.
        second.redoDocument(second.jobs[2].id)
        precondition(second.jobs.suffix(2).allSatisfy { $0.state == .pending })
        precondition(done(second.jobs[0]) == first)
        second.start(settings: draft)
        try await wait { !second.isRunning }
        precondition(done(second.jobs[3]).url != final.url && fm.fileExists(atPath: final.url.path))
        print("PASS window lease, interruption recovery, explicit Start only, retry unfinished, redo one + dependent reel")
    }

    @MainActor private static func tampering(_ folder: URL) async throws {
        let journal = folder.appendingPathComponent("queue.json")
        let worker = Probe()
        let q = BatchRenderQueue(directory: folder, worker: worker, checkpoint: journal, keepCompleted: true)
        for id in ["first","later"] { precondition(q.addDocument(id: id, title: id)) }
        precondition(q.appendReel(title: "final"))
        q.start(settings: BatchRenderSettings())
        try await wait { !q.isRunning }
        let first = done(q.jobs[0]), last = done(q.jobs[1])
        let file = try Data(contentsOf: journal)
        let snapshot = try BatchCheckpoint.read(journal)
        precondition(snapshot.version == 1 && snapshot.rows.allSatisfy { $0.itemOptions == nil })
        precondition(snapshot.rows.map(\.document) == ["first","later",nil])
        let swapped = BatchRenderQueue(directory: folder, worker: worker)
        do { try await swapped.restore(from: journal, expecting: ["later","first"]); preconditionFailure("wrong order") } catch {}
        precondition(swapped.jobs.isEmpty && !swapped.isRestoring)
        var json = try JSONSerialization.jsonObject(with: file) as! [String: Any]
        let rows = json["rows"] as! [[String: Any]]
        var bad = rows
        bad[0]["document"] = "../escape"
        json["rows"] = bad
        try JSONSerialization.data(withJSONObject: json).write(to: journal)
        do { try await swapped.restore(from: journal); preconditionFailure("unsafe input") } catch {}
        bad = rows
        bad[0]["id"] = rows[1]["id"]
        json["rows"] = bad
        try JSONSerialization.data(withJSONObject: json).write(to: journal)
        do { try await swapped.restore(from: journal); preconditionFailure("duplicate ID") } catch {}
        try file.write(to: journal)
        try Data("FIRST".utf8).write(to: first.url)
        try await swapped.restore(from: journal)
        precondition(swapped.jobs[0].state == .pending && swapped.jobs[2].state == .pending)
        precondition(done(swapped.jobs[1]) == last)
        // A symlink to byte-identical data must never become a recovered share item.
        let saved = folder.appendingPathComponent("elsewhere")
        try fm.moveItem(at: last.url, to: saved)
        try fm.createSymbolicLink(at: last.url, withDestinationURL: saved)
        let check = try snapshot.restore(in: folder)
        precondition(check.allSatisfy { $0.state == .pending })
        swapped.clear()
        precondition(!fm.fileExists(atPath: journal.path) && fm.fileExists(atPath: saved.path))
        print("PASS stale digest invalidation, hostile journal, duplicate ID and symlink blocked, clear retains outputs")
    }

    private static func segments(_ root: URL) async throws {
        let scratch = root.appendingPathComponent("scratch")
        try fm.createDirectory(at:scratch,withIntermediateDirectories:true)
        let old = try JSONDecoder().decode(BatchRenderSettings.self,from:Data(#"{"halfSize":true,"includeAudio":false}"#.utf8))
        precondition(old.segmentSeconds == nil && old.halfSize && !old.includeAudio)
        let cache = BatchSliceCache(parent:root,job:UUID())
        let spec = movie(91, fps:30).spec
        let slots = try BatchSliceCache.spans(spec:spec,seconds:1)
        precondition(slots == [0..<30,30..<60,60..<90,90..<91])
        let max = try BatchSliceCache.spans(spec:movie(216000,fps:60).spec, seconds:1)
        precondition(max.count == 3600 && max.first == 0..<60 && max.last == 215940..<216000)
        for seconds in [Int?.none,0,4,600] {
            let skipped = try BatchSliceCache.spans(spec:spec,seconds:seconds)
            precondition(skipped.isEmpty)
        }
        for bad in [-1,601,Int.max] {
            do { _ = try BatchSliceCache.spans(spec:spec,seconds:bad); preconditionFailure("invalid interval") } catch {}
        }
        var picks = [Int]()
        func render(_ source:String = "A", _ engine:String = "1", seconds:Int=1, stop:Int? = nil) async throws -> [BatchMovie] {
            try await cache.collect(spec:spec,seconds:seconds,source:source,engine:engine,scratch:scratch,progress:{_ in}) {
                range, piece, url in
                precondition(range.count == piece.frames && !piece.hasAudio && piece.fps == 30)
                picks.append(range.lowerBound)
                try Data("\(source)-\(range)-\(engine)".utf8).write(to:url)
                if stop == range.lowerBound { throw CancellationError() }
            }
        }
        do { _ = try await render(stop:60); preconditionFailure("did not stop") } catch is CancellationError {}
        let leftovers = try fm.contentsOfDirectory(atPath:scratch.path)
        precondition(leftovers.isEmpty)
        picks = []
        let complete = try await render()
        precondition(picks == [60,90] && complete.count == 4)
        picks = []
        _ = try await render()
        precondition(picks.isEmpty)
        try Data("x".utf8).write(to:cache.folder.appendingPathComponent("1.json"))
        try Data("y".utf8).write(to:complete[2].url)
        _ = try await render()
        precondition(picks == [30,60])
        picks = []
        _ = try await render("B")
        precondition(picks == [0,30,60,90])
        picks = []
        _ = try await render("B","2")
        precondition(picks == [0,30,60,90])
        picks = []
        _ = try await render("B","2",seconds:2)
        precondition(picks == [0,60])
        let outside = root.appendingPathComponent("external")
        let target = cache.folder.appendingPathComponent("0.json")
        try fm.moveItem(at:target,to:outside)
        try fm.createSymbolicLink(at:target,withDestinationURL:outside)
        do { _ = try await render("B","2",seconds:2); preconditionFailure("receipt symlink followed") } catch {}
        precondition(fm.fileExists(atPath:outside.path))
        try fm.removeItem(at:target)
        cache.discard()
        precondition(!fm.fileExists(atPath:cache.folder.path))
        print("PASS within-shot resume: legacy settings, 3600 windows, partial frame, cancellation, corruption, new source/engine/range, symlink refusal")
    }

    struct RecoveryValue:Codable,Equatable {
        let offsets:[UUID:Int]
        let channels:Set<UUID>
        let order:[UUID]
    }

    static func runPin(_ path:URL,mode:String) throws {
        let ids = (0..<24).map {
            UUID(uuid:(0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,UInt8($0)))
        }
        let order = mode == "edit" ? Array(ids.reversed()) : ids
        let pairs = ids.enumerated().map { ($0.element,$0.offset) }
        let input = mode == "voice" ? "take-changed" : "same-take"
        let value = RecoveryValue(offsets:Dictionary(uniqueKeysWithValues:mode == "first" ? pairs : Array(pairs.reversed())),
                                  channels:Set(mode == "first" ? ids : Array(ids.reversed())),order:order)
        let outcome = try MasterCutSnapshot.pin(value,input:input,at:path,limit:4096) { bytes in
            String(bytes.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 },radix:16)
        }
        print(outcome.current + " " + (outcome.superseded ?? "-"))
    }

    static func reopenedPin(in root:URL) throws {
        let path = root.appendingPathComponent("native-pin.json")
        func process(_ mode:String) throws -> [String] {
            let child = Process(), output = Pipe()
            child.executableURL = URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL
            child.arguments = ["--native-pin",path.path,mode]
            child.standardOutput = output
            try child.run()
            child.waitUntilExit()
            precondition(child.terminationStatus == 0)
            return String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
                .split(whereSeparator:{ $0.isWhitespace }).map(String.init)
        }
        let original = try process("first")
        let bytes = try Data(contentsOf:path)
        let reopened = try process("second")
        let after = try Data(contentsOf:path)
        precondition(original == reopened && original.count == 2 && original[1] == "-" && after == bytes)
        let edited = try process("edit")
        precondition(edited[0] != original[0] && edited[1] == original[0])
        let changedVoice = try process("voice")
        precondition(changedVoice[0] != edited[0] && changedVoice[1] == edited[0])
        let target = root.appendingPathComponent("outside.json")
        try fm.moveItem(at:path,to:target)
        try fm.createSymbolicLink(at:path,withDestinationURL:target)
        do { try runPin(path,mode:"second"); preconditionFailure("snapshot link followed") }
        catch { precondition(fm.fileExists(atPath:target.path)) }
        print("PASS Native master snapshot: independent processes, UUID dictionaries/sets, ordered edit, new sound, symlink refusal")
    }

    @MainActor static func main() async throws {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--native-pin" {
            try runPin(URL(fileURLWithPath:CommandLine.arguments[2]),mode:CommandLine.arguments[3])
            return
        }
        let root = fm.temporaryDirectory.appendingPathComponent("render-test-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try planTests()
        try reopenedPin(in:root)
        try await segments(root.appendingPathComponent("segments"))
        try await queueTests(root.appendingPathComponent("queue"))
        try await cancellation(root.appendingPathComponent("cancellation"))
        try await rejected(root.appendingPathComponent("malformed"))
        try await perItem(root.appendingPathComponent("per-item"))
        try await recovery(root.appendingPathComponent("recovery"))
        try await tampering(root.appendingPathComponent("tampering"))
        #if BATCH_PACKAGE_INPUTS
        try await checkPacks(Array(CommandLine.arguments.dropFirst()), in: root)
        #endif
    }
}
