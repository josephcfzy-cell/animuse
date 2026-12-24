import Foundation

extension FilmAgentTests {
    /// Exercise the same drawing, ink, stage, persistence and SVG paths as
    /// production. Fixture art is hand-authored and never shipped in the app.
    static func keyArtChecks() throws {
        let brief="剧情成片：6秒，【雨站】检票员在檐下等车。检票员挥手。检票员放下手。"
        let role=DirectorBoard.Role(name:"检票员",design:"冷蓝雨衣，暖铜袖扣和立体侧脸")
        var board=DirectorBoard(title:"檐下检票员",setting:"雨站",cast:[role],shots:[
            .init(beat:"检票员在檐下等车",lens:"全景",moves:["静候"],end:[53],weight:1),
            .init(beat:"检票员挥手",lens:"全景",moves:["挥手"],end:[53],weight:1),
            .init(beat:"检票员放下手",lens:"全景",moves:["静候"],end:[53],weight:1)
        ],lockedShotFrames:[48,48,48])
        var look=DirectorBoard.OriginalLook(key:.upperLeft,shadow:"#182442",mid:"#767A99",
            light:"#FFF4CE",accent:"#E2804F",air:"#91ABBF",motif:"雨丝与铜扣")
        let scenery=try JSONDecoder().decode(DirectorScenery.self,from:Data(OriginalArtAcceptanceFixture.scenery.utf8))
        let layers=try scenery.layers()
        var drawing=try JSONDecoder().decode(DirectorDrawing.self,from:Data(OriginalArtAcceptanceFixture.character.utf8))
        let unmarked=try drawing.parts()
        check(!DirectorDrawing.detailNotes(unmarked,style:role.design,closeUp:true).isEmpty,"close-up asks for editable eyes")
        check(DirectorDrawing.detailNotes(unmarked,style:"戴面具",closeUp:true).isEmpty,"masked portrait is intentional")
        check(DirectorDrawing.detailNotes(unmarked,style:role.design).isEmpty,"wide shot is not retried for missing eye marks")
        // Give the same test drawing a registered socket, a clear brow gap
        // and a moving iris. This exercises the actual portrait finishes.
        guard let h=drawing.pieces.firstIndex(where:{ $0.part=="头" }) else { throw DirectionFailure("missing face") }
        let head=drawing.pieces[h]
        var paths=head.paths
        paths.replaceSubrange(4...6,with:[
            "F9DFBD M 31 -400 Q 43 -410 56 -400 L 53 -391 L 35 -391 Z",
            "1A273B M 44 -402 Q 48 -403 50 -400 Q 51 -394 47 -393 Q 43 -393 43 -397 Z",
            "492E38 M 29 -417 Q 43 -423 57 -416 L 53 -415 L 32 -416 Z"
        ])
        drawing.pieces[h] = .init(part:head.part,x:head.x,y:head.y,paths:paths,eyeGroups:[[4,2,1,1]])
        let source=try drawing.parts()
        check(DirectorDrawing.detailNotes(source,style:role.design,closeUp:true).isEmpty,"registered eye needs no retry")
        var crowded=drawing
        paths[6]="492E38 M 29 -415 Q 43 -421 57 -414 L 53 -413 L 32 -414 Z"
        crowded.pieces[h] = .init(part:head.part,x:head.x,y:head.y,paths:paths,eyeGroups:[[4,2,1,1]])
        let notes=DirectorDrawing.detailNotes(try crowded.parts(),style:role.design,closeUp:true)
        check(notes.contains { $0.contains("眉眼过近") },"close-up feedback accounts for control points")
        check(source.allSatisfy { $0.art.shapes.allSatisfy { $0.strokeHex==nil && $0.strokeWidth==0 } },
              "fill-only wire paths are eligible for the local finishing passes")
        try DirectorDrawing.requireOriginalArtQuality(source)
        // The coat has two large faces joined by a thin midtone. Neither
        // a hole, a bright stripe nor one flat colour should qualify.
        guard let coat=source.firstIndex(where:{ $0.joint=="躯干" }) else { throw DirectionFailure("missing coat") }
        for defect in ["gap","stripe","flat"] {
            var candidate=source,shapes=source[coat].art.shapes
            shapes[0].gradient=nil
            switch defect {
            case "gap": shapes.removeFirst()
            case "stripe": shapes[0].fillHex="#FF20AA"
            default:
                for i in shapes.indices { shapes[i].fillHex="#324A66" }
            }
            candidate[coat]=source[coat].withArt(VectorArt(shapes:shapes))
            check((try? DirectorDrawing.requireOriginalArtQuality(candidate))==nil,"reject \(defect) on coat")
        }
        check(!DirectorDrawing.omitsLinework("A clear silhouette with a readable profile"),"silhouette design keeps ink")
        check(DirectorDrawing.omitsLinework("纯剪影动画") && DirectorDrawing.omitsLinework("no outlines"),"intentional flat drawing")
        check(board.figureBrief(0).isEmpty && board.figureBrief(-1).isEmpty,"ordinary drawing unchanged")
        var pens=Set<[InkProfile]>()
        var glints=Set<Double>()
        for style in DirectorBoard.OriginalLook.Style.allCases {
            look.style=style
            board.originalLook=look
            let figure=board.figureBrief(0)
            check(figure.contains(style.figure) && figure.contains("检票员挥手"),"actor gets the approved action")
            var close=board
            close.shots.append(.init(beat:"看见故人",lens:"主角",moves:["表情"],end:[53],weight:1))
            let context=close.figureBrief(0)
            check(context.contains("看见故人") && !context.contains("检票员放下手"),"late close shot takes priority")
            close.shots[3].actorView = .init(actor:0,angle:.back)
            check(!close.needsPortraitDetail(0),"rear close-up does not force a face")
            check(DirectorScenery.input(name:"雨站",brief:brief,board:board).contains(style.setting),"layout reaches set painter")
            let places=Array(repeating:board.setting,count:board.shots.count)
            let marks=try DirectorScenery.productionMarks(board:board,places:places,brief:brief)[board.setting] ?? []
            check(marks.contains(34) && marks.contains(53),"protect both start and end of blocking")
            let graded=DirectorScenery.lightSet(layers,look:look,marks:marks)
            _=try scenery.measureProduction(graded,marks:marks)
            check(layers.map(\.art) != graded.map(\.art),"visible depth treatment")
            for (a,b) in zip(layers,graded) {
                check(a.id==b.id && a.maskStencils==b.maskStencils && a.art?.pointTopology==b.art?.pointTopology,"registered set contours")
                if a.tags.contains("film-set-cutout") { check(a.art==b.art,"untouched foreground holes") }
            }
            let base=try DirectorDrawing.finishMaterials(source,look:look)
            let volume=try DirectorDrawing.finishFaceVolume(base.parts,look:look)
            let face=try DirectorDrawing.finishPortrait(volume.parts,look:look)
            let detail=try DirectorDrawing.finishHighlights(face.parts,look:look,angle:nil,previous:nil,freshLids:face.eyes)
            check(face.eyes==1,"\(style.rawValue) has a tapered lid")
            check(detail.glints==1,"\(style.rawValue) has an iris highlight")
            if let face=detail.parts.first(where:{ $0.joint=="头" }),let eye=face.eyeGroups?.first,
               let radius=face.art.shapes[eye.first+1].gradient?.radius { glints.insert(radius) }
            let line=try DirectorDrawing.finishLinework(detail.parts,look:look)
            try DirectorDrawing.requireOriginalArtQuality(line.parts)
            check(line.rims>0 && line.parts.map(\.art.pointTopology)==source.map(\.art.pointTopology),"ink preserves paths")
            pens.insert(line.parts.flatMap { $0.art.shapes.compactMap(\.ink) })
            let compiled=try DirectorStage.compile(board,brief:brief,seconds:6,sources:[.drawing(line.parts)],
                                                    original:Project(),originalSets:["雨站":scenery])
            let saved=try ProjectFile.decode(JSONEncoder().encode(compiled))
            let edges=saved.layers.filter { $0.tags.contains("director:edge-light") }
            check(edges.count==2,"head and coat have separate lights after reopening")
            for edge in edges {
                guard let owner=saved.layer(edge.parentID),edge.maskStencils.count==2,
                      let matte=saved.layer(edge.maskStencils[1].source) else { throw DirectionFailure("missing edge masks") }
                check(!matte.visible && matte.parentID==owner.id && matte.boundBoneIDs==owner.boundBoneIDs &&
                      matte.art?.pointTopology==owner.art?.pointTopology &&
                      edge.maskStencils==[MaskStencil(source:owner.id,excludeStrokes:true),
                                          MaskStencil(source:matte.id,operation:.subtract)],"clipped to animated parent")
                check(matte.anim.x.keys.count==144 && matte.anim.x.keys[47].easing == .segmentStep,"cut-safe track")
                let dx=matte.anim.x.value(at:0)
                check(style == .anime ? dx>0 : dx<0,"key rim versus opposing shade")
            }
            let svg=try StandaloneSVG.encode(saved,time:0)
            check(!svg.isEmpty,"native SVG exports")
            if let path=ProcessInfo.processInfo.environment["ANIMUSE_KEY_ART_EXPORT"] {
                let dir=URL(fileURLWithPath:path,isDirectory:true)
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                try svg.write(to:dir.appendingPathComponent(style.rawValue+".svg"),options:.withoutOverwriting)
            }
        }
        check(pens.count==3,"distinct editable pressure or ink for every style")
        check(glints.count==3,"iris highlights use the selected art direction")
        check(layers.map(\.art)==(try? scenery.layers().map(\.art)),"source paint unchanged")
        try edgeLightChecks(source,look:look)
    }

    private static func edgeLightChecks(_ parts:[DirectorPart],look:DirectorBoard.OriginalLook) throws {
        var project=Project()
        project.duration=2
        project.fps=24
        let rig=try DirectorStage.install(.drawing(parts),name:"检票员",index:0,original:Project(),into:&project)
        guard let h=rig.joints["头"] else { throw DirectionFailure("missing head") }
        project.layers[rig.base].anim.scaleX.setKey(time:0,value:-1.2)
        project.layers[h].anim.rotation.setKey(time:0,value:-18)
        project.layers[h].anim.rotation.setKey(time:1,value:23)
        func lit(_ design:DirectorBoard.OriginalLook,_ enabled:Bool) throws -> Project {
            var p=project
            for _ in 0..<2 {
                try DirectorStage.installCharacterLight(design,rig:rig,actor:0,parts:parts,angles:[:],
                    cuts:[0..<24,24..<48],allowOverlays:enabled,in:&p)
            }
            return p
        }
        var legacy=look,diffuse=look
        legacy.style=nil
        diffuse.key = .diffuse
        for p in [try lit(legacy,true),try lit(diffuse,true),try lit(look,false)] {
            check(!p.layers.contains { $0.tags.contains("director:edge-light") },"skip legacy, diffuse or protected turns")
        }
        let p=try lit(look,true)
        let overlays=p.layers.filter { $0.tags.contains("director:edge-light") }
        check(overlays.count==2,"idempotent light installation")
        guard let light=overlays.first(where:{ $0.parentID==p.layers[h].id }),
              let source=light.maskStencils.last?.source else { throw DirectionFailure("missing head light") }
        for frame in [0,12,23,24,47] {
            let pose=Pose.unprojected(project:p,time:p.frameClock.seconds(frame))
            guard let a=pose.layerTransform[p.layers[h].id],let b=pose.layerTransform[source] else {
                throw DirectionFailure("missing projected layers")
            }
            let delta=b.apply(.zero)-a.apply(.zero)
            check(delta.normalized.distance(to:Vec2(-0.65,-0.76).normalized)<0.00001,"ink follows stage light through nod and reflection")
        }
    }
}
