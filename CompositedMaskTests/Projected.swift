import Foundation

enum Projected {
    static func run(output:URL, expect:(Bool,String) -> Void) throws {
        var base = Project(name:"Off-plane projected alpha")
        base.canvasWidth = 160; base.canvasHeight = 96
        base.fps = 24; base.duration = 1; base.transparentBackground = true
        var lens = MultiplaneCamera(enabled:true,aperture:0,perspective:0.95)
        base.camera.multiplane = lens
        base.camera.useTrackCenter = true
        base.camera.x.setKey(time:0,value:80,easing:.linear)
        base.camera.x.setKey(time:0.5,value:87)
        base.camera.y.setKey(time:0,value:48)
        base.camera.zoom.setKey(time:0,value:1.1,easing:.linear)
        base.camera.zoom.setKey(time:0.5,value:1.22)

        func rect(_ name:String,_ depth:Double,_ order:Int,_ x:Double,_ y:Double,_ right:Double,_ bottom:Double,
                  alpha:Double = 1,color:String = "#0055FF",visible:Bool = true) -> Layer {
            let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:
                Shapes.rect(.init(minX:x,minY:y,maxX:right,maxY:bottom)))])
            var row = Layer(name:name,kind:.vector,order:order,visible:visible,art:art,bounds:art.bounds)
            row.planeDistance = depth
            row.anim.opacity.setKey(time:0,value:alpha)
            return row
        }
        let rawA = rect("Hidden raw A",12,0,47,19,117,80,color:"#000000",visible:false)
        let rawB = rect("Hidden raw B",13,1,48,28,121,78,color:"#000000",visible:false)
        var near = rect("Moving near leaf",8,2,34,27,84,75,alpha:0.6)
        near.anim.x.setKey(time:0,value:0,easing:.linear)
        near.anim.x.setKey(time:0.5,value:8)
        let far = rect("Far leaf",14,3,54,31,112,74,alpha:0.4)
        let center = rect("Nested receiver",12,4,35,20,120,88,alpha:0.9)
        let cover = rect("Final red receiver",9,8,10,12,150,93,alpha:0.75,color:"#FF0000")
        base.layers = [rawA,rawB,near,far,center,cover]
        let a = try GroupCompositeEdit.create(name:"Hidden nearer matte",members:[near.id,far.id],in:&base)
        let b = try GroupCompositeEdit.create(name:"Nested matte",members:[a,center.id],in:&base)
        try GroupCompositeEdit.apply(target:a,isolate:true,blend:.normal,opacity:0.5,at:0,in:&base)
        try GroupCompositeEdit.apply(target:b,isolate:true,blend:.normal,opacity:0.8,at:0,in:&base)
        try MaskStackEdit.apply(.set(target:a,entries:[.init(source:rawA.id,opacity:0.8)]),in:&base)
        try MaskStackEdit.apply(.set(target:b,entries:[.init(source:rawB.id,opacity:0.75)]),in:&base)
        try GroupCompositeEdit.routeMask(target:b,policy:MemberMask(seed:.hide,rules:[
            .init(child:a,role:.compositeAddHidden)
        ]),in:&base)
        base.layers[base.layerIndex(a)!].visible = false
        base.layers[base.layerIndex(b)!].visible = false

        for (label,pinhole) in [("parallel",false),("pinhole",true)] {
            var p = base
            if pinhole {
                var rig = Camera3D()
                rig.yaw.setKey(time:0,value:-4,easing:.linear)
                rig.yaw.setKey(time:0.5,value:12)
                lens.camera3D = rig
                p.camera.multiplane = lens
            }
            try MaskStackEdit.apply(.set(target:cover.id,entries:[
                .init(source:b,opacity:0.9,composited:true)
            ]),in:&p)
            try ProjectFile.validate(p)
            let copy = try ProjectFile.decode(JSONEncoder().encode(p))
            expect(copy == p,"projected nested graph preserves editability and track keys")
            let g = try CompositeMaskGraph.plan(copy)
            expect(g.usesProjectedMattes && g.order == [a,b],"projected graph samples source before its consumer")
            try StandaloneSVG.check(copy)
            let package = output.appendingPathComponent("projected-\(label).animuse-pack")
            try ProjectPack.save(copy,audioURL:nil,to:package)
            expect(g.layers[center.id]?.maskStencils.first?.source == a,"inside source carries nested alpha")
            for f in [0,6,12] {
                let drawing = try StandaloneSVG.encode(copy,time:p.frameClock.seconds(f))
                expect(!drawing.isEmpty,"real standalone frame was delivered: \(label) \(f)")
                try drawing.write(to:output.appendingPathComponent("projected-\(label)-\(f).svg"))
            }
            let sequence = output.appendingPathComponent("projected-\(label)-frames.zip")
            if FileManager.default.fileExists(atPath:sequence.path) { try FileManager.default.removeItem(at:sequence) }
            let recipe = FrameDeliveryRecipe(format:.svg,sequence:true,from:0,through:12)
            let delivered = try recipe.write(project:copy,playhead:0,to:sequence,prepare:{ _ in
                fatalError("SVG sequence unexpectedly requested native textures")
            },render:{ _,_,_,_ in
                fatalError("SVG sequence unexpectedly requested native raster")
            },progress:{ _ in })
            expect(delivered == 13 && FileManager.default.fileExists(atPath:sequence.path),"actual source-clock SVG sequence published")
            if !pinhole {
                try HTMExport.checkMatteOutput(for:copy)
                let exactCount = try HTMExport.exactFrameCount(for:copy)
                expect(exactCount == 24,"exact web keeps source clock")
                for (mode,exact) in [("exact",true),("sampled",false)] {
                    let content = HTMExport.encode(project:copy,audio:nil,options:.init(fps:24,loops:false,everySourceFrame:exact))
                    expect(!content.isEmpty,"real \(mode) parallel web scene delivered")
                    try Data(content.utf8).write(to:output.appendingPathComponent("projected-\(mode).html"))
                }
            } else {
                do {
                    try HTMExport.checkMatteOutput(for:copy)
                    fatalError("light web preflight used pinhole in nested matte")
                } catch ProjectedMatteOutput.Problem.webPinhole { expect(true,"light UI correctly names pinhole limitation") }
                do {
                    _ = try HTMExport.exactFrameCount(for:copy)
                    fatalError("exact/AI web admission used pinhole in nested matte")
                } catch ProjectedMatteOutput.Problem.webPinhole { expect(true,"exact web and handoff refuse pinhole") }
                for exact in [false,true] {
                    expect(HTMExport.encode(project:copy,audio:nil,options:.init(everySourceFrame:exact)).isEmpty,
                           "direct HTML encoder cannot produce a fallback frame")
                }

                var effects = LayerEffects(); effects.shadow = true
                var blocked = copy
                blocked.layers[blocked.layerIndex(center.id)!].effects = effects
                _ = try CompositeMaskGraph.plan(blocked)
                do {
                    try StandaloneSVG.check(blocked)
                    fatalError("projected SVG declared a scope with a visual effect")
                } catch ProjectedMatteOutput.Problem.vectorScope { expect(true,"preflight fails closed without limiting native graph") }
                do {
                    _ = try StandaloneSVG.encode(blocked,time:0)
                    fatalError("direct frame encoder used a visual effect")
                } catch ProjectedMatteOutput.Problem.vectorScope { expect(true,"direct projected SVG rejects unsupported vector treatment") }
                let missing = output.appendingPathComponent("blocked-projected-frames.zip")
                do {
                    _ = try recipe.write(project:blocked,playhead:0,to:missing,prepare:{ _ in
                        fatalError("unsupported sequence prepared textures")
                    },render:{ _,_,_,_ in
                        fatalError("unsupported sequence rendered")
                    },progress:{ _ in })
                    fatalError("unsupported SVG sequence wrote a frame")
                } catch ProjectedMatteOutput.Problem.vectorScope {
                    expect(!FileManager.default.fileExists(atPath:missing.path),"refused sequence publishes no partial file")
                }
            }
        }
    }
}
