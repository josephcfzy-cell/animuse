import Foundation

/// Single-track progressive QuickTime Photo-JPEG. One JPEG access unit per
/// presentation time, exact rational timebase, single contiguous media chunk.
/// No AVAssetWriter or codec support is assumed by the Linux proof renderer.
final class StereoMovie {
    private let file: FileHandle
    private let plan: StereoDelivery.Plan
    private let standard: StereoStandard
    private let layout: StereoLayout
    private let swapped: Bool
    private var sizes = [UInt32]()
    private var mediaBytes: UInt64 = 0
    private var mdatAt: UInt64 = 0
    private var closed = false

    init(url: URL, plan: StereoDelivery.Plan, standard: StereoStandard, layout: StereoLayout, swapped: Bool) throws {
        self.plan = plan; self.standard = standard; self.layout = layout; self.swapped = swapped
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw StereoDelivery.Problem.destination
        }
        file = try FileHandle(forWritingTo: url)
        var type = QT()
        type.tag("qt  "); type.word(0); type.tag("qt  ")
        try file.write(contentsOf: type.atom("ftyp"))
        mdatAt = try file.offset()
        var header = QT()
        header.word(1); header.tag("mdat"); header.long(0)
        try file.write(contentsOf: header.data)
    }

    deinit { if !closed { try? file.close() } }

    func add(_ bytes: Data) throws {
        guard !closed, sizes.count < plan.range.count, let size = UInt32(exactly: bytes.count),
              bytes.starts(with: [255,216]), bytes.suffix(2) == Data([255,217]) else {
            throw StereoDelivery.Problem.encoding
        }
        try file.write(contentsOf: bytes)
        sizes.append(size)
        mediaBytes += UInt64(size)
    }

    func finish() throws {
        guard !closed, sizes.count == plan.range.count else { throw StereoDelivery.Problem.encoding }
        let end = try file.offset()
        guard end == mdatAt + 16 + mediaBytes else { throw StereoDelivery.Problem.encoding }
        var length = QT()
        length.long(mediaBytes + 16)
        try file.seek(toOffset: mdatAt + 8)
        try file.write(contentsOf: length.data)
        try file.seek(toOffset: end)
        try file.write(contentsOf: movieAtom())
        try file.close()
        closed = true
    }

    private func videoEntry() -> Data {
        var desc = QT()
        desc.zero(6); desc.half(1)                     // self-contained data reference
        desc.zero(4); desc.tag("appl"); desc.word(0); desc.word(0x300)
        desc.half(plan.width); desc.half(plan.height)
        desc.word(72<<16); desc.word(72<<16)
        desc.word(0); desc.half(1)
        let name = "Photo - JPEG"
        desc.data.append(UInt8(name.utf8.count)); desc.tag(name); desc.zero(31 - name.utf8.count)
        desc.half(24); desc.half(0xffff)
        let sar = standard.sar
        desc.child("pasp") { $0.word(sar.0); $0.word(sar.1) }
        // st3d defines left-first layouts only. A cross-eyed or chromatic
        // master must not be falsely tagged as conventional side-by-side.
        if !swapped, layout == .sideBySide || layout == .topBottom {
            desc.child("st3d") { s in s.word(0); s.data.append(layout == .sideBySide ? 2 : 1) }
        }
        return desc.atom("jpeg")
    }

    private func sampleTable() -> Data {
        var stbl = QT()
        stbl.child("stsd") { s in s.word(0); s.word(1); s.data.append(videoEntry()) }
        stbl.child("stts") { s in s.word(0); s.word(1); s.word(sizes.count); s.word(plan.denominator) }
        stbl.child("stsc") { s in s.word(0); s.word(1); s.word(1); s.word(sizes.count); s.word(1) }
        stbl.child("stsz") { s in
            s.word(0); s.word(0); s.word(sizes.count)
            for size in sizes { s.word(Int(size)) }
        }
        stbl.child("co64") { s in s.word(0); s.word(1); s.long(mdatAt + 16) }
        return stbl.atom("stbl")
    }

    private func movieAtom() -> Data {
        let duration = plan.range.count * plan.denominator
        var movie = QT()
        movie.child("mvhd") { h in
            h.zero(12); h.word(plan.numerator); h.word(duration)
            h.word(1<<16); h.half(1<<8); h.zero(10); h.matrix()
            h.zero(24); h.word(2)
        }
        movie.child("trak") { track in
            track.child("tkhd") { h in
                h.word(7); h.zero(8); h.word(1); h.word(0); h.word(duration); h.zero(16)
                h.matrix()
                h.word((plan.width << 16) * standard.sar.0 / standard.sar.1)
                h.word(plan.height << 16)
            }
            track.child("mdia") { mdia in
                mdia.child("mdhd") { h in
                    h.zero(12); h.word(plan.numerator); h.word(duration); h.zero(4)
                }
                mdia.handler("mhlr", "vide")
                mdia.child("minf") { minf in
                    minf.child("vmhd") { h in h.word(1); h.zero(8) }
                    minf.handler("dhlr", "alis")
                    minf.child("dinf") { dinf in
                        dinf.child("dref") { ref in
                            ref.word(0); ref.word(1)
                            ref.child("url ") { $0.word(1) }
                        }
                    }
                    minf.data.append(sampleTable())
                }
            }
        }
        return movie.atom("moov")
    }

    /// Metadata sizes are bounded by the 1,000,000-sample plan. The payload
    /// itself uses extended-size mdat and a 64-bit chunk offset.
    private struct QT {
        var data = Data()
        mutating func zero(_ count: Int) { data.append(Data(count: count)) }
        mutating func tag(_ text: String) { data.append(contentsOf: text.utf8) }
        mutating func half(_ value: Int) {
            data.append(UInt8(truncatingIfNeeded: value >> 8))
            data.append(UInt8(truncatingIfNeeded: value))
        }
        mutating func word(_ value: Int) { half(value >> 16); half(value) }
        mutating func long(_ value: UInt64) {
            word(Int(value >> 32)); word(Int(value & 0xffffffff))
        }
        mutating func matrix() {
            word(1<<16); zero(12); word(1<<16); zero(12); word(1<<30)
        }
        mutating func handler(_ kind: String, _ sub: String) {
            child("hdlr") { h in h.word(0); h.tag(kind); h.tag(sub); h.zero(13) }
        }
        func atom(_ type: String) -> Data {
            var box = QT()
            box.word(data.count + 8); box.tag(type); box.data.append(data)
            return box.data
        }
        mutating func child(_ type: String, _ build: (inout QT) -> Void) {
            var content = QT()
            build(&content)
            data.append(content.atom(type))
        }
    }
}
