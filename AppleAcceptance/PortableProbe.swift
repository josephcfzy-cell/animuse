import Foundation

@main
enum PortableProbe {
    static func main() async throws {
        let project = try await AcceptanceFixture.reviewedScene()
        precondition(project.layers.count == 4)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("probe-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try AcceptanceFixture.writeCues(url)
        guard let pcm = VoiceSamples.readWAV(url, sampleRate: 48_000, channels: 2) else { fatalError("PCM") }
        precondition(pcm.count == 4 * 48_000 * 2 && pcm[0] == 0 && pcm[50_000...310_000].allSatisfy { $0 == 0 })
        precondition(pcm.prefix(48_000).contains { $0 > 0.3 } && pcm.suffix(48_000).contains { $0 > 0.3 })
        // Validate the detector with synthetic rows including padding, plus rejection controls.
        let stride = AcceptanceFixture.width * 4 + 32
        for f in 0..<AcceptanceFixture.frames {
            var row = [UInt8](repeating: 0, count: stride * AcceptanceFixture.height)
            let x = Int(AcceptanceFixture.expectedX(f).rounded())
            for i in (x-20)..<(x+20) { row[stride * (AcceptanceFixture.height / 2) + 4*i + 2] = 255 }
            _ = try row.withUnsafeBytes { try AcceptanceFixture.inspectBGRA($0, stride: stride, frame: f) }
            let wrong = try? row.withUnsafeBytes { try AcceptanceFixture.inspectBGRA($0, stride: stride, frame: (f + 48) % 96) }
            precondition(wrong == nil, "a frozen frame must fail")
        }
        print("PASS portable fixture: local 4-edit review + rollback + undo + persistence + 96 poses, PCM cues, detector controls. NOT Apple, native rendering or live AI.")
    }
}
