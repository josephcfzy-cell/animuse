import Foundation

/// A static, script-free SVG at a single requested project time. Do not
/// crop frames out of HTMExport: its sample budget and JS skinning do not
/// describe the requested pose. Only visible layers and used PNGs are emitted.
struct StandaloneSVG {
    private let pose: Pose
    private let camera: AffineTransform
    private let viewport: String
    private var definitions: [String] = []
    private var compositeIDs: [UUID:String] = [:]
    private let mattePlan: CompositeMaskGraph.Plan
    private var sequence = 0
    private var stencilBytesRemaining = 64 * 1024 * 1024
    private var matteMargin = 0.0

    private var projectedCommandsRemaining = 240_000
    private var projectedFieldsRemaining = 8_192

    /// Explicit backend-only bridge, not a new exportable layer kind. A
    /// stereo reference render can supply an already projected RGBA window
    /// for one verified mesh frame; arbitrary bitmap SVG export is unchanged.
    struct ProjectedRaster {
        let box: Rect
        let png: Data
        static let empty = Self(box:.zero,png:Data())

        var svg: String {
            guard !png.isEmpty else { return "" }
            return "<image x=\"\(box.minX)\" y=\"\(box.minY)\" width=\"\(box.width)\" height=\"\(box.height)\" preserveAspectRatio=\"none\" xlink:href=\"data:image/png;base64,\(png.base64EncodedString())\"/>"
        }
    }
    private let projectedRasters: [UUID:ProjectedRaster]

    static func check(_ p: Project) throws {
        try preflight(p,format:.svg)
    }

    /// Reference bitmap workers can use SVG as a PRIVATE sharp-ray drawing
    /// command stream. A standalone SVG is not a finite-pupil deliverable.
    static func checkRaster(_ p:Project) throws {
        try preflight(p,format:.pupilRaster)
    }

    /// The private SVG/Cairo adapter implements the native nine taps only
    /// when authored canvas pixels exactly equal reference raster pixels.
    /// Apple samples bilinearly at fractional display/export scales.
    static func checkRasterSize(_ p:Project,width:Int,height:Int) throws {
        guard CompositeMaskGraph.usesSampledPupil(p) else { return }
        try requireExpansionGrid(p,plan:CompositeMaskGraph.plan(p),size:(width,height))
    }

    private static func requireExpansionGrid(_ p:Project,plan:CompositeMaskGraph.Plan,size:(Int,Int)?) throws {
        guard plan.pupilExpansion().depth > 0 else { return }
        guard let (w,h) = size, Double(w) == p.canvasWidth, Double(h) == p.canvasHeight
        else { throw ProjectedMatteOutput.Problem.expansionGrid }
    }

    private static func preflight(_ p:Project,format:ProjectedMatteOutput.Format) throws {
        if p.isPerspectiveCamera {
            try p.camera.multiplane?.camera3D?.validate()
            guard !p.layers.contains(where:{ $0.art?.hasPointColors == true })
            else { throw PointColors.Problem.perspective }
        }
        let mattePlan = try CompositeMaskGraph.plan(p)
        try ProjectedMatteOutput.check(p,plan:mattePlan,format:format)
        try CompositeMaskGraph.checkPortableParticleWork(mattePlan)
        // Projection eligibility is evaluated on each *visible sampled* drawing.
        // Inactive switch children and unused assets must not block delivery.
        // Prevent an unchecked imported particle count from triggering an
        // excessive allocation before any SVG bytes are produced.
        var total = 0
        for l in p.layers where l.kind == .particle {
            guard let s = l.particle, s.areaW > 0, s.areaH > 0 else {
                throw FrameDeliveryProblem.unsupported("该粒子设置")
            }
            let fixed = s.scatterPoints?.count ?? 0
            let burst = mattePlan.particleLayers.contains(l.id) && fixed > 0 ? fixed : s.count
            guard (0...65_535).contains(burst), fixed <= 65_535 else {
                throw FrameDeliveryProblem.unsupported("该粒子设置")
            }
            total += max(burst,fixed)
            guard total <= 100_000 else { throw FrameDeliveryProblem.unsupported("超过十万个粒子") }
        }
    }

    static func encode(_ p: Project, time: Double, projectedRasters: [UUID:ProjectedRaster] = [:]) throws -> Data {
        try documentData(p,time:time,projectedRasters:projectedRasters,rasterOverscan:false).svg
    }

    /// Some raster engines clip filter inputs to the *root* viewport even
    /// with explicit mask/filter regions. For those consumers only, return
    /// an overscanned root and the exact gutter to crop after rasterization.
    /// User-facing SVG stills and sequences retain their original canvas.
    static func documentData(_ p:Project, time:Double, projectedRasters:[UUID:ProjectedRaster],
                             rasterOverscan:Bool) throws -> (svg:Data,margin:Int,minimumSigma:Double?) {
        let data = try documentData(p,time:time,projectedRasters:projectedRasters,rasterOverscan:rasterOverscan,bitmapSize:nil)
        guard let margin = Int(exactly:data.margin) else { throw FrameDeliveryProblem.pixels }
        return (data.svg,margin,data.minimumSigma)
    }

    static func documentData(_ p:Project,time:Double,projectedRasters:[UUID:ProjectedRaster],
                             rasterOverscan:Bool,bitmapSize:(Int,Int)?) throws -> (svg:Data,margin:Double,minimumSigma:Double?) {
        try documentData(p,time:time,projectedRasters:projectedRasters,rasterOverscan:rasterOverscan,bitmapSize:bitmapSize,pupil:nil)
    }

    static func rasterDocument(_ p:Project,time:Double,projectedRasters:[UUID:ProjectedRaster],
                               bitmapSize:(Int,Int),pupil:Vec2?) throws -> (svg:Data,margin:Double,minimumSigma:Double?) {
        try documentData(p,time:time,projectedRasters:projectedRasters,rasterOverscan:true,bitmapSize:bitmapSize,pupil:pupil)
    }

    private static func documentData(_ p:Project,time:Double,projectedRasters:[UUID:ProjectedRaster],
                                     rasterOverscan:Bool,bitmapSize:(Int,Int)?,pupil:Vec2?) throws
        -> (svg:Data,margin:Double,minimumSigma:Double?) {
        try Task.checkCancellation()
        guard time.isFinite, time >= 0, time < p.duration else { throw FrameDeliveryProblem.range }
        // Validate source/recipient scope before Pose can allocate instances.
        let mattePlan = try CompositeMaskGraph.plan(p)
        if mattePlan.usesProjectedMattes && p.camera.exposure?.active == true {
            throw ProjectedMatteOutput.Problem.temporalRaster
        }
        try ProjectedMatteOutput.check(p,plan:mattePlan,format:pupil == nil ? .svg : .pupilRaster)
        try requireExpansionGrid(p,plan:mattePlan,size:bitmapSize)
        try CompositeMaskGraph.checkPortableParticleWork(mattePlan)
        let pose = try pupil.map { try Pose.projectedPupil(project:p,time:time,tap:$0) } ?? Pose(project:p,time:time)
        let z = max(0.01, pose.camera.zoom)
        let camera = AffineTransform.translation(Vec2(p.canvasWidth/2, p.canvasHeight/2))
            * AffineTransform.scale(z, z) * AffineTransform.translation(-pose.camera.center)
        let size = "\(HTMExport.n(p.canvasWidth)) \(HTMExport.n(p.canvasHeight))"
        var writer = Self(pose:pose,camera:camera,viewport:size,mattePlan:mattePlan,projectedRasters:projectedRasters)
        let data = try writer.document(rasterOverscan:rasterOverscan,bitmapSize:bitmapSize)
        return (data.svg,rasterOverscan ? writer.matteMargin : 0,data.minimumSigma)
    }

    private static func clean(_ s: String) -> String {
        String(s.unicodeScalars.filter {
            $0.value == 9 || $0.value == 10 || $0.value == 13 ||
            ($0.value >= 32 && $0.value != 0xfffe && $0.value != 0xffff)
        })
    }

    private func matrix(_ m: AffineTransform) throws -> String {
        guard m.array.allSatisfy(\.isFinite) else { throw FrameDeliveryProblem.unsupported("非有限变换") }
        let parts = m.array.map { v -> String in
            if let i = Int(exactly: v) { return String(i) }
            return String(v)
        }
        return "matrix(" + parts.joined(separator: " ") + ")"
    }

    /// librsvg samples only the allocated surface. A defocused background
    /// can extend beyond the frame yet fade to the sky at all four edges.
    /// Measure the kernel in output pixels, including the layer transform
    /// and the camera. Keep layered mattes on their own memory contract.
    private func blurMargin(_ layers:[Layer],bitmapSize:(Int,Int)?) -> Double {
        let p=pose.project
        guard pose.depthPlanes==nil,mattePlan.order.isEmpty,
              let size=bitmapSize,(1...16_384).contains(size.0),(1...16_384).contains(size.1),
              p.canvasWidth>0,p.canvasHeight>0 else { return 0 }
        let scale=min(Double(size.0)/p.canvasWidth,Double(size.1)/p.canvasHeight)
        guard scale.isFinite,scale>0 else { return 0 }
        var radius=0.0
        for layer in layers where layer.kind == .vector && layer.hasVisualEffects && pose.isVisible(layer) {
            let blur=pose.evaluatedEffects(layer).blur
            guard blur>0,let transform=pose.layerTransform[layer.id] else { continue }
            let m=camera*transform
            // The final SVG Gaussian uses a standard deviation of blur/2.
            let kernel=2*blur*max(hypot(m.a,m.c),hypot(m.b,m.d))
            if kernel.isFinite { radius=max(radius,kernel) }
        }
        guard radius>0 else { return 0 }
        // Preserve FrameRender's existing single-surface capacity, even
        // for an extreme zoom or a canvas touching the dimension limit.
        var pad=min(256,Int(ceil(min(256,radius*scale)))+1)
        while pad>0 {
            let width=size.0+2*pad,height=size.1+2*pad
            if max(width,height)<=16_384,width*height<=48*1024*1024 { return Double(pad)/scale }
            pad/=2
        }
        return 0
    }

    private mutating func document(rasterOverscan:Bool,bitmapSize:(Int,Int)?) throws -> (svg:Data,minimumSigma:Double?) {
        let p = pose.project
        let w = HTMExport.n(p.canvasWidth), h = HTMExport.n(p.canvasHeight)
        let frame = Int((pose.time * p.frameRate).rounded())
        let canvas = "width=\"\(w)\" height=\"\(h)\""
        var body = ""
        if !p.transparentBackground {
            body += "<rect \(canvas) \(HTMExport.paint(p.backgroundHex, "fill"))/>"
        }
        if let g = p.backgroundGradient {
            let bounds = Rect(minX: 0, minY: 0, maxX: p.canvasWidth, maxY: p.canvasHeight)
            definitions.append(HTMExport.gradientDef("background", g, bounds: bounds))
            body += "<rect \(canvas) transform=\"\(try matrix(camera))\" fill=\"url(#background)\"/>"
        }
        var order = p.renderOrder
        var spans = try GroupCompositeEdit.spans(p, order: order)
        if let depth = pose.depthPlanes, depth.sortsPerPose {
            // A dolly/orbit may cross a sheet. Keep isolated folders intact,
            // ordering their contents within their own stacking context.
            let layout = DepthPlanes.Stack(depth:depth, order:order, spans:spans)
            let indices = layout.flattened(in:depth).flatMap { $0 }
            guard indices.count == order.count else { throw GroupCompositeEdit.Problem.hierarchy }
            if !indices.elementsEqual(order.indices) {
                order = indices.map { order[$0] }
                spans = try GroupCompositeEdit.spans(p, order:order)
            }
        }
        let layout = pose.depthPlanes.map { DepthPlanes.Stack(depth:$0,order:order,spans:spans) }
        if rasterOverscan { matteMargin=blurMargin(order,bitmapSize:bitmapSize) }
        var matteScale = 1.0
        if mattePlan.usesGaussianMatte || mattePlan.pupilExpansion().depth > 0 {
            guard let layout, let depth = pose.depthPlanes else { throw CompositeMaskGraph.Problem.depth }
            let width,height: Int
            if let size = bitmapSize, rasterOverscan {
                (width,height) = size
                matteScale = min(Double(width)/p.canvasWidth,Double(height)/p.canvasHeight)
                guard matteScale.isFinite, matteScale > 0 else { throw FrameDeliveryProblem.pixels }
            } else {
                guard let w = Int(exactly:ceil(p.canvasWidth)), let h = Int(exactly:ceil(p.canvasHeight))
                else { throw FrameDeliveryProblem.pixels }
                (width,height) = (w,h)
            }
            // Clamp sigma and select allocation in actual raster pixels,
            // especially when SD fit enlarges a small authored scene. The
            // mask and filter attributes themselves still use scene units.
            let physical = try mattePlan.projectedMargin(depth:depth,layout:layout,
                eye:p.camera.multiplane?.stereo,pixelScale:max(0.01,pose.camera.zoom*matteScale),
                canvasPixelScale:matteScale)
            matteMargin = Double(physical)/matteScale
            try mattePlan.checkSurface(width:width,height:height,margin:physical)
        }
        for (i,id) in mattePlan.order.enumerated() { compositeIDs[id] = "matte" + String(i) }
        for id in mattePlan.order {
            let value = try compositeSource(id,plan:mattePlan,order:order,spans:spans)
            guard value.utf8.count <= stencilBytesRemaining else {
                throw FrameDeliveryProblem.unsupported("组合成蒙版超出矢量输出容量")
            }
            stencilBytesRemaining -= value.utf8.count
            definitions.append(value)
        }
        let starts = Dictionary(grouping:spans.indices, by:{ spans[$0].range.lowerBound })
        let ends = Dictionary(grouping:spans.indices, by:{ spans[$0].range.upperBound })
        let contexts = layout?.mixed ?? []
        var open = [Int:String](), close = Set<Int>()
        var minimumSigma:Double?
        if let layout, let depth = pose.depthPlanes {
            for (index, part) in layout.sheets.enumerated() {
                let band = depth.band(part,pixelScale:max(0.01,pose.camera.zoom*matteScale))
                guard band.sigma > 0, order[band.range].contains(where:pose.isVisible) else { continue }
                let sigma = band.sigma/matteScale
                if rasterOverscan && mattePlan.usesGaussianMatte {
                    minimumSigma = min(minimumSigma ?? sigma,sigma)
                }
                let id = "plane\(index)"
                let pad = Double(band.padding)/matteScale
                let bw = HTMExport.n(p.canvasWidth + 2*pad)
                let bh = HTMExport.n(p.canvasHeight + 2*pad)
                let effect: String
                if let iris = band.iris {
                    effect = HTMExport.irisPrimitives(id,iris.footprint(),sigma:sigma,sign:band.pupilSign)
                } else {
                    effect = "<feGaussianBlur stdDeviation=\"\(HTMExport.n(sigma))\"/>"
                }
                definitions.append("<filter id=\"\(id)\" filterUnits=\"userSpaceOnUse\" x=\"\(HTMExport.n(-pad))\" y=\"\(HTMExport.n(-pad))\" width=\"\(bw)\" height=\"\(bh)\" color-interpolation-filters=\"sRGB\">\(effect)</filter>")
                open[band.range.lowerBound] = "<g filter=\"url(#\(id))\">"
                close.insert(band.range.upperBound)
            }
        }
        // The blur wraps co-planar art (including same-plane groups), but
        // sits INSIDE cross-plane groups, before their mask and opacity.
        for i in order.indices {
            try Task.checkCancellation()
            for index in starts[i] ?? [] where contexts.contains(index) {
                body += try markup(spans[index].layer, id:"group\(index)")
            }
            body += open[i] ?? ""
            for index in starts[i] ?? [] where !contexts.contains(index) {
                body += try markup(spans[index].layer, id:"group\(index)")
            }
            if pose.isVisible(order[i]) { body += try markup(order[i], id:"layer\(i)") }
            for _ in ends[i+1] ?? [] { body += "</g>" }
            if close.contains(i+1) { body += "</g>" }
            if body.utf8.count > 96 * 1024 * 1024 { throw FrameDeliveryProblem.unsupported("单帧过大的图像") }
        }
        let rootCanvas:String, viewBox:String
        if rasterOverscan && matteMargin > 0 {
            let width = HTMExport.n(p.canvasWidth + 2 * matteMargin)
            let height = HTMExport.n(p.canvasHeight + 2 * matteMargin)
            rootCanvas = "width=\"\(width)\" height=\"\(height)\""
            let origin = HTMExport.n(-matteMargin)
            viewBox = "\(origin) \(origin) \(width) \(height)"
        } else {
            rootCanvas = canvas
            viewBox = "0 0 \(viewport)"
        }
        let content = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" \(rootCanvas) viewBox="\(viewBox)" data-frame="\(frame)" data-fps="\(p.frameClock.label)">
        <defs>\(definitions.joined())</defs>
        \(body)
        </svg>
        """
        return (Data(content.utf8),minimumSigma)
    }

    private mutating func vector(_ layer: Layer, id: String, white: Bool = false, excludingStrokes: Bool = false) throws -> String {
        guard let sample = VectorPointPose(layer: layer, pose: pose) else {
            throw FrameDeliveryProblem.unsupported("缺少路径的矢量层「\(layer.name)」")
        }
        var art = try sample.renderedArt(layer: layer, pose: pose, excludingStrokes:excludingStrokes)
        if white { art = HTMExport.stencilArt(art) }
        if let pin = pose.depthPlanes?[layer.id]?.pinhole {
            guard !art.hasPointColors else { throw PointColors.Problem.perspective }
            let projection = SVGProjection(pin:pin, stage:pose.layerTransform[layer.id] ?? .identity,
                                           camera:camera, name:layer.name)
            guard layer.jointPatch?.liveFill != true, !layer.hasVisualEffects else {
                throw FrameDeliveryProblem.unsupported("透视下的缝补或图层特效「\(layer.name)」")
            }
            var result = ""
            for (i, shape) in art.shapes.enumerated() {
                try Task.checkCancellation()
                var pigment = shape
                pigment.opacity = 1 // composite fill and stroke before applying shape alpha
                let prefix = id + "s" + String(i)
                result += "<g opacity=\"\(HTMExport.n(shape.opacity))\">"
                if let ramp = pigment.gradient {
                    result += try projection.paint(pigment,gradient:ramp,id:prefix,defs:&definitions,
                                                   remaining:&projectedCommandsRemaining,fields:&projectedFieldsRemaining)
                    pigment.gradient = nil
                    pigment.fillHex = "#00000000"
                }
                let paths = try projection.paths(pigment, remaining:&projectedCommandsRemaining)
                let paintID = shape.gradient == nil ? prefix : prefix+"Pen"
                result += HTMExport.staticArt(paths, fill:nil, defs:&definitions, counter:&sequence,
                                                animatedID:paintID)
                result += "</g>"
            }
            return result
        }
        if layer.jointPatch?.liveFill == true {
            guard let fill = JointFill(layer: layer, pose: pose), art.shapes.count == 1,
                  let window = art.shapes.first else {
                throw FrameDeliveryProblem.unsupported("无法采样缝补源「\(layer.name)」")
            }
            let d = HTMExport.pointPath(window.commands)
            definitions.append("<clipPath id=\"\(id)Window\"><path d=\"\(d)\"/></clipPath>")
            let pigment = white ? HTMExport.stencilArt(fill.painted) : fill.painted
            let paths = HTMExport.staticArt(pigment,fill:nil,defs:&definitions,counter:&sequence,animatedID:id)
            return "<g clip-path=\"url(#\(id)Window)\"><g transform=\"\(try matrix(fill.sourceToPatch))\">\(paths)</g></g>"
        }
        // Asking the shared SVG writer for named paths keeps C/Q control
        // points and closed subpaths, rather than flattening to polylines.
        return HTMExport.staticArt(art, fill: nil, defs: &definitions, counter: &sequence, animatedID: id)
    }

    /// Build canonical definitions in topological order. The group, its
    /// nested masks and paint all render normally over transparent pixels.
    /// Referencing a definition never copies the scene backdrop or an eye.
    private mutating func compositeSource(_ root:UUID,plan:CompositeMaskGraph.Plan,
                                          order:[Layer],spans:[GroupCompositeEdit.Span]) throws -> String {
        guard let prefix = compositeIDs[root], let scope = spans.first(where:{ $0.layer.id == root }),
              let members = plan.members[root] else { throw CompositeMaskGraph.Problem.source }
        let included = spans.indices.filter { members.contains(spans[$0].layer.id) }
        let begins = Dictionary(grouping:included,by:{ spans[$0].range.lowerBound })
        let finishes = Dictionary(grouping:included,by:{ spans[$0].range.upperBound })
        var body = "<g id=\"\(prefix)\">"
        for i in scope.range {
            try Task.checkCancellation()
            for j in begins[i] ?? [] {
                body += try markup(spans[j].layer,id:prefix+"Group"+String(j),matteRoot:root,resolved:plan.layers)
            }
            let row = order[i]
            if pose.compositeMatteOpacity(row,within:root,resolvedLayers:plan.layers) > 0.001 {
                body += try markup(row,id:prefix+"Layer"+String(i),matteRoot:root,resolved:plan.layers)
            }
            for _ in finishes[i+1] ?? [] { body += "</g>" }
            guard body.utf8.count <= stencilBytesRemaining else {
                throw FrameDeliveryProblem.unsupported("组合成蒙版超出矢量输出容量")
            }
        }
        return body+"</g>"
    }

    private mutating func markup(_ layer: Layer, id: String, matteRoot:UUID? = nil,
                                 resolved:[UUID:Layer] = [:]) throws -> String {
        let name = HTMExport.esc(Self.clean(layer.name))
        let opacity = HTMExport.n(matteRoot.map {
            pose.compositeMatteOpacity(layer,within:$0,resolvedLayers:resolved)
        } ?? pose.compositeOpacity(layer))
        var attrs = "id=\"\(id)\" opacity=\"\(opacity)\""
        if layer.isolatedGroup == true {
            let mode = HTMExport.cssBlend(layer.id == matteRoot ? .normal : (layer.blendMode ?? .normal))
            attrs += " style=\"isolation:isolate;mix-blend-mode:\(mode)\""
        } else if let mode = layer.blendMode, mode != .normal { attrs += " style=\"mix-blend-mode:\(HTMExport.cssBlend(mode))\"" }
        let entries = layer.maskStencils
        if !entries.isEmpty {
            guard entries.count <= MaskStencil.limit else { throw MaskStackEdit.Problem.settings }
            let project = pose.project
            var writer = MaskSVG(id:id + "Mask", width:project.canvasWidth, height:project.canvasHeight, logicalMargin:matteMargin)
            for (j, entry) in entries.enumerated() {
                let mid = entry.source
                let name = id + "Stencil" + String(j)
                if entry.composited == true {
                    guard let alpha = compositeIDs[mid] else { throw CompositeMaskGraph.Problem.source }
                    writer.append(entry,name:name,markup:"<use xlink:href=\"#\(alpha)\"/>",whitened:false,
                                  attributes:"",defs:&definitions)
                    continue
                }
                guard let source = pose.layerAt(mid) else { throw MaskStackEdit.Problem.source }
                var m = camera * (pose.layerTransform[mid] ?? .identity)
                if pose.depthPlanes?.frame != nil {
                    guard source.kind == .vector || projectedRasters[mid] != nil else {
                        throw FrameDeliveryProblem.unsupported("透视下的非矢量蒙版「\(source.name)」")
                    }
                    m = .identity // projected paths are already in output pixels
                }
                var art: String
                switch source.kind {
                case .vector: art = try vector(source, id:name, white:true, excludingStrokes:entry.excludeStrokes == true)
                case .image:
                    if let raster = projectedRasters[mid] {
                        guard raster.png.count <= stencilBytesRemaining else {
                            throw FrameDeliveryProblem.unsupported("过大的三维蒙版素材")
                        }
                        stencilBytesRemaining -= raster.png.count
                        art = raster.svg
                        break
                    }
                    guard let png = MaskSVG.image(source, in:project, xlink:true) else { throw MaskStackEdit.Problem.png }
                    guard png.utf8.count <= stencilBytesRemaining else {
                        throw FrameDeliveryProblem.unsupported("过大的蒙版素材")
                    }
                    stencilBytesRemaining -= png.utf8.count
                    art = png
                    if let bone = source.boundBoneIDs.first { m = m * pose.skinMatrix(forBone:bone) * (source.rigidBindOffset ?? .identity) }
                case .text:
                    guard !source.hasCurvers, var spec = source.text, spec.boxWidth <= 0, !spec.text.contains(where: \.isNewline),
                          source.boundBoneIDs.isEmpty else { throw MaskStackEdit.Problem.source }
                    var copy = source
                    spec.text = Self.clean(spec.text)
                    copy.text = spec
                    art = HTMExport.textMarkup(copy)
                default: throw MaskStackEdit.Problem.source
                }
                if source.hasVisualEffects {
                    definitions.append(HTMExport.filterDef(name + "FX", pose.evaluatedEffects(source),bounds:source.bounds))
                    art = "<g filter=\"url(#\(name)FX)\">\(art)</g>"
                }
                let transform = " transform=\"\(try matrix(m))\" opacity=\"\(HTMExport.n(pose.stencilOpacity[mid] ?? 1))\""
                writer.append(entry,name:name,markup:art,whitened:source.kind == .vector && !source.hasVisualEffects,
                              attributes:transform,defs:&definitions)
            }
            definitions.append(writer.definition)
            attrs += " mask=\"url(#\(id)Mask)\""
        }
        if layer.isolatedGroup == true { return "<g \(attrs)><title>\(name)</title>" }
        var transform = camera * (pose.layerTransform[layer.id] ?? .identity)
        if pose.depthPlanes?.frame != nil {
            guard layer.kind == .vector || projectedRasters[layer.id] != nil else {
                throw FrameDeliveryProblem.unsupported("透视下的非矢量图层「\(layer.name)」")
            }
            transform = .identity
        }
        if layer.kind != .vector, !layer.samplesTextureMesh, let bone = layer.boundBoneIDs.first {
            guard layer.boundBoneIDs.count == 1 else { throw FrameDeliveryProblem.unsupported("多骨骼变形的非矢量层「\(layer.name)」") }
            transform = transform * pose.skinMatrix(forBone: bone) * (layer.rigidBindOffset ?? .identity)
        }
        var fx = ""
        if layer.hasVisualEffects {
            definitions.append(HTMExport.filterDef("\(id)FX", pose.evaluatedEffects(layer),bounds:layer.bounds))
            fx = " filter=\"url(#\(id)FX)\""
        }
        let inner: String
        switch layer.kind {
        case .vector: inner = try vector(layer, id: id)
        case .image:
            if let raster = projectedRasters[layer.id] {
                inner = raster.svg
                break
            }
            guard let asset = pose.project.assets.first(where: { $0.id == layer.assetID }),
                  asset.pngBase64.utf8.count <= 64 * 1024 * 1024,
                  let png = Data(base64Encoded: asset.pngBase64),
                  png.starts(with: [137,80,78,71,13,10,26,10]), png.count >= 33,
                  !layer.bounds.isEmpty else { throw FrameDeliveryProblem.unsupported("缺少或无效的 PNG「\(layer.name)」") }
            if layer.samplesTextureMesh {
                let grid = try CurverImageGrid(layer:layer, pose:pose)
                inner = grid.svg(prefix:id, image:png.base64EncodedString(), xlink:true, defs:&definitions)
                break
            }
            let x = HTMExport.n(layer.bounds.minX), y = HTMExport.n(layer.bounds.minY)
            let w = HTMExport.n(layer.bounds.width), h = HTMExport.n(layer.bounds.height)
            inner = "<image x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"\(h)\" preserveAspectRatio=\"none\" xlink:href=\"data:image/png;base64,\(png.base64EncodedString())\"/>"
        case .text:
            guard var spec = layer.text, spec.boxWidth <= 0, !spec.text.contains(where: \.isNewline) else {
                throw FrameDeliveryProblem.unsupported("自动换行或多行文字「\(layer.name)」")
            }
            var clean = layer
            spec.text = Self.clean(spec.text)
            clean.text = spec
            if layer.pathFollow?.bend == true {
                let grid = try CurverImageGrid(layer: layer, pose: pose)
                inner = grid.svg(prefix: id, image: "", xlink: true, defs: &definitions, textLayer: clean)
            } else { inner = HTMExport.textMarkup(clean) }
        case .particle:
            guard let particle = layer.particle else { throw FrameDeliveryProblem.unsupported("缺少设置的粒子层") }
            if particle.curve != nil || mattePlan.particleLayers.contains(layer.id) {
                guard let art = layer.art else { throw FrameDeliveryProblem.unsupported("缺少粒子图稿") }
                let sprite = mattePlan.particleLayers.contains(layer.id)
                    ? HTMExport.staticParticleStamp(art)
                    : HTMExport.staticArt(art,fill:nil,defs:&definitions,counter:&sequence)
                definitions.append("<g id=\"\(id)Sprite\">\(sprite)</g>")
            } else {
                let art = PropFactory.particleSprite(kind: particle.kind, colorHex: nil)
                let size: Double = ["rain":70.0, "snow":60, "bubbles":90, "leaves":72, "petals":56][particle.kind] ?? 64
                let k = size / max(1, max(art.bounds.width, art.bounds.height))
                let sprite = HTMExport.staticArt(art, fill: nil, defs: &definitions, counter: &sequence, animatedID: id)
                definitions.append("<g id=\"\(id)Sprite\" transform=\"scale(\(k))\">\(sprite)</g>")
            }
            var copies = ""
            for instance in pose.particleTransforms[layer.id] ?? [] {
                copies += "<use xlink:href=\"#\(id)Sprite\" transform=\"\(try matrix(instance.transform))\" opacity=\"\(HTMExport.n(instance.opacity))\"/>"
            }
            inner = copies
        case .group, .switchLayer: return ""
        }
        return "<g \(attrs)><title>\(name)</title><g transform=\"\(try matrix(transform))\"\(fx)>\(inner)</g></g>\n"
    }
}

/// Project the sampled drawing itself, not a CSS transform on a group.
/// Positive control weights bound the rational Bézier on each accepted
/// interval. Ordinary SVG has no general rational path command.
private struct SVGProjection {
    let pin: PlaneHomography
    let stage, camera: AffineTransform
    let name: String

    private struct Control {
        let p: Vec2
        let w: Double
    }

    private func control(_ p: Vec2) throws -> Control {
        let world = stage.apply(p)
        guard let projected = pin.screen(world) else {
            throw FrameDeliveryProblem.unsupported("控制点触及近裁面或位于镜头后方的透视图层「\(name)」")
        }
        let pixel = camera.apply(projected)
        let w = pin.w.x * world.x + pin.w.y * world.y + pin.w.z
        guard abs(pixel.x) < 1e7, abs(pixel.y) < 1e7, w.isFinite else {
            throw FrameDeliveryProblem.unsupported("透视投影超出安全范围「\(name)」")
        }
        return Control(p:pixel, w:w)
    }

    func paths(_ source:VectorShape, remaining:inout Int) throws -> VectorArt {
        // The ramp, if present, was emitted separately before this pen.
        guard source.gradient == nil else { throw badPaint }
        guard source.commands.count <= remaining else { throw excessive }
        var result = [VectorShape]()
        if HexColor.parse(source.fillHex).a > 0 {
            let path = try project(source.commands, remaining:&remaining)
            result.append(VectorShape(fillHex:source.fillHex, commands:path, opacity:source.opacity))
        }
        if let pen = source.strokeHex, source.strokeWidth > 0, HexColor.parse(pen).a > 0 {
            // Expand in local units BEFORE either affine or projective
            // deformation. Use a single non-zero winding fill, so overlapping
            // round caps do not double the alpha of a translucent stroke.
            var stroke = [PathCommand]()
            let width = source.strokeWidth
            guard width.isFinite, width <= 4096 else { throw excessive }
            func add(_ a:Vec2, _ b:Vec2) throws {
                guard a.distance(to:b) > 1e-10 else { return }
                let outline = Shapes.capsule(from:a, to:b, width:width)
                stroke += try project(outline, remaining:&remaining)
            }
            func strokeCurve(_ a:Vec2, _ b:Vec2, _ c:Vec2, _ d:Vec2, _ depth:Int) throws {
                // Test both the source hull and the projected hull. The latter
                // avoids undersampling strokes viewed close to the lens.
                let u = try control(a).p, v = try control(d).p
                let q = try control(b).p, r = try control(c).p
                if max(q.distanceToSegment(u,v), r.distanceToSegment(u,v)) <= 0.08 &&
                    max(b.distanceToSegment(a,d), c.distanceToSegment(a,d)) <= 0.12 {
                    try add(a,d); return
                }
                guard depth < 14 else { throw excessive }
                let ab = (a+b)/2, bc = (b+c)/2, cd = (c+d)/2
                let l = (ab+bc)/2, r2 = (bc+cd)/2, mid = (l+r2)/2
                try strokeCurve(a,ab,l,mid,depth+1)
                try strokeCurve(mid,r2,cd,d,depth+1)
            }
            var cursor = Vec2.zero, start = Vec2.zero
            for cmd in source.commands {
                switch cmd {
                case .move(let p): start = p; cursor = p
                case .line(let p): try add(cursor,p); cursor = p
                case .quad(let q,let p):
                    try strokeCurve(cursor,cursor.lerp(q,2.0/3),p.lerp(q,2.0/3),p,0); cursor = p
                case .cubic(let b,let c,let p): try strokeCurve(cursor,b,c,p,0); cursor = p
                case .close: try add(cursor,start); cursor = start
                }
            }
            result.append(VectorShape(fillHex:pen, commands:stroke, opacity:source.opacity))
        }
        return VectorArt(shapes:result)
    }

    private var excessive: FrameDeliveryProblem {
        .unsupported("超过精度或单帧复杂度上限的透视路径「\(name)」")
    }

    private func project(_ input:[PathCommand], remaining:inout Int) throws -> [PathCommand] {
        var output = [PathCommand]()
        func emit(_ command:PathCommand) throws {
            guard remaining > 0 else { throw excessive }
            if remaining % 256 == 0 { try Task.checkCancellation() }
            remaining -= 1
            output.append(command)
        }
        // The tangent-matched cubic B has error (N - W*B)/W. Express
        // the numerator in degree-six Bernstein form, bounding its norm
        // by the largest coefficient. Recurse rather than guessing from
        // midpoints, which miss symmetric S-curves.
        func curve(_ a:Vec2, _ b:Vec2, _ c:Vec2, _ d:Vec2, _ level:Int) throws {
            let controls = try [a,b,c,d].map(control)
            let u = controls[0], v = controls[1], r = controls[2], s = controls[3]
            let left = u.p + (v.p-u.p)*(v.w/u.w), right = s.p + (r.p-s.p)*(r.w/s.w)
            let cubic = [u.p,left,right,s.p]
            let factors = [1.0,3,3,1], denominator = [1.0,6,15,20,15,6,1]
            let lower = min(u.w,v.w,r.w,s.w)
            var ok = true
            for k in 1...5 {
                var error = Vec2.zero
                for i in max(0,k-3)...min(k,3) {
                    let j = k-i
                    let weight = controls[i].w * factors[i] * factors[j]
                    error += (controls[i].p - cubic[j]) * weight
                }
                guard error.length <= 0.05 * lower * denominator[k] else { ok = false; break }
            }
            if ok {
                try emit(.cubic(c1:left,c2:right,to:s.p))
                return
            }
            guard level < 14 else { throw excessive }
            let ab = (a+b)/2, bc = (b+c)/2, cd = (c+d)/2
            let l = (ab+bc)/2, r2 = (bc+cd)/2, mid = (l+r2)/2
            try curve(a,ab,l,mid,level+1)
            try curve(mid,r2,cd,d,level+1)
        }
        var cursor = Vec2.zero, start = Vec2.zero
        for command in input {
            switch command {
            case .move(let p): try emit(.move(control(p).p)); start = p; cursor = p
            case .line(let p): try emit(.line(control(p).p)); cursor = p
            case .quad(let q,let p):
                try curve(cursor,cursor.lerp(q,2.0/3),p.lerp(q,2.0/3),p,0); cursor = p
            case .cubic(let b,let c,let p): try curve(cursor,b,c,p,0); cursor = p
            case .close: try emit(.close); cursor = start
            }
        }
        return output
    }
}

// SVG has affine gradientTransform, but no projective gradientTransform.
// Keep ONE editable projected Bézier silhouette and ONE stop list per paint.
// Clip a disjoint cover of local gradient fields to the silhouette. Each
// field is the inverse projection's tangent at its cell centre. Subdivision
// controls colour error on smooth spans, and displacement (in output
// pixels, not colour-space units) at discontinuities.
private extension SVGProjection {
    private var badPaint: FrameDeliveryProblem {
        .unsupported("无法在矢量精度或渐变预算内表示的透视填色「\(name)」")
    }

    /// SVG objectBoundingBox uses the path itself, not the control hull or
    /// storage bounds (which also include stroke width and an AA margin).
    private func paintBox(_ commands:[PathCommand]) throws -> Rect {
        var cursor = Vec2.zero, start = Vec2.zero, bounds: Rect?
        func add(_ p: Vec2) {
            let r = Rect(center:p,size:.zero)
            bounds = bounds?.union(r) ?? r
        }
        func curve(_ a:Vec2,_ b:Vec2,_ c:Vec2,_ d:Vec2) {
            add(a); add(d)
            let e = b-a, f = c-b, g = d-c
            func extrema(_ u:Double,_ v:Double,_ w:Double) {
                let A = u-2*v+w, B = 2*(v-u), C = u
                func include(_ t:Double) {
                    guard t > 0 && t < 1 else { return }
                    let ab = a.lerp(b,t), bc = b.lerp(c,t), cd = c.lerp(d,t)
                    add(ab.lerp(bc,t).lerp(bc.lerp(cd,t),t))
                }
                if A == 0 { if B != 0 { include(-C/B) }; return }
                let discriminant = B*B-4*A*C
                guard discriminant >= 0 else { return }
                let q = -0.5 * (B + (B < 0 ? -sqrt(discriminant) : sqrt(discriminant)))
                include(q/A); if q != 0 { include(C/q) }
            }
            extrema(e.x,f.x,g.x); extrema(e.y,f.y,g.y)
        }
        for cmd in commands {
            switch cmd {
            case .move(let p): cursor = p; start = p
            case .line(let p): add(cursor); add(p); cursor = p
            case .quad(let q,let p):
                curve(cursor,cursor.lerp(q,2.0/3),p.lerp(q,2.0/3),p)
                cursor = p
            case .cubic(let b,let c,let p): curve(cursor,b,c,p); cursor = p
            case .close: cursor = start
            }
        }
        guard let rect = bounds, rect.width > 1e-7, rect.height > 1e-7,
              rect.width.isFinite, rect.height.isFinite else { throw badPaint }
        return rect
    }

    func paint(_ shape:VectorShape, gradient g:Gradient, id:String,
               defs:inout [String], remaining:inout Int, fields:inout Int) throws -> String {
        guard shape.commands.count <= remaining, fields > 0 else { throw excessive }
        let path = try project(shape.commands,remaining:&remaining)
        let source = try paintBox(shape.commands)
        let cover = try paintBox(path).insetBy(-1,-1)
        let local = stage * AffineTransform.translation(Vec2(source.minX,source.minY))
            * AffineTransform.scale(source.width,source.height)

        // H maps normalized paint-box coordinates into homogeneous output
        // pixels, including parent transforms, camera zoom and lens shift.
        typealias V = SIMD3<Double>
        func dot(_ a:V,_ b:V) -> Double { a.x*b.x + a.y*b.y + a.z*b.z }
        func cross(_ a:V,_ b:V) -> V {
            V(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x)
        }
        func column(_ p:V) -> V {
            let x = dot(pin.x,p), y = dot(pin.y,p), w = dot(pin.w,p)
            return V(camera.a*x+camera.c*y+camera.tx*w,
                     camera.b*x+camera.d*y+camera.ty*w,w)
        }
        let a = column(V(local.a,local.b,0)), b = column(V(local.c,local.d,0))
        let c = column(V(local.tx,local.ty,1))
        let det = dot(a,cross(b,c))
        guard det.isFinite, abs(det) > 1e-14 else { throw badPaint }
        let X = cross(b,c)/det, Y = cross(c,a)/det, W = cross(a,b)/det
        let radial = g.isRadial
        let origin, end:Vec2
        let stops:[GradientStop]
        if let values = g.stops {
            guard (2...32).contains(values.count) else { throw badPaint }
            stops = values
            origin = g.start ?? (radial ? Vec2(0.5,0.5) : .zero)
            end = radial ? (g.end ?? origin) : (g.end ?? .unitX)
        } else {
            guard !radial, g.angleDeg.isFinite else { throw badPaint }
            stops = [GradientStop(offset:0,hex:g.fromHex),GradientStop(offset:1,hex:g.toHex)]
            let r = VectorArt.computeBounds([shape]), length = hypot(r.width,r.height)/2
            let angle = g.angleDeg * Angle.deg2rad
            let delta = Vec2(cos(angle)*length/r.width,sin(angle)*length/r.height)
            origin = Vec2(0.5,0.5)-delta; end = Vec2(0.5,0.5)+delta
        }
        let axis = end-origin, radius = g.radius ?? 0.5
        let tolerance = radial ? radius-axis.length : axis.length
        guard tolerance > 1e-7, tolerance.isFinite, !radial || radius >= 0.001,
              [origin.x,origin.y,end.x,end.y,radius].allSatisfy({ $0.isFinite && abs($0)<1e6 })
        else { throw badPaint }
        let kind = radial ? "radialGradient" : "linearGradient"
        let paintID = id+"Paint", clip = id+"Silhouette"
        var colors = "", slope = 0.0
        var cuts: [Double] = []
        for (n,stop) in stops.enumerated() {
            guard (0...1).contains(stop.offset), [7,9].contains(stop.hex.utf8.count),
                  stop.hex.first == "#", stop.hex.dropFirst().allSatisfy({$0.isASCII && $0.isHexDigit})
            else { throw badPaint }
            if n > 0 {
                let prior = stops[n-1], span = stop.offset-prior.offset
                guard span >= 0 else { throw badPaint }
                let p = HexColor.parse(prior.hex), q = HexColor.parse(stop.hex)
                let difference = max(abs(p.r-q.r),abs(p.g-q.g),abs(p.b-q.b),abs(p.a-q.a))
                // Keep every stop (including runs of 3+ at one offset) in
                // source order. Never replace a step by an epsilon ramp.
                if difference != 0 {
                    if span == 0 {
                        if cuts.last != stop.offset { cuts.append(stop.offset) }
                    } else { slope = max(slope,difference/span) }
                }
            }
            colors += "<stop offset=\"\(stop.offset)\" \(HTMExport.paint(stop.hex,"stop-color"))/>"
        }
        // Wide steps expose fixed-point sampling loss in some SVG viewers:
        // one unit across thousands of screen pixels. Express the same field
        // in 64 units and divide both axes of its transform by 64. Multiplying
        // by a power of two changes neither the projected paint nor the stops.
        // Keep the old coordinates for small, continuous or unbounded paints.
        let large = max(cover.width,cover.height) >= 160
        let normalized = [origin.x,origin.y,end.x,end.y,radius].allSatisfy { abs($0) <= 4 }
        let units: Double = !cuts.isEmpty && large && normalized ? 64 : 1
        let o = origin*units, e = end*units
        let coords = radial
            ? "cx=\"\(o.x)\" cy=\"\(o.y)\" fx=\"\(e.x)\" fy=\"\(e.y)\" r=\"\(radius*units)\""
            : "x1=\"\(o.x)\" y1=\"\(o.y)\" x2=\"\(e.x)\" y2=\"\(e.y)\""
        defs.append("<\(kind) id=\"\(paintID)\" gradientUnits=\"userSpaceOnUse\" \(coords)>\(colors)</\(kind)>")
        defs.append("<clipPath id=\"\(clip)\" clipPathUnits=\"userSpaceOnUse\"><path id=\"\(id)q0\" d=\"\(HTMExport.pointPath(path))\"/></clipPath>")
        var result = "<g clip-path=\"url(#\(clip))\">"
        var serial = 0
        func visit(_ x:Int,_ y:Int,_ width:Int,_ height:Int,_ level:Int) throws {
            guard level <= 38, fields > 0 else { throw badPaint }
            if fields % 32 == 0 { try Task.checkCancellation() }
            let hx = Double(width)/2, hy = Double(height)/2
            let point = Vec2(Double(x)+hx,Double(y)+hy)
            let p = V(point.x,point.y,1)
            let w = dot(W,p)
            let range = abs(W.x)*hx + abs(W.y)*hy
            // The homogeneous divide must be valid on this entire rectangle.
            // A small denominator amplifies both approximation and round-off.
            guard w.isFinite, w > range else { throw badPaint }
            let uv = Vec2(dot(X,p),dot(Y,p))/w
            let u = Vec2(a.x-point.x*a.z,a.y-point.y*a.z)*w
            let v = Vec2(b.x-point.x*b.z,b.y-point.y*b.z)*w
            let translation = point-u*uv.x-v*uv.y
            let map = AffineTransform(a:u.x,b:u.y,c:v.x,d:v.y,tx:translation.x,ty:translation.y)
            guard abs(u.x*v.y-u.y*v.x) > 1e-12,
                  map.array.allSatisfy({ $0.isFinite && abs($0) < 1e9 }) else { throw badPaint }
            let inverse = map.inverted
            // Exact source displacement is J*d / (1 + dW/W). Bound
            // |J*d| at the corners. A focal radial gradient is Lipschitz
            // with constant 1 / (radius - distance(focus, centre)).
            let dx = inverse.applyVector(.unitX)*hx, dy = inverse.applyVector(.unitY)*hy
            let change = radial ? max((dx+dy).length,(dx-dy).length)/tolerance
                : (abs(axis.dot(dx))+abs(axis.dot(dy)))/axis.dot(axis)
            let error = (range/(w-range))*change*slope
            guard error.isFinite else { throw badPaint }
            // Write L(d) = uv + J*d for the affine field about this
            // centre. For the exact inverse homography F we have
            // L(d) = F(d / (1 - dot(W.xy,d)/w)). Thus a sample on the
            // wrong side of any cut is within 'drift' of that cut in
            // output pixels, even for an off-centre radial focus.
            let drift = hypot(hx,hy) * (range / (w-range))
            var refineCut = false
            if !cuts.isEmpty && drift > 0.025 {
                // Cull only when the FULL envelope of both F and L lies
                // strictly to one side. A focal ramp's t-level is a
                // circle at focus.lerp(centre,t) with radius r*t; no
                // inverse quadratic, sampling grid or near-focus pole.
                let inflate = w / (w-range)
                if radial {
                    let reach = max((dx+dy).length,(dx-dy).length) * inflate
                    refineCut = cuts.contains { t in
                        abs(uv.distance(to:end.lerp(origin,t)) - radius*t) <= reach
                    }
                } else {
                    let at = (uv-origin).dot(axis) / axis.dot(axis)
                    let reach = change * inflate
                    refineCut = cuts.contains { abs(at-$0) <= reach }
                }
            }
            if error > 0.0025 || refineCut {
                guard width > 1 || height > 1 else { throw badPaint }
                let uWeight = radial ? dx.length : abs(axis.dot(dx))
                let vWeight = radial ? dy.length : abs(axis.dot(dy))
                let wx = abs(W.x)*hx, wy = abs(W.y)*hy
                // Minimize the screen bound near steps, including boxes
                // that are very long along the gradient's tangent.
                let penalty = refineCut
                    ? hypot(hx,hy/2)*(wx+wy/2) - hypot(hx/2,hy)*(wx/2+wy)
                    : wx*uWeight - wy*vWeight
                if width > 1 && (height == 1 || penalty > 0 || (penalty == 0 && width >= height)) {
                    let mid = width/2
                    try visit(x,y,mid,height,level+1)
                    try visit(x+mid,y,width-mid,height,level+1)
                } else {
                    let mid = height/2
                    try visit(x,y,width,mid,level+1)
                    try visit(x,y+mid,width,height-mid,level+1)
                }
                return
            }
            let code = id+"Field"+String(serial)
            serial += 1; fields -= 1
            let components = [u.x/units,u.y/units,v.x/units,v.y/units,translation.x,translation.y]
            let matrix = components.map { String($0) }.joined(separator:" ")
            defs.append("<\(kind) id=\"\(code)\" xlink:href=\"#\(paintID)\" gradientUnits=\"userSpaceOnUse\" gradientTransform=\"matrix(\(matrix))\"/>")
            // Integral edges + crispEdges: tiles form a partition, not a
            // stack of partially transparent, overlapping colour patches.
            result += "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(width)\" height=\"\(height)\" shape-rendering=\"crispEdges\" fill=\"url(#\(code))\"/>"
        }
        guard [cover.minX,cover.minY,cover.maxX,cover.maxY].allSatisfy({$0.isFinite && abs($0)<1e7}) else { throw badPaint }
        let x = Int(floor(cover.minX)), y = Int(floor(cover.minY))
        try visit(x,y,Int(ceil(cover.maxX))-x,Int(ceil(cover.maxY))-y,0)
        return result + "</g>"
    }
}
