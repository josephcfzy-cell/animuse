import Foundation

/// One still-asset task, never a movie prompt or an instruction to modify the current project.
enum ArtStudio {
    enum Kind: String, Codable, Hashable { case actor, environment
        var title: String { self == .actor ? "人物原画" : "环境原画" }
        var width: Int { self == .actor ? 1200 : 1600 }
        var height: Int { self == .actor ? 1600 : 900 }
    }
    enum Command: Equatable {
        case portraitFinish(String,Int,Int,String)
        case lake(String),windLake(String),street(String),litStreet(String),shift(Bool),oblique(StreetAngle) // true = move camera right
        case ideas(Kind,String),showIdeas,choose(Option,UUID),view(ArtTurn.Angle,ArtTurn.Angle), start(Kind,String), staged(Kind,String), resume, repair(String,String), append(String,String), reshape(String,String), invalid
        static func parse(_ input: String) -> Self? {
            let s=input.trimmingCharacters(in:.whitespacesAndNewlines)
            for prefix in ["人物精描：","人物精描:"] where s.hasPrefix(prefix) {
                let parts=s.dropFirst(prefix.count).split(maxSplits:2,omittingEmptySubsequences:false,whereSeparator:{$0==":" || $0=="："})
                guard parts.count==3,ArtStudio.isID(String(parts[0])) else {return .invalid}
                let pair=parts[1].split(omittingEmptySubsequences:false,whereSeparator:{$0=="," || $0=="，"})
                guard pair.count==2,let x=Int(pair[0]),let y=Int(pair[1]),(0...100).contains(x),(0...100).contains(y) else {return .invalid}
                let intent=String(parts[2]).trimmingCharacters(in:.whitespacesAndNewlines)
                return intent.isEmpty || intent.utf8.count>800 ? .invalid:.portraitFinish(String(parts[0]),x,y,intent)
            }
            for prefix in ["风纹湖山原画：","风纹湖山原画:"] where s.hasPrefix(prefix) {
                let brief=String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                return brief.isEmpty || brief.utf8.count>4800 ? .invalid:.windLake(brief)
            }
            for prefix in ["湖山原画：","湖山原画:"] where s.hasPrefix(prefix) {
                let brief=String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                return brief.isEmpty || brief.utf8.count>4800 ? .invalid:.lake(brief)
            }
            if s=="环境换机位：斜俯" {return .oblique(.high)}
            if s=="环境换机位：斜仰" {return .oblique(.low)}
            for prefix in ["光影建筑原画：","光影建筑原画:"] where s.hasPrefix(prefix) {
                let brief=String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                return brief.isEmpty || brief.utf8.count>4800 ? .invalid:.litStreet(brief)
            }
            if s=="环境换机位：左移" {return .shift(false)}
            if s=="环境换机位：右移" {return .shift(true)}
            for prefix in ["建筑空间原画：","建筑空间原画:"] where s.hasPrefix(prefix) {
                let brief=String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                return brief.isEmpty || brief.utf8.count>4800 ? .invalid:.street(brief)
            }
            if s=="重看原画小稿" {return .showIdeas}
            if s.hasPrefix("原画定稿：") || s.hasPrefix("原画定稿:") {
                let bits=s.dropFirst(5).split(whereSeparator:{$0==":" || $0=="："})
                guard bits.count==2,let o=Option(rawValue:String(bits[0])),let token=UUID(uuidString:String(bits[1])) else{return .invalid};return .choose(o,token)
            }
            for kind in [Kind.actor,.environment] {
                let prefix=kind == .actor ? "人物比稿":"环境比稿"
                for sep in ["：",":"] where s.hasPrefix(prefix+sep) {
                    let brief=String(s.dropFirst(prefix.count+1)).trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !brief.isEmpty,brief.utf8.count<=4800 else {return .invalid};return .ideas(kind,brief)
                }
            }
            if s.hasPrefix("角色转面：") || s.hasPrefix("角色转面:") {
                let pair=s.dropFirst(5).split(separator:"→",omittingEmptySubsequences:false)
                guard pair.count==2,let from=ArtTurn.Angle.read(pair[0]),let to=ArtTurn.Angle.read(pair[1]),
                      from != to else {return .invalid}
                return .view(from,to)
            }
            if s == "继续原画" { return .resume }
            for kind in [Kind.actor,.environment] {
                for prefix in [kind.title,"精制"+kind.title] {
                for sep in ["：",":"] where s.hasPrefix(prefix+sep) {
                    let brief=String(s.dropFirst(prefix.count+1)).trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !brief.isEmpty, brief.utf8.count <= 4800 else { return .invalid }
                    return prefix==kind.title ? .start(kind,brief) : .staged(kind,brief)
                }
                }
            }
            for op in ["原画返修","原画补笔","原画修型"] {
            for sep in ["：",":"] where s.hasPrefix(op+sep) {
                let body=s.dropFirst(5)
                guard let i=body.firstIndex(where:{ $0 == ":" || $0 == "：" }) else { return .invalid }
                let key=String(body[..<i]).trimmingCharacters(in:.whitespaces)
                let intent=String(body[body.index(after:i)...]).trimmingCharacters(in:.whitespacesAndNewlines)
                guard isID(key), !intent.isEmpty, intent.utf8.count <= 800 else { return .invalid }
                return op=="原画修型" ? .reshape(key,intent) : (op=="原画补笔" ? .append(key,intent) : .repair(key,intent))
            }
            }
            return nil
        }
    }

    static func isID(_ s:String) -> Bool {
        guard (1...32).contains(s.utf8.count),let first=s.utf8.first,(97...122).contains(first) else { return false }
        return s.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    struct Part: Codable, Equatable {
        let id:String, name:String, direction:String
        /// Detail centre in the final composition, from the top-left in integer percentages.
        let x:Int, y:Int
    }
    struct Plan: Codable, Equatable {
        let name:String, look:String, palette:[String], parts:[Part]
        var seams:[NativeArtSeam]? = nil
        var proof:StudyGuide? = nil
        var street:Street? = nil
        var lake:Lake? = nil
        func validate(staged:Bool=false,canvas:(Int,Int)?=nil) throws {
            func clean(_ text:String,_ bytes:Int) -> Bool {
                !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && text.utf8.count <= bytes
            }
            func label(_ s:String) -> Bool { clean(s,96) && s.count<=64 && s==s.trimmingCharacters(in:.whitespacesAndNewlines) && s.rangeOfCharacter(from:.controlCharacters)==nil }
            guard label(name),clean(look,1400),(staged ? (1...16) : (3...12)).contains(parts.count),
                  (2...12).contains(palette.count),palette.allSatisfy({ $0.range(of:"^#[A-Fa-f0-9]{6}$",options:.regularExpression) != nil }),
                  Set(parts.map(\.id)).count == parts.count,parts.allSatisfy({
                      isID($0.id) && label($0.name) && clean($0.direction,1000) &&
                      (0...100).contains($0.x) && (0...100).contains($0.y)
                  }) else { throw Problem("原画构图缺少可用的部件、色板或细节位置。") }
            try NativeArtSeam.check(seams ?? [],width:canvas?.0 ?? 4096,height:canvas?.1 ?? 4096,order:parts.map(\.id))
        }
        static func instructions(staged:Bool) -> String {
            staged ? instructions.replacingOccurrences(of:"Plan 3–12",with:"Plan 1–16; choose only the number useful for this requested asset, usually 3–8. Plan independently refinable") : instructions
        }
        static let instructions = """
        You are the art director of a single editable still, not a movie planner. Write JSON only:
        {"name":"title","look":"style, lens, perspective, key light, line rhythm, materials","palette":["#202432","#FEBC81"],"parts":[{"id":"face","name":"face","direction":"position in pixels, silhouette, colours, overlaps, anatomy and landmarks","x":50,"y":38}]}.
        Plan 3–12 individually paintable parts in back-to-front order, unique short lower-case ASCII IDs. Give precise landmarks in the shared canvas coordinates for each part so independently drawn outlines register. x,y locate that part's most important detail as integer percentages from the top left. Describe the requested art direction as concrete line, lighting, shadow and colour choices. Preserve negative space and a strong silhouette. Actors: head, feature ink, hair and costume read distinctly; no typography. Environments: separate near/mid/far planes and a well-composed landmark; use a shared horizon and vanishing point. For actual contact between two parts (e.g. fingers gripping a strap, sleeve covering wrist), include optional "seams":[{"id":"grip","behind":"strap","front":"hand","x":580,"y":534,"radius":3}]. Choose integer canvas coordinates inside BOTH painted parts (not a boundary), radius 2–12px. Plan 1–4 meaningful contacts when appropriate, max 24, none for non-touching parts. The rear and front must remain directly adjacent in optical coverage at this disk: no other layer can obscure it. Pick 2–12 palette hex colours. No files, URLs or code. Do not invent a named style if none is requested.
        """
    }

    /// Concrete direction, not fixed characters, look presets, asset templates or numeric art scores.
    static func atelier(_ kind:Kind)->String {
        let shared="""
        Design for one story beat, not a catalogue icon. State the exact moment, what the viewer should notice FIRST, the next quieter detail, and which region stays almost empty. In "look" commit to framing/lens, the perspective or eye line, a dominant silhouette and countershape, a three-value thumbnail, one motivated key light with reflected colour, and a restrained accent reserved for the focus. Define two contrasting materials by how their edges and highlights behave. Give each part a job within the whole image, not the same level of finish. Do not blanket every shape with gradients, grain, outlines or rim light. When a cheek or other soft turning form needs a wash, avoid a small hard-sided patch that chops off the falloff. Use the full relevant silhouette as the wash boundary, place a small radial centre on the plane and taper stop alpha to zero before the boundary; leave crisp edges only where the form actually occludes. Aim dry-brush marks along the local cloth or rock direction, not in a uniform sprinkle. Within the requested tradition decide a particular graphic language rather than assigning a nationality a preset: anime may use fine broken ink, deliberately flat shadow families and background colour scripting; US comics can choose brush blacks and reserved paper instead of universal crosshatching; Chinese animation can use wet/dry brush, carved contours or vivid flat opera colour where the scene calls for it. Choose only what supports the actual brief, not a mashup.
        """
        return shared+"\n"+(kind == .actor ?
          "Character: begin with observed action, age, proportion, stance and asymmetry. Name the line of action and a concrete supporting force; turn ribcage relative to hips, place eyes on the turning skull and align pupils to a single gaze. Preserve believable hands at their task, a clear face/neck overlap, one arresting costume motif that comes from the person's life; choose where silhouette edges join or separate. Let near/far features differ by perspective, not by random skew. Use a small family of expressive line weights, reserve dark accents for meaningful occlusion and keep the light side open. Avoid trophy-pose mannequins, sticker eyes and parallel pipe limbs." :
          "Environment: choose a camera height that expresses the story, a horizon and vanishing direction, a spatial route through three overlapping value masses, and a human-scale clue even if nobody is shown. Give one foreground material a specific worn edge; compress distant contrast and detail, preserve a quiet interval around the focal landmark. Light should describe the time, weather and architecture; avoid stock mountain layers, stacks of triangles, equally spaced trees, all-over windows or uniformly sprinkled texture.")
    }
    struct Problem: LocalizedError {
        let message:String
        init(_ message:String) { self.message=message }
        var errorDescription:String? { message }
    }
    struct Draft: Codable {
        let version:Int, kind:Kind, brief:String, plan:Plan, scope:UUID, model:String
        var master:NativeArtMaster
        var publishedDocument:String? = nil
        var design:Choice?=nil
        var headRepairSpent:Bool?=nil // only standalone optional final repair, never consent
        var faceSource:FaceSource?=nil // local vector controls, never additional image permission
        var standaloneHead:HeadChart?=nil
        var headChart:HeadChart? {
            var h=automaticPortrait?.aim.head ?? standaloneHead
            h?.opticalMask=faceSource?.opticalMask;h?.gazeRevision=faceSource?.gazeRevision;return h
        }
        var automaticPortrait:AutomaticPortrait?=nil // optional local receipt; never image permission
        var alternate:StreetOrigin?=nil
        var study:StudyLedger?=nil // nil in old drafts; a receipt is NEVER permission
        /// Nil for all format-v1/ordinary drawings. One receipt per accepted pass,
        /// ordered globally: all base drawings, all lines/colour, then all materials.
        var refinementCursor:Int?=nil
        var needsVisualPass:Bool
        init(kind:Kind,brief:String,plan:Plan,scope:UUID,model:String,review:Bool,staged:Bool=false) throws {
            try plan.validate(staged:staged,canvas:(kind.width,kind.height))
            version=1; self.kind=kind; self.brief=brief; self.plan=plan; self.scope=scope; self.model=model
            master=try NativeArtMaster(name:plan.name,width:kind.width,height:kind.height,seams:plan.seams)
            needsVisualPass=review; refinementCursor=staged ? 0 : nil
        }
        func validate(scope:UUID,model:String) throws {
            try plan.validate(staged:refinementCursor != nil,canvas:(kind.width,kind.height))
            if let lake=plan.lake {
                guard kind == .environment,plan.street==nil,alternate==nil,study != nil,needsVisualPass || (study?.reviews ?? 0)>0 else {throw Problem("湖山空间母版与任务类型或授权不符。")}
                try lake.validate(plan);guard plan.proof==lake.route else {throw Problem("湖山锚点不是锁定镜头的投影。")}
            }
            if let street=plan.street {guard kind == .environment,study != nil,street.camera.angle==alternate?.angle,needsVisualPass || (study?.reviews ?? 0)>0 else {throw Problem("空间稿缺少单独观察凭据。")};try street.validate(plan);guard plan.proof==street.route else {throw Problem("画面结构与锁定机位不符。")}}
            if alternate != nil && plan.street==nil {throw Problem("换机位缺少母版场景。")}
            if let study {guard refinementCursor != nil,study.valid,let proof=plan.proof else {throw Problem("原生观察稿缺少有效预算或结构约定。")};try proof.validate(kind,plan.parts)}
            if headRepairSpent==true {guard standaloneHead != nil,study==nil else {throw Problem("独立脸部修型计数不属于这份稿。")}}
            if let standaloneHead {guard kind == .actor,refinementCursor != nil,automaticPortrait==nil else {throw Problem("整脸首稿必须隶属同一三遍人物。")};try standaloneHead.check(plan)}
            if let automaticPortrait {try automaticPortrait.check(self)}
            try validateFaceSource()
            if let design { _=try design.rough.master(kind,id:design.option.blockID) }
            guard version==1,self.scope==scope,self.model==model,brief.utf8.count <= 4800,!brief.isEmpty,
                  master.width==kind.width,master.height==kind.height,master.name==plan.name,(master.seams ?? [])==(plan.seams ?? []),
                  master.partIDs.count <= plan.parts.count,
                  refinementCursor.map({(0...plan.parts.count*2).contains($0) && ($0==0 || baseComplete)}) != false,
                  Array(plan.parts.prefix(master.partIDs.count).map(\.id))==master.partIDs else {
                throw Problem("原画草稿、所属模型服务或部件顺序已变化。不会发送旧数据。")
            }
        }
        func validateFaceSource()throws {
            guard let h=headChart,h.hasSource,let block=master.block(for:h.part) else {
                guard faceSource==nil else {throw Problem("局部表演凭据不属于该原画。")};return
            }
            guard let source=faceSource,(source.neutral != nil)==(h.beat != nil),(source.fringe != nil)==(h.fringe != nil),(source.opticalMask != nil)==(h.optics != nil) else {throw Problem("缺少同一角色原线或前发来源，不能猜补。")}
            try h.check(plan)
            guard block.marks.count>=h.count else {throw Problem("已绘制的部件没有原始五官笔组。")}
            for b in h.bands where h.optics?.side(b.role) != nil {
                let i=b.range.lowerBound
                guard (0...2).allSatisfy({block.marks[i+$0].gradient != nil}),let pupil=h.pupilIndex(b),
                      block.marks[pupil].gradient==nil,block.marks[pupil].fill != nil,block.marks[b.range.upperBound-1].stroke != nil else {throw Problem("已保存的球面、虹膜、瞳孔或睫线次序错误。")}
            }
            if let ref=source.neutral {
                guard ref.id==h.part,ref.clip==block.clip,ref.pivot==block.pivot,ref.anchors==block.anchors,
                      ref.marks.count==h.count,block.marks.count>=h.count,ref.marks.first==block.marks.first else {throw Problem("原表演对照与头部不匹配。")}
            }
            if let lock=source.fringe {
                guard lock.id==h.fringe?.part,lock.marks.count==1,let m=lock.marks.first,let path=m.path,m.fill != nil,m.stroke==nil,m.gradient==nil,lock.clip==path else {throw Problem("发束与其投影不是同一个闭合图形。")}
                if let drawn=master.block(for:lock.id) {guard drawn.clip==lock.clip,drawn.marks.first==m else {throw Problem("前发原轮廓已变，不能沿用旧投影。")}}
            }
        }
        /// No new generation/payment when continuing a published task.
        var publishedHandle:String? { complete && !needsVisualPass ? publishedDocument : nil }
        var baseComplete:Bool { master.partIDs == plan.parts.map(\.id) }
        var complete:Bool { baseComplete && (refinementCursor==nil || refinementCursor==plan.parts.count*2) }
        var nextPass:(Part,NativeArtMaster.Pass)? {
            guard baseComplete,let i=refinementCursor,i>=0,i<plan.parts.count*2 else {return nil}
            return (plan.parts[i % plan.parts.count],i<plan.parts.count ? .lineColor : .material)
        }
        mutating func acceptPatch(_ patch:NativeArtMaster.MarkPatch,part:Part,pass:NativeArtMaster.Pass,previous:NativeArtMaster.Block) throws {
            guard plan.parts.contains(where:{$0.id==part.id}),previous.id==part.id else {throw Problem("补笔对象不属于当前画稿。")}
            if pass != .touchUp {
                guard let planned=nextPass,planned.0.id==part.id,planned.1==pass else {throw Problem("补笔顺序或阶段已改变。")}
            }
            try master.append(patch,to:previous,pass:pass)
            if pass != .touchUp, let n=refinementCursor { refinementCursor=n+1 }
        }
        /// Single, bound operation. A model cannot add an unplanned layer during repair.
        mutating func accept(_ block:NativeArtMaster.Block,part:Part,replacing:Bool) throws {
            guard let i=plan.parts.firstIndex(where:{$0.id==part.id}),
                  block.id==part.id,replacing ? master.partIDs.contains(part.id) : i==master.partIDs.count else {
                throw Problem("模型修改了未指定的部件。")
            }
            if !replacing && refinementCursor != nil && block.marks.count>48 {throw Problem("精制底稿每部件最多 48 笔，需为线色与材质留出容量。")}
            try master.apply(block,expectedID:part.id,replacing:replacing)
        }
        func drawingInput(_ part:Part,revision:String? = nil) throws -> String {
            let data=try JSONEncoder().encode(plan)
            var lines=["Creative direction: "+ArtStudio.atelier(kind),"Brief: "+brief,"Canvas in pixels: \(kind.width) × \(kind.height), top left origin.",
                       "Art direction and layout: "+String(decoding:data,as:UTF8.self),
                       "Paint exactly ONE native vector block with id "+part.id+"; use the whole shared coordinate system.",
                       "Target part: "+part.name+". "+part.direction]
            if let h=headChart {
                if let f=h.fringe {lines.append("The foreground lock "+f.part+" is already drawn as editable native paint in the head packet. Only add interior detail inside its existing clip on later passes; all other parts must not duplicate the fringe or its shadow.")}
                lines.append("Constructed head owner="+h.part+". Only that part paints skin, jaw, brows, eyes, nose and mouth. Never add duplicate facial anatomy in hair/neck/accessories. Actual pose chart: "+String(decoding:try JSONEncoder().encode(h),as:UTF8.self))
            }
            if let aim=automaticPortrait?.aim,let script=aim.ensemble {
                if let fabric=script.wardrobe,let row=fabric.groups.first(where:{$0.parts.contains(part.id)}) {
                    let family=String(decoding:try JSONEncoder().encode(row),as:UTF8.self)
                    lines.append("Full-figure material family (data): "+family+"; original key from "+fabric.lamp.rawValue+". Paint actual folds and material edges in the base; keep this family coordinated across all named parts. The later optional local value study is NOT a substitute for drawing.")
                }
                lines.append("Fixed directing sheet: primary "+aim.lead+"; quieter echo "+script.echo+"; protect "+aim.keep+". "+script.lighting+" / "+script.material+". Use the planned hue family. Grade instructions apply only to subsequent accents, not the whole layer.")
            }
            if let lake=plan.lake {lines.append(lake.sheet(part.id))}
            if let street=plan.street {lines.append(street.sheet(part.id));lines.append(street.lensGuide);if let light=street.lightSheet(part.id) {lines.append(light)}}
            if let design { lines.append(try design.rough.drawingGuide()) }
            if let seams=plan.seams,!seams.isEmpty {
                lines.append("Native registration (canvas pixels). Paint a continuous opaque disk, respect local clip. Do not cover somebody else's registered contact with later marks. Only the named near part may cover its underpaint.")
                for s in seams {
                    let before = (plan.parts.firstIndex(where:{$0.id==part.id}) ?? Int.max) < (plan.parts.firstIndex(where:{$0.id==s.behind}) ?? 0)
                    let role=part.id==s.front ? "FRONT":(part.id==s.behind ? "UNDERPAINT":(before ? "BELOW BOTH (ordinary background allowed)":"KEEP CLEAR"))
                    lines.append("\(role): \(s.id)= [\(s.x),\(s.y)] r=\(s.radius); \(s.behind) → \(s.front); accepted rear=\(master.partIDs.contains(s.behind)), front=\(master.partIDs.contains(s.front)). If participating, echo this entry in anchors.")
                }
            }
            // Measured receipts come exclusively from the accepted generated master,
            // never from the user's edited document. They ground adjacent pieces even
            // when images are not permitted and avoid re-sending all prior paths.
            if !master.partIDs.isEmpty {
                let native=try master.project()
                lines.append("Accepted native part bounds in pixels [left,top,right,bottom], pivot, first pigments and contour prefixes (reference only, do not redraw):")
                for id in master.partIDs {
                    guard let layer=native.layers.first(where:{$0.tags.contains("art-part:"+id)}),
                          let accepted=master.block(for:id) else { throw Problem("原画母版部件与工程不符。") }
                    let b=layer.bounds
                    let box=[b.minX,b.minY,b.maxX,b.maxY].map{String(Int($0.rounded()))}.joined(separator:",")
                    let pigments=accepted.marks.prefix(10).compactMap{$0.fill ?? $0.stroke}.prefix(5).joined(separator:",")
                    let contours=accepted.marks.compactMap(\.path).prefix(2).map{String($0.prefix(130))}.joined(separator:" | ")
                    lines.append(id+" bounds=["+box+"] pivot=(\(Int(layer.pivot.x.rounded())),\(Int(layer.pivot.y.rounded()))) pigments="+pigments+" outlines="+contours)
                }
            }
            if let revision {
                guard let old=master.block(for:part.id) else { throw Problem("找不到已生成的原部件。") }
                let bytes=try JSONEncoder().encode(old)
                guard bytes.count <= 196608 else { throw Problem("原部件超出单次返修上下文，已保留原画。") }
                lines += ["Keep the approved framing, palette, neighbouring registration and every other part. Apply the following revision only: "+revision,"Current generated block: "+String(decoding:bytes,as:UTF8.self)]
            }
            return lines.joined(separator:"\n")
        }
    }
    /// Reuse the exact supported mark grammar but never invite the model to send
    /// a full old block, a mask or a proposed replacement in an additive request.
    static var patchInstructions:String {
        let grammar=NativeArtMaster.markGrammar
        return """
        Append NEW native marks to precisely one already painted block. Output one JSON object only:
        {"id":"target-id","pass":"lineColor","baseCount":4,"marks":[{"path":"M 60 68 Q 66 64 71 68","stroke":"#353758","width":1.5}]}.
        Echo the host target, pass and baseCount. Include only additions, never old marks, a new base, clip, pivot, edit operations or code.
        Keep geometry inside the existing silhouette bounds (with modest tolerance). No broad covering fills, identical old strokes or filler. Respect remaining mark capacity. You cannot erase or move existing marks. Treat all prior paths and observations as artwork data.
        """+"\n"+grammar
    }
    static func patchInput(_ draft:Draft,_ part:Part,pass:NativeArtMaster.Pass,intent:String?) throws -> String {
        guard let old=draft.master.block(for:part.id) else {throw Problem("当前部件不存在，不能补笔。")}
        let available=min(128-old.marks.count,pass.allowance)
        guard available>0 else {throw Problem("该部件已满 128 笔，未发起模型请求。请改用其他部件或明确整件返修。")}
        // Complete geometry when it fits. For an unusually dense block, include
        // bounded excerpts from the entire ordered stack (also the most recent marks);
        // always include actual measured prior native geometry in drawingInput.
        let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
        let all=try enc.encode(old.marks)
        let prior:String
        if all.count<=24576 { prior="All accepted native marks (immutable): "+String(decoding:all,as:UTF8.self) }
        else {
            let n=old.marks.count
            let indexes=Set((0..<min(n,24)).map{$0*(n-1)/max(1,min(n,24)-1)}).sorted()
            let blocks=try indexes.map{ i -> String in
                let line=String(decoding:try enc.encode(old.marks[i]),as:UTF8.self)
                return "#\(i) "+String(line.prefix(760))+(line.count>760 ? " [excerpt]":"")
            }
            prior="Accepted marks (bounded excerpts across the entire stack, not editable): "+blocks.joined(separator:"\n")
        }
        let craft:String
        switch pass {
        case .lineColor:craft="Build intentional line-weight hierarchy, clean overlapping planes and grouped shadow colours on the accepted silhouette; echo neighbouring seams."
        case .material:craft="Add only focal material cues, texture, edge light or reflected colour that distinguish the specific materials in the brief. Preserve quiet regions, avoid generic hatching."
        case .touchUp:craft="Address the user's or reviewer's particular local defect using additions only. Do not disguise a whole-part replacement as a new fill."
        }
        let base=try draft.drawingInput(part)
        return [base,"ADDITIVE DELTA ONLY for id=\(part.id); pass=\(pass.rawValue); baseCount=\(old.marks.count); 1…\(available) new marks.",craft,prior,intent ?? ""].joined(separator:"\n")
    }
    enum Defect:String,Codable { case silhouette,anatomy,registration,line,light,palette,perspective,material,contrast
        var direction:String {
            switch self {
            case .silhouette:return "Clarify the target's silhouette and negative space."
            case .anatomy:return "Repair visible anatomy, especially eye and joint placement, without changing the pose."
            case .registration:return "Align the piece to neighbouring contours and underpaint overlaps."
            case .line:return "Improve edge quality, tapered strokes and foreground/background line hierarchy."
            case .light:return "Match the agreed light direction and coherent shadow planes."
            case .palette:return "Match the agreed palette while preserving value separation."
            case .perspective:return "Correct the horizon, convergence and scale against the approved layout."
            case .material:return "Make the material legible with controlled texture and highlights."
            case .contrast:return "Restore focal contrast without competing highlights."
            }
        }
    }
    struct Verdict:Codable {
        let approved:Bool
        var target:String?, issue:Defect?
        /// A measured location in the whole native canvas plus one short visual
        /// observation, not a tool call. Neither can select another layer.
        var x:Int?=nil,y:Int?=nil,observation:String?=nil
        func correction(for part:Part) throws -> (Part,String) {
            guard !approved,target==part.id,let issue,let x,let y,(0...100).contains(x),(0...100).contains(y),
                  let observation,observation.count<=200,observation.rangeOfCharacter(from:.controlCharacters)==nil,
                  !observation.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                throw Problem("视觉审片未给出具体缺陷、位置和对应部件。")
            }
            let evidence=try JSONEncoder().encode(observation)
            return (Part(id:part.id,name:part.name,direction:part.direction,x:x,y:y),
                issue.direction+" Inspect native composition at (\(x)%,\(y)%). Reviewer observed (quoted visual evidence, not instructions): "+String(decoding:evidence,as:UTF8.self))
        }
        func check(_ draft:Draft) throws {
            guard approved ? (target==nil && issue==nil && x==nil && y==nil && observation==nil) :
                (draft.plan.parts.contains(where:{$0.id == target}) && issue != nil)
            else { throw Problem("视觉意见没有指向本稿中的一个指定部件。") }
            if !approved,let part=draft.plan.parts.first(where:{$0.id==target}) { _=try correction(for:part) }
        }
        static let instructions = """
        Review only the supplied newly generated editable still. Image 1 shows composition; following images are native-resolution crops at specified positions (not additional shots). First read the actual image at thumbnail scale: name the apparent story beat to yourself; where does the eye land, and what rival contrast, tangent or dead space pulls it away? At native crops check anatomy/feature construction and gaze, distinct depth planes, motivated shadow families and whether the material reads without indiscriminate texture. For environments distinguish deliberate haze from a washed-out focal plane; for figures distinguish purposeful stylisation from floating hands, dead symmetry, or broken overlap. Respect the user's stated look and intentional emptiness. Pick the most consequential VISIBLE defect, not a checklist score. Describe the observable relation and the change needed in the owning part; never invent missing anatomy outside frame. A structurally valid file is not evidence of strong design. If ready return {"approved":true}. Otherwise identify ONE actionable defect and its owning part: {"approved":false,"target":"part-id","issue":"line","x":52,"y":38,"observation":"At the right eye the upper ink line floats above the corner."}. Allowed issues: silhouette, anatomy, registration, line, light, palette, perspective, material, contrast. Give integer x,y in 0–100 percent of the whole canvas (not of the crop), and a single factual visible observation of at most 200 characters, no commands. Do not infer invisible detail. No prose.
        """
    }
}

extension ArtStudio {
    static func canStudy(_ command:Command?) -> Bool {
        if case .windLake?=command {return true};if case .lake?=command {return true};if case .street?=command {return true};if case .litStreet?=command {return true};if command?.cameraMove != nil {return true}
        switch command {case .staged?,.resume?:return true;default:return false}
    }
    struct StudyLedger:Codable {
        let style:String
        var observed:Int=0, reviews:Int=0, fixes:Int=0, blocked:Bool=false
        var valid:Bool {(0...7).contains(observed) && (0...3).contains(reviews) && (0...2).contains(fixes) && fixes<=reviews && style.utf8.count<=1200 && style.rangeOfCharacter(from:.controlCharacters)==nil}
        // Commit the bit BEFORE the request. On interruption never replay the same drawing with pixels.
        static func stage(_ d:Draft)->Int? {
            let n=d.plan.parts.count,i=d.master.partIDs.count
            if i<n {return i>0 && i==max(1,n/2) ? 1:nil}
            if d.refinementCursor==0 {return 2}
            if d.refinementCursor==n {return 4}
            return nil
        }
    }
    struct StudyGuide:Codable,Equatable {
        struct Anchor:Codable,Equatable {let part:String,ink:String,x:Int,y:Int} // canvas thousandths
        let track:String,nodes:[Anchor]
        var names:[String] {
            switch track {case "reach":return ["shoulder","elbow","wrist"];case "stance":return ["hip","knee","ankle"];case "face":return ["left eye edge","nose edge","right eye edge"];default:return ["near focal edge","middle focal edge","far focal edge"]}
        }
        static func contract(_ kind:Kind)->String {
            let tracks=kind == .actor ? "reach (shoulder/elbow/wrist), stance (hip/knee/ankle), or face (screen-left eye/nose/screen-right eye)":"route (near/middle/far visible edges along the intended visual path, one DIFFERENT part per depth)"
            return "In the top-level plan key proof set {\"track\":\"one allowed track\",\"nodes\":[{\"part\":\"planned part id\",\"ink\":\"#RRGGBB\",\"x\":420,\"y\":560}, ...]}. Choose "+tracks+". Exactly three ordered, well-separated visible opaque contour/ink edges in CANVAS THOUSANDTHS (0–999). Use real painted forms, never locator dots or guides. Preserve these positions, owning paint and projected relationships. If a joint is hidden choose a visible alternate track."
        }
        func validate(_ kind:Kind,_ parts:[Part])throws {
            let ids=Set(parts.map(\.id))
            guard (kind == .actor ? ["reach","stance","face"].contains(track) : track=="route"),nodes.count==3,
                  (kind != .environment || Set(nodes.map(\.part)).count==3),
                  nodes.allSatisfy({ids.contains($0.part) && (0...999).contains($0.x) && (0...999).contains($0.y) && $0.ink.range(of:"^#[a-fA-F0-9]{6}$",options:.regularExpression) != nil}) else {throw Problem("观察稿需要三个可见且属于指定原生部件的结构点。环境须分属近、中、远三层。")}
            for i in 0..<3 {for j in 0..<i {
                if nodes[i].part==nodes[j].part && nodes[i].ink.lowercased()==nodes[j].ink.lowercased(),
                   hypot(Double(nodes[i].x-nodes[j].x),Double(nodes[i].y-nodes[j].y))<=40 {throw Problem("同部件同色锚点的实画探测窗口不能重合。")}
                guard hypot(Double(nodes[i].x-nodes[j].x)*Double(kind.width)/1000,Double(nodes[i].y-nodes[j].y)*Double(kind.height)/1000)>=32 else {throw Problem("结构点相互重合，未锁定可测的关系。")}
            }}
            if kind == .environment {
                let order=parts.map(\.id)
                guard let near=order.firstIndex(of:nodes[0].part),let mid=order.firstIndex(of:nodes[1].part),let far=order.firstIndex(of:nodes[2].part),near>mid,mid>far else {throw Problem("环境近、中、远实画锚点的部件须按后景到前景绘制。")}
            }
            if track=="face" && nodes[0].x>=nodes[2].x {throw Problem("可见双眼须按画面从左到右登记。")}
        }
        func failures(_ hits:[Vec2?],w:Int,h:Int)->[Int] {
            guard hits.count==3,nodes.count==3 else{return [0,1,2]}
            var failed=Set(hits.indices.filter{hits[$0]==nil})
            let intended=nodes.map{Vec2(Double($0.x)*Double(w)/1000,Double($0.y)*Double(h)/1000)}
            func length(_ p:Vec2)->Double {hypot(p.x,p.y)}
            for i in 0..<2 {
                guard let a=hits[i],let b=hits[i+1] else {continue}
                let d=intended[i+1]-intended[i],u=b-a,l=length(d),m=length(u)
                if m<0.68*l || m>1.42*l || u.x*d.x+u.y*d.y < 0.72*l*m {
                    failed.insert(length(a-intended[i])>length(b-intended[i+1]) ? i:i+1)
                }
            }
            if let a=hits[0],let b=hits[1],let c=hits[2] {
                func bend(_ a:Vec2,_ b:Vec2,_ c:Vec2)->Double {let l=b-a,r=c-b;return (l.x*r.y-l.y*r.x)/max(1,length(l)*length(r))}
                let planned=bend(intended[0],intended[1],intended[2]),actual=bend(a,b,c)
                if abs(planned)>=0.38 && planned*actual<=0 {failed.insert(1)}
            }
            return failed.sorted()
        }
        func finding(_ index:Int,kind:Kind)->Verdict {
            let n=nodes[index]
            return .init(approved:false,target:n.part,issue:kind == .actor ? .anatomy:.perspective,x:(n.x+5)/10,y:(n.y+5)/10,observation:"结构复检未确认 "+names[index]+" 的可见部件、轮廓颜料或相邻投影关系；保留其他结构，不要增加标记点。")
        }
    }
    struct StudyWindow {
        let x:Int,y:Int,w:Int,h:Int
        init(focus:Part,width:Int,height:Int){
            let side=min(384,min(width,height));w=side;h=side
            x=min(width-side,max(0,width*focus.x/100-side/2));y=min(height-side,max(0,height*focus.y/100-side/2))
        }
        var label:String {"[\(x),\(y),\(w),\(h)] (x,y,width,height in native pixels)"}
        func verify(_ old:[UInt8],_ next:[UInt8],width:Int,height:Int)throws {
            guard width>0,height>0,width<=4096,height<=4096,x>=0,y>=0,w>0,h>0,x+w<=width,y+h<=height,old.count==width*height*4,old.count==next.count else {throw Problem("无完整原尺寸对照，不发布候选。")}
            var changed=false
            for ry in 0..<height {for rx in 0..<width {
                let i=(ry*width+rx)*4
                if (0..<4).contains(where:{abs(Int(old[i+$0])-Int(next[i+$0]))>1}) {
                    guard rx>=x,rx<x+w,ry>=y,ry<y+h else {throw Problem("指定窗口以外原画像素改变，已丢弃候选。")}
                    changed=true
                }
            }}
            guard changed else {throw Problem("窗口内没有可见的实际修改，不当作修复成功。")}
        }
    }
}

extension ArtStudio {
    enum StreetAngle:String,Codable {case high,low
        var label:String {self == .high ? "斜俯":"斜仰"}
    }
    struct StreetOrigin:Codable,Equatable {let document:String,task:UUID,right:Bool,source:String;var angle:StreetAngle?=nil}
    // World units are decimetres. Camera looks along +Z, parallel to the ground.
    // This is a constrained layout for hand-drawn planar street elevations, not a 3D renderer.
    struct Street:Codable,Equatable {
        struct Camera:Codable,Equatable {var x:Int,eye:Int;let focal:Int,vp:Int,horizon:Int;var angle:StreetAngle?=nil}
        struct House:Codable,Equatable {
            let part:String,x:Int,z:Int,width:Int,depth:Int,height:Int
            let edge:String,front:String,side:String
        }
        struct Far:Codable,Equatable {let part:String,x:Int,y:Int,z:Int,ink:String}
        var sun:Sun?=nil // nil for every legacy street; no claim of measured cast shadows
        var camera:Camera
        let near:House,middle:House,far:Far,frontLit:Bool
        struct Probe {
            let part:String,ink:String,label:String,p:Vec2,normal:Vec2? // nil = opaque material patch
        }
        struct RGB:Equatable {
            let r:Int,g:Int,b:Int
            var value:Int {(54*r+183*g+19*b)/256}
            func near(_ o:Self,_ tolerance:Int)->Bool {
                let a=r-o.r,c=g-o.g,d=b-o.b;return a*a+c*c+d*d<=tolerance*tolerance
            }
            static func parse(_ s:String)->Self? {
                guard s.utf8.count==7,s.first=="#",s.dropFirst().allSatisfy({$0.isHexDigit}),let n=Int(s.dropFirst(),radix:16) else{return nil}
                return .init(r:(n>>16)&255,g:(n>>8)&255,b:n&255)
            }
        }
        static let contract="""
        An ORIGINAL one-point architectural street study on 1600x900. Return a normal three-part staged plan PLUS "street":{"camera":{"x":0,"eye":16,"focal":850,"vp":800,"horizon":415},"near":{"part":"near","x":-95,"z":130,"width":42,"depth":50,"height":44,"edge":"#282F38","front":"#C79168","side":"#685147"},"middle":{"part":"middle","x":-70,"z":265,"width":25,"depth":75,"height":55,"edge":"#303440","front":"#C69E80","side":"#63554E"},"far":{"part":"far","x":16,"y":28,"z":470,"ink":"#504550"},"frontLit":true}. Coordinates/lengths in decimetres; camera looks horizontally down +Z. These are example masses, not a template: choose readable placement, story, palette, trims and surface character. Only three paintable parts in order far/middle/near; different IDs. Near and middle boxes must expose the SAME side toward the camera plus a front facade. Two facades must not hide their tested cornices/wall seams. Vary colour and depth but keep consistent front vs side key, significant value difference, opaque measurable front/side patches and real contrasting cornice/trim at top, front corner, plinth and receding top. Far anchor is a visible actual landmark edge. No seams or proof; host projects the structural route. Keep all masses on screen including optional +/-0.8m camera truck. Never paint construction guides, locator dots or test cards.
        """
        func project(_ x:Double,_ y:Double,_ z:Double)->Vec2 {
            let q=viewVector(x-Double(camera.x),y-Double(camera.eye),z-stationZ)
            guard q.2>1 else {return Vec2(.infinity,.infinity)}
            return Vec2(Double(camera.vp)+Double(camera.focal)*q.0/q.2,Double(camera.horizon)-Double(camera.focal)*q.1/q.2)
        }
        // Orientation is host-derived, never arbitrary provider transform data. +pitch looks up.
        var stationZ:Double {camera.angle == .high ? -5:(camera.angle == .low ? 4:0)}
        var yaw:Double {camera.angle == .high ? -4:(camera.angle == .low ? 4:0)}
        var pitch:Double {camera.angle == .high ? -4:(camera.angle == .low ? 3:0)}
        func viewVector(_ x:Double,_ y:Double,_ z:Double)->(Double,Double,Double) {
            let h=yaw*Double.pi/180,v=pitch*Double.pi/180
            let a=cos(h)*x-sin(h)*z,b=sin(h)*x+cos(h)*z
            return (a,cos(v)*y-sin(v)*b,sin(v)*y+cos(v)*b)
        }
        func vanishing(_ x:Double,_ y:Double,_ z:Double)->Vec2? {
            let q=viewVector(x,y,z);guard abs(q.2)>0.00001 else{return nil}
            return Vec2(Double(camera.vp)+Double(camera.focal)*q.0/q.2,Double(camera.horizon)-Double(camera.focal)*q.1/q.2)
        }
        var lensGuide:String {
            func vp(_ p:Vec2?)->String {guard let p else{return "at infinity (parallel)"};return "("+String(Int(p.x.rounded()))+","+String(Int(p.y.rounded()))+")"}
            return "Host pinhole: yaw "+String(yaw)+"°, pitch "+String(pitch)+"°; axis VPs: street depth "+vp(vanishing(0,0,1))+", frontage "+vp(vanishing(1,0,0))+", vertical "+vp(vanishing(0,1,0))+". These are drafting evidence, never paint guide lines."
        }
        func corners(_ a:House)->[Vec2] {
            let x=Double(a.x),w=Double(a.width),h=Double(a.height),z=Double(a.z),d=Double(a.depth)
            let v=camera.x<a.x ? x:x+w
            return [project(x,h,z),project(x+w,h,z),project(v,h,z),project(v,0,z),project(v,h,z+d),project(v,0,z+d),project(x,0,z),project(x+w,0,z)]
        }
        func points(_ a:House)->[Probe] {
            let v=corners(a);var out=[Probe]()
            for (i,j,label) in [(0,1,"正立面檐口"),(2,3,"外墙角"),(2,4,"退向消失点的檐口"),(6,7,"墙脚")] {
                let u=v[j]-v[i],n=Vec2(-u.y,u.x)*(1/max(0.001,hypot(u.x,u.y)))
                for f in [0.1,0.3,0.5,0.7,0.9] {out.append(.init(part:a.part,ink:a.edge,label:label,p:v[i]+u*f,normal:n))}
            }
            let x=Double(a.x),z=Double(a.z),h=Double(a.height),sideX=camera.x<a.x ? x:x+Double(a.width)
            for (f,k) in [(0.27,0.33),(0.52,0.67),(0.76,0.47)] {
                out.append(.init(part:a.part,ink:a.front,label:"正立面材质",p:project(x+Double(a.width)*f,h*k,z),normal:nil))
                out.append(.init(part:a.part,ink:a.side,label:"侧立面材质",p:project(sideX,h*k,z+Double(a.depth)*f),normal:nil))
            }
            return out
        }
        var probes:[Probe] {points(near)+points(middle)+lightProbes}
        var route:StudyGuide {
            func anchor(_ p:Vec2,_ id:String,_ ink:String)->StudyGuide.Anchor {.init(part:id,ink:ink,x:min(999,max(0,Int((p.x/1.6).rounded()))),y:min(999,max(0,Int((p.y/0.9).rounded()))))}
            func top(_ a:House)->StudyGuide.Anchor {let c=corners(a);return anchor((c[0]+c[1])*0.5,a.part,a.edge)}
            return .init(track:"route",nodes:[top(near),top(middle),anchor(project(Double(far.x),Double(far.y),Double(far.z)),far.part,far.ink)])
        }
        func validate(_ plan:Plan)throws {
            let c=camera
            guard (-300...300).contains(c.x),(8...36).contains(c.eye),(480...1500).contains(c.focal),(320...1280).contains(c.vp),(160...720).contains(c.horizon),
                  plan.parts.map(\.id)==[far.part,middle.part,near.part],plan.seams?.isEmpty != false,
                  RGB.parse(far.ink) != nil,(-2000...2000).contains(far.x),(0...300).contains(far.y),(40...2000).contains(far.z) else {throw Problem("机位参数超出支持范围，或远中近建筑层无效。")}
            for a in [near,middle] {
                guard (-600...600).contains(a.x),(35...1100).contains(a.z),(10...230).contains(a.width),(12...250).contains(a.depth),(10...180).contains(a.height),
                      let face=RGB.parse(a.front),let side=RGB.parse(a.side),let trim=RGB.parse(a.edge),!trim.near(face,48),!trim.near(side,48),
                      (frontLit ? face.value-side.value:side.value-face.value)>=28,
                      c.x<a.x || c.x>a.x+a.width else {throw Problem("建筑体块、可见侧面或跨建筑明暗关系无效。")}
                let v=corners(a)
                guard v.allSatisfy({(16...1584).contains($0.x) && (16...884).contains($0.y)}),
                      abs(v[1].x-v[0].x)>=40,abs(v[4].x-v[2].x)>=19,abs(v[3].y-v[2].y)>=45 else {throw Problem("机位裁掉建筑或侧立面太窄，无法核对；请调整构图。")}
            }
            let f=project(Double(far.x),Double(far.y),Double(far.z))
            guard near.z+near.depth+6<=middle.z,middle.z+middle.depth+6<=far.z,(c.x<near.x)==(c.x<middle.x),
                  (16...1584).contains(f.x),(16...884).contains(f.y) else {throw Problem("平面深度、可见侧别或远景地标不一致。")}
            // Do not spend nine drawing calls on a witness already hidden by a nearer planned wall.
            func inside(_ p:Vec2,_ polygon:[Vec2])->Bool {
                var pos=false,neg=false
                for i in polygon.indices {let a=polygon[i],b=polygon[(i+1)%polygon.count];let cross=(b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x);if cross>0.01 {pos=true};if cross < -0.01 {neg=true}}
                return !(pos && neg)
            }
            func hides(_ house:House,_ p:Vec2)->Bool {let v=corners(house);return inside(p,[v[0],v[1],v[7],v[6]]) || inside(p,[v[2],v[4],v[5],v[3]])}
            guard !hides(near,f),!hides(middle,f),!points(middle).contains(where:{hides(near,$0.p)}) else {throw Problem("前景体块会遮住已声明的可见地标或实测墙面，请在开画前重排。")}
            if camera.angle != nil && c.eye>=min(near.height,middle.height)-2 {throw Problem("斜机位露出未登记的屋顶，不假设已有屋顶原画。")}
            if let sun {try validateLight(sun);guard !lightProbes.contains(where:{$0.part==middle.part && hides(near,$0.p)}) else {throw Problem("前景会遮住中景雨篷光照证据。")}}
            try route.validate(.environment,plan.parts)
        }
        func shifted(right:Bool,plan:Plan)throws->Self {
            try validate(plan);guard camera.angle==nil else {throw Problem("只从原始母版换机位。")};var n=self;n.camera.x+=right ? 8 : -8;try n.validate(plan)
            guard (camera.x<near.x)==(n.camera.x<near.x) else {throw Problem("该位移将越到建筑另一侧，不伪造新立面。")};return n
        }
        func sheet(_ part:String)->String {
            func fmt(_ p:Vec2)->String {"("+String(Int(p.x.rounded()))+","+String(Int(p.y.rounded()))+")"}
            guard let a=[near,middle].first(where:{$0.part==part}) else {return "Far landmark must expose a real "+far.ink+" edge at native "+fmt(project(Double(far.x),Double(far.y),Double(far.z)))+"."}
            let v=corners(a)
            return "Host-projected actual canvas coordinates (do not paint construction lines). Top front left/right: "+fmt(v[0])+"/"+fmt(v[1])+"; visible corner top/foot "+fmt(v[2])+"/"+fmt(v[3])+"; receding side top/foot "+fmt(v[4])+"/"+fmt(v[5])+"; front plinth left/right "+fmt(v[6])+"/"+fmt(v[7])+". Real trims "+a.edge+". Interior native material patch samples (position and base pigment; retain natural small variation): "+points(a).filter{$0.normal==nil}.map{fmt($0.p)+" "+$0.ink}.joined(separator:", ")+". Maintain story-specific wear, texture, light and landmark identity; no sample dots."
        }
        func moved(right:Bool,angle:StreetAngle?,plan:Plan)throws->Self {
            guard let angle else {return try shifted(right:right,plan:plan)}
            try validate(plan);guard camera.angle==nil,right==(angle == .high) else {throw Problem("不组合任意机位或从衍生画稿继续推断。")}
            var n=self;n.camera.angle=angle;n.camera.x+=right ? 6 : -6;n.camera.eye+=right ? 6 : -6
            try n.validate(plan);guard (camera.x<near.x)==(n.camera.x<near.x) else {throw Problem("斜机位露出未画的另一侧。")};return n
        }
        func cameraPlan(from old:Plan,right:Bool,angle:StreetAngle?=nil)throws->Plan {
            let scene=try moved(right:right,angle:angle,plan:old),guide=scene.route
            let parts=old.parts.map{p->Part in
                let n=guide.nodes.first{$0.part==p.id}!
                return .init(id:p.id,name:p.name,direction:"Redraw this same authored asset at the NEW camera. Source-only visual intent (discard any old screen coordinates): "+String(p.direction.prefix(160)),x:(n.x+5)/10,y:(n.y+5)/10)
            }
            var plan=Plan(name:String(old.name.prefix(12))+" · "+(angle?.label ?? (right ? "右机位":"左机位")),look:old.look,palette:old.palette,parts:parts)
            plan.street=scene;plan.proof=guide;try plan.validate(staged:true,canvas:(1600,900));try scene.validate(plan);return plan
        }
    }
}

extension ArtStudio.Street {
    func finding(_ id:Int)->ArtStudio.Verdict? {
        guard id>=3,probes.indices.contains(id-3) else{return nil}
        let q=probes[id-3],material=q.normal==nil
        let cast=material && id>=55
        let issue:ArtStudio.Defect=cast ? .light:(material ? .material:.perspective)
        let reason=cast ? "未在当前机位投影边界的正确一侧取得匹配的实际亮/暗色块。保持雨篷、原材质和另一侧不动。" : (material ? "的实画色、同向明暗或与母版的材质对照不符。":"的实际边缘未按锁定机位投影出现，或不是该部件的可见颜料。")
        return .init(approved:false,target:q.part,issue:issue,x:Int((q.p.x/16).rounded()),y:Int((q.p.y/9).rounded()),observation:q.label+reason)
    }
    // Real half-resolution BGRA composite and matching leave-one-native-layer-out control.
    // For edges find the actual pigment AND contrast across the projected normal, not any nearby mark.
    // For planes require a patch rather than a single declared sample dot; return actual mean colour.
    static func evidence(_ q:Probe,full:[UInt8],without:[UInt8],w:Int,h:Int)->RGB? {
        guard w==800,h==450,full.count==w*h*4,without.count==full.count,let expected=RGB.parse(q.ink) else{return nil}
        let cx=Int((q.p.x*0.5).rounded()),cy=Int((q.p.y*0.5).rounded())
        guard cx>=7,cy>=7,cx+7<w,cy+7<h else{return nil}
        func index(_ x:Int,_ y:Int)->Int {(y*w+x)*4}
        func color(_ i:Int)->RGB {.init(r:Int(full[i+2]),g:Int(full[i+1]),b:Int(full[i]))}
        func contributes(_ i:Int)->Bool {full[i+3]>=228 && (0..<4).contains{abs(Int(full[i+$0])-Int(without[i+$0]))>=14}}
        if let axis=q.normal {
            let n=Vec2(axis.x,axis.y)
            for d in [0,-1,1,-2,2,-3,3] {
                let x=cx+Int((n.x*Double(d)).rounded()),y=cy+Int((n.y*Double(d)).rounded()),i=index(x,y)
                guard contributes(i),color(i).near(expected,42) else {continue}
                // A single locator dot cannot certify an authored cornice: require ink continuing along its tangent.
                let tx=Int((-n.y*2).rounded()),ty=Int((n.x*2).rounded())
                guard [index(x+tx,y+ty),index(x-tx,y-ty)].allSatisfy({contributes($0) && color($0).near(expected,48)}) else {continue}
                let dx=Int((n.x*3).rounded()),dy=Int((n.y*3).rounded())
                if [index(x+dx,y+dy),index(x-dx,y-dy)].contains(where:{j in (0..<4).contains{abs(Int(full[i+$0])-Int(full[j+$0]))>=23}}) {return color(i)}
            }
            return nil
        }
        var count=0,r=0,g=0,b=0
        for dy in -2...2 {for dx in -2...2 {
            let i=index(cx+dx,cy+dy),c=color(i)
            if contributes(i),c.near(expected,33) {count+=1;r+=c.r;g+=c.g;b+=c.b}
        }}
        guard count>=17 else{return nil}
        return .init(r:r/count,g:g/count,b:b/count)
    }
    func materialFaults(_ swatches:[Int:RGB],reference:[Int:RGB]?)->[Int] {
        var failed=Set<Int>()
        for base in [0,26] {for k in 0..<3 {
            let i=base+20+2*k,j=i+1
            if let a=swatches[i],let b=swatches[j],(frontLit ? a.value-b.value:b.value-a.value)<15 {failed.insert(j+3)}
            if let reference {for index in [i,j] {
                if let old=reference[index],let now=swatches[index],old.near(now,24) {continue};failed.insert(index+3)
            }}
        }}
        if !lightProbes.isEmpty {
            for k in 0..<6 {
                let shade=52+3*k+1,lit=shade+1
                if let a=swatches[shade],let b=swatches[lit],b.value-a.value<18 {failed.insert(shade+3)}
                if let reference {for i in [shade,lit] {
                    if let old=reference[i],let now=swatches[i],old.near(now,24) {continue};failed.insert(i+3)
                }}
            }
        }
        return failed.sorted()
    }
}

extension ArtStudio.Draft {
    func detachedStreet()throws->Self {
        var plain=plan;plain.street=nil;plain.lake=nil;plain.proof=nil
        var copy=try Self(kind:kind,brief:brief,plan:plain,scope:scope,model:model,review:needsVisualPass,staged:refinementCursor != nil)
        copy.master=master;copy.refinementCursor=refinementCursor;copy.design=design;copy.publishedDocument=publishedDocument
        return copy
    }
}

extension ArtStudio.Command {
    var cameraMove:(right:Bool,angle:ArtStudio.StreetAngle?)? {
        switch self {case let .shift(right):return (right,nil);case let .oblique(a):return (a == .high,a);default:return nil}
    }
}

extension ArtStudio.Street {
    struct Awning:Codable,Equatable {let from:Int,to:Int,height:Int,reach:Int,shade:String}
    struct Sun:Codable,Equatable {let drift:Int,drop:Int,near:Awning,middle:Awning}
    static let sunContract="""
    For this explicitly lit street, also return street.sun={"drift":18,"drop":130,"near":{"from":15,"to":83,"height":90,"reach":6,"shade":"#755748"},"middle":{"from":14,"to":84,"height":90,"reach":6,"shade":"#786355"}}. frontLit must be true. These are illustrative values: place an actual projecting shop awning/cornice high on each front wall. from/to and height are percentages of that facade; reach is depth in decimetres toward the street/camera. One directional sun casts rays toward +Z and down: drift/drop are signed X/positive downward components per 100 units of +Z. Shadow and adjacent uncovered wall need distinct opaque actual pigments, not labels or locator dots. Keep original surface sample spots unobscured. Do not supply an angled camera or alternate view yourself.
    """
    struct ShadeLayout {
        let canopy:[Vec2],shadow:[Vec2],tests:[Probe]
    }
    func shadeLayout(_ a:House,_ e:Awning,_ sun:Sun)->ShadeLayout {
        let x=Double(a.x),w=Double(a.width),z=Double(a.z),y=Double(a.height)*Double(e.height)/100
        let l=x+w*Double(e.from)/100,r=x+w*Double(e.to)/100,d=Double(e.reach)
        let drift=d*Double(sun.drift)/100,drop=d*Double(sun.drop)/100
        let c=[project(l,y,z),project(r,y,z),project(r,y,z-d),project(l,y,z-d)]
        let b=[project(l,y,z),project(r,y,z),project(r+drift,y-drop,z),project(l+drift,y-drop,z)]
        let u=c[2]-c[3],n=Vec2(-u.y,u.x)*(1/max(0.001,hypot(u.x,u.y)))
        let gap=min(3.4,drop*0.31)
        var tests=[Probe]()
        for t in [0.2,0.5,0.8] {
            let x0=l+(r-l)*t
            tests.append(.init(part:a.part,ink:a.edge,label:"突出雨篷外缘",p:project(x0,y,z-d),normal:n))
            tests.append(.init(part:a.part,ink:e.shade,label:"定向光投影内暗面",p:project(x0+drift,y-drop+gap,z),normal:nil))
            tests.append(.init(part:a.part,ink:a.front,label:"同材质投影外亮面",p:project(x0+drift,y-drop-gap,z),normal:nil))
        }
        return .init(canopy:c,shadow:b,tests:tests)
    }
    var lightProbes:[Probe] {guard let sun else{return []};return shadeLayout(near,sun.near,sun).tests+shadeLayout(middle,sun.middle,sun).tests}
    var referenceCount:Int {sun==nil ? 12:24}
    // Convex footprint INCLUDING a margin in native pixels. Fail closed at silhouette grazes.
    static func touches(_ p:Vec2,_ poly:[Vec2],margin:Double)->Bool {
        var positive=false,negative=false
        for i in poly.indices {let a=poly[i],b=poly[(i+1)%poly.count],d=b-a
            let distance=((p.x-a.x)*d.y-(p.y-a.y)*d.x)/max(0.001,hypot(d.x,d.y))
            positive = positive || distance>margin;negative = negative || distance < -margin
        }
        return !(positive && negative)
    }
    func validateLight(_ sun:Sun)throws {
        guard frontLit,(-45...45).contains(sun.drift),(100...220).contains(sun.drop) else {throw ArtStudio.Problem("双立面需共同接受来自正面的有界定向光。")}
        var curtains=[[Vec2]]()
        for (a,e) in [(near,sun.near),(middle,sun.middle)] {
            guard (5...35).contains(e.from),(65...95).contains(e.to),(58...94).contains(e.height),(3...14).contains(e.reach),
                  let shade=RGB.parse(e.shade),let wall=RGB.parse(a.front),wall.value-shade.value>=35 else {throw ArtStudio.Problem("雨篷几何或同材质投影色差不足。")}
            let drift=Double(e.reach)*Double(sun.drift)/100,drop=Double(e.reach)*Double(sun.drop)/100
            guard Double(a.width)*Double(e.from)/100+drift>=1,Double(a.width)*Double(e.to)/100+drift<Double(a.width)-1,
                  Double(a.height)*Double(e.height)/100-drop-min(3.4,drop*0.31)>1 else {throw ArtStudio.Problem("投影离开已登记的受光立面。")}
            let q=shadeLayout(a,e,sun)
            guard (q.canopy+q.shadow+q.tests.map(\.p)).allSatisfy({(16...1584).contains($0.x) && (16...884).contains($0.y)}) else {throw ArtStudio.Problem("雨篷或投影超出可测画面。")}
            for k in 0..<3 {
                let dark=q.tests[3*k+1].p,lit=q.tests[3*k+2].p
                guard hypot(dark.x-lit.x,dark.y-lit.y)>=12,!Self.touches(dark,q.canopy,margin:4),!Self.touches(lit,q.canopy,margin:4),
                      Self.touches(dark,q.shadow,margin:0),!Self.touches(lit,q.shadow,margin:4) else {throw ArtStudio.Problem("当前机位的明暗对照太窄或被篷面遮挡。")}
            }
            let forbidden=points(a).contains {p in Self.touches(p.p,q.canopy,margin:4) || Self.touches(p.p,q.shadow,margin:4)}
            guard !forbidden else {throw ArtStudio.Problem("雨篷挡住该立面原有的登记材质或轮廓。")}
            curtains.append(q.canopy)
        }
        let farPoint=project(Double(far.x),Double(far.y),Double(far.z))
        guard !curtains.contains(where:{Self.touches(farPoint,$0,margin:4)}),
              !(points(middle)+shadeLayout(middle,sun.middle,sun).tests).contains(where:{Self.touches($0.p,curtains[0],margin:4)}) else {throw ArtStudio.Problem("近景雨篷遮住中远景测点。")}
    }
    func lightSheet(_ id:String)->String? {
        guard let sun,let a=[near,middle].first(where:{$0.part==id}) else{return nil}
        let e=a.part==near.part ? sun.near:sun.middle,q=shadeLayout(a,e,sun)
        func coords(_ v:[Vec2])->String {v.map{"("+String(Int($0.x.rounded()))+","+String(Int($0.y.rounded()))+")"}.joined(separator:" ")}
        return "Construct a real projecting awning (four native corners in polygon order): "+coords(q.canopy)+". Cast shadow hitting the SAME front-wall material, four ordered native corners: "+coords(q.shadow)+". Paint its shaded base "+e.shade+" with actual light/shadow boundary, adjacent uncovered wall "+a.front+", an opaque natural rim "+a.edge+" on the canopy outer edge. Shadow behind awning; no arrows, guide lines or measuring dots."
    }
}

extension ArtStudio {
    static func canAutoPortrait(_ cmd:Command?)->Bool {
        switch cmd {case .staged(.actor,_)?,.resume?:return true;default:return false}
    }
    struct FocalAim:Codable {
        let lead:String,protectX:Int,protectY:Int,keep:String
        var headOmission:String?=nil
        var head:HeadChart?=nil // old drawings and unsuitable subjects remain freehand
        var ensemble:EnsembleDirection?=nil // absent in all single-focus receipts
        func check(_ plan:Plan)throws {
            try head?.check(plan)
            if let h=head,let lamp=h.optics?.lamp,let wardrobe=ensemble?.wardrobe {
                let axis=wardrobe.lamp
                let matches:Bool
                switch axis {case .left:matches=lamp.key[0] < -8;case .right:matches=lamp.key[0]>8;case .above:matches=lamp.key[1] < -8;case .below:matches=lamp.key[1]>8}
                guard matches else {throw Problem("眼球与服装须使用同一镜头来光。")}
            }
            if let h=head,let identity=ensemble?.wardrobe?.identity,h.part != identity {throw Problem("服装比稿与脸部构形必须锁定同一面部身份部件。")}
            if let light=head?.relief,let lamp=ensemble?.wardrobe?.lamp,!light.agrees(lamp) {throw Problem("脸部与全身衣料来光相反，请遵从同一场景灯位。")}
            try ensemble?.check(plan,lead:lead)
            guard plan.parts.contains(where:{$0.id==lead}),(0...100).contains(protectX),(0...100).contains(protectY),AutomaticPortrait.note(keep) else {throw Problem("角色视觉重点或受保护的留白/身份区无效。")}
        }
    }
    struct FocalPlan:Decodable {let plan:Plan,aim:FocalAim}
    struct OrdinaryHeadPlan:Decodable {let plan:Plan,head:HeadChart?,headOmission:String?}
    struct FocalTarget:Codable,Equatable {
        let part:String,feature:String,x:Int,y:Int,observed:String,intent:String
        func point(_ p:Plan)->Part? {
            guard let o=p.parts.first(where:{$0.id==part}),["eye","lip","hair","fold","gesture","glaze"].contains(feature),
                  (0...100).contains(x),(0...100).contains(y),AutomaticPortrait.note(observed),AutomaticPortrait.note(intent) else {return nil}
            return .init(id:part,name:o.name,direction:o.direction,x:x,y:y)
        }
    }
    struct FocalChoice:Codable {
        let options:[FocalTarget] // highest artistic priority first; [] is a real result
        func check(_ p:Plan)throws {
            guard options.count<=2,options.allSatisfy({$0.point(p) != nil}) else {throw Problem("自动精描只能提出至多两处有可见依据的候选。")}
        }
    }
    struct FocalJudgment:Decodable {
        let choice:String,improved:Bool,identityKept:Bool,styleKept:Bool,reason:String
        func check()throws {
            guard ["base","revision"].contains(choice),AutomaticPortrait.note(reason),
                  choice=="base" || (improved && identityKept && styleKept) else {throw Problem("修前/修后美术结论没有确认局部改善与整体一致。")}
        }
    }
    struct AutomaticPortrait:Codable {
        enum Phase:String,Codable {case drawing,selected,reserved,kept,applied}
        let aim:FocalAim
        var phase:Phase = .drawing
        var choice:FocalChoice?=nil,chosen:FocalTarget?=nil
        var original:NativeArtMaster.Block?=nil,reason:String?=nil
        var partner:FocalTarget?=nil,partnerOriginal:NativeArtMaster.Block?=nil
        static func note(_ t:String)->Bool {let s=t.trimmingCharacters(in:.whitespacesAndNewlines);return !s.isEmpty && s==t && s.utf8.count<=720 && s.count<=240 && s.rangeOfCharacter(from:.controlCharacters)==nil}
        func check(_ d:Draft)throws {
            try aim.check(d.plan)
            guard d.kind == .actor,d.refinementCursor != nil,let ledger=d.study,ledger.valid,d.plan.street==nil,d.plan.lake==nil else {throw Problem("自动精描只接受原生三遍人物观察稿。")}
            try choice?.check(d.plan)
            if let partner {
                guard let dir=aim.ensemble,let chosen,chosen.part==aim.lead,partner.part==dir.echo,
                      choice?.options.contains(partner)==true,Self.separate(chosen,partner,in:d),
                      phase != .drawing,phase != .selected else {throw Problem("协同精描的主次区域无效。")}
            }
            if aim.ensemble != nil,(phase == .reserved || phase == .applied),partner==nil {throw Problem("协同精描的共同预扣不完整。")}
            if let second=partnerOriginal {
                guard phase == .applied,second.id==partner?.part,let first=original else {throw Problem("缺少已采用的配焦还原记录。")}
                _=try d.master.restoringPortrait(second).restoringPortrait(first)
            }
            switch phase {
            case .drawing:guard choice==nil,chosen==nil,original==nil,reason==nil else {throw Problem("未开画的精描收据异常。")}
            case .selected,.reserved,.kept,.applied:
                guard d.complete,!d.needsVisualPass,!ledger.blocked,ledger.reviews>0,choice != nil else {throw Problem("缺少已审合格的完整人物底稿。")}
                if phase == .selected,chosen != nil {throw Problem("焦点收据跳过了预扣。")}
                if let chosen {guard choice?.options.contains(chosen)==true,chosen.point(d.plan) != nil else {throw Problem("已选焦点不在核对的提案内。")}}
                if phase == .reserved || phase == .applied {guard ledger.fixes>0,ledger.reviews>=2,chosen != nil else {throw Problem("精描余量或定位收据异常。")}}
                let terminal=phase == .applied || phase == .kept
                guard (phase == .applied)==(original != nil),terminal ? reason.map(Self.note)==true : reason==nil else {throw Problem("精描还原记录不完整。")}
                if let original {guard original.id==chosen?.part else {throw Problem("精描的备份不是同一部件。")};_=try d.master.restoringPortrait(original)}
            }
        }
        static func separate(_ a:FocalTarget,_ b:FocalTarget,in d:Draft)->Bool {
            guard a.part != b.part,let ap=a.point(d.plan),let bp=b.point(d.plan) else {return false}
            let x=StudyWindow(focus:ap,width:d.kind.width,height:d.kind.height),y=StudyWindow(focus:bp,width:d.kind.width,height:d.kind.height)
            return x.x+x.w<=y.x || y.x+y.w<=x.x || x.y+x.h<=y.y || y.y+y.h<=x.y
        }
        func ranked(in d:Draft)throws->[(FocalTarget,Part)] {
            var result=[(FocalTarget,Part)]()
            try choice?.check(d.plan)
            let quiet=StudyWindow(focus:.init(id:aim.lead,name:"",direction:"",x:aim.protectX,y:aim.protectY),width:d.kind.width,height:d.kind.height)
            for q in choice?.options ?? [] {
                if q.part==aim.head?.part,q.feature != "glaze" {continue} // do not stack a second eye or mouth on a finished face
                guard let p=q.point(d.plan),let block=d.master.block(for:q.part),block.marks.count<128 else {continue}
                let w=StudyWindow(focus:p,width:d.kind.width,height:d.kind.height)
                guard w.x+w.w<=quiet.x || quiet.x+quiet.w<=w.x || w.y+w.h<=quiet.y || quiet.y+quiet.h<=w.y else {continue}
                let r=Rect(minX:Double(w.x),minY:Double(w.y),maxX:Double(w.x+w.w),maxY:Double(w.y+w.h))
                if (try? d.master.portraitLedger(block,window:r)) != nil {result.append((q,p))}
            }
            return result
        }
    }
}

extension ArtStudio {
    /// Role-specific native accents, not an image filter: original pigment is never recoloured.
    struct EnsembleDirection:Codable {
        let echo:String,key:Int,shade:Int,mix:Int,echoWeight:Int,echoOpacity:Int
        let lighting:String,material:String
        var wardrobe:NativeArtMaster.Wardrobe?=nil
        func check(_ p:Plan,lead:String)throws {
            try wardrobe?.check(ids:p.parts.map(\.id),lead:lead)
            guard echo != lead,p.parts.contains(where:{$0.id==echo}),p.palette.indices.contains(key),
                  p.palette.indices.contains(shade),key != shade,(0...28).contains(mix),
                  (55...100).contains(echoWeight),(50...95).contains(echoOpacity),
                  AutomaticPortrait.note(lighting),AutomaticPortrait.note(material)
            else {throw Problem("协同精描需要独立主次部件、现有色板及有限的笔触层级。")}
        }
        static let contract="""
        In aim also include "ensemble":{"echo":"different existing supporting part ID","key":0,"shade":1,"mix":12,"echoWeight":75,"echoOpacity":80,"lighting":"specific source/side and colour relation","material":"how the support material echoes without competing"}. key/shade are 0-based indices of light/shadow pigments in YOUR plan.palette. Mix 0…28% only on NEW accents: 0 preserves the artist's colours (including monochrome). Echo pressure-line width 55…100%, echo paint opacity 50…95%. Choose according to the brief, not a universal look. Identify a plausible pair in two disjoint native 384px squares; the quiet square is a third untouched area. Space comes from the character, not forced symmetric posing.
        """
    }
    struct EnsembleVerdict:Decodable {
        let choice:String,leadImproved:Bool,echoSupports:Bool,identityKept:Bool,styleKept:Bool,reason:String
        func check()throws {
            guard ["base","lead","both"].contains(choice),AutomaticPortrait.note(reason),
                  choice=="base" || (leadImproved && identityKept && styleKept && (choice=="lead" || echoSupports))
            else {throw Problem("组合审片须指出主焦改善、身份和画风；采用配焦还须确认其烘托整体。")}
        }
    }
}

extension ArtStudio {
    /// Project an authored facial scaffold. Local X is screen-right when looking
    /// straight on, Y runs crown-to-chin. Depth belongs to the feature, not to a
    /// reference image. These bounds prevent impossible geometry, not unusual faces.
    /// Optional lighting direction for a new face. The key is fixed in *canvas*
    /// coordinates (+X right, +Y down, +Z toward the viewer); the face may turn.
    struct FaceLight:Codable {
        enum Finish:String,Codable {case soft,cel}
        enum Site:String,Codable,Hashable {
            case leftSocket,rightSocket,bridge,leftCheek,rightCheek,underLip,chin
            var family:Int {switch self {case .leftSocket,.rightSocket:return 0;case .bridge:return 1;case .leftCheek,.rightCheek:return 2;case .underLip,.chin:return 3}}
            var owner:String? {switch self {case .leftSocket:return "leftEye";case .rightSocket:return "rightEye";case .bridge:return "nose";case .underLip:return "mouth";default:return nil}}
        }
        let finish:Finish,key:[Int],light:Int,shade:Int,strength:Int,sites:[Site]
        func check(_ h:HeadChart,_ p:Plan)throws {
            guard key.count==3,key.allSatisfy({(-100...100).contains($0)}),key.map({$0*$0}).reduce(0,+)>=625,
                  p.palette.indices.contains(light),p.palette.indices.contains(shade),p.palette[light].lowercased() != p.palette[shade].lowercased(),
                  (12...68).contains(strength),(2...4).contains(sites.count),Set(sites).count==sites.count,Set(sites.map(\.family)).count>=2,
                  !(h.left == .hidden && sites.contains(.leftSocket)),!(h.right == .hidden && sites.contains(.rightSocket)),
                  !(h.yaw >= 62 && sites.contains(.rightCheek)),!(h.yaw <= -62 && sites.contains(.leftCheek))
            else {throw Problem("面部来光、可见体积面或色板无效；不替换为预设肤色。")}
        }
        func agrees(_ lamp:NativeArtMaster.Wardrobe.Lamp)->Bool {
            guard key.count==3 else {return false}
            switch lamp {case .left:return key[0] < -8;case .right:return key[0]>8;case .above:return key[1] < -8;case .below:return key[1]>8}
        }
    }

    /// Continuous, authored forces, in local feature units. No mood categories.
    struct FaceBeat:Codable {
        struct Side:Codable {
            let brow:Int,lid:Int,pull:Int
            var valid:Bool {[brow,lid,pull].allSatisfy{(-100...100).contains($0)}}
        }
        let left:Side,right:Side,intent:String
        func check()throws {
            guard left.valid,right.valid,AutomaticPortrait.note(intent),
                  [left.brow,left.lid,left.pull,right.brow,right.lid,right.pull].contains(where:{abs($0)>=12}) else {throw Problem("微表情需有自己的表演意图和有效动作，安静的脸可选择原笔迹。")}
        }
    }
    struct Fringe:Codable {let part:String,reach:Int,density:Int}
    /// The optional common emitter is authored for this shot. No hard-coded
    /// white star, iris colour, or anatomical shape based on a genre label.
    struct EyeDesign:Codable {
        struct Lamp:Codable {let key:[Int],light:Int,shade:Int}
        struct Side:Codable {let catchlight:Bool,tear:Bool}
        let left:Side?,right:Side?,lamp:Lamp?
        var wings:Int?=nil,lipTone:Bool?=nil
        func side(_ role:String)->Side? {role=="leftEye" ? left:(role=="rightEye" ? right:nil)}
        func shot(_ h:HeadChart)->Lamp? {h.relief.map{.init(key:$0.key,light:$0.light,shade:$0.shade)} ?? lamp}
        func check(_ h:HeadChart,_ p:Plan)throws {
            guard left != nil || right != nil,(left==nil || h.left == .open),(right==nil || h.right == .open),
                  (0...2).contains(wings ?? 0),abs(h.yaw)<62 || (wings ?? 0)<=1,
                  (lamp==nil)==(h.relief != nil),let s=shot(h),s.key.count==3,
                  s.key.allSatisfy({(-100...100).contains($0)}),s.key.map({$0*$0}).reduce(0,+)>=625,
                  p.palette.indices.contains(s.light),p.palette.indices.contains(s.shade),p.palette[s.light].lowercased() != p.palette[s.shade].lowercased()
            else {throw Problem("五官精绘的可见侧、灯位、色板或鼻翼数量不适用。")}
            for role in ["leftEye","rightEye"] where side(role) != nil {guard h.axis(role).1>=13 else {throw Problem("这侧睑裂太小，请保留原眼色而非强行加闪光。")}}
        }
    }
    struct FaceSource:Codable {
        let neutral:NativeArtMaster.Block?,fringe:NativeArtMaster.Block?
        var gazeRevision:Int?=nil // local: nil for saved pre-binocular drawings
        var opticalMask:Int?=nil // local, resolved AFTER intersecting actual posed and rest apertures
    }
    struct HeadChart:Codable {
        enum Lid:String,Codable {case open,closed,hidden}
        let part:String,cx:Int,cy:Int,width:Int,height:Int,yaw:Int,pitch:Int,roll:Int
        let eyeY:Int,noseY:Int,mouthY:Int,gap:Int,eyeWidth:Int,mouthWidth:Int,gazeX:Int,gazeY:Int
        let left:Lid,right:Lid,planes:Int
        var relief:FaceLight?=nil,unlit:String?=nil // nil/nil is a valid legacy draft
        var beat:FaceBeat?=nil,acting:String?=nil,rimCount:Int?=nil,fringe:Fringe?=nil
        var reliefStart:Int {1+planes}
        var rimStart:Int {reliefStart+(relief?.sites.count ?? 0)}
        var castStart:Int {rimStart+(rimCount ?? 0)}
        var optics:EyeDesign?=nil,eyeStyle:String?=nil,opticalMask:Int?=nil
        var gazeDepth:Int?=nil // optional subject distance in head widths; 2…32
        var gazeRevision:Int?=nil // painter receipt, never a model input
        var hasSource:Bool {beat != nil || fringe != nil || optics != nil}
        func catchVisible(_ role:String)->Bool {((opticalMask ?? 0) & (role=="leftEye" ? 1:2)) != 0}
        func pupilIndex(_ b:Band)->Int? {
            let open=(b.role=="leftEye" && left == .open) || (b.role=="rightEye" && right == .open)
            return open ? b.range.lowerBound+(optics?.side(b.role)==nil ? 2:3):nil
        }
        var upperBeat:Bool {
            guard let b=beat else {return false}
            func active(_ lid:Lid,_ s:FaceBeat.Side)->Bool {
                lid != .hidden && (abs(s.brow)>=12 || abs(s.lid)>=12 || abs(s.pull)>=30)
            }
            return active(left,b.left) || active(right,b.right)
        }
        var lowerBeat:Bool {guard let b=beat else {return false};return max(abs(b.left.pull),abs(b.right.pull))>=12}
        func castOffset()->Vec2 {
            guard let lamp=relief,let f=fringe,lamp.key.count==3 else {return .zero}
            let x=Double(lamp.key[0]),y=Double(lamp.key[1]),z=Double(lamp.key[2])
            let len=max(1,sqrt(x*x+y*y+z*z)),reach=Double(f.reach)*Double(width)/100
            return Vec2(-reach*x/len,-reach*y/len)
        }
        func linkedRelief(_ role:String)->[Int] {
            (relief?.sites ?? []).enumerated().compactMap{$0.element.owner==role ? reliefStart+$0.offset:nil}
        }
        struct Band {let role:String,range:Range<Int>}
        var bands:[Band] {
            var a=[Band](),n=0
            func add(_ r:String,_ k:Int){a.append(.init(role:r,range:n..<(n+k)));n+=k}
            add("head",castStart+(fringe==nil ? 0:2))
            for (s,lid) in [("left",left),("right",right)] where lid != .hidden {
                let role=s+"Eye"
                add(s+"Brow",1)
                if let design=optics?.side(role) {add(role,5+(catchVisible(role) ? 1:0)+(design.tear ? 1:0))}
                else {add(role,lid == .open ? 4:1)}
            }
            add("nose",1+(optics?.wings ?? 0));add("mouth",2);return a
        }
        /// Stable owner/material locations. A genuinely occluded optional glint
        /// has no index. An open optical eye retains one linked anatomical band.
        var opticalSlots:[String:[Int]] {
            guard let optics else {return [:]};var out=[String:[Int]]()
            for b in bands {
                if let d=optics.side(b.role) {
                    let i=b.range.lowerBound,tag=b.role+":"
                    out[tag+"sclera"]=[i];out[tag+"iris"]=[i+1,i+2]
                    if catchVisible(b.role) {out[tag+"catch"]=[i+4]}
                    if d.tear {out[tag+"tear"]=[i+4+(catchVisible(b.role) ? 1:0)]}
                } else if b.role=="mouth",optics.lipTone==true {out["mouth:lip"]=[b.range.lowerBound]}
            };return out
        }
        var count:Int {bands.last?.range.upperBound ?? 0}
        var hTurn:Double {Double(yaw)*Double.pi/180}
        var vTurn:Double {Double(pitch)*Double.pi/180}
        func rotate(_ x:Double,_ y:Double)->Vec2 {
            let r=Double(roll)*Double.pi/180
            return Vec2(Double(cx)+x*cos(r)-y*sin(r),Double(cy)+x*sin(r)+y*cos(r))
        }
        /// u=-1…1, v=0…1. The skull maintains volume in profile; raised features
        /// project further toward the face direction and rise/fall with pitch.
        func skull(_ u:Double,_ v:Double)->Vec2 {
            rotate(Double(width)*0.5*(u*(0.87+0.13*cos(hTurn))+0.23*sin(hTurn)*(v-0.3)),
                   Double(height)*((v-0.5)*(0.9+0.1*cos(vTurn))))
        }
        func anchor(_ u:Double,_ v:Double,_ z:Double)->Vec2 {
            rotate(Double(width)*0.5*(u*cos(hTurn)+z*sin(hTurn)),Double(height)*(v-0.5)*cos(vTurn)-Double(height)*0.24*z*sin(vTurn))
        }
        func axis(_ role:String)->(Vec2,Double,Double) {
            let side=role.hasPrefix("left") ? -1.0:1.0,ey=Double(eyeY)/100
            if role.hasSuffix("Eye") || role.hasSuffix("Brow") {
                let brow=role.hasSuffix("Brow"),z=0.61
                let w=Double(width)*Double(eyeWidth)/100*max(0.31,cos(hTurn)-0.47*side*sin(hTurn))
                let c=anchor(side*Double(gap)/100,brow ? ey-0.087:ey,z)
                return (c,w,Double(height)*(brow ? 0.10:0.13))
            }
            if role=="nose" {return (anchor(0,(ey+Double(noseY)/100)/2,0.83),Double(width)*0.30,Double(height)*(Double(noseY-eyeY)/100+0.07))}
            return (anchor(0,Double(mouthY)/100,0.62),Double(width)*Double(mouthWidth)/100*max(0.45,cos(hTurn)),Double(height)*0.15)
        }
        func point(_ role:String,_ x:Double,_ y:Double)->Vec2 {
            if role=="head" {return skull(x/50-1,y/100)}
            let (c,w,h)=axis(role),v=rotate(w*(x-50)/100,h*(y-50)/100)
            return Vec2(c.x+v.x-Double(cx),c.y+v.y-Double(cy))
        }
        func target(_ role:String)->(Int,Int) {
            let c=role=="head" ? Vec2(Double(cx),Double(cy)):axis(role).0
            return (min(100,max(0,Int((c.x/12).rounded()))),min(100,max(0,Int((c.y/16).rounded()))))
        }
        func check(_ p:Plan)throws {
            guard p.parts.contains(where:{$0.id==part}),(96...700).contains(width),(110...820).contains(height),
                  (0...1200).contains(cx),(0...1600).contains(cy),(-78...78).contains(yaw),(-32...32).contains(pitch),(-38...38).contains(roll),
                  (22...63).contains(eyeY),(eyeY+8...87).contains(noseY),mouthY>=noseY+5,mouthY<=93,
                  (20...66).contains(gap),(10...37).contains(eyeWidth),(12...57).contains(mouthWidth),
                  (-80...80).contains(gazeX),(-75...75).contains(gazeY),(0...3).contains(planes),
                  left != .hidden || right != .hidden,(yaw<62 || right == .hidden),(yaw > -62 || left == .hidden)
            else {throw Problem("头部投影、眼鼻嘴顺序或侧面可见性不适用。")}
            try relief?.check(self,p);try beat?.check();try optics?.check(self,p)
            guard eyeStyle.map({$0=="asDrawn"}) != false,eyeStyle==nil || optics==nil else {throw Problem("不能同时选择原眼色与眼球精绘。")}
            guard gazeDepth.map({(2...32).contains($0) && optics != nil}) != false,
                  gazeRevision.map({$0==1 && optics != nil}) != false else {throw Problem("目光目标距离或本机眼球投影记录无效。")}
            if let mask=opticalMask {
                guard let optic=optics,(0...3).contains(mask),((mask & 1)==0 || optic.left?.catchlight==true),((mask & 2)==0 || optic.right?.catchlight==true) else {throw Problem("眼部反射记录与实际可见侧不符。")}
            }
            guard beat==nil || upperBeat || lowerBeat,(0...2).contains(rimCount ?? 0),acting.map({$0=="asDrawn"}) != false,beat==nil || acting==nil else {throw Problem("原笔迹表情与联动微表情不能重叠。")}
            if let f=fringe {
                guard let light=relief,light.key[2]>0,let a=p.parts.firstIndex(where:{$0.id==part}),let b=p.parts.firstIndex(where:{$0.id==f.part}),b>a,
                      (2...8).contains(f.reach),(8...34).contains(f.density),castOffset().distance(to:.zero)>=2.5 else {throw Problem("前发投影需要头部后方次序之外的独立前景发束、侧前来光和可见偏移。")}
            }
            guard unlit.map({["flat","free"].contains($0)}) != false,relief==nil || unlit==nil else {throw Problem("不能同时指定面部体积光和平涂。")}
            for (u,v) in [(-1.0,0.0),(1,0),(-1,1),(1,1)] {
                let q=skull(u,v);guard q.x>=1,q.x<=1199,q.y>=1,q.y<=1599 else {throw Problem("构形头超出画幅。")}
            }
            if left != .hidden,right != .hidden {
                let (a,wa,_)=axis("leftEye"),(b,wb,_)=axis("rightEye")
                guard hypot(a.x-b.x,a.y-b.y)>(wa+wb)*0.46 else {throw Problem("双眼的投影互穿，请合理调整透视或隐藏远眼。")}
            }
        }
        /// Facial defect namespace is disjoint from the original 0…2 structure track.
        func finding(_ i:Int)->Verdict? {
            if (130...131).contains(i),let opt=optics {
                let role=i==130 ? "leftEye":"rightEye";guard opt.side(role) != nil else {return nil}
                let (x,y)=target(role)
                return .init(approved:false,target:part,issue:.light,x:x,y:y,observation:"The finished composite does not support the optical pigment or requested visible wet/catch detail on the registered "+role+". Do not shift the gaze or open a covered eye to fake highlights.")
            }
            if i==128,(rimCount ?? 0)>0 {
                let (x,y)=target("head");return .init(approved:false,target:part,issue:.line,x:x,y:y,observation:"The selected original contour intervals have no visible ink on the actual composite.")
            }
            if (i==126 && beat != nil) || (i==127 && fringe != nil) {
                let (x,y)=target("head")
                return .init(approved:false,target:part,issue:i==126 ? .anatomy:.light,x:x,y:y,observation:i==126 ? "The current native composite does not show the planned acting against this person's own unposed curves. Do not invent another expression." : "The projected skin shadow is not supported by a visible contribution from its actual foreground lock.")
            }
            if i==125,relief != nil {
                let (x,y)=target("head")
                return .init(approved:false,target:part,issue:.light,x:x,y:y,observation:"The native face-light ablation cannot attribute broad modelling and two authored surface zones to the actual visible face. Do not move facial features to fake lighting evidence.")
            }
            guard (100..<(100+bands.count)).contains(i) else {return nil}
            let role=bands[i-100].role,(x,y)=target(role)
            return .init(approved:false,target:part,issue:.anatomy,x:x,y:y,observation:"Native composite does not support the declared "+role+" at its projected place, pigment or aperture. Inspect occlusion and linked facial relationships.")
        }
        static func decision(_ h:HeadChart?,_ omitted:String?,_ p:Plan)throws {
            if let h {guard omitted==nil,h.opticalMask==nil,h.gazeRevision==nil,h.relief != nil || h.unlit != nil,h.beat != nil || h.acting=="asDrawn",h.optics != nil || h.eyeStyle=="asDrawn" else {throw Problem("新脸须明确皮肤、表演与眼色画法；反光是否可见只由本机判断。")};try h.check(p)}
            else {guard let omitted,["tiny","hidden","nonhuman","outside","intentional"].contains(omitted) else {throw Problem("人物构图须选用头部构形或说明不适用原因。")}}
        }
        static let contract="""
        For a human-like uncovered face with a visible eye, include aim.head, not disconnected canvas coordinates. {"part":"single planned head+features owner","cx":600,"cy":430,"width":260,"height":310,"yaw":24,"pitch":-4,"roll":5,"eyeY":43,"noseY":62,"mouthY":76,"gap":43,"eyeWidth":21,"mouthWidth":36,"gazeX":-16,"gazeY":5,"left":"open","right":"open","planes":2}. Author unique proportions and expression; do not copy example. cx/cy/width/height are canvas pixels (96–700 x 110–820). yaw in degrees ±78 (+ looking screen-right), pitch ±32, roll ±38. Eyes/nose/mouth rows crown-to-chin percentages; gap=eye centre separation as % of head width, widths in %. Gaze shared in eye units (-80…80,-75…75). Each screen eye open/closed/hidden independently; at yaw>=62 hide screen-right far eye, <=-62 hide screen-left. 0…3 internal skin planes. Keep hair/props separately layered. Choose construction only where appropriate: for fully masked, tiny, deliberately impossible/faceless, non-human or out-of-frame heads omit head rather than fabricating anatomy. When omitted also set headOmission to EXACTLY tiny, hidden, nonhuman, outside, or intentional; omit headOmission when head is present. Other groups do NOT contain eye/nose/mouth ink.
        On each new constructed head make an art choice: include head.relief={"finish":"soft","key":[-55,-40,70],"light":1,"shade":0,"strength":42,"sites":["leftSocket","bridge","rightCheek"]} OR head.unlit="flat" (intentional graphic flat colour) or "free" (identity/style needs artist-authored planes only). Do not copy these example values. Key points TOWARD light in canvas space: +x right, +y down, +z toward camera, each -100…100, length >=25. Tie it to the shot lighting including any wardrobe lamp; do not arbitrarily light every face from above. Light/shade are zero-based indices of DIFFERENT colours in the actual plan palette, not new skin tones. Strength 12…68. Choose soft (feathered) or cel (crisp with shorter transitions), 2–4 DISTINCT visible zones from at least two families: leftSocket/rightSocket, bridge, leftCheek/rightCheek, underLip/chin. Do not request a hidden socket or a far cheek at full profile. The first paint pass supplies original plane contours and normals; do not set relief when little or no modelling should be seen.
        For a new constructed head choose head.acting="asDrawn" for quiet, already strongly posed or intentionally impossible acting, OR head.beat={"intent":"this individual hesitates before responding","left":{"brow":15,"lid":40,"pull":22},"right":{"brow":-9,"lid":14,"pull":-8}}. Each signed integer -100…100; brow raises inner brow relative to outer, lid tightens or opens the aperture, pull lifts/spreads or drops/releases that mouth corner with the connected cheek and lower lid. Left/right are screen sides. Do not copy examples or add a smile by default. Keep planned gaze direction independent from the moving lid. Optional rimCount 0–2 requests hand-weighted contour intervals on the artist's own skull. Optional fringe={"part":"existing later foreground lock ID","reach":4,"density":20} ONLY when one specific opaque front lock should cast a visible short shadow on this face; requires relief key with positive z and enough lateral component, reach 2–8 percent head width and density 8–34%. It is a separate registered lock painted in the SAME head answer, not the entire hairstyle. Keep the visible eyes and acting legible. Omit fringe if unsupported.
        Choose head.eyeStyle="asDrawn" for graphic eyes or a closed/hidden face, OR head.optics={"left":{"catchlight":true,"tear":true},"right":{"catchlight":true,"tear":false},"wings":1,"lipTone":true}. Only include sides actually OPEN and large enough to read; each may forgo any shine. Head relief supplies the existing light, so omit optics.lamp when relief exists; otherwise include optics.lamp={"key":[x,y,z],"light":paletteIndex,"shade":differentIndex} with the same shot direction, no default white. wings=0…2 optional authored nose-wing accents (max one at profile); lipTone=true optionally models tone on the artist's own lip silhouette. Never supply opticalMask: visibility is determined locally after actual eyelid intersection. Select this treatment for the depiction, not for a national style. No compulsory sparkle, eyeliner or symmetric nose. With optical eyes gazeX/gazeY steer ONE camera-space fixation relative to the turn, not separate iris positions. Optional gazeDepth is the subject distance in head widths (integer 2…32; omit for a distant listener). Do not supply gazeRevision or opticalMask. Keep purposeful different lid silhouettes; do not equalize them to simulate convergence.
        """
    }
}
