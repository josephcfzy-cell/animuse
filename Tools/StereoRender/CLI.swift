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

@main struct StereoRender {
    static let help = """
    animuse-stereo input.animuse output.zip|output.mov [options]
        --layout pair|sideBySide|topBottom|anaglyph|rows|columns|checker
        --baseline 0...400     --convergence 2...100    mm and metres
        --swap | --normal      --standard project|pal|ntsc|palI|ntscI
        --scale 0.5|0.75|1     project raster only
        --range 0:23           inclusive output frames; default: full timeline
        --channels             additionally write isolated R/G/B/A TIFFs
        --transparent          remove canvas and gradient (TIFF)
    Uses saved stereo settings unless overridden. Closed local input, no scripts,
    network or overwrites. SVG/Cairo reference raster (not 3D Metal). Silent movies.
    For supported deep mattes, saved shutter is integrated independently inside
    each eye, including supported finite-pupil rays, before standard fit,
    field weaving, and layout.
    """

    static func run(_ args: [String]) throws {
        guard args.count >= 2 else { throw CLIProblem("Missing input or output") }
        let input = URL(fileURLWithPath: args[0]), out = URL(fileURLWithPath: args[1])
        let attr = try input.resourceValues(forKeys: [.isRegularFileKey,.fileSizeKey])
        guard input.pathExtension.lowercased() == "animuse", attr.isRegularFile == true,
              let size = attr.fileSize, (1...160*1024*1024).contains(size) else {
            throw CLIProblem("Use a local .animuse file up to 160 MiB.")
        }
        let project = try ProjectFile.decode(Data(contentsOf: input, options: .mappedIfSafe))
        var job = StereoDelivery(settings: project.camera.multiplane?.stereo ?? StereoSettings())
        switch out.pathExtension.lowercased() {
        case "zip": job.output = .tiff
        case "mov": job.output = .mov
        default: throw CLIProblem("Use .mov or .zip")
        }
        var seen = Set<String>(), it = args.dropFirst(2).makeIterator()
        while let key = it.next() {
            guard seen.insert(key).inserted else { throw CLIProblem("Repeated option: " + key) }
            func value() throws -> String {
                guard let arg = it.next(), !arg.isEmpty else { throw CLIProblem("Missing value for " + key) }
                return arg
            }
            switch key {
            case "--layout":
                guard let v = StereoLayout(rawValue: try value()) else { throw CLIProblem("Unknown layout") }
                job.settings.layout = v
            case "--standard":
                guard let v = StereoStandard(rawValue: try value()) else { throw CLIProblem("Unknown rate") }
                job.standard = v
            case "--baseline", "--convergence", "--scale":
                guard let v = Double(try value()), v.isFinite else { throw CLIProblem("Expected a number") }
                if key == "--baseline" { job.settings.baselineMM = v }
                else if key == "--convergence" { job.settings.convergenceM = v }
                else { job.scale = v }
            case "--swap", "--normal":
                guard !seen.contains("--swap") || !seen.contains("--normal") else { throw CLIProblem("Conflicting eye order") }
                job.settings.swapEyes = key == "--swap"
            case "--channels": job.channels = true
            case "--transparent": job.transparent = true
            case "--range":
                let pair = try value().components(separatedBy: ":")
                guard pair.count == 2, let a = Int(pair[0]), let b = Int(pair[1]) else { throw CLIProblem("Expected FIRST:LAST") }
                job.first = a; job.last = b
            default: throw CLIProblem("Unknown option: " + key)
            }
        }
        let plan = try job.plan(project)
        try StandaloneSVG.checkRasterSize(project,width:plan.inputWidth,height:plan.inputHeight)
        let count = try job.write(project, to: out, prepare: StandaloneSVG.checkRaster, render: { p, t, w, h in
            try StereoHost.pixels(p,t,w,h)
        }, pupil:SVGHost.pupilRay, progress: { _ in })
        let result: [String: Any] = [
            "layout":job.settings.layout.rawValue,"images":count,"width":plan.width,"height":plan.height,
            "fps":[plan.numerator,plan.denominator],"first":plan.range.lowerBound,"last":plan.range.upperBound - 1,
            "output":out.lastPathComponent
        ]
        var data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
        data.append(10); FileHandle.standardOutput.write(data)
    }

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--help"] { print(help); return }
        let task = Task.detached { try run(args) }
        let signals = [SIGINT, SIGTERM].map { number -> DispatchSourceSignal in
            signal(number, SIG_IGN)
            let handler = DispatchSource.makeSignalSource(signal: number, queue: .global())
            handler.setEventHandler { task.cancel() }
            handler.resume()
            return handler
        }
        defer { signals.forEach { $0.cancel() } }
        do { try await task.value }
        catch is CancellationError { exit(130) }
        catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(2) }
    }
}
