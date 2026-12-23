import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Model-authored SVG source is NEVER displayed in a web renderer. Every group and the assembled
/// drawing must survive the strict static SVGScene importer before a preview/publication/export.
enum FreeSVGStudio {
    struct Problem:LocalizedError {let reason:String;init(_ s:String){reason=s};var errorDescription:String?{reason}}
    enum Format:String,Codable,Equatable {case portrait,landscape
        var width:Int {self == .portrait ? 1200 : 1600};var height:Int {self == .portrait ? 1600 : 900}
    }
    enum Command:Equatable {
        case start(Format?,String),figure(String),complexPose(String),resume,retouch(String,String),export,invalid
        static func parse(_ text:String)->Self? {
            let s=text.trimmingCharacters(in:.whitespacesAndNewlines)
            if s=="继续SVG原画" {return .resume};if s=="导出SVG母版" {return .export}
            if s.hasPrefix("SVG修稿：") || s.hasPrefix("SVG修稿:") {
                let rest=s.dropFirst(6)
                guard let i=rest.firstIndex(where:{$0==":" || $0=="："}) else{return .invalid}
                let id=String(rest[..<i]),note=String(rest[rest.index(after:i)...]).trimmingCharacters(in:.whitespacesAndNewlines)
                return key(id) && !note.isEmpty && note.utf8.count<=1200 ? .retouch(id,note):.invalid
            }
            for prefix in ["SVG复杂姿势原画：","SVG复杂姿势原画:"] where s.hasPrefix(prefix) {
                let brief=String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                return !brief.isEmpty && brief.utf8.count<=4800 ? .complexPose(brief):.invalid
            }
            for prefix in ["SVG人物结构原画：","SVG人物结构原画:"] where s.hasPrefix(prefix) {
                let brief=String(s.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                return !brief.isEmpty && brief.utf8.count<=4800 ? .figure(brief):.invalid
            }
            let prefixes:[(String,Format?)]=[("SVG艺术原画",nil),("自由原画",nil),("SVG人物原画",.portrait),("SVG环境原画",.landscape)]
            for (prefix,fmt) in prefixes where s.hasPrefix(prefix+"：") || s.hasPrefix(prefix+":") {
                let brief=String(s.dropFirst(prefix.count+1)).trimmingCharacters(in:.whitespacesAndNewlines)
                return !brief.isEmpty && brief.utf8.count<=4800 ? .start(fmt,brief):.invalid
            }
            return nil
        }
    }
    static func canStudy(_ text:String)->Bool {
        switch Command.parse(text) {case .start?,.figure?,.complexPose?,.resume?:return true;default:return false}
    }
    static func key(_ s:String)->Bool {
        (1...40).contains(s.utf8.count) && s.utf8.first.map{(97...122).contains($0)}==true && s.utf8.allSatisfy{(97...122).contains($0)||(48...57).contains($0)||$0==45}
    }
    static func clean(_ s:String,bytes:Int)->Bool {!s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && s.utf8.count<=bytes && s.rangeOfCharacter(from:.controlCharacters)==nil}
    struct Download {let title:String,data:Data}
    static func probe(_ plan:Plan)throws {
        let fmt=plan.format,t="<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 "+String(fmt.width)+" "+String(fmt.height)+"\">"+plan.defs+"<path d=\"M1 1L3 1L3 3Z\" fill=\"#222222\"/></svg>"
        _=try Master.compile(t,format:fmt,title:plan.title)
    }
    // Normalized canvas coordinates in thousandths. Integers make crop and locality checks
    // identical on the server-independent Swift host and the device.
    struct Window:Codable,Equatable {
        let x:Int,y:Int,w:Int,h:Int
        var valid:Bool {(0...999).contains(x) && (0...999).contains(y) && (1...1000).contains(w) && (1...1000).contains(h) && x+w<=1000 && y+h<=1000}
        var local:Bool {valid && w*h<=400_000}
        func pixels(_ width:Int,_ height:Int)throws->(Int,Int,Int,Int) {
            guard valid,(1...4096).contains(width),(1...4096).contains(height) else {throw Problem("观察窗口超出画布。")}
            return (x*width/1000,y*height/1000,((x+w)*width+999)/1000,((y+h)*height+999)/1000)
        }
        var label:String {"[\(x),\(y),\(w),\(h)] / 1000 (x,y,width,height from top left)"}
    }
    struct Direction:Codable,Equatable {
        let line:String,values:String,space:String,identity:String,light:String
        var valid:Bool {[line,values,space,identity,light].allSatisfy {FreeSVGStudio.clean($0,bytes:480)}}
        var note:String {"Line/edge: "+line+"; value groups: "+values+"; perspective/overlap: "+space+"; identity landmarks: "+identity+"; lighting: "+light}
    }
    struct Part:Codable,Equatable {let id:String,note:String;var focus:Window?=nil}
    struct Plan:Codable,Equatable {
        let title:String,format:Format,look:String,defs:String,groups:[Part]
        var figure:FigureGuide?=nil // only explicit structure-study jobs keep this plan
        var direction:Direction?=nil
        var pinnedStyle:String?=nil // host sets this from the project owner, never from the provider
        func checkStudy()throws {
            guard direction?.valid==true,pinnedStyle.map({FreeSVGStudio.clean($0,bytes:1200)}) != false,groups.allSatisfy({$0.focus?.valid==true}) else {throw Problem("观察工作流需要完整的线条、明度、空间、识别点、光照约定和逐组关注区域。")}
        }
        func check(_ requested:Format?)throws {
            guard requested==nil || requested==format,clean(title,bytes:120),title.count<=64,clean(look,bytes:3200),
                  (1...12).contains(groups.count),Set(groups.map(\.id)).count==groups.count,
                  groups.allSatisfy({key($0.id) && clean($0.note,bytes:1000)}),defs.utf8.count<=18432 else {throw Problem("构图或语义分组不合法。")}
            try figure?.validate(parts:groups.map(\.id),format:format)
            if !defs.isEmpty {try Fragment.check(defs,root:"defs",id:nil)}
        }
    }
    // The model supplies compact, declarative recipes. It cannot supply a program or a rendered cache.
    struct DetailField:CodingKey {
        let stringValue:String
        init?(stringValue:String){self.stringValue=stringValue}
        var intValue:Int? {nil};init?(intValue:Int){return nil}
    }
    struct Group:Codable,Equatable {
        let id:String,svg:String
        let characterDetails:[NativeCharacterDetails.Recipe]?,environmentDetails:[NativeEnvironmentDetails.Recipe]?
        let surfaceLights:[NativeSurfaceLight.Recipe]?,surfaceBindings:[NativeSurfaceBinding.Binding]?
        let facialDetails:[NativeFacialDetails.Recipe]?
        static let perGroup=8,perMaster=32,expandedGroupBytes=192*1024
        enum CodingKeys:String,CodingKey {case id,svg,characterDetails,environmentDetails,surfaceLights,surfaceBindings,facialDetails}
        init(id:String,svg:String,characterDetails:[NativeCharacterDetails.Recipe]?=nil,environmentDetails:[NativeEnvironmentDetails.Recipe]?=nil,surfaceLights:[NativeSurfaceLight.Recipe]?=nil,surfaceBindings:[NativeSurfaceBinding.Binding]?=nil,facialDetails:[NativeFacialDetails.Recipe]?=nil) {
            self.id=id;self.svg=svg;self.characterDetails=characterDetails;self.environmentDetails=environmentDetails;self.surfaceLights=surfaceLights;self.surfaceBindings=surfaceBindings;self.facialDetails=facialDetails
        }
        init(from decoder:Decoder)throws {
            let all=try decoder.container(keyedBy:DetailField.self)
            guard all.allKeys.allSatisfy({CodingKeys(rawValue:$0.stringValue) != nil}) else {throw Problem("分组只接受 id、svg、characterDetails、environmentDetails、surfaceLights、surfaceBindings、facialDetails；不接受程序、附件或预展开缓存。")}
            let c=try decoder.container(keyedBy:CodingKeys.self)
            func list<T:Decodable>(_ key:CodingKeys,_ type:T.Type)throws->[T]? {
                guard c.contains(key) else {return nil}
                var u=try c.nestedUnkeyedContainer(forKey:key)
                guard (u.count ?? 0)<=Self.perGroup else {throw Problem("单组内最多 8 条细节/光照配方和 8 项表面绑定。")}
                var r=[T]()
                while !u.isAtEnd {
                    guard r.count<Self.perGroup else {throw Problem("单组细节配方过多。")}
                    do {r.append(try u.decode(type))}
                    catch {throw Problem(key.rawValue+" 第 "+String(r.count+1)+" 条不合规范：只接受协议指定的类型、完整字段、范围与唯一 ID。")}
                }
                return r
            }
            let char=try list(.characterDetails,NativeCharacterDetails.Recipe.self),env=try list(.environmentDetails,NativeEnvironmentDetails.Recipe.self)
            let lights=try list(.surfaceLights,NativeSurfaceLight.Recipe.self),bindings=try list(.surfaceBindings,NativeSurfaceBinding.Binding.self)
            let faces=try list(.facialDetails,NativeFacialDetails.Recipe.self)
            let materialCount=(char?.count ?? 0)+(env?.count ?? 0)+(faces?.count ?? 0)
            guard materialCount+(lights?.count ?? 0)<=Self.perGroup else {throw Problem("单组内最多 8 条细节/光照配方和 8 项表面绑定。")}
            self.init(id:try c.decode(String.self,forKey:.id),svg:try c.decode(String.self,forKey:.svg),characterDetails:char,environmentDetails:env,surfaceLights:lights,surfaceBindings:bindings,facialDetails:faces)
        }
        var materialIDs:[String] {(characterDetails ?? []).map(\.id)+(environmentDetails ?? []).map(\.id)}
        var detailIDs:[String] {materialIDs+(surfaceLights ?? []).map(\.id)+(facialDetails ?? []).map(\.id)}
        /// A light always belongs to a particular surface. Explicit bindings extend older material tools only.
        func bindings()throws->[NativeSurfaceBinding.Binding] {
            let explicit=surfaceBindings ?? [],ids=Set(materialIDs)
            guard explicit.count<=Self.perGroup,explicit.allSatisfy({ids.contains($0.recipe) && key($0.target)}),Set(explicit.map(\.recipe)).count==explicit.count else {throw Problem("表面绑定必须引用本组的角色或环境配方及具名轮廓；不接受重复、过期或多余的绑定。")}
            let implicit=(surfaceLights ?? []).map{NativeSurfaceBinding.Binding(recipe:$0.id,target:$0.target)}
            let features=(facialDetails ?? []).map{NativeSurfaceBinding.Binding(recipe:$0.id,target:$0.target)}
            guard (implicit+features).allSatisfy({key($0.target)}) else {throw Problem("光照必须绑定有效的本组轮廓 ID。")}
            return implicit+features+explicit
        }
        // An omitted collection in a retake keeps that collection. An explicit [] clears it.
        func overlay(on old:Self)->Self {
            .init(id:id,svg:svg,characterDetails:characterDetails ?? old.characterDetails,environmentDetails:environmentDetails ?? old.environmentDetails,surfaceLights:surfaceLights ?? old.surfaceLights,surfaceBindings:surfaceBindings ?? old.surfaceBindings,facialDetails:facialDetails ?? old.facialDetails)
        }
        func composed(in f:Format)throws->(svg:String,definitions:String) {
            let bindings=try bindings()
            guard !detailIDs.isEmpty else {return (svg,"")} // byte-exact legacy source, including whitespace
            var marks=[(id:String,content:String)](),estimated=svg.utf8.count
            func append(_ rid:String,_ geometry:()throws->String)throws {
                let content:String
                do {content=try geometry()}catch {throw Problem("本机细节 "+rid+" 无法展开："+String((error as NSError).localizedDescription.prefix(240)))}
                estimated+=content.utf8.count+rid.utf8.count+13
                guard !content.isEmpty,estimated<=Self.expandedGroupBytes else {throw Problem("本机展开后单组最多 192 KiB，请减少当前组细节数量或密度。")}
                marks.append((rid,content))
            }
            // Paint illumination on the surface first; hair/seams/rain remain above it, under the next authored sibling.
            var opticalDefs=""
            for r in surfaceLights ?? [] {
                try append(r.id){
                    let paint=try NativeSurfaceLight.paint(r,canvasWidth:f.width,canvasHeight:f.height)
                    opticalDefs+=paint.definitions;estimated+=paint.definitions.utf8.count
                    return paint.content
                }
            }
            for r in facialDetails ?? [] {try append(r.id){try NativeFacialDetails.expand(r,canvasWidth:f.width,canvasHeight:f.height)}}
            for r in characterDetails ?? [] {try append(r.id){try NativeCharacterDetails.expand(r,canvasWidth:f.width,canvasHeight:f.height)}}
            for r in environmentDetails ?? [] {try append(r.id){try NativeEnvironmentDetails.expand(r,canvasWidth:f.width,canvasHeight:f.height)}}
            if !bindings.isEmpty {
                let out:(svg:String,definitions:String)
                do {out=try NativeSurfaceBinding.paint(svg:svg,marks:marks,bindings:bindings)}
                catch {throw Problem("本机轮廓绑定失败："+String(error.localizedDescription.prefix(240)))}
                guard out.svg.utf8.count+out.definitions.utf8.count+opticalDefs.utf8.count<=Self.expandedGroupBytes else {throw Problem("包括轮廓裁切在内，单组原画不能超过 192 KiB。")}
                return (out.svg,opticalDefs+out.definitions)
            }
            // No bindings: preserve the original expansion and bytes of previously saved source receipts.
            let body=marks.map{"<g id=\""+$0.id+"\">"+$0.content+"</g>"}.joined()
            let tail=svg.lastIndex(where:{!$0.isWhitespace}).map{svg.index(after:$0)} ?? svg.endIndex
            let text=svg[..<tail],suffix=svg[tail...]
            if text.hasSuffix("</g>") {return (String(text.dropLast(4))+body+"</g>"+suffix,"")}
            if text.hasSuffix("/>") {return (String(text.dropLast(2))+">"+body+"</g>"+suffix,"")}
            throw Problem("带配方的原画组必须以 </g> 或 /> 结束。")
        }
        func recipeJSON()throws->String {
            struct Recipes:Encodable {let characterDetails:[NativeCharacterDetails.Recipe]?,environmentDetails:[NativeEnvironmentDetails.Recipe]?,surfaceLights:[NativeSurfaceLight.Recipe]?,surfaceBindings:[NativeSurfaceBinding.Binding]?,facialDetails:[NativeFacialDetails.Recipe]?}
            let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
            return String(decoding:try enc.encode(Recipes(characterDetails:characterDetails,environmentDetails:environmentDetails,surfaceLights:surfaceLights,surfaceBindings:surfaceBindings,facialDetails:facialDetails)),as:UTF8.self)
        }
    }
    struct Master:Codable,Equatable {
        let id:UUID,brief:String,plan:Plan
        private(set) var groups:[Group]=[]
        // Missing in pre-surface jobs. Do not silently reinterpret their authored native stacking
        // on export/reopen. New jobs retain correct stacking even after removing their last light.
        private(set) var surfaceStackVersion:Int?=1
        // A missing field reopens old native publications as static masks. A retake is a NEW
        // project, where accepted bindings can become live without overwriting the earlier one.
        private(set) var liveSurfaceVersion:Int?=1
        func fork(asOrdinaryRevision:Bool=false)->Self {
            var next=plan
            if asOrdinaryRevision {next.figure=nil}
            return .init(id:UUID(),brief:brief,plan:next,groups:groups,surfaceStackVersion:surfaceStackVersion)
        }
        var complete:Bool {groups.count==plan.groups.count}
        private func validateStructure()throws {
            try plan.check(nil)
            guard (surfaceStackVersion==nil || surfaceStackVersion==1),(liveSurfaceVersion==nil || liveSurfaceVersion==1) else {throw Problem("不支持这份母版的绘制顺序版本。")}
            guard !brief.isEmpty,brief.utf8.count<=4800,groups.map(\.id)==Array(plan.groups.prefix(groups.count).map(\.id)) else {throw Problem("草稿和已接受的语义分组不符。")}
            var literalIDs=Set(plan.groups.map(\.id)),recipeIDs=Set<String>()
            var authoredReferences=Set<String>(),generatedIDs=Set<String>()
            if !plan.defs.isEmpty {
                let defs=try Fragment.inspect(plan.defs,root:"defs",id:nil)
                literalIDs.formUnion(defs.ids);authoredReferences.formUnion(defs.references)
            }
            for g in groups {
                guard g.svg.utf8.count<=65536,g.detailIDs.count<=Group.perGroup else {throw Problem("组原文或配方数超过预算。")}
                let parsed=try Fragment.inspect(g.svg,root:"g",id:g.id,recipeRoot:!g.detailIDs.isEmpty)
                literalIDs.formUnion(parsed.ids);authoredReferences.formUnion(parsed.references)
                let clips=Set(try g.bindings().map{NativeSurfaceBinding.clipID(for:$0.target)})
                guard generatedIDs.isDisjoint(with:clips) else {throw Problem("两个分组不能共用一个表面轮廓 ID。")}
                generatedIDs.formUnion(clips)
                for light in g.surfaceLights ?? [] {
                    for id in NativeSurfaceLight.definitionIDs(for:light) {
                        guard generatedIDs.insert(id).inserted else {throw Problem("本机连续光影定义不得与另一份轮廓或光照重名。")}
                    }
                }
                for rid in g.detailIDs {
                    guard key(rid),recipeIDs.insert(rid).inserted,recipeIDs.count<=Group.perMaster else {throw Problem("配方 ID 必须合法且全稿唯一；整稿最多 32 条细节配方。")}
                }
            }
            guard generatedIDs.isEmpty || surfaceStackVersion==1 else {throw Problem("轮廓绑定需要已验证的绘制顺序版本。")}
            guard generatedIDs.isDisjoint(with:literalIDs),generatedIDs.isDisjoint(with:recipeIDs),generatedIDs.isDisjoint(with:authoredReferences) else {throw Problem("软件生成的裁切 ID 不得被手绘 SVG 或配方重复声明、引用。")}
            guard recipeIDs.isDisjoint(with:literalIDs) else {throw Problem("配方 ID 与已有 SVG 元素、共用定义或语义组的 ID 冲突。")}
        }
        /// The SAME end product drives strict import, rendering, disk pin and user export; no fallback on error.
        func source(only:String?=nil,omitting:String?=nil,andOmitting second:String?=nil)throws->String {
            try validateStructure()
            guard only==nil || groups.contains(where:{$0.id==only}) else {throw Problem("指定原画组不存在。")}
            let f=plan.format
            var src="<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(f.width)\" height=\"\(f.height)\" viewBox=\"0 0 \(f.width) \(f.height)\">\n"+plan.defs
            var nodes="",definitions=""
            for g in groups where (only==nil || g.id==only) && g.id != omitting && g.id != second {
                let part=try g.composed(in:f)
                nodes+="\n"+part.svg;definitions+=part.definitions
                // Account for root close and, when present, the generated root-level <defs> wrapper.
                guard src.utf8.count+nodes.utf8.count+definitions.utf8.count+(definitions.isEmpty ? 7 : 21)<=896*1024 else {throw Problem("展开后的完整 SVG 超过 896 KiB。")}
            }
            if !definitions.isEmpty {src+="\n<defs>"+definitions+"</defs>"}
            return src+nodes+"\n</svg>"
        }
        func checked()throws {_=try source()}
        func project(only:String?=nil,omitting:String?=nil,andOmitting second:String?=nil)throws->Project {
            guard !groups.isEmpty else {throw Problem("没有可导入的原画组。")}
            let raw=try source(only:only,omitting:omitting,andOmitting:second) // validates the actual ground-truth geometry and target IDs first
            var links=[String:String]()
            if liveSurfaceVersion==1 {
                for g in groups where (only==nil || g.id==only) && g.id != omitting && g.id != second {
                    for b in try g.bindings() {links[NativeSurfaceBinding.clipID(for:b.target)]=b.target}
                }
            }
            return try Self.compile(raw,format:plan.format,title:plan.title,surfacePainterStack:surfaceStackVersion==1,liveMaterialTargets:links)
        }
        static func compile(_ source:String,format:Format,title:String,surfacePainterStack:Bool=true,liveMaterialTargets:[String:String]=[:])throws->Project {
            guard source.utf8.count<=896*1024 else {throw Problem("母版超过本地生成预算。")}
            var project=Project(name:title)
            project.canvasWidth=Double(format.width);project.canvasHeight=Double(format.height);project.transparentBackground=true
            var o=SVGScene.Options();o.strictArtwork=true;o.makeRig=false;o.surfacePainterStack=surfacePainterStack;o.liveMaterialTargets=liveMaterialTargets
            o.center=Vec2(project.canvasWidth/2,project.canvasHeight/2);o.size=max(project.canvasWidth,project.canvasHeight);o.rootName=title
            let receipt=SVGScene.load(source,into:&project,options:o)
            guard receipt.rootID != nil,receipt.tracks==0,project.bones.isEmpty,project.layers.contains(where:{$0.visible && $0.kind == .vector && $0.art?.isEmpty==false}) else {throw Problem("SVG 未通过严格静态导入：请只使用本机支持的静态矢量、有效的本地引用和有限几何。")}
            try ProjectFile.validate(project);return project
        }
        mutating func accept(_ group:Group,as target:String,replacing:Bool)throws {
            guard group.id==target,plan.groups.contains(where:{$0.id==target}),group.svg.utf8.count<=64*1024 else {throw Problem("回答越过目标组或单组 64 KiB 上限。")}
            try Fragment.check(group.svg,root:"g",id:target)
            var candidate=self
            if replacing {
                guard complete,let i=groups.firstIndex(where:{$0.id==target}) else {throw Problem("不能返修不存在的组。")}
                let old=groups[i],replacement=group.overlay(on:old);guard replacement.svg != old.svg || (replacement.characterDetails ?? []) != (old.characterDetails ?? []) || (replacement.environmentDetails ?? []) != (old.environmentDetails ?? []) || (replacement.surfaceLights ?? []) != (old.surfaceLights ?? []) || (replacement.surfaceBindings ?? []) != (old.surfaceBindings ?? []) || (replacement.facialDetails ?? []) != (old.facialDetails ?? []) else {throw Problem("修订没有改变原画或配方。")}
                candidate.groups[i]=replacement
            } else {
                guard !complete,plan.groups[groups.count].id==target else {throw Problem("分组进度已变，不覆盖旧稿。")};candidate.groups.append(group)
            }
            if surfaceStackVersion==nil,let part=candidate.groups.first(where:{$0.id==target}),try !part.bindings().isEmpty {
                // The first bound edit may upgrade a pre-feature master only if the previous
                // artwork already paints in exactly the same order. Compare real layer UUIDs
                // in ONE old native import; two fresh imports would mint unrelated UUIDs.
                if !groups.isEmpty {
                    var old=try project()
                    let order=old.renderOrder.map(\.id)
                    guard let root=old.layers.firstIndex(where:{$0.parentID==nil && $0.kind == .group && $0.tags.contains("import")}) else {throw Problem("无法验证旧稿的绘制顺序。")}
                    if !old.layers[root].tags.contains(Project.svgPainterStackTag) {old.layers[root].tags.append(Project.svgPainterStackTag)}
                    guard old.renderOrder.map(\.id)==order else {throw Problem("旧稿含顺序不同的重叠图层，新增轮廓绑定会改变原画。请新开 SVG 原画任务；原件和其他组未动。")}
                }
                candidate.surfaceStackVersion=1
            }
            // A globally nonempty picture is not evidence that this particular new group compiles.
            _=try candidate.project(only:target)
            _=try candidate.project()
            self=candidate
        }
        func drawingInput(target:Part,revision:String?)throws->String {
            let fmt=plan.format
            var result=["Original brief: "+brief,"Canvas \(fmt.width) × \(fmt.height). Keep one coordinate system.","Art direction: "+plan.look,
                        "Immutable shared definitions:\n"+plan.defs,"Painter order:\n"+plan.groups.map{$0.id+": "+$0.note}.joined(separator:"\n"),
                        "Draw ONLY <g id=\""+target.id+"\">…</g>: "+target.note]
            if let figure=plan.figure {result.append("Locked projected character landmarks in 0..1000 canvas coordinates, external visible paint of owning group required. "+figure.description(for:target.id))}
            if let direction=plan.direction {
                result.append("Locked visual contract for this master: "+direction.note)
                if let focus=target.focus {result.append("Target study window: "+focus.label)}
            }
            for g in groups where g.id != target.id {
                // Short bounded source excerpts for neighbours; not the editable current project.
                result.append("Accepted "+g.id+" contour/paint excerpt: "+String(g.svg.prefix(650))+(g.detailIDs.isEmpty ? "" : " | occupied detail IDs: "+g.detailIDs.joined(separator:",")))
            }
            if let revision, let old=groups.first(where:{$0.id==target.id}) {
                result.append("Exact old native recipe parameters (not expanded paths): "+(try old.recipeJSON())+". Omit each collection to retain it, [] to remove all in that collection, or return its COMPLETE replacement array. Keep IDs of retained material and its surface targets. Changing a silhouette while retaining a binding regenerates its clip; clear or replace the binding when removing a target/recipe.")
                result.append("Replace this entire named group, retain all unchanged good contours, frame and alignment. User/critic correction: "+revision+"\nExact old group:\n"+old.svg)
            }
            return result.joined(separator:"\n")
        }
    }
    // Enforce fragment boundaries and a strict attribute allow-list BEFORE source can be retained
    // or shared. A native importer ignoring an unknown attribute isn't an export safety check.
    final class Fragment:NSObject,XMLParserDelegate {
        var stack=[String](),seen=false,bad=false,badOuterAttributes=false,identifiers=Set<String>(),references=Set<String>()
        let expected:String,id:String?,recipeRoot:Bool
        init(_ root:String,_ id:String?,_ recipeRoot:Bool){expected=root;self.id=id;self.recipeRoot=recipeRoot}
        static let allowed:Set<String>=["g","defs","linearGradient","radialGradient","stop","clipPath","path","rect","circle","ellipse","polygon","polyline","line","use","symbol"]
        static let paint:Set<String>=["fill","stroke","stroke-width","stroke-linecap","stroke-linejoin","stroke-dasharray","fill-opacity","stroke-opacity","opacity","color","clip-path"]
        static func fields(_ tag:String)->Set<String> {
            if tag=="defs" {return ["id"]}
            if tag=="clipPath" {return ["id","clipPathUnits"]}
            if tag=="linearGradient" {return ["id","x1","y1","x2","y2","gradientUnits","spreadMethod"]}
            if tag=="radialGradient" {return ["id","cx","cy","fx","fy","r","gradientUnits","spreadMethod"]}
            if tag=="stop" {return ["offset","stop-color","stop-opacity"]}
            var a=paint.union(["id","data-role","data-name","transform","style"])
            switch tag {
            case "use":a.formUnion(["href","x","y","width","height"])
            case "symbol":a.formUnion(["overflow","viewBox","preserveAspectRatio"])
            case "path":a.insert("d")
            case "rect":a.formUnion(["x","y","width","height","rx","ry"])
            case "ellipse":a.formUnion(["cx","cy","rx","ry"])
            case "circle":a.formUnion(["cx","cy","r"])
            case "line":a.formUnion(["x1","y1","x2","y2"])
            case "polygon","polyline":a.insert("points")
            default:break
            };return a
        }
        static func safePaint(_ k:String,_ v:String)->Bool {
            let lower=v.lowercased()
            guard !v.contains("@"),!v.contains("!"),!v.contains("{"),!v.contains("}"),!v.contains("\\"),!lower.contains("javascript:"),!lower.contains("data:") else{return false}
            if v.contains("(") || v.contains(")") || lower.contains("url") {
                return ["fill","stroke","clip-path"].contains(k) && SVGScene.TimedReader.fragment(v) != nil
            }
            return true
        }
        @discardableResult static func check(_ text:String,root:String,id:String?,recipeRoot:Bool=false)throws->Set<String> {
            return try inspect(text,root:root,id:id,recipeRoot:recipeRoot).ids
        }
        static func inspect(_ text:String,root:String,id:String?,recipeRoot:Bool=false)throws->(ids:Set<String>,references:Set<String>) {
            let lower=text.lowercased()
            guard text.utf8.count<=65536,!text.contains("<!"),!text.contains("<?"),!text.contains("&"),!text.utf8.contains(0),!lower.contains("javascript:") else {throw Problem("只接受静态内联 SVG；声明、实体或处理指令不可用。")}
            let reader=Fragment(root,id,recipeRoot),xml=XMLParser(data:Data(text.utf8))
            xml.shouldResolveExternalEntities=false;xml.delegate=reader
            let parsed=xml.parse()
            if reader.badOuterAttributes {throw Problem("带配方的最外层 <g> 只可保留 id/data-name/data-role；transform、stroke、opacity、clip-path 或 style 请移到里面的手绘子组。")}
            guard parsed,xml.parserError==nil,reader.seen,reader.stack.isEmpty,!reader.bad else {throw Problem("片段必须是唯一指定的 SVG 根/组，且只含许可的静态元素、属性与本地片段引用。")}
            return (reader.identifiers,reader.references)
        }
        func parser(_ parser:XMLParser,didStartElement tag:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]=[:]) {
            func no(){bad=true;parser.abortParsing()}
            guard Self.allowed.contains(tag),a.keys.allSatisfy(Self.fields(tag).contains),stack.count<32 else {no();return}
            if stack.isEmpty {
                guard !seen,tag==expected,id==nil || a["id"]==id else {no();return}
                if recipeRoot && !Set(a.keys).isSubset(of:["id","data-name","data-role"]) {badOuterAttributes=true;no();return}
                seen=true
            } else if tag=="defs" {no();return}
            for (k,v) in a {
                if k=="href",v.first=="#" {references.insert(String(v.dropFirst()))}
                if let ref=SVGScene.TimedReader.fragment(v) {references.insert(ref)}
                guard !v.contains("\\"),!v.contains("%2"),!v.contains("://"),!v.contains("//"),!v.lowercased().contains("data:") else {no();return}
                if k=="href" {guard tag=="use",v.first=="#",SVGScene.TimedReader.validIdentifier(String(v.dropFirst())) else {no();return}}
                if k=="style" {
                    let decls=v.split(separator:";",omittingEmptySubsequences:true);var keys=Set<String>()
                    guard !decls.isEmpty,decls.count<=Self.paint.count else {no();return}
                    for d in decls {
                        let parts=d.split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
                        guard parts.count==2 else {no();return}
                        let prop=parts[0].trimmingCharacters(in:.whitespacesAndNewlines),val=parts[1].trimmingCharacters(in:.whitespacesAndNewlines)
                        if let ref=SVGScene.TimedReader.fragment(val) {references.insert(ref)}
                        guard !val.isEmpty,Self.paint.contains(prop),keys.insert(prop).inserted,Self.safePaint(prop,val) else {no();return}
                    }
                } else if Self.paint.contains(k) {
                    guard Self.safePaint(k,v) else {no();return}
                } else if v.lowercased().contains("url(") {no();return}
            }
            if let id=a["id"] {identifiers.insert(id)}
            stack.append(tag)
        }
        func parser(_ parser:XMLParser,didEndElement tag:String,namespaceURI:String?,qualifiedName:String?){if stack.popLast() != tag {bad=true}}
        func parser(_ parser:XMLParser,foundCharacters string:String){if !string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {bad=true;parser.abortParsing()}}
    }
    struct Request {let system:String,user:String}
    static func planningRequest(_ format:Format?,brief:String)->Request {
        .init(system:planPrompt,user:"Format: "+(format?.rawValue ?? "choose portrait for a character composition or landscape for a setting")+"; original brief: "+brief)
    }
    static func plan(_ format:Format?,brief:String,using generate:(Request)async throws->Plan)async throws->Plan {
        guard !brief.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,brief.utf8.count<=4800 else {throw Problem("原画简报无效。")}
        try Task.checkCancellation();let p=try await generate(planningRequest(format,brief:brief))
        try Task.checkCancellation();try p.check(format);try probe(p);return p
    }
    static func groupRequest(_ master:Master,part:Part,revision:String?)throws->Request {
        .init(system:drawingPrompt,user:try master.drawingInput(target:part,revision:revision))
    }
    static let planPrompt="""
    Art-direct an original free-form editable SVG illustration, NOT an animation, template, rig, trait list or icon. Decide silhouette/acting or perspective, focal hierarchy, a story-specific light, controlled negative space and material handling. Return JSON {"title":"short human title","format":"portrait or landscape","look":"overall drawing direction, palette, shared anchor coordinates in pixels, gesture, perspective and shadow design","defs":"optional exact <defs>…</defs> or empty string","groups":[{"id":"lowercase-id","note":"specific composition, position, colour, overlap and artistic intention"}]}. Plan 1–12 semantic groups back to front; choose as few as composition needs. Portrait 1200×1600, landscape 1600×900. Centralize reusable gradient/clip definitions; local IDs start lower case letters, then lowercase letters/numbers/hyphens. No URL, CSS, executable content, text or bitmaps. Think in two scales: author unique large contours yourself; for repeated local hair/fabric/reflection/wood/rain microstructure, specify the intended region, direction, palette and optical density in the group note so the later draw request can use supported on-device recipes. For form lighting and clean texture edges, designate named opaque surfaces in painter order (e.g. cheek under fringe, wet wood behind railing), key direction, bounce tint and foreground occluders. No drawing yet. Keep shared defs within 18 KiB; do not define unused speculative effects.
    """
    static let drawingPrompt="""
    You are the original illustrator: compose a refined, intentional static vector painting, not data describing how to draw. Return JSON {"id":"assigned-id","svg":"<g id=\\"assigned-id\\">…</g>"} for exactly ONE top-level semantic group. Draw freely inside it with nested g, paths (including smooth/curved and relative SVG path commands), bounded basic primitives, transforms, solid paint or local gradients/clip paths from the supplied defs. First put down the actual silhouette/value shapes, then the few details that explain character, depth and material. Vary contour speed, shadow masses and edge handling with the brief: don't fill space with stock repetitive hatching. Use presentation attributes (or simple inline paint styles), #RRGGBB colours, opacity and url(#local-id). Supported shared definitions include objectBoundingBox gradients with 2–32 stops and userSpaceOnUse clip paths. When available, use an inline href="#local-id" only for a previously declared reusable shape/group in shared defs; if the strict native importer rejects it, draw the paths directly. No cross-group reference outside shared defs. Prefix nested IDs with this group id to avoid collisions. No extra root <svg>, defs, stylesheet, foreignObject, scripts, event handlers, external references, hyperlinks, images, text, SMIL, or filters. Do not emit JSON points/marks, Markdown or prose. Only documented primitives will import.
    Optional TOP-LEVEL native arrays: characterDetails, environmentDetails, surfaceLights, surfaceBindings, facialDetails. Coordinates use the WHOLE untransformed canvas. With any recipe the outer g may ONLY carry id/data-name/data-role. Author all meaningful large shapes as literal SVG. Direct the local software with compact parameters only, never use a program or external asset to draw/expand details. No generated geometry caches. EVERY recipe id is unique throughout the whole drawing, including shared SVG definitions, shape/group ids and other recipes. 8 recipes (character + environment + light + facial feature) total per group; 32 per master. Each retake array is independent: omitted retains the entire old collection, [] clears that collection, otherwise return its complete replacement. Keep or remove a material binding with its recipe.
    For surface-bound paint give the opaque target its own id in the group's authored SVG, then put the object covering it (bangs crossing a face, a strap crossing a coat, a railing across water) AFTER it in paint order. Add surfaceBindings:[{"recipe":"coat-seam","target":"coat-panel"}] for existing characterDetails/environmentDetails entries. A surfaceLights or facialDetails recipe embeds its own mandatory target (do NOT also put it in surfaceBindings). Software copies the actual contour into an editable native mask, clips detail to it and inserts it right above that surface, UNDER later authored siblings. On a shared surface native light is below facial features, then character material, then environmental material; array order within each class. Unbound legacy detail still paints above all authored nodes, useful for airborne rain, not for skin or cloth. Don't use generated mask ids in your SVG. Never invent a missing surface.
    Target restrictions: direct child of the neutral outer g, not a nested g, symbol, use, transformed or already-clipped node. Unique id like "coat-panel" ([a-z][a-z0-9-]{0,39}), explicit solid fill="#RRGGBB" and no stroke/style/transform/translucency. Use rect without corner radius, ellipse, circle, polygon, or single closed M/L/H/V/C/S/Q/T path (relative allowed, no arcs/holes). The region is the canvas area of the painted volume, not a substitute rectangle mask: hug the real shape. Keep unbound recipe-only <g id="assigned-id"></g> if no named surface is needed.
    \(NativeCharacterDetails.instructions)
    \(NativeEnvironmentDetails.instructions)
    \(NativeSurfaceLight.instructions)
    \(NativeFacialDetails.instructions)
    """
}


// An authored 2D construction sheet, not a pose estimator. Compare visible rendered
// evidence to the approved drawing plan without imposing a realistic adult body ratio.
extension FreeSVGStudio {
    struct FigureMark:Codable,Equatable {
        let role:String,group:String,pigment:String,x:Int,y:Int,r:Int
        var at:String {"\(role)/\(group) @(\(x),\(y)) r=\(r) \(pigment)"}
        var rgb:(Int,Int,Int)? {
            guard pigment.utf8.count==7,pigment.first=="#",pigment.dropFirst().allSatisfy({$0.isHexDigit}),let v=Int(pigment.dropFirst(),radix:16) else{return nil}
            return (v>>16,(v>>8)&255,v&255)
        }
        var repairWindow:Window {
            let d=max(r*2,32),l=max(0,x-d),t=max(0,y-d)
            return .init(x:l,y:t,w:min(1000,x+d)-l,h:min(1000,y+d)-t)
        }
    }
    struct FigureGuide:Codable,Equatable {
        let frame:String,view:String,signature:String,marks:[FigureMark]
        var pose:PoseProof?=nil // richer opt-in schema; old construction sheets remain one-sided
        static let prompt="""
        For this requested SINGLE HUMAN CHARACTER reserve an additional "figure":{"frame":"face|full","view":"front|quarter|profile","signature":"visible identity motif and what must remain invariant","marks":[{"role":"nose","group":"face","x":500,"y":360,"r":16,"pigment":"#815846"}]}. x,y and search radius r=6..30 are integer canvas thousandths. All views need near-eye,nose,chin,signature; front and quarter also need far-eye (profile omits far-eye). Full figure additionally requires shoulder,elbow,wrist,hand-contact on ONE visible arm and hip,knee,ankle,toe on ONE visible leg. Use exactly these roles. Choose the view/framing honestly from the brief; if incompatible (rear, fully obscured, etc.) do not invent anatomy. For signature specify ONE characteristic, visible design mark (not a generic background patch). Each anchor needs a real locally contrasting pigment, owned by its named original group, at a distinctive existing contour/fold/feature. Do NOT add locator dots, grids, stickers or mark labels. Place the nose between the eye line and chin in projected space. Vary foreshortened limb lengths deliberately, keep distinct projected segments. At most 6 owning groups. Make the facial and body topology of ONE visible side legible; don't claim a second body, hidden fingers or cropped feet are measured.
        """
        func description(for group:String?=nil)->String {
            let own=marks.filter{group==nil || $0.group==group}
            let projection=pose.map{"; "+$0.note} ?? ""
            return "\(frame) \(view)"+projection+"; identity: \(signature); "+own.map(\.at).joined(separator:"; ")
        }
        func validate(parts:[String],format:Format)throws {
            let full=frame=="full",profile=view=="profile"
            var require:Set<String> = ["near-eye","nose","chin","signature"]
            if !profile {require.insert("far-eye")}
            if full {require.formUnion(["shoulder","elbow","wrist","hand-contact","hip","knee","ankle","toe"])}
            if let pose {require.formUnion(PoseProof.otherRoles);require.formUnion(pose.pitchRoles);try pose.check(self,parts:parts)}
            guard format == .portrait,["face","full"].contains(frame),["front","quarter","profile"].contains(view),clean(signature,bytes:320),
                  marks.count==require.count,Set(marks.map(\.role))==require,Set(marks.map(\.group)).count<=6,
                  marks.allSatisfy({parts.contains($0.group) && $0.rgb != nil && (0...999).contains($0.x) && (0...999).contains($0.y) && (6...30).contains($0.r)}) else {throw Problem("人物结构表缺标志、分组、实画颜色或超出探测范围。")}
            let m=Dictionary(uniqueKeysWithValues:marks.map{($0.role,$0)})
            func pos(_ key:String)->(Double,Double) {let v=m[key]!;return (Double(v.x)*0.75,Double(v.y))}
            let near=pos("near-eye"),far=profile ? near:pos("far-eye"),c=pos("chin"),nose=pos("nose")
            let ex=(near.0+far.0)*0.5,ey=(near.1+far.1)*0.5,dx=c.0-ex,dy=c.1-ey,axis=dx*dx+dy*dy
            guard axis>=144 else {throw Problem("头部投影过小或眼线与下颌重合，请改变取景。")}
            let t=((nose.0-ex)*dx+(nose.1-ey)*dy)/axis
            guard (0.03...0.96).contains(t),profile || hypot(near.0-far.0,near.1-far.1)>=8 else {throw Problem("眼鼻颌的投影层次或双眼间距不可辨认。")}
            for (a,b) in chains {let p=pos(a),q=pos(b);guard hypot(p.0-q.0,p.1-q.1)>=6 else {throw Problem("已申明可见的投影关节重合："+a+"/"+b)}}
        }
        var chains:[(String,String)] {
            var result=[("near-eye","nose"),("nose","chin")]
            if view != "profile" {result.append(("near-eye","far-eye"))}
            if frame=="full" {result += [("shoulder","elbow"),("elbow","wrist"),("wrist","hand-contact"),("shoulder","hip"),("hip","knee"),("knee","ankle"),("ankle","toe")]}
            if pose != nil {
                result += [("shoulder","other-shoulder"),("hip","other-hip"),("other-shoulder","other-elbow"),("other-elbow","other-wrist"),("other-wrist","other-hand-contact"),("other-shoulder","other-hip"),("other-hip","other-knee"),("other-knee","other-ankle"),("other-ankle","other-toe")]
                if pose?.pitch != "level" {result += [("upper-a","upper-b"),("lower-a","lower-b")]}
            }
            return result
        }
        struct Hit:Equatable {let x:Int,y:Int}
        struct Fault {let target:FigureMark;let reason:String}
        // Require observable group contribution AND a matching pigment on a contrasting
        // local edge; a matching flat background or completely occluded feature cannot pass.
        static func locate(_ mark:FigureMark,full:[UInt8],without:[UInt8],w:Int,h:Int,allow:((Int,Int)->Bool)?=nil)throws->Hit? {
            guard (8...1024).contains(w),(8...1024).contains(h),full.count==w*h*4,without.count==full.count,
                  (0...999).contains(mark.x),(0...999).contains(mark.y),(6...30).contains(mark.r),let rgb=mark.rgb else {throw Problem("无效的结构探测画面或坐标。")}
            let cx=mark.x*w/1000,cy=mark.y*h/1000,rx=max(3,mark.r*w/1000),ry=max(3,mark.r*h/1000)
            var hit:Hit?,best=Double.greatestFiniteMagnitude,matches=0
            for y in max(0,cy-ry)...min(h-1,cy+ry) {for x in max(0,cx-rx)...min(w-1,cx+rx) {
                let d=pow(Double(x-cx)/Double(rx),2)+pow(Double(y-cy)/Double(ry),2)
                guard d<=1,allow?(x,y) != false else {continue}
                let i=(y*w+x)*4
                guard full[i+3]>=224,(0..<4).contains(where:{abs(Int(full[i+$0])-Int(without[i+$0]))>=14}) else {continue}
                let dr=Int(full[i+2])-rgb.0,dg=Int(full[i+1])-rgb.1,db=Int(full[i])-rgb.2
                guard dr*dr+dg*dg+db*db<=44*44 else {continue}
                let edge=[(max(0,x-2),y),(min(w-1,x+2),y),(x,max(0,y-2)),(x,min(h-1,y+2))].contains { q in
                    let j=(q.1*w+q.0)*4
                    return (0..<4).contains{abs(Int(full[i+$0])-Int(full[j+$0]))>=20}
                }
                guard edge else {continue}
                matches+=1
                if d<best {best=d;hit=Hit(x:x,y:y)}
            }}
            return matches>=2 ? hit:nil
        }
        func diagnose(_ hits:[String:Hit],w:Int,h:Int)->Fault? {
            let table=Dictionary(uniqueKeysWithValues:marks.map{($0.role,$0)})
            for m in marks where hits[m.role]==nil {return .init(target:m,reason:"未在指定范围找到由该组实际贡献、可见且与指定轮廓颜料相符的 "+m.at+"。检查遮挡、偏位、色样和接触；不要添加定位点。")}
            for (a,b) in chains {
                guard let am=table[a],let bm=table[b],let p=hits[a],let q=hits[b] else {continue}
                let dx=Double(bm.x-am.x)*Double(w)/1000,dy=Double(bm.y-am.y)*Double(h)/1000
                let u=Double(q.x-p.x),v=Double(q.y-p.y),length=hypot(dx,dy),observed=hypot(u,v)
                if observed<0.62*length || observed>1.48*length || u*dx+v*dy<0.55*observed*length {
                    let errorA=hypot(Double(p.x)-Double(am.x*w)/1000,Double(p.y)-Double(am.y*h)/1000)
                    let errorB=hypot(Double(q.x)-Double(bm.x*w)/1000,Double(q.y)-Double(bm.y*h)/1000)
                    return .init(target:errorA>errorB ? am:bm,reason:"实画 "+a+"→"+b+" 的投影长度或方向偏离开稿结构（计划 "+String(Int(length))+"，观察 "+String(Int(observed))+" 个抽样像素）。保留已锁定的另一端。")
                }
            }
            // Pair lengths alone can accept a bent knee/elbow on the wrong side of
            // the projected chain. Compare signed turns only where the original design
            // has a substantial bend and all rays are resolved at the sampling scale.
            var triples=frame=="full" ? [("shoulder","elbow","wrist"),("hip","knee","ankle"),("elbow","wrist","hand-contact")] : []
            if pose != nil {triples += [("other-shoulder","other-elbow","other-wrist"),("other-hip","other-knee","other-ankle"),("other-elbow","other-wrist","other-hand-contact")]}
            for (a,b,c) in triples {
                guard let ma=table[a],let mb=table[b],let mc=table[c],let pa=hits[a],let pb=hits[b],let pc=hits[c] else {continue}
                func sine(_ x:Double,_ y:Double,_ u:Double,_ v:Double)->Double? {
                    let len=hypot(x,y),next=hypot(u,v)
                    return len>=3 && next>=3 ? (x*v-y*u)/(len*next):nil
                }
                let sx=Double(w)/1000,sy=Double(h)/1000
                if let wanted=sine(Double(mb.x-ma.x)*sx,Double(mb.y-ma.y)*sy,Double(mc.x-mb.x)*sx,Double(mc.y-mb.y)*sy),
                   let got=sine(Double(pb.x-pa.x),Double(pb.y-pa.y),Double(pc.x-pb.x),Double(pc.y-pb.y)),
                   abs(wanted)>=0.28,got*wanted < 0.12*abs(wanted) {
                    let entries=[(ma,pa),(mb,pb),(mc,pc)]
                    let furthest=entries.max { lhs,rhs in
                        hypot(Double(lhs.1.x)-Double(lhs.0.x)*sx,Double(lhs.1.y)-Double(lhs.0.y)*sy) <
                        hypot(Double(rhs.1.x)-Double(rhs.0.x)*sx,Double(rhs.1.y)-Double(rhs.0.y)*sy)
                    }
                    return .init(target:furthest?.0 ?? mb,reason:"实际 "+a+"/"+b+"/"+c+" 的弯折方向与姿势设定相反或被拉直。请局部重建关节，不要改变已验收的另一端。")
                }
            }
            if let pose,let bad=pose.pitchFault(hits,marks:table,w:w,h:h) {return bad}
            return nil
        }
    }
}

extension FreeSVGStudio {
    struct PoseProof:Codable,Equatable {
        struct Cover:Codable,Equatable {let role:String,front:String,ink:String}
        let side:String,pitch:String,overlaps:[Cover]
        static let otherRoles=Set(["other-shoulder","other-elbow","other-wrist","other-hand-contact","other-hip","other-knee","other-ankle","other-toe"])
        var pitchRoles:Set<String> {pitch=="level" ? []:["upper-a","upper-b","lower-a","lower-b"]}
        var note:String {
            "Unprefixed chains belong to ACTOR "+side+"; other-* belong to opposite side. Pitch cue: "+pitch+". Rear landmarks and covering paint: "+overlaps.map{$0.role+" behind "+$0.front+" "+$0.ink}.joined(separator:"; ")
        }
        static let prompt="""
        Override the one-side/role list for complex pose. frame MUST be full; face is front or quarter. Include all ordinary full marks PLUS other-shoulder,other-elbow,other-wrist,other-hand-contact,other-hip,other-knee,other-ankle,other-toe. Unprefixed roles correspond to the actor's own left/right, not screen left; keep that assignment through crossing. Inside figure include pose:{side:"left|right",pitch:"high|low|level",overlaps:[{role:"other-wrist",front:"foreground-group-id",ink:"#RRGGBB"}]}. Plan 1–2 actually hidden limb landmarks, each genuinely PAINTED UNDER a later opaque foreground group. Rear feature must still be real contrasting paint when the covering group is removed. Front ink identifies the actual cover at that position; a missing rear limb, a dot, or hidden opacity is not a solution. Keep the union of all owner groups + covers + distinct rear/front pairs <=6 (usually 3–4 groups, no need to split every joint). All unlisted marks must be visible. For high/low add upper-a,upper-b,lower-a,lower-b: edge endpoints of TWO intrinsically equal-width recurring details at distinct body heights/depths, upper pair well above lower, not locator guides. Make upper span clearly wider for a designed top-down pitch cue, lower wider for a low-angle cue; choose level when no such comparison is requested. No numerical camera-angle claim; preserve subject-specific foreshortening.
        """
        func check(_ guide:FigureGuide,parts:[String])throws {
            guard guide.frame=="full",guide.view != "profile",["left","right"].contains(side),["high","low","level"].contains(pitch),
                  (1...2).contains(overlaps.count),Set(overlaps.map(\.role)).count==overlaps.count else {throw Problem("双侧结构须指定人物自身左右、全身取景及一到两处真实遮挡。")}
            let roles=Set(["shoulder","elbow","wrist","hand-contact","hip","knee","ankle","toe"]).union(Self.otherRoles)
            // One visible blob cannot substantiate both homologous joints.
            let hidden=Set(overlaps.map(\.role))
            for name in roles where !name.hasPrefix("other-") && !hidden.contains(name) && !hidden.contains("other-"+name) {
                if let a=guide.marks.first(where:{$0.role==name}),let b=guide.marks.first(where:{$0.role=="other-"+name}),a.group==b.group,a.pigment.lowercased()==b.pigment.lowercased() {
                    guard hypot(Double(a.x)-Double(b.x),Double(a.y)-Double(b.y))>Double(max(a.r,b.r)) else {throw Problem("两侧同名关节不能共用同一色标和重叠探测区域："+name)}
                }
            }
            var owners=Set(guide.marks.map(\.group)),pairs=Set<String>()
            for cover in overlaps {
                guard roles.contains(cover.role),let rear=guide.marks.first(where:{$0.role==cover.role}),
                      let ri=parts.firstIndex(of:rear.group),let fi=parts.firstIndex(of:cover.front),ri<fi,
                      cover.ink.range(of:"^#[0-9a-fA-F]{6}$",options:.regularExpression) != nil else {throw Problem("遮挡声明必须引用后画的另一组、不透明前景色及已规划的肢体点。")}
                owners.insert(cover.front);pairs.insert(rear.group+":"+cover.front)
            }
            guard owners.count+pairs.count<=6 else {throw Problem("分组剔除对照超过6次预算，请归并背景与肢体组。")}
            guard pitch != "level" else {return}
            let names=["upper-a","upper-b","lower-a","lower-b"]
            let marks=names.compactMap {name in guide.marks.first(where:{$0.role==name})}
            guard marks.count==4,marks.allSatisfy({(0...999).contains($0.x) && (0...999).contains($0.y)}) else {throw Problem("俯仰结构需要上下两组真实重复细节的可见端点。")}
            let points=marks.map{(Double($0.x)*0.75,Double($0.y))}
            guard Self.projectedScale(points,pitch:pitch,margin:1.18) else {throw Problem("未规划可测的上下透视尺度差，请改用平视或重新安排等宽参照物。")}
        }
        static func projectedScale(_ p:[(Double,Double)],pitch:String,margin:Double)->Bool {
            guard p.count==4 else {return false}
            let a=p[0],b=p[1],c=p[2],d=p[3],upper=hypot(a.0-b.0,a.1-b.1),lower=hypot(c.0-d.0,c.1-d.1)
            return min(upper,lower)>=4 && max(a.1,b.1)<min(c.1,d.1) && abs(a.0-b.0)>abs(a.1-b.1) && abs(c.0-d.0)>abs(c.1-d.1) &&
                (pitch=="high" ? upper>=margin*lower:lower>=margin*upper)
        }
        func pitchFault(_ hits:[String:FigureGuide.Hit],marks:[String:FigureMark],w:Int,h:Int)->FigureGuide.Fault? {
            guard pitch != "level" else {return nil}
            let names=["upper-a","upper-b","lower-a","lower-b"]
            let pts=names.compactMap{hits[$0]}.map{(Double($0.x),Double($0.y))}
            guard !Self.projectedScale(pts,pitch:pitch,margin:1.08) else {return nil}
            let targets=names.compactMap{marks[$0]}
            func drift(_ m:FigureMark)->Double {guard let p=hits[m.role] else {return .infinity};return hypot(Double(p.x)-Double(m.x)*Double(w)/1000,Double(p.y)-Double(m.y)*Double(h)/1000)}
            guard let worst=targets.max(by:{drift($0)<drift($1)}) else{return nil}
            return .init(target:worst,reason:"上下等宽设计参照的实画投影没有预期的近大远小；修复偏离最远的端点，不据此猜测真实相机角度。")
        }
    }
}

extension FreeSVGStudio.PoseProof {
    enum Contact {case proven(FreeSVGStudio.FigureGuide.Hit),missingRear,missingCover}
    // Four images at the same camera/coordinates. Looking merely for a rear colour in
    // an isolated group would not prove the foreground actually caused the occlusion.
    static func witness(mark:FreeSVGStudio.FigureMark,cover:Cover,full:[UInt8],minusRear:[UInt8],minusFront:[UInt8],minusBoth:[UInt8],w:Int,h:Int)throws->Contact {
        typealias G=FreeSVGStudio.FigureGuide
        let paint=FreeSVGStudio.FigureMark(role:"cover-"+mark.role,group:cover.front,pigment:cover.ink,x:mark.x,y:mark.y,r:mark.r)
        guard let rgb=paint.rgb,full.count==minusRear.count,full.count==minusFront.count,full.count==minusBoth.count else {throw FreeSVGStudio.Problem("遮挡对照数据不全。")}
        guard try G.locate(mark,full:minusFront,without:minusBoth,w:w,h:h) != nil else {return .missingRear}
        if try G.locate(mark,full:full,without:minusRear,w:w,h:h) != nil {return .missingCover}
        let located=try G.locate(mark,full:minusFront,without:minusBoth,w:w,h:h) {x,y in
            let i=(y*w+x)*4
            guard full[i+3]>=246,(0..<4).allSatisfy({abs(Int(full[i+$0])-Int(minusRear[i+$0]))<=2}),
                  (0..<4).contains(where:{abs(Int(full[i+$0])-Int(minusFront[i+$0]))>=14}) else {return false}
            let a=Int(full[i+2])-rgb.0,b=Int(full[i+1])-rgb.1,c=Int(full[i])-rgb.2
            return a*a+b*b+c*c<=44*44
        }
        return located.map(Contact.proven) ?? .missingCover
    }
}
