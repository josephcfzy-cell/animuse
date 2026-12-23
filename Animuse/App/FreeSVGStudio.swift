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
        case start(Format?,String),resume,retouch(String,String),export,invalid
        static func parse(_ text:String)->Self? {
            let s=text.trimmingCharacters(in:.whitespacesAndNewlines)
            if s=="继续SVG原画" {return .resume};if s=="导出SVG母版" {return .export}
            if s.hasPrefix("SVG修稿：") || s.hasPrefix("SVG修稿:") {
                let rest=s.dropFirst(6)
                guard let i=rest.firstIndex(where:{$0==":" || $0=="："}) else{return .invalid}
                let id=String(rest[..<i]),note=String(rest[rest.index(after:i)...]).trimmingCharacters(in:.whitespacesAndNewlines)
                return key(id) && !note.isEmpty && note.utf8.count<=1200 ? .retouch(id,note):.invalid
            }
            let prefixes:[(String,Format?)]=[("SVG艺术原画",nil),("自由原画",nil),("SVG人物原画",.portrait),("SVG环境原画",.landscape)]
            for (prefix,fmt) in prefixes where s.hasPrefix(prefix+"：") || s.hasPrefix(prefix+":") {
                let brief=String(s.dropFirst(prefix.count+1)).trimmingCharacters(in:.whitespacesAndNewlines)
                return !brief.isEmpty && brief.utf8.count<=4800 ? .start(fmt,brief):.invalid
            }
            return nil
        }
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
    struct Part:Codable,Equatable {let id:String,note:String}
    struct Plan:Codable,Equatable {
        let title:String,format:Format,look:String,defs:String,groups:[Part]
        func check(_ requested:Format?)throws {
            guard requested==nil || requested==format,clean(title,bytes:120),title.count<=64,clean(look,bytes:3200),
                  (1...12).contains(groups.count),Set(groups.map(\.id)).count==groups.count,
                  groups.allSatisfy({key($0.id) && clean($0.note,bytes:1000)}),defs.utf8.count<=18432 else {throw Problem("构图或语义分组不合法。")}
            if !defs.isEmpty {try Fragment.check(defs,root:"defs",id:nil)}
        }
    }
    struct Group:Codable,Equatable {let id:String,svg:String}
    struct Master:Codable,Equatable {
        let id:UUID,brief:String,plan:Plan
        private(set) var groups:[Group]=[]
        func fork()->Self {.init(id:UUID(),brief:brief,plan:plan,groups:groups)}
        var complete:Bool {groups.count==plan.groups.count}
        func source(only:String?=nil)->String {
            let fmt=plan.format
            // Raw, unmodified definition and group strings; fragments are never reserialized.
            return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(fmt.width)\" height=\"\(fmt.height)\" viewBox=\"0 0 \(fmt.width) \(fmt.height)\">\n"+([plan.defs]+groups.filter{only==nil || $0.id==only}.map(\.svg)).joined(separator:"\n")+"\n</svg>"
        }
        func checked()throws {
            try plan.check(nil)
            guard !brief.isEmpty,brief.utf8.count<=4800,groups.map(\.id)==Array(plan.groups.prefix(groups.count).map(\.id)) else {throw Problem("草稿和已接受的语义分组不符。")}
            for g in groups {try Fragment.check(g.svg,root:"g",id:g.id)}
        }
        func project(only:String?=nil)throws->Project {
            try checked();guard !groups.isEmpty,only==nil || groups.contains(where:{$0.id==only}) else {throw Problem("没有可导入的原画组。")}
            return try Self.compile(source(only:only),format:plan.format,title:plan.title)
        }
        static func compile(_ source:String,format:Format,title:String)throws->Project {
            guard source.utf8.count<=896*1024 else {throw Problem("母版超过本地生成预算。")}
            var project=Project(name:title)
            project.canvasWidth=Double(format.width);project.canvasHeight=Double(format.height);project.transparentBackground=true
            var o=SVGScene.Options();o.strictArtwork=true;o.makeRig=false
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
                guard complete,let i=groups.firstIndex(where:{$0.id==target}),groups[i].svg != group.svg else {throw Problem("不能返修不存在或没有改变的组。")}
                candidate.groups[i]=group
            } else {
                guard !complete,plan.groups[groups.count].id==target else {throw Problem("分组进度已变，不覆盖旧稿。")};candidate.groups.append(group)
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
            for g in groups where g.id != target.id {
                // Short bounded source excerpts for neighbours; not the editable current project.
                result.append("Accepted "+g.id+" contour/paint excerpt: "+String(g.svg.prefix(650)))
            }
            if let revision, let old=groups.first(where:{$0.id==target.id}) {
                result.append("Replace this entire named group, retain all unchanged good contours, frame and alignment. User/critic correction: "+revision+"\nExact old group:\n"+old.svg)
            }
            return result.joined(separator:"\n")
        }
    }
    // Enforce fragment boundaries and a strict attribute allow-list BEFORE source can be retained
    // or shared. A native importer ignoring an unknown attribute isn't an export safety check.
    final class Fragment:NSObject,XMLParserDelegate {
        var stack=[String](),seen=false,bad=false
        let expected:String,id:String?
        init(_ root:String,_ id:String?){expected=root;self.id=id}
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
        static func check(_ text:String,root:String,id:String?)throws {
            let lower=text.lowercased()
            guard text.utf8.count<=65536,!text.contains("<!"),!text.contains("<?"),!text.contains("&"),!text.utf8.contains(0),!lower.contains("javascript:") else {throw Problem("只接受静态内联 SVG；声明、实体或处理指令不可用。")}
            let reader=Fragment(root,id),xml=XMLParser(data:Data(text.utf8))
            xml.shouldResolveExternalEntities=false;xml.delegate=reader
            guard xml.parse(),xml.parserError==nil,reader.seen,reader.stack.isEmpty,!reader.bad else {throw Problem("片段必须是唯一指定的 SVG 根/组，且只含许可的静态元素、属性与本地片段引用。")}
        }
        func parser(_ parser:XMLParser,didStartElement tag:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]=[:]) {
            func no(){bad=true;parser.abortParsing()}
            guard Self.allowed.contains(tag),a.keys.allSatisfy(Self.fields(tag).contains),stack.count<32 else {no();return}
            if stack.isEmpty {
                guard !seen,tag==expected,id==nil || a["id"]==id else {no();return};seen=true
            } else if tag=="defs" {no();return}
            for (k,v) in a {
                guard !v.contains("\\"),!v.contains("%2"),!v.contains("://"),!v.contains("//"),!v.lowercased().contains("data:") else {no();return}
                if k=="href" {guard tag=="use",v.first=="#",SVGScene.TimedReader.validIdentifier(String(v.dropFirst())) else {no();return}}
                if k=="style" {
                    let decls=v.split(separator:";",omittingEmptySubsequences:true);var keys=Set<String>()
                    guard !decls.isEmpty,decls.count<=Self.paint.count else {no();return}
                    for d in decls {
                        let parts=d.split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
                        guard parts.count==2 else {no();return}
                        let prop=parts[0].trimmingCharacters(in:.whitespacesAndNewlines),val=parts[1].trimmingCharacters(in:.whitespacesAndNewlines)
                        guard !val.isEmpty,Self.paint.contains(prop),keys.insert(prop).inserted,Self.safePaint(prop,val) else {no();return}
                    }
                } else if Self.paint.contains(k) {
                    guard Self.safePaint(k,v) else {no();return}
                } else if v.lowercased().contains("url(") {no();return}
            }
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
    Art-direct an original free-form editable SVG illustration, NOT an animation, template, rig, trait list or icon. Decide silhouette/acting or perspective, focal hierarchy, a story-specific light, controlled negative space and material handling. Return JSON {"title":"short human title","format":"portrait or landscape","look":"overall drawing direction, palette, shared anchor coordinates in pixels, gesture, perspective and shadow design","defs":"optional exact <defs>…</defs> or empty string","groups":[{"id":"lowercase-id","note":"specific composition, position, colour, overlap and artistic intention"}]}. Plan 1–12 semantic groups back to front; choose as few as composition needs. Portrait 1200×1600, landscape 1600×900. Centralize reusable gradient/clip definitions; local IDs start lower case letters, then lowercase letters/numbers/hyphens. No URL, CSS, executable content, text or bitmaps. No drawing yet. Keep shared defs within 18 KiB; do not define unused speculative effects.
    """
    static let drawingPrompt="""
    You are the original illustrator: compose a refined, intentional static vector painting, not data describing how to draw. Return JSON {"id":"assigned-id","svg":"<g id=\\"assigned-id\\">…</g>"} for exactly ONE top-level semantic group. Draw freely inside it with nested g, paths (including smooth/curved and relative SVG path commands), bounded basic primitives, transforms, solid paint or local gradients/clip paths from the supplied defs. First put down the actual silhouette/value shapes, then the few details that explain character, depth and material. Vary contour speed, shadow masses and edge handling with the brief: don't fill space with stock repetitive hatching. Use presentation attributes (or simple inline paint styles), #RRGGBB colours, opacity and url(#local-id). Supported shared definitions include objectBoundingBox gradients with 2–32 stops and userSpaceOnUse clip paths. When available, use an inline href="#local-id" only for a previously declared reusable shape/group in shared defs; if the strict native importer rejects it, draw the paths directly. No cross-group reference outside shared defs. Prefix nested IDs with this group id to avoid collisions. No extra root <svg>, defs, stylesheet, foreignObject, scripts, event handlers, external references, hyperlinks, images, text, SMIL, or filters. Do not emit JSON points/marks, Markdown or prose. Only documented primitives will import.
    """
}
