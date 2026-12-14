import Foundation

@main enum Check {
    static let dir = ProjectStore.exportsDirectory
    static func file(_ name: String) -> URL { dir.appendingPathComponent(name) }
    static func fails(_ block: () throws -> Void) {
        do { try block(); fatalError("Should not have succeeded") } catch {}
    }

    static func fixture() throws -> Project {
        var p = Project(name: "Transfer")
        p.canvasWidth = 161; p.canvasHeight = 97; p.duration = 55; p.fps = 24
        p.transparentBackground = true
        let shape = VectorShape(fillHex: "#F22041",
            commands: Shapes.rect(Rect(minX: 8, minY: 8, maxX: 48, maxY: 48)))
        let art = VectorArt(shapes: [shape])
        var bone = Bone(name: "Translate")
        bone.anim.x.setKey(time: 0, value: 0, easing: .linear)
        bone.anim.x.setKey(time: 1, value: 48)
        p.bones = [bone]
        var red = Layer(name: "赤 & <title>", kind: .vector, art: art, bounds: art.bounds, boundBoneIDs:[bone.id])
        red.anim.y.setKey(time: 0, value: 0, easing: .linear)
        red.anim.y.setKey(time: 1, value: 12)
        let maskArt = VectorArt(shapes: [VectorShape(fillHex:"#000000",
            commands: Shapes.circle(center: Vec2(84,28), r:15))])
        var mask = Layer(name:"Don't paint me", kind:.vector, order:1, visible:false, art:maskArt, bounds:maskArt.bounds)
        mask.anim.x.setKey(time: 0, value: 0, easing: .linear)
        mask.anim.x.setKey(time: 1, value: 36)
        let blueArt = VectorArt(shapes:[VectorShape(fillHex:"#00B7E8", commands:
            Shapes.rect(Rect(minX:65, minY:10, maxX:150, maxY:50)))])
        var blue = Layer(name:"Blue", kind:.vector, order:2, art:blueArt, bounds:blueArt.bounds)
        blue.maskLayerID = mask.id
        let path: [PathCommand] = [.move(Vec2(15,78)), .cubic(c1:Vec2(45,48),c2:Vec2(80,98),to:Vec2(145,63))]
        let inkArt = VectorArt(shapes:[VectorShape(fillHex:"#00000000",strokeHex:"#FFC714",strokeWidth:6,commands:path)])
        var ink = Layer(name:"Brush",kind:.vector,order:3,art:inkArt,bounds:inkArt.bounds)
        try ink.setInkStop(shape:0,command:0,width:1,hex:"#FFC714")
        try ink.setInkStop(shape:0,command:1,width:16,hex:"#FFC714")
        try ink.setInkKey(shape:0,time:0,end:0.35)
        try ink.setInkKey(shape:0,time:1,end:1)
        let text = Layer(name:"Heading", kind:.text,order:4,bounds:Rect(minX:0,minY:0,maxX:160,maxY:10),
            text:TextSpec(text:"</text><script>&\u{1}",fontSize:6))
        let hidden = Layer(name:"HIDDEN_SENTINEL",kind:.text,order:5,visible:false,text:TextSpec(text:"SENSITIVE_SENTINEL"))
        p.layers = [red, mask, blue, ink, text, hidden]
        try p.addLayerComp(name:"Red",isolating:[red.id])
        try p.addLayerComp(name:"Ribbon",isolating:[ink.id])
        return p
    }

    static func execute(_ request: FrameDeliveryRecipe, _ project: Project, _ url: URL) throws -> Int {
        let r = Renderer()
        return try request.write(project:project, playhead:0.5, to:url, prepare:{ p in
            precondition(request.format != .svg)
            r.prepare(project:p,streamingShotAssets:true)
        }, render:{ p,t,w,h in
            precondition(request.format != .svg)
            return r.renderBGRA(project:p,time:t,width:w,height:h)!
        },progress:{ _ in })
    }

    @MainActor static func main() async throws {
        let fm = FileManager.default
        let p = try fixture()
        try await profiles(p)
        try await perspective()
        let bytes = try JSONEncoder().encode(p)
        try bytes.write(to:file("Transfer.animuse"))
        let roundtrip = try ProjectFile.decode(bytes)
        precondition(roundtrip == p)
        let vm = AppModel()
        vm.project = p; vm.currentTime = 0.5
        vm.renderQueue.isRunning = true
        fails { try vm.startFrameDelivery(FrameDeliveryRecipe()) }
        vm.renderQueue.isRunning = false
        for kind in FrameFormat.allCases {
            for seq in [false, true] {
                let request = FrameDeliveryRecipe(format:kind,sequence:seq,from:seq ? 11 : nil,through:seq ? 13 : nil)
                try vm.startFrameDelivery(request)
                guard let job = vm.exportTask else { fatalError("No worker") }
                await job.value
                precondition(vm.exportTask == nil && vm.exportProgress == nil && vm.project == p)
                guard let url = vm.exportResult else { fatalError(vm.exportMessage ?? "No result") }
                let target = file("host." + kind.rawValue + (seq ? ".zip" : ""))
                try fm.moveItem(at:url,to:target)
                fails { _ = try execute(request,p,target) }
            }
        }
        let svg = FrameDeliveryRecipe(format:.svg,sequence:true,from:1271,through:1273)
        _ = try execute(svg,p,file("tail.zip"))
        _ = try execute(svg,p,file("tail-again.zip"))
        let a = try Data(contentsOf:file("tail.zip")), b = try Data(contentsOf:file("tail-again.zip"))
        precondition(a == b)
        var split = FrameDeliveryRecipe(format:.svg,sequence:true,from:11,through:13,split:true)
        let count = try execute(split,p,file("split.zip"))
        precondition(count == 6)
        split.directory = true
        let loose = try execute(split,p,file("transfer.frames"))
        precondition(loose == count)
        let last = try FrameDeliveryRecipe().plan(project:p,playhead:p.duration)
        precondition(last.range == 1319..<1320)
        for bad in [FrameDeliveryRecipe(from:-1), FrameDeliveryRecipe(from:1320),
                    FrameDeliveryRecipe(from:0,through:1), FrameDeliveryRecipe(through:1),
                    FrameDeliveryRecipe(sequence:true,from:12,through:11),
                    FrameDeliveryRecipe(sequence:true,through:2), FrameDeliveryRecipe(quality:0)] {
            fails { _ = try bad.plan(project:p,playhead:0) }
        }
        var long = p; long.duration = 4_000
        fails { _ = try FrameDeliveryRecipe(sequence:true).plan(project:long,playhead:0) }
        let folder = try FrameDeliveryRecipe(sequence:true,directory:true).plan(project:long,playhead:0)
        precondition(folder.count == 96_000)
        long.duration = 10; long.canvasWidth = 3840; long.canvasHeight = 2160
        fails { _ = try FrameDeliveryRecipe(format:.tiff,sequence:true).plan(project:long,playhead:0) }
        fails { _ = try FrameBitmap.encode(bgra:[1,2,3],width:1,height:1,format:.jpg) }
        for q in [1, 50, 100] {
            let data = try FrameBitmap.encode(bgra:[0,0,255,255],width:1,height:1,format:.jpg,quality:q)
            try data.write(to:file("red\(q).jpg"))
        }
        var bad = p
        bad.layers[4].text?.boxWidth = 70
        fails { _ = try execute(svg,bad,file("unsupported.zip")) }
        precondition(!fm.fileExists(atPath:file("unsupported.zip").path))
        bad = p
        bad.camera.multiplane = MultiplaneCamera(enabled:true)
        bad.camera.multiplane?.camera3D = Camera3D()
        fails { _ = try execute(svg,bad,file("unsupported.zip")) }

        // A real failure during the second frame may not publish the partial
        // file or leave a hidden staging directory.
        for folder in [true,false] {
            var job = FrameDeliveryRecipe(format:.bmp, sequence:true,from:0,through:2)
            job.directory = folder
            let url = file(folder ? "broken.frames" : "broken.zip")
            fails {
                try job.write(project:p,playhead:0,to:url,prepare:{ _ in },render:{ _,t,w,h in
                    if t > 0 { throw ExportError.renderFailed }
                    return [UInt8](repeating:0,count:w*h*4)
                },progress:{_ in})
            }
            precondition(!fm.fileExists(atPath:url.path))
        }
        let partials = try fm.contentsOfDirectory(atPath:dir.path).filter { $0.hasPrefix(".animuse-") || $0.hasPrefix(".frame-") }
        precondition(partials.isEmpty)
        print("PASS Swift: editor worker with synthetic BGRA, exact poses and ranges, 5 stills + 5 sequences, ZIP/directory comp isolation, deterministic tail, failure cleanup and budgets.")
    }
}
