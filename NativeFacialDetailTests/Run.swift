import Foundation
@main enum FacialProbes {
    static func main()throws {
        typealias N=NativeFacialDetails
        let eye:[String:Any]=["id":"focus","target":"face","kind":"eyePlanes","guide":[[225,300],[241,280],[269,278],[288,295],[273,310],[242,314]],"palette":["#312F45","#D8DFDC","#617C75","#899598","#FFEDBF"],"inkWidth":2.1,"light":[-0.8,-0.6],"iris":[0.55,0.52,0.21,0.42]]
        let lip:[String:Any]=["id":"lip","target":"face","kind":"lipPlanes","guide":[[231,371],[245,364],[260,361],[273,368],[263,384],[243,384]],"palette":["#532F3E","#AF6571","#C78181","#76464F","#F1AEA0"],"inkWidth":1.2,"light":[-0.8,-0.6],"parting":[0.48,0.52,0.12]]
        func paint(_ d:[String:Any])throws->String {
            let recipe=try JSONDecoder().decode(N.Recipe.self,from:JSONSerialization.data(withJSONObject:d))
            return try N.expand(recipe,canvasWidth:1200,canvasHeight:1600)
        }
        var n=0
        func need(_ ok:Bool,_ s:String)throws {guard ok else {throw N.Issue(s)};n+=1}
        for orig in [eye,lip] {
            let plain=try paint(orig)
            try need(try paint(orig)==plain && plain.contains("C") && plain.utf8.count<=43008,"nondeterministic or degenerate face geometry")
            for i in 0..<7 {
                var turned=orig
                let angle=Double(i-3)*0.21,scale=0.63+0.2*Double(i),co=cos(angle),si=sin(angle)
                turned["guide"]=(orig["guide"] as! [[Int]]).map{pt in let x=Double(pt[0]-230)*scale,y=Double(pt[1]-300)*scale;return [260+co*x-si*y,410+si*x+co*y]}
                try need(try paint(turned) != plain,"rotating guide did not change planes")
            }
            for bad:[String:Any] in [
                ["guide":[[100,100],[130,150],[150,167],[190,100],[140,125],[120,125]]],
                ["guide":[[100,100],[190,60],[110,30],[200,100],[170,125],[120,125]]],
                ["guide":[[100,100],[130,60],[150,30],[110,500],[140,125],[120,125]]],
                ["guide":Array(repeating:[400,900],count:5)],["target":"invalid test"],["id":"face"],
                ["light":[0.001,0.01]],["inkWidth":23],["inkWidth":0.001],["image":"not allowed"],["palette":["#abcdef"]],
                ["light":[1,1,1]],["guide":[[1,2,3]]],["fixedTemplate":"profile"],["parting":NSNull(),"iris":NSNull()] ] {
                let invalid=orig.merging(bad){_,v in v}
                do {_=try paint(invalid)}catch {n+=1;continue};throw N.Issue("invalid face contract admitted")
            }
        }
        for u in [0.06,0.18,0.5,0.82,0.94] {
            var a=eye;a["iris"]=[u,0.56,0.28,0.5]
            try need(try paint(a) != paint(eye),"gaze has no effect")
        }
        for gap in [0.0,0.1,0.44] {
            var a=lip;a["parting"]=[0.46,0.57,gap]
            try need(try paint(a) != paint(lip),"seam/gap has no effect")
        }
        print("PASS \(n) local facial geometry/codec checks. No image model or external geometry.")
    }
}
