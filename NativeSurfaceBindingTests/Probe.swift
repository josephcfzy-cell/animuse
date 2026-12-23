import Foundation

/// Small literal engineering fixture. It is deliberately not a user-facing drawing.
@main struct NativeSurfaceBindingProbe {
    typealias B=NativeSurfaceBinding
    struct Failed:Error {let description:String;init(_ s:String){description=s}}
    static func main()throws {
        var checked=0
        func check(_ yes:Bool,_ why:String)throws {guard yes else {throw Failed(why)}; checked+=1}
        func rejected(_ why:String,_ run:()throws->Void)throws {
            do {try run()} catch {checked+=1;return}; throw Failed("unexpectedly accepted: "+why)
        }
        guard CommandLine.arguments.count==2 else {throw Failed("output directory")}
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        let shape="<path id='shell' data-name='表面' fill='#334455' d='M 120 100 Q 400 28 690 175 L 670 365 Q 540 410 478 360 L 328 255 L 255 405 Q 140 390 120 300 Z'></path>"
        let top="<rect id='post' x='420' y='56' width='54' height='390' fill='#FF4080'/>"
        let fg="<g id='foreground' transform='translate(17 0)'><circle cx='220' cy='300' r='29' fill='#DCFD81'/></g>"
        let source="<g id='plate'>\n  "+shape+"\n "+top+" "+fg+"\n</g>  "
        let sun="<rect x='53' y='47' width='720' height='410' fill='#DDBCA5'/>"
        let tint="<circle cx='420' cy='180' r='110' fill='#50E2FC'/>"
        let loose="<rect x='788' y='83' width='15' height='23' fill='#E07731'/>"
        let marks=[(id:"base-coat",content:sun),(id:"unbound",content:loose),(id:"sun-lit",content:tint)]
        let binds=[B.Binding(recipe:"sun-lit",target:"shell"),.init(recipe:"base-coat",target:"shell")]
        let painted=try B.paint(svg:source,marks:marks,bindings:binds)
        try check(painted.definitions.components(separatedBy:"<clipPath ").count==2,"multiple mask definitions for same surface")
        let expected="<g clip-path=\"url(#native-surface-shell)\"><g id=\"base-coat\">"+sun+"</g><g id=\"sun-lit\">"+tint+"</g></g>"
        try check(painted.svg==source.replacingOccurrences(of:shape,with:shape+expected).replacingOccurrences(of:"\n</g>  ",with:"\n<g id=\"unbound\">"+loose+"</g></g>  "),"markup bytes, within-surface order, sibling z, unbound end")
        let reverse=try B.paint(svg:source,marks:marks,bindings:binds.reversed())
        try check(reverse.svg==painted.svg && reverse.definitions==painted.definitions,"binding array order unexpectedly controls z")
        let json=try JSONEncoder().encode(binds);try check(try JSONDecoder().decode([B.Binding].self,from:json)==binds,"binding persistence")
        let xml:(String,String)->String={ body,defs in "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1600\" height=\"900\" viewBox=\"0 0 1600 900\">"+(defs.isEmpty ? "" : "<defs>"+defs+"</defs>")+body+"</svg>" }
        func write(_ data:Data,_ name:String)throws {try data.write(to:out.appendingPathComponent(name))}
        func render(_ raw:String,_ file:String)throws->Project {
            let p=try FreeSVGStudio.Master.compile(raw,format:.landscape,title:"Bound surface")
            let d=try JSONEncoder().encode(p);try write(d,file+".animuse")
            let disk=try ProjectFile.decode(Data(contentsOf:out.appendingPathComponent(file+".animuse")))
            try check(disk==p,"disk reconstruction");try write(StandaloneSVG.encode(disk,time:0),file+".svg")
            return disk
        }
        let generated=xml(painted.svg,painted.definitions);try write(Data(generated.utf8),"source.svg")
        let disk=try render(generated,"native");_=try render(xml(source,""),"clean")
        try check(disk.layers.contains{$0.maskLayerID != nil},"no native mask connection")
        try check(disk.layers.filter{$0.tags.contains("clip") && $0.art?.isEmpty == false}.count==1,"expected shared exact editable mask")
        // Reimporting fresh static artwork, even without a single bound brush, must use
        // real SVG stacking. A folder's descendants cannot float over a later sibling.
        let poster="<g id='poster'><rect id='paper' width='800' height='500' fill='#eeeeee'/><g id='flap'><g id='sewn'><rect id='stitch' x='350' y='150' width='200' height='200' fill='#550000'/></g></g>"+top+"</g>"
        let fresh=try render(xml(poster,""),"nested-unbound")
        var legacy=fresh
        for i in legacy.layers.indices {legacy.layers[i].tags.removeAll{$0==Project.svgPainterStackTag}}
        try check(fresh.renderOrder.map(\.name).firstIndex(of:"stitch")! < fresh.renderOrder.map(\.name).firstIndex(of:"post")!,"nested plain no-binding SVG did not maintain order")
        try check(legacy.renderOrder.map(\.name).firstIndex(of:"stitch")! > legacy.renderOrder.map(\.name).firstIndex(of:"post")!,"legacy native order must not be globally changed")
        // Root remains one host slot after relative layer edits; moving the flap after the
        // foreground moves its subtree in the fresh project's actual render traversal.
        var reordered=fresh
        let pi=reordered.layers.firstIndex{$0.name=="post"}!,fi=reordered.layers.firstIndex{$0.name=="flap"}!
        reordered.layers[fi].order=reordered.layers[pi].order+5
        try check(reordered.renderOrder.map(\.name).firstIndex(of:"stitch")! > reordered.renderOrder.map(\.name).firstIndex(of:"post")!,"native folder z edit didn't carry grandchildren")
        // New mask opt-in never mutates existing untagged .animuse, including on reopen.
        try check(try ProjectFile.decode(JSONEncoder().encode(legacy)).renderOrder.map(\.name)==legacy.renderOrder.map(\.name),"legacy disk reopen altered order")
        let edited=source.replacingOccurrences(of:"478 360 L 328 255",with:"478 360 L 328 345")
        let revised=try B.paint(svg:edited,marks:marks,bindings:binds)
        try check(revised.definitions != painted.definitions,"source contour edit did not regenerate mask")
        _=try render(xml(revised.svg,revised.definitions),"retake");_=try render(xml(edited,""),"retake-clean")
        let hiddenTop=source.replacingOccurrences(of:top,with:"")
        let hide=try B.paint(svg:hiddenTop,marks:marks,bindings:binds);_=try render(xml(hide.svg,hide.definitions),"without-post")
        let eb=B.Binding(recipe:"s",target:"a"),m=[(id:"s",content:sun)]
        func bound(_ tag:String)throws->(svg:String,definitions:String){try B.paint(svg:"<g id='p'>"+tag+"</g>",marks:m,bindings:[eb])}
        let ok=["<circle id='a' fill='#ffffff' r='5'/>","<ellipse id='a' fill='#ffffff' cx='27' cy='17' rx='9' ry='1'/>","<rect id='a' fill='#ffffff' width='10' height='50' />","<polygon id='a' fill='#ffffff' points='0 0 30 0 30 20 10 12 0 20'/>","<path id='a' fill='#ffffff' d='m 0 0 h 30 v 5 q -2 1 -18 0 t -12 -3 z'/>","<path id='a' fill='#ffffff' d='M0 0C2 1 7 5 10 3S8 12 0 8Z' opacity='1' stroke='none'/>"]
        for t in ok {let b=try bound(t);_=try FreeSVGStudio.Master.compile(xml(b.svg,b.definitions),format:.landscape,title:"Supported")}
        checked+=ok.count
        let invalid=["<g id='a'/>","<g><rect id='a' fill='#222222' width='12' height='15'/></g>","<rect width='12' height='15' fill='#121212'/>","<rect id='a' width='0' height='12' fill='#121212'/>","<rect id='a' width='12' height='12' rx='2' fill='#121212'/>","<rect id='a' width='12' height='12' fill='none'/>","<rect id='a' width='12' height='12' fill='url(#paint)'/>","<rect id='a' width='12' height='12' fill='#121212' opacity='.5'/>","<rect id='a' width='12' height='12' fill='#121212' stroke='#121212'/>","<rect id='a' width='12' height='12' fill='#121212' transform='rotate(20)'/>","<rect id='a' width='12' height='12' fill='#121212' clip-path='url(#c)'/>","<g id='s'/>"+ok[0],ok[0]+ok[0],ok[0]+"<g id='native-surface-a'/>","<path id='a' fill='#121212' d='M0 0L33 0L44 8'/>","<path id='a' fill='#121212' d='M0 0L10 5L20 10Z'/>","<path id='a' fill='#121212' d='M0 0L33 0L44 8ZM5 5L9 5L9 8Z'/>","<path id='a' fill='#121212' d='M0 0A2 2 0 0 1 10 10L10 5Z'/>","<rect id='a' width='12' height='12' fill='#121212'><g/></rect>"]
        for t in invalid {try rejected(t){_=try bound(t)}}
        try rejected("duplicate binding"){_=try B.paint(svg:source,marks:marks,bindings:[binds[0],binds[0]])}
        try rejected("unknown recipe"){_=try B.paint(svg:source,marks:marks,bindings:[.init(recipe:"absent",target:"shell")])}
        try rejected("root transform"){_=try B.paint(svg:source.replacingOccurrences(of:"id='plate'",with:"id='plate' transform='scale(2)'"),marks:marks,bindings:binds)}
        for j in ["{\"recipe\":\"s\",\"target\":\"a\",\"offset\":20}","{\"recipe\":\"s\",\"target\":\"s\"}","{\"recipe\":\"s\",\"target\":\"#a\"}","{\"recipe\":\"s\"}"] {try rejected(j){_=try JSONDecoder().decode(B.Binding.self,from:Data(j.utf8))}}
        print("PASS \(checked) core contour-binding/strict import/editable mask/reopen checks; negative admission cases leave no partial output.")
    }
}
