import Foundation

extension FilmAgentTests {
    static func audioDeliveryChecks() async throws {
        typealias Audit = FilmSoundDeliveryAudit
        let frames = 120, rate = Audit.rate, n = frames*Audit.perFrame
        let starts = [0,24,48,72,96,120]
        // Distinct left/right chirps at the same volume. Silent lead and
        // interior pause, highest-energy last frames (guards audible tail).
        var source = [Float](repeating:0,count:2*n)
        for i in 0..<n where i >= 8*2_000 && !(50*2_000..<55*2_000).contains(i) {
            let t = Double(i)/Double(rate)
            let volume = i < 115*2_000 ? 0.23 : 0.35
            source[i*2] = Float(volume*sin(2*Double.pi*t*(221+31*t)))
            source[i*2+1] = Float(volume*sin(2*Double.pi*t*(587+13*t)))
        }
        let folder = ProjectStore.audioDirectory.appendingPathComponent("audio-qc-\(UUID())",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        let reference = folder.appendingPathComponent("Mix.wav")
        try VoiceSamples.writeWAV(reference,samples:source,sampleRate:48_000,channels:2)
        let picture = folder.appendingPathComponent("Picture.mp4")
        _ = try FilmAgentMedia.command(["ffmpeg","-v","error","-f","lavfi","-i","testsrc2=size=1920x1080:rate=24",
            "-frames:v","120","-an","-c:v","libx264","-crf","30","-preset","ultrafast","-threads","2","-pix_fmt","yuv420p",picture.path])
        func encode(_ tag:String, _ filter:String? = nil, offset:Bool = false) throws -> URL {
            let result = folder.appendingPathComponent(tag+".mp4")
            var args = ["ffmpeg","-v","error","-i",picture.path]
            if offset { args += ["-itsoffset","0.041666667"] }
            args += ["-i",reference.path,"-map","0:v:0","-map","1:a:0","-c:v","copy","-c:a","aac","-b:a","192k"]
            if let filter { args += ["-af",filter] }
            _ = try FilmAgentMedia.command(args+[result.path])
            return result
        }
        func verify(_ url:URL) async throws -> Audit.Receipt {
            try await FilmAgentMedia.verifySound(url,reference:reference,starts:starts)
        }
        let correct = try await verify(encode("Clean"))
        check(correct.findings.isEmpty && correct.samples == n,"decoded AAC on original sample/video clock: \(correct)")
        let swapped = try await verify(encode("Swapped","pan=stereo|c0=c1|c1=c0"))
        check(swapped.samples == n && Set(swapped.findings.filter { $0.kind == .mismatch }.map(\.shot)) == Set(1...5) &&
              Set(swapped.findings.filter { $0.kind == .mismatch }.map(\.channel)) == Set(0...1),
              "swapped channels at identical amplitudes and timestamps detected in all five shots: \(swapped)")
        let shifted = try await verify(encode("Delayed","adelay=2000S:all=1,atrim=end_sample=\(n)"))
        check(shifted.samples == n && shifted.findings.contains { $0.kind == .mismatch && $0.shot == 4 },
              "one-picture-frame delayed audio is not re-aligned or mistaken for clean AAC: \(shifted)")
        let drop = try await verify(encode("Drop","volume=0:enable='between(t,1.2,1.55)'"))
        check(drop.samples == n && [0,1].allSatisfy { channel in
            drop.findings.contains { $0.shot == 2 && $0.channel == channel && $0.kind == .loss && $0.first <= 33 && 33 <= $0.last }
        } && !drop.findings.contains { $0.kind == .loss && ($0.first...$0.last).contains(52) },
             "damaged encoded span flagged; intentional pause ignored: \(drop)")
        let timeGap = try encode("ClockOffset","atrim=end_sample=\(n-2000)",offset:true)
        do { _ = try await verify(timeGap); fatalError("accepted offset audio clock") }
        catch Audit.Problem.discontinuity(0) { check(true,"one-frame edit offset cannot hide in a nominal 5s AAC track") }
        let truncated = try encode("TailMissing","atrim=end_sample=\(n-768)")
        do { _ = try await verify(truncated); fatalError("accepted missing audible tail") }
        catch Audit.Problem.short { check(true,"does not silently trim away final playable samples") }

        let silence = [Float](repeating:0,count:2*8_000)
        let block = [Int16](repeating:0,count:2*6_976)
        var edge = try Audit.Check(reference:silence,frames:4)
        try block.withUnsafeBufferPointer { try edge.append($0,at:0) }
        let edgeResult = try edge.finish(starts:[0,4])
        check(edgeResult.samples == 6_976 && edgeResult.findings.isEmpty,"at most one silent AAC remainder is tolerated")
        var trim = try Audit.Check(reference:silence,frames:4)
        let padded = [Int16](repeating:0,count:2*(8_000+2_112))
        try padded.withUnsafeBufferPointer { try trim.append($0,at:0,visible:2_112..<(8_000+2_112)) }
        let trimResult = try trim.finish(starts:[0,4])
        check(trimResult.samples == 8_000 && trimResult.findings.isEmpty,"priming samples not counted as actual timeline content")
        for offset in [6_975,6_977,8_000] {
            var gap = try Audit.Check(reference:silence,frames:4)
            try block.withUnsafeBufferPointer { try gap.append($0,at:0) }
            let tail = [Int16](repeating:0,count:2*1_024)
            do {
                try tail.withUnsafeBufferPointer { try gap.append($0,at:offset) }
                fatalError("accepted a slipped packet")
            } catch Audit.Problem.discontinuity(3) { check(true,"sample overlap or gap, not silently realigned") }
        }
        do { _ = try Audit.tick(1.0/96_000); fatalError("accepted a timestamp between samples") }
        catch Audit.Problem.clock { check(true,"half-sample PTS is not rounded into acceptance") }
        print("PASS decoded AAC readback · five shots × 24 frames · pristine, swapped, one-frame drift, interior loss, clock offset, truncated tail")
    }
}
