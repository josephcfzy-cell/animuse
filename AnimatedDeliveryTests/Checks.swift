import Foundation

@main struct AnimatedChecks {
    static func main() async throws {
        let out = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let temp = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        let p = try Koi.illustration()
        let keys = p.layers.reduce(0) { n, l in
            n + l.anim.x.keys.count + l.anim.y.keys.count + l.anim.rotation.keys.count + l.anim.opacity.keys.count
        }
        precondition(p.layers.count == 14 && keys == 1050 && p.transparentBackground)
        let w=Koi.width, h=Koi.height, n=Koi.count
        let at0 = Pose(project:p,time:0).layerTransform[p.layers.last!.id]
        let at18 = Pose(project:p,time:p.frameClock.seconds(18)).layerTransform[p.layers.last!.id]
        precondition(at0 != nil && at18 != nil && at0 != at18)
        print("PASS O04 edit: \(p.layers.count) vector layers, \(keys) editable keys and changing evaluated pose on a transparent \(w)x\(h) canvas.")
        let pack = out.appendingPathComponent("Koi.animuse-pack")
        try ProjectPack.save(p,audioURL:nil,to:pack)
        let project = try ProjectPack.load(Data(contentsOf:pack)).0
        precondition(project == p && project.frameClock.count(seconds:project.duration) == n)
        try StandaloneSVG.check(project)
        print("PASS O04 reopen: Koi.animuse-pack preserved all editable channels and 72 source frames at 24000/1001 before native SVG sampling.")
        let clock = project.frameClock
        precondition(SVGHost.canRenderBitmaps)
        for format in [AnimatedFileWriter.Format.webp,.gif,.apng] {
            let suffix = format == .apng ? "png" : format.rawValue
            let file = out.appendingPathComponent("Koi." + suffix)
            var progress=[Double]()
            try AnimatedFileWriter.write(to:file,format:format,width:w,height:h,frames:n,
                                         numerator:clock.numerator,denominator:clock.denominator,render: { f in
                let reference = temp.appendingPathComponent("frame-\(f).rgba")
                if format != .webp { return Array(try Data(contentsOf:reference)) }
                var rgba = try SVGHost.pixels(project,clock.seconds(f),w,h)
                for k in stride(from:0,to:rgba.count,by:4) { rgba.swapAt(k,k+2) }
                PSDWriter.unpremultiply(&rgba)
                try Data(rgba).write(to:reference)
                return rgba
            },progress:{ progress.append($0) })
            precondition(progress.count == n && progress.last == 1 && progress == progress.sorted())
        }
        print("PASS O04 writer: production streaming export of all 72 post-reopen SVGHost/Cairo RGBA frames to GIF, APNG and lossless WebP; no Apple GPU in this test.")
        for format in [AnimatedFileWriter.Format.webp, .apng] {
            let file = temp.appendingPathComponent("high-\(format.rawValue)")
            try AnimatedFileWriter.write(to:file,format:format,width:2,height:2,frames:120,
                                         numerator:120,denominator:1,render:{ frame in
                Array(repeating:[UInt8(frame), 32, 0, 255], count:4).flatMap { $0 }
            },progress:{ _ in })
        }
        try await rejected(in:temp)
        try corpus(in:temp)
    }

    static func rejected(in root:URL) async throws {
        let loc=root.appendingPathComponent("failure-check",isDirectory:true)
        let fm = FileManager.default
        try fm.createDirectory(at:loc,withIntermediateDirectories:true)
        let url = loc.appendingPathComponent("fail.bin")
        func noPart() throws {
            let files = try fm.contentsOfDirectory(atPath:loc.path)
            precondition(files.isEmpty,"temporary file escaped: \(files)")
        }
        for format in AnimatedFileWriter.Format.allCases {
            for reason in 0...3 {
                do {
                    try AnimatedFileWriter.write(to:url,format:format,width:reason == 1 ? Int.max : 2,height:2,
                         frames:reason == 2 ? 0 : 3, numerator:24_000,denominator:reason == 3 ? 0 : 1001,
                         render: { i in
                             precondition(reason == 0)
                             return [UInt8](repeating:255,count:i == 1 ? 15 : 16)
                         },progress:{_ in})
                    preconditionFailure("bad input accepted")
                } catch is AnimatedFileWriter.Problem {}
                try noPart()
            }
            let child = Task.detached {
                try AnimatedFileWriter.write(to:url,format:format,width:2,height:2,frames:3,
                                             numerator:24,denominator:1,render: { f in
                    if f == 1 { withUnsafeCurrentTask { $0?.cancel() } }
                    return [UInt8](repeating:255,count:16)
                },progress:{ _ in })
            }
            do { try await child.value; preconditionFailure("cancellation ignored") } catch is CancellationError {}
            try noPart()
        }
        let marker = Data("do not overwrite".utf8)
        try marker.write(to:url)
        do {
            try AnimatedFileWriter.write(to:url,format:.webp,width:1,height:1,frames:2,numerator:24,denominator:1,
                                         render:{ _ in [] },progress:{ _ in })
            preconditionFailure("existing destination overwritten")
        } catch AnimatedFileWriter.Problem.cannotCreate {}
        let result = try Data(contentsOf:url)
        precondition(result == marker)
        let sizeInvalid = WebPEncoder.header(fileSize:Int(UInt32.max) + 9,width:1,height:1,hasAlpha:true)
        precondition(sizeInvalid == nil)
        for delay in [0,0x1000000] {
            let invalid = try WebPEncoder.losslessFrameData(rgba:[1,2,3,4],width:1,height:1,delayMs:delay)
            precondition(invalid == nil)
        }
        print("PASS O04 refusal: all 3 formats reject bad dimensions, frame count, clock or short buffers, clean midstream cancellation, reject invalid WebP delays/RIFF overflow and preserve existing destinations.")
    }

    static func corpus(in root:URL) throws {
        for (w,h) in [(1,1),(257,37),(16384,1),(33,163)] {
            var s:UInt32 = 0x1a37
            var slices = [[UInt8]]()
            for f in 0..<6 {
                var rgba=[UInt8]()
                for i in 0..<(w*h) {
                    let byte=UInt8(truncatingIfNeeded:i)
                    switch f {
                    case 0: rgba += [255-byte,byte,byte^127,255]
                    case 1: rgba += [byte,byte,255-byte,byte]
                    case 2: rgba += [27,237,111,255]
                    case 3: rgba += [0,0,0,0]
                    case 4:
                        let k=UInt8(truncatingIfNeeded:i % w)
                        rgba += [k,240,k^75,255]
                    default:
                        for _ in 0..<4 {
                            s = 1_664_525 &* s &+ 1_013_904_223
                            rgba.append(UInt8(s >> 24))
                        }
                    }
                }
                slices.append(rgba)
                try Data(rgba).write(to:root.appendingPathComponent("sample-\(w)-\(f).rgba"))
            }
            try AnimatedFileWriter.write(to:root.appendingPathComponent("sample-\(w).webp"),format:.webp,
                                         width:w,height:h,frames:slices.count,numerator:60_000,denominator:1001,
                                         render:{ slices[$0] },progress:{ _ in })
        }
    }
}
