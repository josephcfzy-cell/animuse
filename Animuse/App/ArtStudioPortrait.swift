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
        func candidate(_ old:Draft,focus:Part,direction:EnsembleDirection?=nil,support:Bool=false)throws->Candidate {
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
            var washPaint=self.wash,inkPaint=self.ink
            if let direction {
                guard let aim=old.automaticPortrait?.aim else {throw Problem("缺少原始协同画风。")}
                try direction.check(old.plan,lead:aim.lead)
                guard part==(support ? direction.echo:aim.lead) else {throw Problem("新增线色不属于授权的美术角色。")}
                func grade(_ mark:NativeArtMaster.Mark)throws->NativeArtMaster.Mark {
                    try direction.accent(mark,palette:old.plan.palette,support:support)
                }
                forms=try forms.map(grade);washPaint=try washPaint.map(grade);inkPaint=try inkPaint.map(grade)
            }
            let under=washPaint.map{[$0]} ?? [],marks=under+forms+inkPaint
            guard marks.count<=NativeArtMaster.Pass.touchUp.allowance,marks.count+src.marks.count<=128 else {throw Problem("焦点笔迹超出当前部件补笔余量。")}
            func apply(_ list:[NativeArtMaster.Mark])throws->(Draft,NativeArtMaster.MarkPatch) {
                let patch=NativeArtMaster.MarkPatch(id:part,pass:.touchUp,baseCount:src.marks.count,marks:list)
                var d=old;try d.acceptPatch(patch,part:focus,pass:.touchUp,previous:src);return (d,patch)
            }
            let (full,patch)=try apply(marks)
            let shell:Draft
            if let first=forms.first {
                guard forms.count>1 else {throw Problem("所选细节没有可用的内部色面。")}
                shell=try apply(under+[first]+inkPaint).0
            } else if feature == .gesture {
                if under.isEmpty {shell=old} else {shell=try apply(under).0}
            } else if let m=washPaint,let ramp=m.gradient,let mid=ramp.stops.first,let alpha=m.opacity {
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
        guard auto.aim.ensemble==nil else {throw Problem("双焦稿不能借用单焦授权。")}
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

extension ArtStudio.EnsembleDirection {
    /// Retain stop alpha, opacity falloff, pressure samples and all original geometry. The
    /// two authored palette anchors guide the new coloured accents; no global LUT/face preset.
    func accent(_ m:NativeArtMaster.Mark,palette:[String],support:Bool)throws->NativeArtMaster.Mark {
        func rgb(_ s:String)throws->[Double] {
            let a=Array(s.utf8)
            guard (a.count==7 || a.count==9),a.first==35,
                  a.dropFirst().allSatisfy({(48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)}) else {throw ArtStudio.Problem("新增笔迹的色值无效。")}
            return try [1,3,5].map {i in
                guard let n=Int(String(decoding:a[i..<i+2],as:UTF8.self),radix:16) else {throw ArtStudio.Problem("色板无效。")};return Double(n)
            }
        }
        guard palette.indices.contains(key),palette.indices.contains(shade),(0...28).contains(mix) else {throw ArtStudio.Problem("无对应的明暗母色。")}
        let light=try rgb(palette[key]),dark=try rgb(palette[shade]),amt=Double(mix)/100
        func pigment(_ s:String)throws->String {
            let v=try rgb(s);if mix==0 {return s}
            let l=(0.2126*v[0]+0.7152*v[1]+0.0722*v[2])/255,t=l*l*(3-2*l)
            let out=(0..<3).map {i -> String in
                let anchor=dark[i]+(light[i]-dark[i])*t
                let channel=Int((v[i]+(anchor-v[i])*amt).rounded())
                return String(format:"%02X",max(0,min(255,channel)))
            }.joined()
            return "#"+out+(s.count==9 ? String(s.suffix(2)):"")
        }
        let ramp=try m.gradient.map { r in
            NativeArtMaster.Ramp(kind:r.kind,from:r.from,to:r.to,radius:r.radius,stops:try r.stops.map { .init(at:$0.at,color:try pigment($0.color)) })
        }
        let alpha=m.opacity ?? 1
        guard alpha.isFinite,alpha>0,alpha<=1 else {throw ArtStudio.Problem("原始颜料不透明度无效。")}
        return .init(path:m.path,fill:try m.fill.map(pigment),stroke:try m.stroke.map(pigment),
                     width:m.width.map{support ? $0*Double(echoWeight)/100:$0},
                     opacity:support ? alpha*Double(echoOpacity)/100:m.opacity,
                     gradient:ramp,brush:m.brush,points:m.points,pressure:m.pressure,pathPressure:m.pathPressure,
                     spacing:m.spacing,angle:m.angle,seed:m.seed)
    }
}

extension ArtStudio {
    struct EnsembleRecipes:Decodable {let lead:PortraitFinish,echo:PortraitFinish}
    typealias FocalSlot=(FocalTarget,Part)
    /// An ensemble is optional and transactional. No fallback cloud round, no contact on
    /// replay, no unreviewed single half if an echo cannot be produced or compared.
    @MainActor static func ensembleFinish(_ start:Draft,authorized:Bool,checked:()throws->Void,
        checkpoint:(Draft)throws->Void,visible:(Draft,[FocalSlot])async throws->[Bool],
        design:(Draft,FocalSlot,FocalSlot)async throws->EnsembleRecipes,
        compare:(Draft,PortraitFinish.Candidate,PortraitFinish.Candidate)async throws->EnsembleVerdict)async throws->Draft {
        func gate()throws {try Task.checkCancellation();try checked()}
        try gate()
        guard authorized,var auto=start.automaticPortrait,let script=auto.aim.ensemble,var ledger=start.study else {throw Problem("双焦原画需单独重新授权。")}
        try auto.check(start);var base=start
        func keep(_ why:String)throws->Draft {
            auto.phase = .kept;auto.original=nil;auto.partnerOriginal=nil;auto.reason=why
            base.automaticPortrait=auto;try auto.check(base);try gate();try checkpoint(base);return base
        }
        switch auto.phase {
        case .applied,.kept:return base
        case .drawing:throw Problem("三遍人物尚未通过结构审片。")
        case .reserved:return try keep("双焦已预扣；中断后不重发两处画面，保留底稿。")
        case .selected:break
        }
        guard ledger.fixes<2,ledger.reviews<3 else {return try keep("结构审片已用完本次余量，保留底稿。")}
        let ranked=try auto.ranked(in:base)
        guard ranked.count==2,let lead=ranked.first(where:{$0.0.part==auto.aim.lead}),
              let echo=ranked.first(where:{$0.0.part==script.echo}),AutomaticPortrait.separate(lead.0,echo.0,in:base),
              let first=base.master.block(for:lead.1.id),let second=base.master.block(for:echo.1.id)
        else {return try keep("没有两处独立、避开保护区且互相支持的焦点，不强行补画。")}
        do {
            let seen=try await visible(base,[lead,echo]);try gate()
            guard seen == [true,true] else {return try keep("主焦或配焦在该位置不可见，不强行补画。")}
        } catch is CancellationError {throw CancellationError()} catch {try gate();return try keep("缺少主次部件或光影母色的本机实画依据，不添未经支持的色彩。")}
        ledger.fixes+=1;ledger.reviews+=1;auto.phase = .reserved;auto.chosen=lead.0;auto.partner=echo.0
        base.study=ledger;base.automaticPortrait=auto;try auto.check(base);try gate();try checkpoint(base)
        let a:PortraitFinish.Candidate,b:PortraitFinish.Candidate,v:EnsembleVerdict
        do {
            let pair=try await design(base,lead,echo);try gate()
            guard pair.lead.part==first.id,pair.echo.part==second.id,pair.lead.feature.rawValue==lead.0.feature,
                  pair.echo.feature.rawValue==echo.0.feature else {throw Problem("返回的配方擅自换了焦点。")}
            a=try pair.lead.candidate(base,focus:lead.1,direction:script)
            b=try pair.echo.candidate(a.full,focus:echo.1,direction:script,support:true)
            guard try a.full.master.restoringPortrait(first)==base.master,
                  try b.full.master.restoringPortrait(second)==a.full.master else {throw Problem("候选不能逐步完整还原。")}
            v=try await compare(base,a,b);try gate();try v.check()
        } catch is CancellationError {throw CancellationError()} catch {try gate();return try keep("主次焦点未通过本机实画或整幅美术复核，保留底稿。")}
        guard v.choice != "base" else {return try keep(v.reason)}
        var final=v.choice=="both" ? b.full:a.full
        auto.phase = .applied;auto.reason=v.reason;auto.original=first;auto.partnerOriginal=v.choice=="both" ? second:nil
        final.automaticPortrait=auto;try auto.check(final);try gate()
        do {try checkpoint(final)} catch {try gate();return try keep("双焦还原资料未能完整保存，保留底稿。")}
        return final
    }
}

extension ArtStudio {
    /// Descriptive pixel evidence around the intended feature, NEVER an attractiveness
    /// score. BGRA here is the same premultiplied display buffer used for the review PNG.
    struct FocalDelta {
        let count:Int,value:Int,warmCool:Int
        var note:String {"near-target changed pixels "+String(count)+", mean display-value change "+String(value)+", mean red-minus-blue change "+String(warmCool)}
        static func measure(_ a:[UInt8],_ b:[UInt8],w:Int,h:Int,cx:Int,cy:Int)throws->Self {
            guard (1...384).contains(w),(1...384).contains(h),(0..<w).contains(cx),(0..<h).contains(cy),
                  a.count==w*h*4,b.count==a.count else {throw Problem("原尺寸主次焦点对照不完整。")}
            var n=0,sum=0,temperature=0
            let r=80
            for y in max(0,cy-r)...min(h-1,cy+r) {for x in max(0,cx-r)...min(w-1,cx+r) {
                let dx=x-cx,dy=y-cy,i=(y*w+x)*4
                guard dx*dx+dy*dy<=r*r,min(a[i+3],b[i+3])>=224 else {continue}
                let blue=Int(b[i])-Int(a[i]),green=Int(b[i+1])-Int(a[i+1]),red=Int(b[i+2])-Int(a[i+2])
                guard max(abs(blue),max(abs(green),abs(red)))>3 else {continue}
                n+=1;sum+=21*red+72*green+7*blue;temperature+=red-blue
            }}
            guard n>=8 else {throw Problem("虽在窗口内添了笔，但在所选主次焦点附近没有可辨的实画变化。")}
            return .init(count:n,value:Int((Double(sum)/Double(100*n)).rounded()),warmCool:Int((Double(temperature)/Double(n)).rounded()))
        }
    }
}

extension ArtStudio {
    enum WardrobeStudy {
        /// Derive exclusively from an approved, published private master. Default path,
        /// old single/dual grants and manual editor data cannot create the wardrobe sheet.
        static func candidate(_ src:Draft)throws->Draft {
            guard src.kind == .actor,src.publishedHandle != nil,let auto=src.automaticPortrait,
                  auto.phase == .kept || auto.phase == .applied,let direction=auto.aim.ensemble,
                  let sheet=direction.wardrobe else {throw Problem("请回到从全身材质入口发布的人物母版。")}
            try src.validate(scope:src.scope,model:src.model)
            var prefix=[String:Int]()
            for old in [auto.original,auto.partnerOriginal].compactMap({$0}) {prefix[old.id]=old.marks.count}
            var d=src
            d.master=try src.master.dressed(sheet,palette:src.plan.palette,key:direction.key,shade:direction.shade,
                                            lead:auto.aim.lead,prefix:prefix)
            // A local variation does not inherit any cloud grant, approval receipt or remote review.
            d.standaloneHead=src.headChart
            d.automaticPortrait=nil;d.study=nil;d.publishedDocument=nil
            return d
        }
        static func protect(_ src:[UInt8],_ next:[UInt8],_ noFace:[UInt8],w:Int,h:Int,
                            face:StudyWindow,quiet:StudyWindow,noTraits:[UInt8]?=nil)throws {
            guard (1...2048).contains(w),(1...2048).contains(h),[src,next,noFace].allSatisfy({$0.count==w*h*4}),noTraits.map({$0.count==src.count}) != false else {throw Problem("全身本机对照不完整。")}
            func inside(_ r:StudyWindow,_ x:Int,_ y:Int)->Bool {x>=r.x && y>=r.y && x<r.x+r.w && y<r.y+r.h}
            var seen=0
            for y in 0..<h {
                if y%64==0 {try Task.checkCancellation()}
                for x in 0..<w {
                    let i=4*(y*w+x)
                    guard src[i+3]==next[i+3] else {throw Problem("轮廓覆盖或透明边发生了变化；保留原稿。")}
                    let owns=src[i+3]>12 && (0..<4).contains(where:{abs(Int(src[i+$0])-Int(noFace[i+$0]))>2})
                    let inFace=inside(face,x,y)
                    if owns && inFace {seen+=1}
                    let trait=noTraits.map {off in src[i+3]>12 && (0..<4).contains(where:{abs(Int(src[i+$0])-Int(off[i+$0]))>2})} ?? false
                    if owns || trait || inFace || inside(quiet,x,y) {
                        guard (0..<4).allSatisfy({src[i+$0]==next[i+$0]}) else {throw Problem("实画面部或保护区被服装透色影响；保留原稿。")}
                    }
                }
            }
            guard seen>=16 else {throw Problem("原尺寸保护窗里不能核对可见的身份部件，保留原稿。")}
        }
        /// Locate material where switching ONLY this group changes the actual final image.
        /// This is a scope test (not aesthetic scoring). Avoid choosing swatches from fully
        /// hidden parts or isolated jewellery dots when claiming a whole-figure change.
        struct Footprint {let tiles:Set<Int>,cx:Int,cy:Int,pixels:Int}
        static func footprint(_ actual:[UInt8],_ without:[UInt8],w:Int,h:Int)throws->Footprint {
            guard (10...1024).contains(w),(12...1024).contains(h),actual.count==w*h*4,without.count==actual.count else {throw Problem("无法分离材质的实画贡献。")}
            var bins=[Int](repeating:0,count:120),sx=bins,sy=bins
            for y in 0..<h {if y%64==0 {try Task.checkCancellation()};for x in 0..<w {
                let i=4*(y*w+x)
                guard min(actual[i+3],without[i+3])>=224,(0..<3).contains(where:{abs(Int(actual[i+$0])-Int(without[i+$0]))>3}) else {continue}
                let k=(y*12/h)*10+x*10/w;bins[k]+=1;sx[k]+=x;sy[k]+=y
            }}
            let tiles=Set(bins.indices.filter{bins[$0]>=12}),n=bins.reduce(0,+)
            guard tiles.count>=2,n>=64,let best=tiles.sorted().max(by:{bins[$0]<bins[$1]}) else {throw Problem("某个材质家族未在成稿中形成可见的衣料面积；不拿小装饰充当全身变化。")}
            return .init(tiles:tiles,cx:Int((100*Double(sx[best])/Double(bins[best]*w)).rounded()),cy:Int((100*Double(sy[best])/Double(bins[best]*h)).rounded()),pixels:n)
        }
        static func coversFigure(_ footprints:[Footprint])throws {
            let tiles=footprints.reduce(into:Set<Int>()){$0.formUnion($1.tiles)}
            let xs=tiles.map{$0%10},ys=tiles.map{$0/10}
            guard (2...3).contains(footprints.count),tiles.count>=5,let x=xs.min(),let x2=xs.max(),let y=ys.min(),let y2=ys.max(),
                  x2-x>=3 || y2-y>=3 else {throw Problem("变化只集中在狭窄一处，不作为全身材质版。")}
        }
    }
}
