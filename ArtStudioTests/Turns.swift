import Foundation

enum TurnSuite {
    static func run()throws->Int {
        var passed=0
        func check(_ value:Bool,_ msg:String)throws {guard value else {throw ArtStudio.Problem("turn fixture: "+msg)};passed+=1}
        func no(_ f:()throws->Void)throws {do {try f()} catch {passed+=1;return};throw ArtStudio.Problem("turn fixture: unexpectedly accepted")}
        func part(_ id:String)->ArtStudio.Part {.init(id:id,name:id,direction:"test: measured registration",x:50,y:50)}
        let p=ArtStudio.Plan(name:"Test actor",look:"two-tone costume",palette:["#F2B392","#36597C"],parts:["head","coat","gaze"].map(part))
        func art(_ id:String,_ color:String,_ path:String)throws->NativeArtMaster.Block {
            let json:[String:Any]=["id":id,"name":id,"marks":[["path":path,"fill":color]]]
            return try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:json))
        }
        let frontHead="M 370 205 L 625 205 L 625 445 L 370 445 Z"
        let sideHead="M 395 205 L 575 220 L 582 277 L 625 320 L 569 330 L 550 401 L 478 445 L 415 415 L 366 298 Z"
        let frontCoat="M 255 462 L 755 462 L 755 900 L 255 900 Z"
        let sideCoat="M 372 462 L 604 476 L 636 634 L 591 900 L 354 875 L 367 580 Z"
        func build(_ name:String,_ head:String,_ coat:String,_ skin:String="#F2B392",_ uniform:String="#36597C",_ occlude:Bool=false)throws->NativeArtMaster {
            var m=try NativeArtMaster(name:name,width:1200,height:1600)
            for b in [try art("head",skin,head),try art("coat",uniform,coat),try art("gaze","#332B38","M 490 307 L 512 307 L 510 313 L 492 314 Z")] {
                try m.apply(b,expectedID:b.id,replacing:false)
            }
            if occlude {
                let veil=##"{"id":"mist","name":"veil","marks":[{"path":"M 320 160 L 650 160 L 650 454 L 320 454 Z","gradient":{"kind":"linear","from":[0,0],"to":[1,0],"stops":[{"at":0,"color":"#998888"},{"at":1,"color":"#FFFFFF"}]}}]}"##
                try m.apply(NativeArtMaster.decodeBlock(Data(veil.utf8)),expectedID:"mist",replacing:false)
            }
            return m
        }
        var source=try ArtStudio.Draft(kind:.actor,brief:"test",plan:p,scope:UUID(),model:"mock",review:false)
        source.master=try build(p.name,frontHead,frontCoat);source.publishedDocument="mock-original"
        let snapshot=source.master,stack=try ArtTurn.Stack(source.master)
        let layout=ArtTurn.Layout(head:"head",coat:"coat",rows:["coat","head","gaze"].map{.init(id:$0,x:50,y:50,direction:"Redraw in the target coordinates.")})
        let old=NativeArtSeam(id:"collar",behind:"head",front:"coat",x:550,y:435,radius:3)
        var contactPlan=p;contactPlan.seams=[old]
        var registered=try ArtStudio.Draft(kind:.actor,brief:"coat on top of neck",plan:contactPlan,scope:UUID(),model:"mock",review:false)
        func block(_ b:NativeArtMaster.Block,_ anchors:[String:[Int]])throws->NativeArtMaster.Block {
            var o=try JSONSerialization.jsonObject(with:JSONEncoder().encode(b)) as! [String:Any];o["anchors"]=anchors
            return try NativeArtMaster.decodeBlock(JSONSerialization.data(withJSONObject:o))
        }
        for a in [
            try block(art("head","#F2B392",frontHead),["collar":[550,435]]),
            try block(art("coat","#36597C","M 255 420 L 755 420 L 755 900 L 255 900 Z"),["collar":[550,435]]),
            try art("gaze","#222222","M 490 307 L 512 307 L 510 313 L 492 314 Z")
        ] {try registered.accept(a,part:contactPlan.parts.first(where:{$0.id==a.id})!,replacing:false)}
        let anchorSource=try ArtTurn.inputs(registered,.front,stack:ArtTurn.Stack(registered.master),part:"head")
        try check(anchorSource.contains("collar") && anchorSource.contains("(550,435)"),"native source contact is explicit")
        let relocated=NativeArtSeam(id:"collar",behind:"coat",front:"head",x:497,y:430,radius:2)
        var targetLayout=layout;targetLayout.seams=[relocated]
        try check(try targetLayout.plan(registered,target:.profile).seams==[relocated],"new view recomputes contact location/depth with stable partners")
        try no {_=try layout.plan(registered,target:.profile)}
        targetLayout.seams=[.init(id:"collar",behind:"head",front:"gaze",x:500,y:430,radius:3)]
        try no {_=try targetLayout.plan(registered,target:.profile)}
        targetLayout.seams=[.init(id:"collar",behind:"coat",front:"head",x:1210,y:430,radius:3)]
        try no {_=try targetLayout.plan(registered,target:.profile)}
        let targetPlan=try layout.plan(source,target:.profile)
        try check(targetPlan.parts.map(\.id)==["coat","head","gaze"] && targetPlan.palette==p.palette,"source colours and semantic IDs preserved; order can change")
        try check(ArtStudio.Command.parse("角色转面：三分之四→正面") == .view(.quarter,.front) && ArtStudio.Command.parse("角色转面：正面→正面") == .invalid && ArtStudio.Command.parse("故事角色转面：正面→背面")==nil,"literal target route only")
        try no {_=try layout.plan(source,target:.back)}
        let wrong=ArtTurn.Layout(head:"head",coat:"gaze",rows:layout.rows)
        try no {_=try wrong.plan(source,target:.profile)}
        let odd=ArtTurn.Layout(head:"head",coat:"coat",rows:layout.rows+[.init(id:"rogue",x:50,y:50,direction:"another part")])
        try no {_=try odd.plan(source,target:.profile)}
        let visible=try ArtTurn.inputs(source,.front,stack:stack,part:"head")
        try check(visible.contains("#F2B392") && visible.contains("370") && visible.contains("cross-sections") && visible.contains("M 370"),"contains actual measured paints, silhouettes and path geometry")
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:source.master)}
        let good=try build(targetPlan.name,sideHead,sideCoat)
        try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:good)
        try check(try ProjectFile.decode(JSONEncoder().encode(good.project())).layers==good.project().layers,"distinct editable native project reopens")
        try check(source.master==snapshot,"acceptable view does not alter source")
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:build("wrong",sideHead,sideCoat,"#16FF22"))}
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:build("wrong",sideHead,sideCoat,"#F2B392","#FF2010"))}
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:build("wow","M 395 205 L 560 210 L 548 275 L 435 280 Z",sideCoat))}
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:build("flat",sideHead,frontCoat))}
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.profile,layout:layout,master:build("hidden",sideHead,sideCoat,"#F2B392","#36597C",true))}
        try check(ArtStudio.Command.parse("角色转面：正面→三分之四")==(.view(.front,.quarter)),"three-quarter is a real target")
        try no {_=try layout.plan(source,target:.quarter)}
        var qLayout=layout
        let eyeInk="#332B38"
        let q=ArtTurn.Quarter(near:.init(group:"gaze",ink:eyeInk,x0:441,y0:306,x1:473,y1:306),
                              far:.init(group:"gaze",ink:eyeInk,x0:536,y0:309,x1:551,y1:309),
                              noseGroup:"gaze",noseInk:eyeInk,noseX:513,noseY:346)
        qLayout.quarter=q
        _=try qLayout.plan(source,target:.quarter)
        var qc=good
        let ink=try art("gaze",eyeInk,"M 440 302 L 474 302 L 474 310 L 440 310 Z M 535 306 L 552 306 L 552 313 L 535 313 Z M 511 344 L 515 344 L 515 348 L 511 348 Z")
        try qc.apply(ink,expectedID:"gaze",replacing:true)
        try ArtTurn.approve(source:stack,angle:.front,target:.quarter,layout:qLayout,master:qc)
        let rebuilt=try NativeArtMaster.reopen(qc.archive())
        try ArtTurn.approve(source:stack,angle:.front,target:.quarter,layout:qLayout,master:rebuilt)
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.quarter,layout:qLayout,master:good)}
        var covered=qc
        let cover=try art("cover","#F2B392","M 420 280 L 565 280 L 565 370 L 420 370 Z")
        try covered.apply(cover,expectedID:"cover",replacing:false)
        try no {try ArtTurn.approve(source:stack,angle:.front,target:.quarter,layout:qLayout,master:covered)}
        // Both marks are supported by the actual underlying coat, not just a nominal side.
        func marked(_ m:NativeArtMaster,_ path:String,_ colour:String="#D93450")throws->NativeArtMaster {
            var v=m;try v.apply(art("identity-mark",colour,path),expectedID:"identity-mark",replacing:false);return v
        }
        let badgeFront="M 333 563 L 363 563 L 363 583 L 333 583 Z"
        let badgeQuarter="M 410 566 L 430 566 L 430 582 L 410 582 Z"
        let bSource=try ArtTurn.Stack(marked(source.master,badgeFront))
        var protectedLayout=qLayout;protectedLayout.badgeLock=true
        let same=try marked(qc,badgeQuarter)
        try ArtTurn.approve(source:bSource,angle:.front,target:.quarter,layout:protectedLayout,master:same)
        let opposite=try marked(qc,"M 566 566 L 586 566 L 586 582 L 566 582 Z")
        try no {try ArtTurn.approve(source:bSource,angle:.front,target:.quarter,layout:protectedLayout,master:opposite)}
        let wrongInk=try marked(qc,badgeQuarter,"#45DD52")
        try no {try ArtTurn.approve(source:bSource,angle:.front,target:.quarter,layout:protectedLayout,master:wrongInk)}
        try no {_=try ArtTurn.measureBadge(ArtTurn.Stack(marked(source.master,badgeFront,"#36597C")),coat:"coat")}
        try no {_=try ArtTurn.measureBadge(ArtTurn.Stack(marked(source.master,"M 10 565 L 30 565 L 30 585 L 10 585 Z")),coat:"coat")}
        let sideStack=try ArtTurn.Stack(good)
        let mirror=try build("mirrored","M 605 205 L 425 220 L 418 277 L 375 320 L 431 330 L 450 401 L 522 445 L 585 415 L 634 298 Z","M 628 462 L 396 476 L 364 634 L 409 900 L 646 875 L 633 580 Z")
        try no {try ArtTurn.approve(source:sideStack,angle:.profile,target:.back,layout:layout,master:mirror)}
        // Optional, explicitly local previous model-authored character. Never upload its bytes or publish it as another new angle.
        let env=ProcessInfo.processInfo.environment
        if let plan=env["ANIMUSE_TURN_FIXTURE_PLAN"],let master=env["ANIMUSE_TURN_FIXTURE_MASTER"] {
            let original=try JSONDecoder().decode(ArtStudio.Plan.self,from:Data(contentsOf:URL(fileURLWithPath:plan)))
            let m=try NativeArtMaster.reopen(Data(contentsOf:URL(fileURLWithPath:master)))
            var d=try ArtStudio.Draft(kind:.actor,brief:"locally accepted reference",plan:original,scope:UUID(),model:"fixture",review:false)
            d.master=m;try d.validate(scope:d.scope,model:d.model)
            let s=try ArtTurn.Stack(m),x=try s.sample("head-neck"),y=try s.sample("field-jacket")
            let excerpt=try ArtTurn.inputs(d,.quarter,stack:s,part:"field-jacket")
            try check(x.count>=13 && y.count>=13 && !x.dominant.isEmpty && !y.dominant.isEmpty && excerpt.contains("Source contour excerpts"),"actual prior character has visible identity evidence")
            try check(try NativeArtMaster.reopen(m.archive())==m,"actual source master unchanged and reopenable")
            print("Local supplied original: native head/garment visible samples \(x.count), \(y.count). No network; no claim a new angle was generated by the app.")
        }
        return passed
    }
}
