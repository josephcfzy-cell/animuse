import Foundation

extension ArtStudio {
    /// One new focal cluster on an existing published ACTOR. This is not a face detector.
    /// Recipes are compiled to ordinary editable native marks. SVG strings from the legacy
    /// expanders are discarded; neither model XML nor a raster is imported into the master.
    struct PortraitFinish:Decodable {
        enum Feature:String,Decodable {case eye,lip,hair,fold,gesture,glaze}
        let part:String,feature:Feature,face:NativeFacialDetails.Recipe?,fiber:NativeCharacterDetails.Recipe?
        let wash:NativeArtMaster.Mark?,ink:[NativeArtMaster.Mark]
        enum Key:String,CodingKey {case part,feature,face,fiber,wash,ink}
        init(from decoder:Decoder)throws {
            let all=try decoder.container(keyedBy:NativeFacialDetails.Key.self)
            let c=try decoder.container(keyedBy:Key.self)
            feature=try c.decode(Feature.self,forKey:.feature)
            let facial=feature == .eye || feature == .lip
            let fiberMode=feature == .hair || feature == .fold
            var names=Set(["part","feature","wash","ink"])
            if facial {names.insert("face")};if fiberMode {names.insert("fiber")}
            guard all.allKeys.allSatisfy({names.contains($0.stringValue)}) else {throw Problem("精描配方含未支持的操作。")}
            part=try c.decode(String.self,forKey:.part)
            if facial {face=try c.decode(NativeFacialDetails.Recipe.self,forKey:.face);fiber=nil}
            else if fiberMode {fiber=try c.decode(NativeCharacterDetails.Recipe.self,forKey:.fiber);face=nil}
            else {face=nil;fiber=nil}
            wash=try c.decodeIfPresent(NativeArtMaster.Mark.self,forKey:.wash)
            if c.contains(.ink) {
                var rows=try c.nestedUnkeyedContainer(forKey:.ink),marks=[NativeArtMaster.Mark]()
                while !rows.isAtEnd {guard marks.count<2 else {throw Problem("一个焦点最多两条辅助压感线。")}
                    marks.append(try rows.decode(NativeArtMaster.Mark.self))}
                ink=marks
            } else {ink=[]}
        }
        static let contract="""
        Design one local portrait focal detail inside the supplied crop and opaque paint of this exact part. JSON only:
        {"part":"requested-part","feature":"eye|lip|hair|fold|gesture|glaze","face":{one eyePlanes or lipPlanes recipe},"wash":{optional native radial fade mark},"ink":[up to two optional original pressure strokes]}.
        For hair or fold REPLACE face with "fiber":{one hairLock or clothFold recipe, density 2…8}. A face recipe's target must be the requested part ID. A feature is not a prescribed face: author the two boundary curves, near/far scale, gaze or parted lip for the actual expression. Don't silently draw a second eye, erase approved eyebrows, invent a glint in a dark silhouette, or imitate a national stereotype. Hair follows the head turn in a few gathered locks; cloth uses one fold belonging to the actual pose/light. Reuse colours of the underpainting and decide which edge deserves focus; flat inks and muted accents are valid.
        For a subtle existing brow, lid or stray lock choose "gesture": neither face nor fiber, just 1–2 original pressure ink curves and optional underwash. Do NOT repaint an already good eye. For reflected warmth on skin, an existing lip or a garment choose "glaze": one radial wash only, no ink, no facial preset. Shape the wash to match the lit plane; retain the user's original palette and negative space.
        For a face use the optional open pressure strokes for an interrupted brow or lid accent. Their first and last forces must taper; use M/L/Q/C with native pathPressure, no brush or fill, 0.15…12 px. Optional wash goes below the feature, exactly one closed radial shaded shape with a transparent final stop, opacity at most 0.65. Only add it when it supports local colour interaction. Return no XML, external data or full master. All controls and paint must stay inside the authorised rectangle and existing painted surface. Every expanded fill, wash and ink remains individually editable.
        """
        struct Candidate {let patch:NativeArtMaster.MarkPatch,full:Draft,shell:Draft,focus:Part,feature:Feature}
        func candidate(_ old:Draft,focus:Part)throws->Candidate {
            guard old.kind == .actor,old.complete,focus.id==part,
                  let src=old.master.block(for:part),old.plan.parts.contains(where:{$0.id==part}) else {throw Problem("不是本人物母版中指定的已完成部件。")}
            let w=old.kind.width,h=old.kind.height,window=StudyWindow(focus:focus,width:w,height:h)
            var forms=[NativeArtMaster.Mark]()
            func fill(_ path:String,_ hex:String,_ alpha:Double) {
                forms.append(.init(path:path,fill:hex,stroke:nil,width:nil,opacity:alpha,gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil))
            }
            if let f=face {
                guard f.target==part,(feature == .eye && f.kind == .eyePlanes) || (feature == .lip && f.kind == .lipPlanes) else {throw Problem("眼唇类别或原有表面不匹配。")}
                _=try NativeFacialDetails.expand(f,canvasWidth:w,canvasHeight:h,record:fill)
            } else if let f=fiber {
                guard (2...8).contains(f.density),(feature == .hair && f.kind == .hairLock) || (feature == .fold && f.kind == .clothFold) else {throw Problem("这里只展开一束头发或一处衣褶，不堆叠纹理。")}
                _=try NativeCharacterDetails.expand(f,canvasWidth:w,canvasHeight:h,record:fill)
            } else if feature == .gesture {
                guard !ink.isEmpty else {throw Problem("自由眉线、眼线或游丝须至少有一条压感曲线。")}
            } else if feature == .glaze {
                guard wash != nil,ink.isEmpty else {throw Problem("独立色罩只接受一组可退到透明的柔光；不要同时重画五官。")}
            } else {throw Problem("没有可编辑的焦点笔迹。")}
            if let m=wash {
                guard m.path != nil,m.brush==nil,m.stroke==nil,m.fill==nil,m.pathPressure==nil,
                      let g=m.gradient,g.kind=="radial",(2...8).contains(g.stops.count),let last=g.stops.last,
                      last.color.count==9,last.color.hasSuffix("00"),g.stops.contains(where:{HexColor.parse($0.color).a>0}),
                      let opacity=m.opacity,opacity>0,opacity<=0.65 else {throw Problem("柔光必须使用能退到透明的有限径向色阶，不得盖平原稿。")}
            }
            for m in ink {
                guard m.brush==nil,m.fill==nil,m.gradient==nil,m.path != nil,m.stroke != nil,
                      let width=m.width,(0.15...12).contains(width),let p=m.pathPressure,
                      let tip=p.first?.first,let end=p.last?.last,tip<=0.35,end<=0.35,
                      p.joined().contains(where:{$0>max(tip,end)}) else {throw Problem("辅助眉线或游丝必须是带起收笔的原生压感曲线。")}
            }
            let under=wash.map{[$0]} ?? [],marks=under+forms+ink
            guard marks.count<=NativeArtMaster.Pass.touchUp.allowance,marks.count+src.marks.count<=128 else {throw Problem("焦点笔迹超出当前部件补笔余量。")}
            func apply(_ list:[NativeArtMaster.Mark])throws->(Draft,NativeArtMaster.MarkPatch) {
                let patch=NativeArtMaster.MarkPatch(id:part,pass:.touchUp,baseCount:src.marks.count,marks:list)
                var d=old;try d.acceptPatch(patch,part:focus,pass:.touchUp,previous:src);return (d,patch)
            }
            let (full,patch)=try apply(marks)
            let shell:Draft
            if let first=forms.first {
                guard forms.count>1 else {throw Problem("所选细节没有可用的内部色面。")}
                shell=try apply(under+[first]+ink).0
            } else if feature == .gesture {
                if under.isEmpty {shell=old} else {shell=try apply(under).0}
            } else if let m=wash,let ramp=m.gradient,let mid=ramp.stops.first,let alpha=m.opacity {
                // Same support, one flat pigment. Unlike dropping the whole wash this
                // distinguishes changing a plane's value from adding an interior falloff.
                let gain=zip(ramp.stops,ramp.stops.dropFirst()).reduce(0.0){sum,p in
                    sum+(p.1.at-p.0.at)*(HexColor.parse(p.0.color).a+HexColor.parse(p.1.color).a)/2
                }
                let flat=NativeArtMaster.Mark(path:m.path,fill:String(mid.color.prefix(7)),stroke:nil,width:nil,opacity:max(0.001,alpha*gain),gradient:nil,brush:nil,points:nil,pressure:nil,spacing:nil,angle:nil,seed:nil)
                shell=try apply([flat]).0
            } else {throw Problem("无法建立同一笔迹的本机对照。")}
            let baseline=try old.master.project(),final=try full.master.project()
            guard let original=baseline.layers.first(where:{$0.tags.contains("art-part:"+part)}),let prior=original.art,
                  let layer=final.layer(original.id),let result=layer.art,result.shapes.count==prior.shapes.count+marks.count,
                  Array(result.shapes.prefix(prior.shapes.count))==prior.shapes else {throw Problem("原有矢量笔迹的对应关系改变。")}
            for shape in result.shapes.dropFirst(prior.shapes.count) {
                let b=VectorArt(shapes:[shape]).bounds
                guard b.minX>=Double(window.x),b.minY>=Double(window.y),b.maxX<=Double(window.x+window.w),
                      b.maxY<=Double(window.y+window.h) else {throw Problem("新增路径超出指定的原尺寸局部，未保存。")}
            }
            return Candidate(patch:patch,full:full,shell:shell,focus:focus,feature:feature)
        }

        /// Full vs original detects the visible change; full vs shell drops only inner
        /// detail planes while keeping wash and brow. Ink without the mask vs the old
        /// isolated surface rejects floating paint even behind an occluding later layer.
        static func proof(original:[UInt8],full:[UInt8],shell:[UInt8],surface:[UInt8],added:[UInt8],
                          w:Int,h:Int,window:StudyWindow,checkFalloff:Bool=false)throws {
            guard (1...2048).contains(w),(1...2048).contains(h),
                  [original,full,shell,surface,added].allSatisfy({$0.count==w*h*4}) else {throw Problem("无法取得完整精描分层对照。")}
            try window.verify(original,full,width:w,height:h)
            var visible=0,inner=0,levels=[Int](repeating:0,count:32)
            for y in 0..<h {
                if y%32==0 {try Task.checkCancellation()}
                for x in 0..<w {
                    let i=(y*w+x)*4,a=added[i+3]
                    if a>3 && surface[i+3]<224 {throw Problem("原有不透明色面不能承托这组笔迹（包括前发遮住的部分），未发布。")}
                    guard a>3 else {continue}
                    if (0..<4).contains(where:{abs(Int(original[i+$0])-Int(full[i+$0]))>3}) {visible+=1}
                    if (0..<4).contains(where:{abs(Int(full[i+$0])-Int(shell[i+$0]))>3}) {inner+=1}
                    if checkFalloff,x>1,y>1,x+2<w,y+2<h,
                       (0..<3).contains(where:{abs(Int(original[i+$0])-Int(full[i+$0]))>3}),
                       [-2,2,-2*w,2*w].allSatisfy({added[i+4*$0+3]>3}) {levels[Int(a)/8]+=1}
                }
            }
            if checkFalloff {
                let used=levels.indices.filter{levels[$0]>=4}
                guard let first=used.first,let last=used.last,used.count>=3,last-first>=3 else {throw Problem("在实际可见色面内部无法区分连续明暗，请调整色阶而非加大轮廓。")}
            }
            guard visible>=8,inner>=4 else {throw Problem("焦点或内部色面在实际合成中被遮住或不可辨；不把看不见的笔数当作精致度。")}
        }
    }
}

extension ArtStudio {
    /// Uses ONLY the unused part of the original study ledger; the first review already
    /// ranked the visible opportunities. Reserve before either request. We never checkpoint
    /// unreviewed art: if the process dies after reservation, resume returns the sound base.
    @MainActor static func autoFinish(_ start:Draft,authorized:Bool,checked:()throws->Void,
        checkpoint:(Draft)throws->Void,visible:(Draft,[(FocalTarget,Part)])async throws->[Bool],
        design:(Draft,FocalTarget,Part)async throws->PortraitFinish,
        compare:(Draft,PortraitFinish.Candidate,FocalTarget)async throws->FocalJudgment) async throws->Draft {
        func gate()throws {try Task.checkCancellation();try checked()}
        try gate()
        guard authorized,var auto=start.automaticPortrait,var ledger=start.study else {throw Problem("需重新确认本次人物自动精描授权。")}
        try auto.check(start)
        var base=start
        func keep(_ reason:String)throws->Draft {
            auto.phase = .kept;auto.original=nil;auto.reason=reason;base.automaticPortrait=auto
            try auto.check(base);try gate();try checkpoint(base);return base
        }
        switch auto.phase {
        case .applied,.kept:return base
        case .drawing:throw Problem("三遍人物底稿尚未通过完整审片。")
        case .reserved:return try keep("上次请求已预扣，不重发画面或重算；保留已审底稿。")
        case .selected:break
        }
        guard ledger.fixes<2,ledger.reviews<3 else {return try keep("结构审片已使用本次剩余额度；保留已审底稿。")}
        let ranked=try auto.ranked(in:base)
        guard !ranked.isEmpty else {return try keep("没有值得修改且避开保护区的焦点；保留已审底稿。")}
        let seen:[Bool]
        do {seen=try await visible(base,ranked);try gate()} catch is CancellationError {throw CancellationError()}
        catch {try gate();return try keep("无法核对候选部件的实际可见贡献；保留已审底稿。")}
        guard seen.count==ranked.count,let i=seen.firstIndex(of:true) else {return try keep("提议的重点没有可见笔迹可供精描；保留已审底稿。")}
        let (target,part)=ranked[i]
        guard let original=base.master.block(for:part.id) else {throw Problem("缺少可保护的原始部件。")}
        ledger.fixes+=1;ledger.reviews+=1;auto.phase = .reserved;auto.chosen=target
        base.study=ledger;base.automaticPortrait=auto
        try auto.check(base);try gate();try checkpoint(base)
        let outcome:(PortraitFinish.Candidate,FocalJudgment)
        do {
            let recipe=try await design(base,target,part);try gate()
            guard recipe.part==part.id,recipe.feature.rawValue==target.feature else {throw Problem("配方擅自更换了优先修订的部件或手法。")}
            let trial=try recipe.candidate(base,focus:part)
            guard try trial.full.master.restoringPortrait(original)==base.master else {throw Problem("非焦点笔迹或原有轴心改变。")}
            let judgment=try await compare(base,trial,target);try gate();try judgment.check()
            outcome=(trial,judgment)
        } catch is CancellationError {throw CancellationError()}
        catch {
            try gate() // never publish into a switched document, task, model or cancelled session
            return try keep("候选未取得完整的局部、结构及整图美术依据；保留已审底稿。")
        }
        let (trial,judgment)=outcome
        guard judgment.choice=="revision" else {return try keep(judgment.reason)}
        var chosen=trial.full
        auto.phase = .applied;auto.original=original;auto.reason=judgment.reason
        chosen.automaticPortrait=auto;try auto.check(chosen);try gate()
        do {try checkpoint(chosen)} catch {try gate();return try keep("无法完整保存可还原的候选；保留已审底稿。")}
        return chosen
    }
}
