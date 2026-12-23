import Foundation

@main enum EnvironmentRecipeChecks {
    enum Fail:Error {case bad(String)}
    typealias D=NativeEnvironmentDetails
    static func main()throws {
        let out=URL(fileURLWithPath:CommandLine.arguments[1]),dec=JSONDecoder()
        var good=0
        func check(_ pass:Bool,_ name:String)throws {guard pass else {throw Fail.bad(name)};good+=1}
        func no(_ body:()throws->Void)throws {do {try body()}catch{good+=1;return};throw Fail.bad("accepted an invalid recipe")}
        let q=[[42.0,43],[365,81],[444,263],[23,242]]
        let base:[String:Any]=["id":"surface","kind":"reflectionRuns","quad":q,"guide":[0.41,0.53,0.64],"palette":["#193D4C","#9C7462","#F5DAA0"],"count":48,"seed":19,"spread":0.62,"strength":0.9]
        func decode(_ v:[String:Any])throws->D.Recipe {try dec.decode(D.Recipe.self,from:JSONSerialization.data(withJSONObject:v))}
        func generate(_ v:[String:Any])throws->String {try D.expand(decode(v),canvasWidth:480,canvasHeight:320)}
        func replacing(_ v:[String:Any],_ k:String,_ value:Any)->[String:Any] {var copy=v;copy[k]=value;return copy}
        func file(_ name:String,_ d:String)throws {
            // Independent background mark is not part of the recipe and must survive hiding it.
            let svg="<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 480 320\" width=\"480\" height=\"320\"><rect x=\"4\" y=\"4\" width=\"8\" height=\"9\" fill=\"#708090\"/><g id=\"surface\">"+d+"</g></svg>"
            try Data(svg.utf8).write(to:out.appendingPathComponent(name+".svg"))
        }
        for kind in ["reflectionRuns","woodGrain","rainVeil"] {
            let o=replacing(base,"kind",kind),src=try generate(o),recipe=try decode(o)
            try check(try dec.decode(D.Recipe.self,from:JSONEncoder().encode(recipe))==recipe,"roundtrip")
            try check(try generate(o)==src && !src.contains("id=") && !src.contains("<svg") && !src.contains("url("),"local deterministic child nodes")
            let n=src.components(separatedBy:"<path ").count-1
            try check(n == (kind=="woodGrain" ? 52:(kind=="rainVeil" ? 48:96)),"scoped distinct paths/count")
            for (k,v):(String,Any) in [("seed",20),("guide",[0.75,0.4,0.2]),("count",37),("strength",0.42),("spread",0.12),("palette",["#164053","#CE9770","#EBE4B6"])] {
                try check(try generate(replacing(o,k,v)) != src,kind+" ignores "+k)
            }
            try file(kind,src);try file(kind+"-east",generate(replacing(o,"guide",[0.83,0.87,0.88])))
            try file(kind+"-west",generate(replacing(o,"guide",[0.12,0.13,0.17])))
            for seed in 0..<16 {
                for count in [4,64] {var z=o;z["count"]=count;z["seed"]=seed;z["guide"]=[0.0,1.0,0.15,0.9,0.2,1.0]
                    let geom=try generate(z);try check(!geom.isEmpty && geom.utf8.count<=48*1024,"budget bound")
                }
            }
        }
        for key in base.keys {var bad=base;bad[key]=nil;try no{_=try generate(bad)}}
        let bad:[(String,Any)]=[
            ("script","dummy"),("expanded",["wrong"]),("seed",-1),("seed",1_000_000_001),("count",3),("count",65),("count",4.5),
            ("kind","wood"),("id","9bad"),("id","far rail"),("id",String(repeating:"t",count:41)),("guide",[0.5]),("guide",[0.5,1.001]),
            ("guide",Array(repeating:0.4,count:2000)),("quad",[[0,0],[10,0],[10,5],[0,5]]),("quad",[[10,10],[350,180],[350,20],[10,220]]),
            ("quad",[[42,43],[23,242],[444,263],[365,81]]),("quad",[[1,2],[400,20],[440,120],[1000,300]]),
            ("quad",[[5,5],[405,20],[50,70],[12,245],[2,4]]),("quad",[[5,5,3],[405,20],[50,70],[12,245]]),
            ("palette",["#123456","#778899","url(#x)"]),("palette",["#123456","#778899"]),("spread",0.01),("strength",1.01)]
        for (k,v) in bad {try no{_=try generate(replacing(base,k,v))}}
        let nan=D.Recipe(id:"field",kind:.rainVeil,quad:q,guide:[.nan,0.5],palette:["#000000","#303030","#bbbbbb"],count:8,seed:1,spread:1,strength:1)
        try no{_=try D.expand(nan,canvasWidth:480,canvasHeight:320)}
        try no{_=try D.expand(decode(base),canvasWidth:Int.max,canvasHeight:17)}
        print("PASS \(good) environment recipe checks: schema/bounds/regular geometry and deterministic art direction. No model or network.")
    }
}
