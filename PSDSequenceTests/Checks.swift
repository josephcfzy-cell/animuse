import Foundation

enum ProjectStore { static let exportsDirectory = URL(fileURLWithPath:CommandLine.arguments[1]) }
enum BatchRenderProblem: Error { case invalidSource }
#if os(Linux)
func autoreleasepool<T>(_ work: () throws -> T) rethrows -> T { try work() }
#endif

final class Renderer {
    private var prepared: Project?
    static func make() -> Renderer? { Renderer() }
    func prepare(project:Project,streamingShotAssets:Bool) {
        precondition(streamingShotAssets && project.transparentBackground && project.backgroundGradient == nil)
        prepared = project
    }
    func readPSDPlate(project:Project,time:Double,width:Int,height:Int,layer:UUID?) -> [UInt8]? {
        precondition(project == prepared)
        return try? Self.read(project,time,layer)
    }
    static func read(_ project:Project,_ time:Double,_ layer:UUID?) throws -> [UInt8] {
        var solo = project
        if let layer {
            for i in solo.layers.indices {
                if solo.layers[i].isRenderable {
                    if solo.layers[i].id != layer { solo.layers[i].visible = false }
                    else { solo.layers[i].blendMode = nil }
                } else if solo.layers[i].isolatedGroup == true {
                    solo.layers[i].blendMode = nil
                    solo.layers[i].anim.opacity = Track(defaultValue:1)
                }
            }
        }
        return try SVGHost.pixels(solo,time,Int(solo.canvasWidth),Int(solo.canvasHeight))
    }
}

@main enum Checks {
    static let dir = ProjectStore.exportsDirectory
    static func url(_ name:String) -> URL { dir.appendingPathComponent(name) }
    static func fixture() throws -> Project {
        var p = Project(name:"风与纸鸢")
        p.canvasWidth = 160; p.canvasHeight = 96
        try p.setFrameRate(numerator:24000,denominator:1001)
        p.duration = p.frameClock.seconds(8)
        p.transparentBackground = false
        p.backgroundHex = "#882299"
        let t = p.frameClock.seconds
        var bone = Bone(name:"风")
        bone.anim.x.setKey(time:t(0),value:0,easing:.linear)
        bone.anim.x.setKey(time:t(7),value:56)
        p.bones = [bone]
        var group = Layer(name:"纸鸢 🪁",kind:.group,order:2)
        var framing = Layer(name:"瞬间",kind:.switchLayer,parentID:group.id,order:2)
        framing.anim.switchIndex.setKey(time:0,value:0)
        framing.anim.switchIndex.setKey(time:t(4),value:1)
        group.childIDs = [framing.id]
        func rect(_ name:String,_ color:String,_ order:Int,x:Int,y:Int,parent:UUID? = nil) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:
                Shapes.rect(Rect(minX:Double(x),minY:Double(y),maxX:Double(x+24),maxY:Double(y+16))))])
            return Layer(name:name,kind:.vector,parentID:parent,order:order,art:art,bounds:art.bounds)
        }
        var red = rect("同名","#FF0000",0,x:16,y:16,parent:framing.id)
        red.boundBoneIDs = [bone.id]
        var blue = rect("同名","#0000FF",1,x:16,y:16,parent:framing.id)
        blue.boundBoneIDs = [bone.id]
        framing.childIDs = [red.id,blue.id]
        var amber = rect("半透明金","#FFCC00",0,x:9,y:60)
        amber.anim.opacity.setKey(time:0,value:0.5)
        amber.anim.x.setKey(time:t(0),value:0,easing:.linear)
        amber.anim.x.setKey(time:t(7),value:21)
        var hidden = rect("手动隐藏","#FF00FF",5,x:120,y:68); hidden.visible = false
        let under = rect("光","#00FF00",1,x:32,y:20)
        var white = rect("星","#FFFFFF",3,x:116,y:8); white.blendMode = .screen
        p.layers = [group,framing,red,blue,amber,hidden,under,white]
        return p
    }
    static func reject(_ work: () throws -> Void) {
        do { try work(); fatalError("invalid operation succeeded") } catch {}
    }
    static func run(_ prompt:String,_ p:Project,_ file:String) async throws -> Exporter.Output {
        guard let a = StudioSequence.plan(prompt)?.actions.first,StudioSequence.valid(a),a.shape == "psd" else { fatalError(prompt) }
        let options = try ExportOptions.layeredPSD(project:p,scope:a.text,first:Int(a.from),last:Int(a.to),
                                                  playhead:p.duration,deep:a.hint == "psd16")
        let result = try await Exporter().export(project:p,options:options,workingDirectory:dir,progress:{ _ in })
        precondition(result.url.pathExtension == url(file).pathExtension)
        try FileManager.default.moveItem(at:result.url,to:url(file))
        return result
    }
    static func main() async throws {
        let source = try fixture()
        let pack = url("Wind.animuse-pack")
        try ProjectPack.save(source,audioURL:nil,to:pack)
        let p = try ProjectPack.load(Data(contentsOf:pack)).0
        precondition(p == source)
        print("PASS edit + reopen: ProjectPack, 24000/1001 fps, 8 frames, 8 layers, rig, switch, Unicode, alpha")
        let full = try await run("导出分层 PSD 序列",p,"all8.zip")
        let span = try await run("导出分层 PSD 序列 2 到 5 帧 16位",p,"range16.zip")
        let single = try await run("导出第 4 帧 PSD",p,"still.psd")
        let last = try await run("导出当前帧 PSD 16位",p,"last.psd")
        let one = try await run("导出 PSD 序列 4 到 4 帧",p,"one.zip")
        let counts: [Int] = [full.frameCount,span.frameCount,single.frameCount,last.frameCount,one.frameCount]; precondition(counts == [8,4,1,1,1])
        let records = try ZipReader.read(Data(contentsOf:url("all8.zip")))
        let sixteen = try ZipReader.read(Data(contentsOf:url("range16.zip")))
        let standalone = try Data(contentsOf:url("still.psd"))
        let archived = try ZipReader.read(Data(contentsOf:url("one.zip")))
        precondition(standalone == records[4].data && archived.count == 1 && archived[0].data == standalone)
        var keys = [UInt32?]()
        for (frame,entry) in records.enumerated() {
            let parsed = try PSDParser.parse(entry.data)
            let ids = parsed.map(\.sourceID)
            if frame == 0 { keys = ids }
            precondition(keys == ids && Set(ids.compactMap { $0 }).count == 6)
            precondition(parsed.map(\.name) == ["半透明金","光","同名","同名","星","手动隐藏"])
            precondition(parsed[2].groups.map(\.name) == ["纸鸢 🪁","瞬间"])
            precondition(parsed[2].visible == (frame < 4) && parsed[3].visible == (frame >= 4))
            precondition(!parsed[5].visible && parsed[5].rgba == [0,0,0,0])
            if (2...5).contains(frame) {
                let deep = try PSDParser.parse(sixteen[frame-2].data)
                precondition(deep == parsed)
            }
        }
        print("PASS output: production Exporter branch, 15 PSDs; 8/16-bit table equivalence, ZIP CRC, one-frame ZIP, standalone, source IDs, no stale switch pixels")
        for prompt in ["导出 PSD 序列 4 到 3 帧","不要导出 PSD","导出 PSD 到 /tmp/secret","导出 PSD 和 PNG","导出 PSD 序列 4.5 到 6 帧","导出 PSD 序列 2 到 5 帧 32位","导出 PSD 序列并删除图层","导出 PSD 序列 0 到 65535 帧"] {
            precondition(StudioSequence.plan(prompt)?.actions.isEmpty == true,prompt)
        }
        let action = StudioSequence.plan("导出分层 PSD 序列 2 到 5 帧 16位")!.actions[0]
        var injected = action; injected.target = "/tmp/refuse"; precondition(!StudioSequence.valid(injected))
        injected = action; injected.to = 6; precondition(!StudioSequence.matches(injected,action))
        injected = action; injected.from = 0.5; precondition(!StudioSequence.valid(injected))
        for pair in [(-1,2),(2,1),(8,8),(1,Int.max)] {
            reject { _ = try ExportOptions.layeredPSD(project:p,scope:"range",first:pair.0,last:pair.1,playhead:0,deep:false) }
        }
        var huge = p; huge.duration = 120; huge.canvasWidth = 1920; huge.canvasHeight = 1080
        reject { try PSDSequence.validate(huge,range:0..<1000,archive:true,depth:8) }
        huge.canvasWidth = .nan
        reject { try PSDSequence.validate(huge,range:0..<1,archive:false,depth:8) }
        var duplicate = p; duplicate.layers.append(p.layers[0])
        reject { try PSDSequence.validate(duplicate,range:0..<1,archive:false,depth:8) }
        var bad = p; bad.layers[4].parentID = bad.layers[4].id
        reject { _ = try PSDSequence.write(project:bad,range:0..<1,archive:false,depth:8,to:url("bad.psd"),
            prepare:{ _ in fatalError() },render:Renderer.read,progress:{ _ in }) }
        let missing = url("reject.zip")
        reject { _ = try PSDSequence.write(project:p,range:0..<3,archive:true,depth:8,to:missing,
            prepare:{ _ in },render:{ pass,t,layer in t == 0 ? try Renderer.read(pass,t,layer) : [0] },progress:{ _ in }) }
        reject { _ = try PSDSequence.write(project:p,range:0..<3,archive:true,depth:8,to:url("all8.zip"),
            prepare:{ _ in fatalError() },render:Renderer.read,progress:{ _ in }) }
        let cancelled = Task.detached {
            try PSDSequence.write(project:p,range:0..<3,archive:true,depth:8,to:missing,
                prepare:{ _ in },render:Renderer.read,progress:{ _ in withUnsafeCurrentTask { $0?.cancel() } })
        }
        do { _ = try await cancelled.value; fatalError("cancelled delivery published") } catch is CancellationError {}
        let outputs = try FileManager.default.contentsOfDirectory(atPath:dir.path)
        precondition(outputs.count == 6 && !outputs.contains("reject.zip") && !outputs.contains("bad.psd"))
        print("PASS invalid/mixed intent, stale count, quota, hierarchy, bad pixels, no overwrite, midstream cancellation and no partial output")
    }
}
