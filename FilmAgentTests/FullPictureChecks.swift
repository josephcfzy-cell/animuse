import Foundation

extension FilmAgentTests {
    /// Use a real 1080p H.264 MP4, including solid frames between the
    /// per-shot quartiles, not only a synthetic thumbnail array.
    static func fullPictureChecks() async throws {
        let url = ProjectStore.audioDirectory.appendingPathComponent("picture-flash-\(UUID()).mp4")
        defer { try? FileManager.default.removeItem(at:url) }
        _ = try FilmAgentMedia.command([
            "ffmpeg","-v","error","-f","lavfi","-i","testsrc2=size=1920x1080:rate=24",
            "-frames:v","96","-an","-vf",
            "drawbox=c=black:t=fill:enable='eq(n,0)+eq(n,12)+eq(n,20)+eq(n,47)+eq(n,95)',drawbox=c=white:t=fill:enable='between(n,21,22)+eq(n,48)+between(n,59,61)'",
            "-c:v","libx264","-preset","ultrafast","-threads","2","-pix_fmt","yuv420p",url.path
        ])
        let starts = [0,48,96]
        let audit = try FilmDeliveryAudit(duration:4)
        let samples = try audit.samples(starts:starts)
        check(!samples.contains(12) && !samples.contains(60),"test flashes include frames missed by sparse inspection")
        let actual = try await FilmAgentMedia.verify(url,duration:4,audio:false,starts:starts)
        check(actual == [
            .init(shot:1,first:12,last:12,kind:.black,sampled:false),
            .init(shot:1,first:20,last:20,kind:.black,sampled:false),
            .init(shot:1,first:21,last:22,kind:.white,sampled:false),
            .init(shot:2,first:59,last:61,kind:.white,sampled:false)
        ],"decoded MP4 detects interior one- and three-frame flashes and adjacent mixed solids without flagging editorial edge fades or crossing cuts: \(actual)")
        check(actual.first?.label.contains("逐帧近黑") == true,"label distinguishes exact frames from static sampling")
        print("PASS decoded 1080p media: black at F12, mixed black/white F20–22 and white F59–61; excluded edge fades and cut boundary F47–48")
        try await motionHoldChecks()
    }

    /// This actually encodes motion with a missing span, then decodes the
    /// delivery. Only one legacy sample hits the interior hold, not enough to measure it.
    static func motionHoldChecks() async throws {
        let folder = ProjectStore.audioDirectory
        let input = folder.appendingPathComponent("picture-motion-\(UUID()).rgb")
        let movie = folder.appendingPathComponent("picture-hold-\(UUID()).mp4")
        defer { try? FileManager.default.removeItem(at:input); try? FileManager.default.removeItem(at:movie) }
        var raw = Data()
        let palette:[[UInt8]] = [[210,30,30],[75,170,45],[20,90,210],[240,160,25]]
        for frame in 0..<96 {
            // Hold at a cut on both sides (must not flag). Separately drop
            // part of a moving first shot and repeat a detailed image.
            // The second hold resumes from where it stopped. The palette
            // repeats every eight steps, so jumping ahead by fifteen would
            // put one alien frame between two identical neighbours, which is
            // exactly the flash the audit must report.
            let motion = (28...37).contains(frame) ? 28 : (41...55).contains(frame) ? 41 : frame > 55 ? frame-14 : frame
            for y in 0..<36 {
                for x in 0..<64 {
                    let tile = ((x+motion*4)/8+y/6)%palette.count
                    raw.append(contentsOf:palette[tile])
                }
            }
        }
        try raw.write(to:input)
        _ = try FilmAgentMedia.command([
            "ffmpeg","-v","error","-f","rawvideo","-pixel_format","rgb24","-video_size","64x36",
            "-framerate","24","-i",input.path,"-an","-vf","scale=1920:1080:flags=neighbor",
            "-c:v","libx264","-crf","18","-preset","fast","-threads","2","-pix_fmt","yuv420p",movie.path
        ])
        let starts = [0,48,96]
        let clock = try FilmDeliveryAudit(duration:4)
        let legacy = try clock.samples(starts:starts)
        check(legacy.filter { (28...37).contains($0) }.count == 1,
              "old stillness sampler cannot establish the held span")
        let found = try await FilmAgentMedia.verify(movie,duration:4,audio:false,starts:starts)
        check(found == [.init(shot:1,first:28,last:37,kind:.motionHold,sampled:false)],
              "mark the held decoded frames inside a moving shot, not a hold spanning a cut: \(found)")
        print("PASS decoded moving 1080p MP4: identified hold F28–37, ignored a deliberate hold across the cut")
    }
}
