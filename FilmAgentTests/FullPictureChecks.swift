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
            "drawbox=c=black:t=fill:enable='eq(n,0)+eq(n,12)+eq(n,95)',drawbox=c=white:t=fill:enable='between(n,59,61)'",
            "-c:v","libx264","-preset","ultrafast","-threads","2","-pix_fmt","yuv420p",url.path
        ])
        let starts = [0,48,96]
        let audit = try FilmDeliveryAudit(duration:4)
        let samples = try audit.samples(starts:starts)
        check(!samples.contains(12) && !samples.contains(60),"test flashes include frames missed by sparse inspection")
        let actual = try await FilmAgentMedia.verify(url,duration:4,audio:false,starts:starts)
        check(actual == [
            .init(shot:1,first:12,last:12,kind:.black,sampled:false),
            .init(shot:2,first:59,last:61,kind:.white,sampled:false)
        ],"decoded MP4 detects interior one- and three-frame flashes without flagging editorial edge fades: \(actual)")
        check(actual.first?.label.contains("逐帧近黑") == true,"label distinguishes exact frames from static sampling")
        print("PASS decoded 1080p media: black at F12 and white at F59–61, omitted by sparse checking; excluded edge fades")
    }
}
