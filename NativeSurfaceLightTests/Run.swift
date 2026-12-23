import Foundation

@main private enum SurfaceLightTests {
    typealias L=NativeSurfaceLight
    struct Fail:Error{let what:String;init(_ what:String){self.what=what}}
    static func main()throws {
        let args=CommandLine.arguments, out=URL(fileURLWithPath:args[1],isDirectory:true)
        let dec=JSONDecoder(),enc=JSONEncoder();var count=0
        func check(_ b:Bool,_ s:String)throws{guard b else{throw Fail(s)};count+=1}
        func no(_ body:()throws->Void)throws{do{try body()}catch{count+=1;return};throw Fail("expected rejection")}
        let raw=##"{"id":"glaze","kind":"formWash","target":"solid","region":[30,30,300,240],"key":[1,0],"palette":["#1D273B","#5986A0","#FFD185"],"strength":0.95,"softness":0.8}"##
        let base=try dec.decode(L.Recipe.self,from:Data(raw.utf8))
        let object=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as! [String:Any]
        func wire(_ o:[String:Any])throws {
            let r=try dec.decode(L.Recipe.self,from:JSONSerialization.data(withJSONObject:o))
            _=try L.expand(r,canvasWidth:360,canvasHeight:300)
        }
        for k in object.keys {var o=object;o.removeValue(forKey:k);try no{try wire(o)}}
        for (k,v):(String,Any) in [("id","BAD"),("id","solid"),("target","other/file#shape"),("target",""),("target",String(repeating:"b",count:41)),("svg","preexpanded"),("unknown",false),("kind","realWorldReflection"),("palette",["#0088ff","rgb(1,2,3)","#ff0000"]),("palette",["#000000"]),("key",[]),("key",[0.01,0.01]),("key",[1.0,0.0,1.0]),("key",[0.1,1.1]),("region",[-0.1,0,120,120]),("region",[2,2,1,12]),("region",[2,2,12,330]),("region",Array(repeating:2,count:2000)),("softness",1.001),("strength",0.049)] {
            var o=object;o[k]=v;try no{try wire(o)}
        }
        var nan=base;nan.key=[.nan,0.4];try no{_=try L.expand(nan,canvasWidth:360,canvasHeight:300)}
        nan=base;nan.region=[30,30,.infinity,180];try no{_=try L.expand(nan,canvasWidth:360,canvasHeight:300)}
        try no{_=try L.expand(base,canvasWidth:Int.max,canvasHeight:300)}
        func file(_ spec:L.Recipe,_ path:String)throws {
            let d=try L.expand(spec,canvasWidth:360,canvasHeight:300)
            // Engineering test only: the far object and overlapping near object have
            // deliberately simple, known coverage. The light is the actual native output.
            let contour="M40 130Q55 32 155 34L320 54Q334 161 309 258L166 217L93 260Q38 235 40 130Z"
            let svg="<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"360\" height=\"300\" viewBox=\"0 0 360 300\"><defs><clipPath id=\"native-surface-solid\" clipPathUnits=\"userSpaceOnUse\"><path d=\""+contour+"\"/></clipPath></defs><g id=\"world\"><g id=\"middle\"><path id=\"solid\" d=\""+contour+"\" fill=\"#8C8B86\"/><g id=\"glaze\" clip-path=\"url(#native-surface-solid)\">"+d+"</g><rect x=\"185\" y=\"15\" width=\"14\" height=\"275\" fill=\"#383F5A\"/></g><g id=\"near\"><rect x=\"0\" y=\"86\" width=\"354\" height=\"11\" fill=\"#6D7058\"/></g></g></svg>"
            try Data(svg.utf8).write(to:out.appendingPathComponent(path+".svg"))
        }
        for k in [L.Kind.formWash,.celPlanes,.edgeSheen] {
            var r=base;r.kind=k
            try file(r,k.rawValue+"-right");r.key=[-1,0];try file(r,k.rawValue+"-left")
            for softness in [0.0,0.1,0.5,1.0] {for strength in [0.05,0.5,1.0] {for dir in [[1.0,0],[0.0,-1],[-0.85,0.4]] {
                r.key=dir;r.softness=softness;r.strength=strength
                for box:[Double] in [[3.125,8.784,12.0,12.0],[1,1,360.0-2,298],[1.0,2,12,295]] {
                    r.region=box
                    let s=try L.expand(r,canvasWidth:360,canvasHeight:300)
                    let p=s.components(separatedBy:"<path ").count-1
                    try check(p>0 && p<=40 && s.utf8.count<=48*1024 && !s.contains("<image") && !s.contains("url(") && !s.contains("id="),"bounded native output")
                    try check(try L.expand(r,canvasWidth:360,canvasHeight:300)==s,"deterministic")
                }
            }}}
            try check(try dec.decode(L.Recipe.self,from:enc.encode(r))==r,"codable")
        }
        print("PASS \(count) surface-light schema, deterministic geometry, finite/budget and orientation cases.")
    }
}
