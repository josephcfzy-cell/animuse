import Foundation
import Dispatch
#if os(Linux)
import Glibc
#else
import Darwin
#endif

struct CLIProblem: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

@main
struct FrameRender {
    static let help = """
    animuse-render --output FOLDER [options] PROJECT.animuse[-pack] ...
    animuse-render --output FOLDER --manifest JOBS.json [--dry-run]
      --format svg,jpg,bmp,tga,tiff    one or more comma-separated formats (default svg)
      --frame N | --range START:END    zero-based, inclusive (default: all frames)
      --split                           render each stored layer comp separately
      --transparent                     remove canvas background / gradient
      --quality 1...100                  JPEG quality, default 92
      --profile NAME                     standard (default), bmp32, tga-rle, tiff-packbits,
                                         tiff16 or tiff16-packbits; require matching format
      --scale 0.5|0.75|1                bitmap scale, default 1
      --loose                           loose frame directories instead of ZIPs
      --manifest JOBS.json              mixed images and MP4, per-job format and range (version 1)
      --dry-run                         validate inputs and report destination names; writes nothing
    Emits JSON Lines for each job. Does not overwrite results. Reads .animuse JSON
    or .animuse-pack. No script or external media lookup. Manifest-only MP4: audio true
    requires the active soundtrack embedded in a pack. audio false writes a silent movie.
    H.264 + optional AAC: installed ffmpeg/libx264 and ffprobe required. Half, three-quarter
    or full size; odd dimensions are padded white. Example job:
    {"source":"Scene.animuse-pack","format":"mp4","first":0,"last":47,"audio":true}
    Bitmap backend: librsvg / Cairo. Manifest entries use project names beside the manifest.
    Bitmaps respect the saved film shutter and grain. SVG cannot bake them.
    """

    private var recipe = FrameDeliveryRecipe(sequence: true)
    private var formats = [FrameFormat.svg]
    private var inputs = [URL]()
    private let folder: URL
    private let dryRun: Bool
    private let manifestJobs: [FrameBatchPlan.Entry]?

    init(_ args: [String]) throws {
        var iterator = args.makeIterator()
        var path: String?, manifest: URL?, seen = Set<String>()
        var named = true
        while let arg = iterator.next() {
            if named && arg == "--" { named = false; continue }
            if !named || !arg.hasPrefix("-") {
                inputs.append(URL(fileURLWithPath: arg))
                continue
            }
            guard seen.insert(arg).inserted else { throw CLIProblem("Repeated option: \(arg)") }
            func parameter() throws -> String {
                guard let value = iterator.next(), !value.isEmpty, !value.hasPrefix("--") else {
                    throw CLIProblem("Missing argument for \(arg)")
                }
                return value
            }
            switch arg {
            case "--output": path = try parameter()
            case "--manifest": manifest = URL(fileURLWithPath: try parameter())
            case "--dry-run": break
            case "--format":
                let names = try parameter().lowercased().components(separatedBy: ",")
                formats = names.compactMap(FrameFormat.init(rawValue:))
                guard formats.count == names.count, Set(formats).count == formats.count else {
                    throw CLIProblem("Expected a unique list from svg,jpg,bmp,tga,tiff")
                }
            case "--frame":
                guard !seen.contains("--range"), let frame = Int(try parameter()), frame >= 0 else {
                    throw CLIProblem("Use --frame N or --range START:END")
                }
                recipe.sequence = false; recipe.from = frame
            case "--range":
                let pair = try parameter().components(separatedBy: ":")
                guard !seen.contains("--frame"), pair.count == 2,
                      let a = Int(pair[0]), let b = Int(pair[1]), a >= 0, a <= b else {
                    throw CLIProblem("Use --frame N or --range START:END")
                }
                recipe.from = a; recipe.through = b
            case "--split": recipe.split = true
            case "--transparent": recipe.transparent = true
            case "--loose": recipe.directory = true
            case "--scale":
                guard let n = Double(try parameter()), [0.5, 0.75, 1].contains(n) else {
                    throw CLIProblem("Expected --scale 0.5, 0.75 or 1")
                }
                recipe.scale = n
            case "--profile":
                guard let profile = FrameProfile(rawValue: try parameter()) else {
                    throw CLIProblem("Unknown bitmap profile.")
                }
                recipe.profile = profile
            case "--quality":
                guard let quality = Int(try parameter()), (1...100).contains(quality) else {
                    throw CLIProblem("Expected --quality 1...100")
                }
                recipe.quality = quality
            default: throw CLIProblem("Unknown option: \(arg)")
            }
        }
        guard let path else { throw CLIProblem("Provide --output FOLDER.") }
        if let manifest {
            guard inputs.isEmpty, seen.isSubset(of: ["--manifest", "--output", "--dry-run"]) else {
                throw CLIProblem("Manifest mode cannot be combined with positional projects or common recipe options.")
            }
            manifestJobs = try FrameBatchPlan.read(manifest)
        } else {
            guard (1...10_000).contains(inputs.count) else {
                throw CLIProblem("Provide 1...10,000 local .animuse or .animuse-pack files.")
            }
            manifestJobs = nil
        }
        guard formats.allSatisfy(recipe.profile.supports),
              !seen.contains("--quality") || formats.contains(.jpg) else {
            throw CLIProblem("Choose matching bitmap format/profile; --quality requires jpg.")
        }
        dryRun = seen.contains("--dry-run")
        guard !recipe.directory || recipe.split || recipe.sequence else {
            throw CLIProblem("--loose requires a sequence or --split.")
        }
        folder = URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func report(_ row: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) else { return }
        data.append(10)
        FileHandle.standardOutput.write(data)
    }

    private func run() throws -> Int32 {
        let fm = FileManager.default
        var lock: Int32 = -1
        if !dryRun {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            lock = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            guard lock >= 0 else { throw CLIProblem("Choose an ordinary output folder, not a symlink.") }
            if flock(lock, LOCK_EX | LOCK_NB) != 0 {
                _ = close(lock); throw CLIProblem("Another image queue is using this output folder.")
            }
        }
        defer { if lock >= 0 { _ = close(lock) } }
        var failed = false
        let batches: [(URL,[FrameBatchPlan.Output],String?)] = manifestJobs.map { $0.map { ($0.input, [$0.output],$0.expectClock) } } ??
            inputs.map { file in (file, formats.map { format -> FrameBatchPlan.Output in
                var request = recipe
                request.format = format
                if format == .svg { request.scale = 1 }
                return .image(request)
            },nil) }
        for (i, batch) in batches.enumerated() {
            let (input, recipes, expected) = batch
            try Task.checkCancellation()
            let source: FrameBatchPlan.Source
            let p: Project
            do {
                source = try FrameBatchPlan.loadSource(input)
                p = source.project
                if let expected, expected != p.frameClock.label {
                    throw CLIProblem("Expected frame clock \(expected), found \(p.frameClock.label).")
                }
                _ = try FrameDeliveryRecipe.frameCount(p)
                try StandaloneSVG.checkRaster(p)
            } catch is CancellationError { throw CancellationError() }
            catch {
                Self.report(["input":input.lastPathComponent,"ok":false,"error":error.localizedDescription])
                failed = true; continue
            }
            let base = LayerCompArchive.safeLabel(input.deletingPathExtension().lastPathComponent)
            for output in recipes {
                try Task.checkCancellation()
                let prefix = String(format:"%04d-",i+1) + base
                if case let .movie(first,last,scale,audio) = output {
                    do {
                        let plan = try MovieBatchPlan(project:p, first:first,last:last,scale:scale,audio:audio)
                        try StandaloneSVG.checkRasterSize(p,width:plan.width,height:plan.height)
                        let host = try MovieHost(source:source,plan:plan)
                        let name = prefix + "-mp4-\(plan.range.lowerBound)-\(plan.range.upperBound - 1).mp4"
                        let url = folder.appendingPathComponent(name)
                        guard !fm.fileExists(atPath:url.path) else { throw FrameDeliveryProblem.destination }
                        if !dryRun { try host.write(to:url) }
                        Self.report(host.receipt(input:input.lastPathComponent,output:name,dryRun:dryRun))
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        Self.report(["input":input.lastPathComponent,"ok":false,"format":"mp4","error":error.localizedDescription])
                        failed = true
                    }
                    continue
                }
                guard case let .image(request) = output else { throw FrameDeliveryProblem.format }
                let format = request.format
                do {
                    guard format == .svg || SVGHost.canRenderBitmaps else {
                        throw CLIProblem("Bitmap output requires the librsvg/Cairo build.")
                    }
                    let plan = try request.plan(project: p, playhead: 0)
                    try StandaloneSVG.checkRasterSize(p,width:plan.width,height:plan.height)
                    let name = prefix + "-" + format.rawValue
                        + "-\(plan.range.lowerBound)-\(plan.range.upperBound - 1)." + plan.fileExtension
                    let url = folder.appendingPathComponent(name)
                    var receipt: [String:Any] = [
                        "input":input.lastPathComponent, "format":format.rawValue,
                        "profile":request.profile.rawValue, "ok":true, "output":name,
                        "first":plan.range.lowerBound, "last":plan.range.upperBound-1,
                        "width":plan.width, "height":plan.height, "fps":p.frameRate, "frameClock":p.frameClock.label
                    ]
                    if format == .jpg { receipt["quality"] = request.quality }
                    if dryRun {
                        guard !fm.fileExists(atPath: url.path) else { throw FrameDeliveryProblem.destination }
                        receipt["mode"] = "preflight"
                        receipt["images"] = plan.count
                        Self.report(receipt)
                        continue
                    }
                    let written = try request.write(project: p, playhead: 0, to: url,
                        prepare: StandaloneSVG.checkRaster, render: { scene, time, width, height in
                            try SVGHost.exposedPixels(scene,time,width,height)
                        }, progress: { _ in })
                    receipt["images"] = written
                    Self.report(receipt)
                } catch is CancellationError { throw CancellationError() }
                catch {
                    Self.report(["input":input.lastPathComponent,"ok":false,"format":format.rawValue,
                                 "error":error.localizedDescription])
                    failed = true
                }
            }
        }
        return failed ? 1 : 0
    }

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--help"] { print(help); return }
        do {
            // Convert a closed encoder pipe into a recoverable per-job
            // failure, never an exit that bypasses scratch cleanup.
            signal(SIGPIPE,SIG_IGN)
            let work = try FrameRender(args)
            let job = Task.detached { try work.run() }
            let handlers = [SIGINT, SIGTERM].map { signum -> DispatchSourceSignal in
                signal(signum, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: signum, queue: .global())
                source.setEventHandler { job.cancel() }
                source.resume()
                return source
            }
            defer { handlers.forEach { $0.cancel() } }
            let result = try await job.value
            if result != 0 { exit(result) }
        } catch is CancellationError {
            Self.report(["ok":false,"error":"cancelled"]); exit(130)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n" + help + "\n").utf8))
            exit(2)
        }
    }
}
