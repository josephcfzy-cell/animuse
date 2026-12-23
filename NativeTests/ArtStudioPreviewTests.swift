import XCTest
import ImageIO
import CoreGraphics
@testable import Animuse

/// Hosted iOS/Metal diagnostic. No actual model is contacted, and this fixture is not an art sample.
final class ArtStudioPreviewTests:XCTestCase {
    func testConstructedFaceUsesVisibleOwnedPupilsNotLookalikeHair() async throws {
        typealias A=ArtStudio;typealias D=A.HeadDrawing
        let head=A.Part(id:"head",name:"Head",direction:"original",x:50,y:32),cover=A.Part(id:"lock",name:"Hair",direction:"outside",x:65,y:30)
        let plan=A.Plan(name:"Head",look:"original",palette:["#382937","#C59680"],parts:[head,cover])
        var ch=A.HeadChart(part:"head",cx:600,cy:500,width:256,height:300,yaw:24,pitch:3,roll:6,eyeY:42,noseY:62,mouthY:76,gap:45,eyeWidth:22,mouthWidth:34,gazeX:22,gazeY:0,left:.open,right:.open,planes:0)
        let p:([[Double]],String,Double?)->D.Pen={.init(curve:$0,color:$1,width:$2,pressure:nil)}
        let shape=p([[50,0],[85,0,100,20,100,49],[100,76,73,98,52,100],[26,98,0,79,0,46],[0,19,18,0,50,0]],"#C59680",nil)
        let brow=p([[4,65],[39,23,65,23,96,58]],"#392C36",3)
        let eye=D.Eye(corners:[54,50],top:[27,7,70,9],bottom:[28,85,69,90],colors:["#EDDFD9","#6F7776","#261E29","#3B2E38"],radius:0.21,pupil:0.60,weight:2)
        let side=D.Side(brow:brow,open:eye,closed:nil)
        var packet=D(skin:shape,planes:[],left:side,right:side,nose:p([[38,8],[52,54,68,74],[40,83]],"#764F50",3),lip:p([[5,52],[32,31,77,42,96,56],[75,85,29,83,5,52]],"#A9646E",nil),seam:p([[8,52],[33,54,73,57,93,56]],"#523943",2))
        ch.relief = .init(finish:.soft,key:[-65,-40,62],light:1,shade:0,strength:64,sites:[.leftSocket,.bridge,.rightCheek])
        let boundary:[[Double]]=[[5,44],[18,6,68,4,94,40],[82,70,50,94,11,72],[3,62,5,44]]
        packet.surfaces=[.init(site:.leftSocket,curve:boundary,normal:[43,35,46],shelter:65),
                         .init(site:.bridge,curve:boundary,normal:[-86,-38,45],shelter:0),
                         .init(site:.rightCheek,curve:boundary,normal:[81,32,42],shelter:18)]
        var d=try A.Draft(kind:.actor,brief:"mock",plan:plan,scope:UUID(),model:"offline",review:false,staged:true);d.standaloneHead=ch
        try d.accept(packet.block(ch,plan:plan),part:head,replacing:false)
        let worker=ArtStudioRender(),first=try await worker.inspectHead(d,ch)
        XCTAssertTrue(first.faults.isEmpty);XCTAssertTrue(first.editable.contains("rightEye"))
        XCTAssertGreaterThanOrEqual(first.tonal.count,2)
        var acting=ch;acting.beat = .init(left:.init(brow:55,lid:42,pull:64),right:.init(brow:-16,lid:12,pull:-26),intent:"Tries not to answer.")
        acting.rimCount=1;acting.fringe = .init(part:cover.id,reach:5,density:30)
        var actingPaint=packet
        actingPaint.edges=[.init(start:24,end:44,color:"#59404B",width:3.5,forces:[0.06,0.78,1,0.07])]
        actingPaint.lock=p([[16,1],[24,0,40,2,44,5],[43,14,36,30,29,32],[32,16,22,10,16,1]],"#42303D",nil)
        var actor=try A.Draft(kind:.actor,brief:"face and fringe",plan:plan,scope:UUID(),model:"offline",review:false,staged:true)
        actor.standaloneHead=acting
        try actor.accept(actingPaint.block(acting,plan:plan),part:head,replacing:false)
        actor.faceSource=try actingPaint.source(acting,plan:plan);let source=try XCTUnwrap(actor.faceSource)
        try actor.accept(XCTUnwrap(source.fringe),part:cover,replacing:false)
        let seen=try await worker.inspectHead(actor,acting)
        XCTAssertFalse(seen.faults.contains(126));XCTAssertFalse(seen.faults.contains(127));XCTAssertFalse(seen.faults.contains(128))
        var unchanged=actor;try unchanged.master.apply(XCTUnwrap(source.neutral),expectedID:head.id,replacing:true)
        let neutral=try await worker.inspectHead(unchanged,acting)
        XCTAssertTrue(neutral.faults.contains(126),"foreground and true skin lighting alone do not count as a facial performance")
        var optics=ch
        optics.optics = .init(left:.init(catchlight:true,tear:true),right:.init(catchlight:true,tear:false),lamp:nil,wings:0,lipTone:true)
        var glassPaint=packet
        let leftIris=A.OpticalPaint.Iris(crown:[0.73,0.91,0.68,0.89,0.76],root:[0.89,0.68,0.91,0.76,0.87],collar:0.86,inner:"#75B09B",depth:69,tear:[16,84,9])
        let rightIris=A.OpticalPaint.Iris(crown:[0.83,0.69,0.92,0.75,0.88],root:[0.70,0.89,0.74,0.91,0.76],collar:0.85,inner:"#7B9B9D",depth:66,tear:nil)
        glassPaint.glass = .init(left:leftIris,right:rightIris,window:[[-86,-46],[76,-51],[82,61],[-75,54]],size:38,density:90,lip:[1,52,61])
        var portrait=try A.Draft(kind:.actor,brief:"painted optical face",plan:plan,scope:UUID(),model:"offline",review:false,staged:true)
        portrait.standaloneHead=optics
        try portrait.accept(glassPaint.block(optics,plan:plan),part:head,replacing:false);portrait.faceSource=try glassPaint.source(optics,plan:plan)
        let fixed=try XCTUnwrap(portrait.headChart),glazed=try await worker.inspectHead(portrait,fixed)
        XCTAssertTrue(glazed.optical.contains("leftEye:sclera"));XCTAssertTrue(glazed.optical.contains("leftEye:iris"))
        XCTAssertTrue(glazed.optical.contains("leftEye:tear"));XCTAssertTrue(glazed.optical.contains("mouth:lip"))
        let eyeCenter=fixed.axis("leftEye").0,lx=Int(eyeCenter.x),ly=Int(eyeCenter.y)
        let hideEye="M \(lx-58) \(ly-34) L \(lx+58) \(ly-34) L \(lx+58) \(ly+34) L \(lx-58) \(ly+34) Z"
        let hair=try JSONSerialization.data(withJSONObject:["id":"lock","name":"Near dark fringe","marks":[["path":hideEye,"fill":"#758F84"]]])
        try portrait.accept(NativeArtMaster.decodeBlock(hair),part:cover,replacing:false)
        let occulted=try await worker.inspectHead(portrait,fixed)
        XCTAssertTrue(occulted.faults.contains(130));XCTAssertFalse(occulted.optical.contains("leftEye:catch"));XCTAssertFalse(occulted.optical.contains("leftEye:iris"))
        var veiled=d
        let veil=try JSONSerialization.data(withJSONObject:["id":"lock","name":"Hair","marks":[["path":"M 390 265 L 815 265 L 815 755 L 390 755 Z","fill":"#C59680"]]])
        try veiled.accept(NativeArtMaster.decodeBlock(veil),part:cover,replacing:false)
        let covered=try await worker.inspectHead(veiled,ch)
        XCTAssertTrue(covered.faults.contains(125));XCTAssertTrue(covered.tonal.isEmpty)
        let c=ch.axis("rightEye").0,x=Int(c.x),y=Int(c.y)
        let path="M \(x-36) \(y-24) L \(x+36) \(y-24) L \(x+36) \(y+24) L \(x-36) \(y+24) Z"
        let block=try JSONSerialization.data(withJSONObject:["id":"lock","name":"Hair","marks":[["path":path,"fill":"#261E29"]]])
        try d.accept(NativeArtMaster.decodeBlock(block),part:cover,replacing:false)
        let obscured=try await worker.inspectHead(d,ch)
        XCTAssertTrue(obscured.faults.contains(100+ch.bands.firstIndex(where:{$0.role=="rightEye"})!))
        XCTAssertFalse(obscured.editable.contains("rightEye"))
    }
    func testPortraitFinishRendersVisibleInnerPlanesAndRejectsOccludedInk() async throws {
        let face=ArtStudio.Part(id:"face",name:"Face",direction:"near eye",x:50,y:35)
        let cover=ArtStudio.Part(id:"cover",name:"Foreground",direction:"hair",x:45,y:35)
        let spec=##"{"part":"face","feature":"eye","face":{"id":"gaze","kind":"eyePlanes","target":"face","guide":[[531,551],[549,530],[578,528],[605,548],[576,568],[546,566]],"palette":["#302537","#DAE0D8","#746B7D","#8B7584","#FFE9C8"],"inkWidth":2,"light":[-0.8,-0.6],"iris":[0.57,0.53,0.21,0.36]}}"##
        let recipe=try JSONDecoder().decode(ArtStudio.PortraitFinish.self,from:Data(spec.utf8))
        func fixture(_ hidden:Bool)throws->ArtStudio.Draft {
            let guide=ArtStudio.StudyGuide(track:"reach",nodes:[(292,250),(292,480),(750,500)].map{
                .init(part:"face",ink:"#C59888",x:$0.0,y:$0.1)
            })
            let plan=ArtStudio.Plan(name:"Near",look:"fixture",palette:["#302537","#C59888"],parts:[face,cover],proof:guide)
            var d=try ArtStudio.Draft(kind:.actor,brief:"fixture",plan:plan,scope:UUID(),model:"offline",review:false,staged:true)
            for (p,shape,color) in [(face,"M 350 300 L 900 300 L 900 1000 L 350 1000 Z","#C59888"),
                                    (cover,hidden ? "M 488 488 L 650 488 L 650 610 L 488 610 Z":"M 620 1000 L 900 1000 L 900 1320 L 620 1320 Z","#292735")] {
                let block="{\"id\":\"\(p.id)\",\"name\":\"\(p.name)\",\"marks\":[{\"path\":\"\(shape)\",\"fill\":\"\(color)\"}]}"
                try d.accept(NativeArtMaster.decodeBlock(Data(block.utf8)),part:p,replacing:false)
            }
            d.refinementCursor=4;return d
        }
        let old=try fixture(false),test=try recipe.candidate(old,focus:face)
        let (before,after)=try await ArtStudioRender().portraitProof(old,test)
        XCTAssertNotEqual(before,after)
        for data in [before,after] {
            let src=try XCTUnwrap(CGImageSourceCreateWithData(data as CFData,nil)),crop=try XCTUnwrap(CGImageSourceCreateImageAtIndex(src,0,nil))
            XCTAssertEqual(crop.width,384);XCTAssertEqual(crop.height,384)
        }
        let worker=ArtStudioRender(),q=ArtStudio.FocalTarget(part:"face",feature:"eye",x:50,y:35,observed:"lid",intent:"clean")
        let visible=try await worker.visibleFoci(old,[(q,face)])
        XCTAssertEqual(visible,[true])
        let pair=try await worker.automaticBoards(old,test)
        XCTAssertEqual(pair.count,2)
        for (k,data) in pair.enumerated() {
            let src=try XCTUnwrap(CGImageSourceCreateWithData(data as CFData,nil)),img=try XCTUnwrap(CGImageSourceCreateImageAtIndex(src,0,nil))
            XCTAssertEqual(img.width,k==0 ? 600:768);XCTAssertEqual(img.height,k==0 ? 400:384);XCTAssertLessThanOrEqual(data.count,768*1024)
        }
        let scarf=ArtStudio.Part(id:"cover",name:"Cloth",direction:"quiet wool",x:62,y:73)
        var ensemble=old
        let look=ArtStudio.EnsembleDirection(echo:"cover",key:1,shade:0,mix:14,echoWeight:80,echoOpacity:75,lighting:"window light",material:"wool")
        ensemble.automaticPortrait = .init(aim:.init(lead:"face",protectX:5,protectY:80,keep:"left silence",ensemble:look))
        let eq=ArtStudio.FocalTarget(part:scarf.id,feature:"gesture",x:scarf.x,y:scarf.y,observed:"fold",intent:"echo")
        let sources=try await worker.visibleFoci(ensemble,[(q,face),(eq,scarf)])
        XCTAssertEqual(sources,[true,true])
        let lead=try recipe.candidate(ensemble,focus:face,direction:look)
        let line=##"{"part":"cover","feature":"gesture","ink":[{"path":"M 710 1168 Q 743 1155 775 1167","stroke":"#B89792","width":6,"pathPressure":[[0.1],[0.75,1,0.1]]}]}"##
        let echo=try JSONDecoder().decode(ArtStudio.PortraitFinish.self,from:Data(line.utf8))
        let layered=try echo.candidate(lead.full,focus:scarf,direction:look,support:true)
        let triple=try await worker.ensembleBoards(ensemble,lead,layered)
        XCTAssertEqual(triple.boards.count,2);XCTAssertTrue(triple.evidence.contains("supporting near-target"))
        for (i,data) in triple.boards.enumerated() {
            let src=try XCTUnwrap(CGImageSourceCreateWithData(data as CFData,nil)),img=try XCTUnwrap(CGImageSourceCreateImageAtIndex(src,0,nil))
            XCTAssertEqual(img.width,i==0 ? 900:768);XCTAssertEqual(img.height,i==0 ? 400:768);XCTAssertLessThanOrEqual(data.count,768*1024)
        }
        let hidden=try fixture(true),behind=try recipe.candidate(hidden,focus:face)
        let noContribution=try await worker.visibleFoci(hidden,[(q,face)])
        XCTAssertEqual(noContribution,[false])
        do {_=try await ArtStudioRender().portraitProof(hidden,behind);XCTFail("occluding foreground must hide the improvement")}
        catch is ArtStudio.Problem {}
    }
    func testLocalWardrobeBoardsHaveVisibleDistinctMaterialsAndKeepSource() async throws {
        typealias A=ArtStudio;typealias W=NativeArtMaster.Wardrobe
        let parts=["face","coat","lining"].map{A.Part(id:$0,name:$0,direction:"test",x:50,y:50)}
        let proof=A.StudyGuide(track:"reach",nodes:[(292,250),(292,480),(750,500)].map{.init(part:"face",ink:"#C59888",x:$0.0,y:$0.1)})
        let plan=A.Plan(name:"Full figure",look:"flat light",palette:["#E2C9AC","#393548"],parts:parts,proof:proof)
        let wool=W.Fabric(name:"wool",parts:["coat"],value:-6,contrast:-12,glaze:14,sheen:0,soft:12,ink:80)
        let silk=W.Fabric(name:"lining",parts:["lining"],value:7,contrast:18,glaze:20,sheen:24,soft:18,ink:108)
        let sheet=W(identity:"face",faceX:50,faceY:35,lamp:.left,groups:[wool,silk])
        var d=try A.Draft(kind:.actor,brief:"test",plan:plan,scope:UUID(),model:"offline",review:true,staged:true)
        for (i,p) in parts.enumerated() {
            let path=["M 350 300 L 900 300 L 900 1000 L 350 1000 Z","M 170 1030 L 590 1030 L 590 1470 L 170 1470 Z","M 680 1030 L 1030 1030 L 1030 1510 L 680 1510 Z"][i]
            let data=try JSONSerialization.data(withJSONObject:["id":p.id,"name":p.name,"marks":[["path":path,"fill":i==0 ? "#C59888":"#85788B"]]])
            try d.accept(NativeArtMaster.decodeBlock(data),part:p,replacing:false)
        }
        d.refinementCursor=6;d.needsVisualPass=false;d.study = .init(style:"ink");d.study!.reviews=1
        d.automaticPortrait = .init(aim:.init(lead:"face",protectX:95,protectY:10,keep:"Keep upper corner.",ensemble:.init(echo:"coat",key:0,shade:1,mix:0,echoWeight:80,echoOpacity:75,lighting:"left",material:"fabric",wardrobe:sheet)),phase:.kept,choice:.init(options:[]),reason:"Keep the eyes.")
        d.publishedDocument="fixture"
        let original=d.master
        let (candidate,a,b,thumb,details)=try await ArtStudioRender().wardrobeBoards(d)
        XCTAssertNotEqual(a,b);XCTAssertEqual(details.count,2);XCTAssertEqual(original,d.master)
        XCTAssertEqual(candidate.master.block(for:"face"),original.block(for:"face"))
        for (data,w,h) in [(a,480,640),(b,480,640),(thumb,180,120)]+details.flatMap({[($0.before,384,384),($0.after,384,384)]}) {
            let input=try XCTUnwrap(CGImageSourceCreateWithData(data as CFData,nil)),img=try XCTUnwrap(CGImageSourceCreateImageAtIndex(input,0,nil))
            XCTAssertEqual(img.width,w);XCTAssertEqual(img.height,h)
        }
    }
    func testFullNativeCanvasAndDistinctUnscaledDetailWindows() async throws {
        let parts=["left","right","ink"].enumerated().map { i,id in
            ArtStudio.Part(id:id,name:id,direction:"Test placement",x:[25,75,50][i],y:50)
        }
        let plan=ArtStudio.Plan(name:"Preview isolation",look:"test",palette:["#FF0000","#0000FF"],parts:parts)
        var candidate=try ArtStudio.Draft(kind:.environment,brief:"test",plan:plan,scope:UUID(),model:"fixture",review:true)
        let fills=["#FF0000","#0000FF","#FFFF00"],xs=[(0,800),(800,1600),(798,802)]
        for (i,part) in parts.enumerated() {
            let (l,r)=xs[i]
            let raw="{\"id\":\"\(part.id)\",\"name\":\"\(part.id)\",\"marks\":[{\"path\":\"M \(l) 0 L \(r) 0 L \(r) 900 L \(l) 900 Z\",\"fill\":\"\(fills[i])\"}]}"
            try candidate.accept(NativeArtMaster.decodeBlock(Data(raw.utf8)),part:part,replacing:false)
        }
        let frames=try await ArtStudioRender().pictures(candidate,details:[parts[0],parts[1]])
        XCTAssertEqual(frames.count,3)
        func image(_ d:Data)throws -> CGImage {
            let src=try XCTUnwrap(CGImageSourceCreateWithData(d as CFData,nil))
            return try XCTUnwrap(CGImageSourceCreateImageAtIndex(src,0,nil))
        }
        let overview=try image(frames[0]),left=try image(frames[1]),right=try image(frames[2])
        XCTAssertEqual(overview.width,640);XCTAssertEqual(overview.height,360)
        XCTAssertEqual(left.width,384);XCTAssertEqual(left.height,384)
        XCTAssertEqual(right.width,384);XCTAssertEqual(right.height,384)
        func channels(_ image:CGImage)throws -> [UInt8] {
            let ctx=try XCTUnwrap(CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            ctx.draw(image,in:CGRect(x:0,y:0,width:1,height:1))
            let p=try XCTUnwrap(ctx.data).assumingMemoryBound(to:UInt8.self)
            return (0..<4).map{p[$0]}
        }
        let a=try channels(left),b=try channels(right)
        XCTAssertGreaterThan(Int(a[0])-Int(a[2]),100);XCTAssertGreaterThan(Int(b[2])-Int(b[0]),100)
    }
    func testNativeStudyUsesRealLayerContributionAndProtectedPixels() async throws {
        let parts=["far","middle","near"].map{ArtStudio.Part(id:$0,name:$0,direction:"Visible edge",x:50,y:40)}
        let colors=["#E02030","#208040","#3050E0"],xs=[200,700,1100]
        let guide=ArtStudio.StudyGuide(track:"route",nodes:[2,1,0].map{i in
            .init(part:parts[i].id,ink:colors[i],x:xs[i]*1000/1600,y:310)
        })
        let plan=ArtStudio.Plan(name:"Route",look:"flat",palette:colors,parts:parts,proof:guide)
        var d=try ArtStudio.Draft(kind:.environment,brief:"route",plan:plan,scope:UUID(),model:"mock",review:true,staged:true)
        func block(_ i:Int,_ color:String,_ x:Int)throws->NativeArtMaster.Block {
            let json="{\"id\":\"\(parts[i].id)\",\"name\":\"\(parts[i].id)\",\"marks\":[{\"path\":\"M \(x) 200 L \(x+80) 200 L \(x+80) 360 L \(x) 360 Z\",\"fill\":\"\(color)\"}]}"
            return try NativeArtMaster.decodeBlock(Data(json.utf8))
        }
        for i in parts.indices {try d.accept(block(i,colors[i],xs[i]),part:parts[i],replacing:false)}
        let renderer=ArtStudioRender()
        let actual=try await renderer.structure(d)
        XCTAssertTrue(actual.isEmpty)
        var changed=d
        try changed.accept(block(1,"#920292",xs[1]),part:parts[1],replacing:true)
        let faulty=try await renderer.structure(changed)
        XCTAssertEqual(faulty,[1])
        let focus=ArtStudio.Part(id:"middle",name:"middle",direction:"edge",x:46,y:31)
        let box=ArtStudio.StudyWindow(focus:focus,width:1600,height:900)
        try await renderer.protect(d,changed,box)
        var escaped=d
        try escaped.accept(block(1,colors[1],1280),part:parts[1],replacing:true)
        do {try await renderer.protect(d,escaped,box);XCTFail("escape outside local window")}
        catch let e as ArtStudio.Problem {XCTAssertTrue(e.message.contains("窗口以外"))}
    }
    func testTwoStreetCamerasAreMeasuredFromNativePaint() async throws {
        let bytes=Data(##"{"camera":{"x":0,"eye":16,"focal":850,"vp":800,"horizon":415},"near":{"part":"near","x":-95,"z":130,"width":42,"depth":50,"height":44,"edge":"#282F38","front":"#C79168","side":"#685147"},"middle":{"part":"middle","x":-70,"z":265,"width":25,"depth":75,"height":55,"edge":"#303440","front":"#C69E80","side":"#63554E"},"far":{"part":"far","x":16,"y":28,"z":470,"ink":"#504550"},"frontLit":true}"##.utf8),street=try JSONDecoder().decode(ArtStudio.Street.self,from:bytes)
        let parts=["far","middle","near"].map{ArtStudio.Part(id:$0,name:$0,direction:"walls",x:50,y:40)}
        var original=ArtStudio.Plan(name:"Street",look:"level",palette:["#FFFFFF","#282F38"],parts:parts)
        original.street=street;original.proof=street.route
        func art(_ plan:ArtStudio.Plan,geometry:ArtStudio.Street,omitShadow:Bool=false)throws->ArtStudio.Draft {
            var d=try ArtStudio.Draft(kind:.environment,brief:"native test",plan:plan,scope:UUID(),model:"test",review:true,staged:true)
            func draw(_ part:ArtStudio.Part,_ marks:[[String:Any]])throws {
                let data=try JSONSerialization.data(withJSONObject:["id":part.id,"name":part.name,"marks":marks])
                try d.accept(NativeArtMaster.decodeBlock(data),part:part,replacing:false)
            }
            func fmt(_ p:Vec2)->String {String(format:"%.2f %.2f",locale:Locale(identifier:"en_US_POSIX"),p.x,p.y)}
            func path(_ pts:[Vec2],closed:Bool)->String {"M "+pts.map(fmt).joined(separator:" L ")+(closed ? " Z":"")}
            let f=geometry.project(Double(geometry.far.x),Double(geometry.far.y),Double(geometry.far.z))
            try draw(parts[0],[["path":path([f,f+Vec2(60,0),f+Vec2(60,50),f+Vec2(0,50)],closed:true),"fill":geometry.far.ink]])
            for (i,a) in [geometry.middle,geometry.near].enumerated() {
                let v=geometry.corners(a)
                var marks:[[String:Any]]=[["path":path([v[0],v[1],v[7],v[6]],closed:true),"fill":a.front],["path":path([v[2],v[4],v[5],v[3]],closed:true),"fill":a.side]]
                if let sun=geometry.sun {
                    let e=a.part==geometry.near.part ? sun.near:sun.middle,q=geometry.shadeLayout(a,e,sun)
                    if !omitShadow {marks.append(["path":path(q.shadow,closed:true),"fill":e.shade])}
                    marks.append(["path":path(q.canopy,closed:true),"fill":a.side])
                    marks.append(["path":path([q.canopy[3],q.canopy[2]],closed:false),"stroke":a.edge,"width":6])
                }
                for (a1,b1) in [(0,1),(2,3),(2,4),(6,7)] {marks.append(["path":path([v[a1],v[b1]],closed:false),"stroke":a.edge,"width":6])}
                try draw(parts[i+1],marks)
            }
            return d
        }
        let renderer=ArtStudioRender(),alternate=try street.cameraPlan(from:original,right:true)
        let a=try art(original,geometry:street),b=try art(alternate,geometry:XCTUnwrap(alternate.street))
        let base=try await renderer.measurement(a),target=try await renderer.measurement(b,reference:base.1)
        XCTAssertTrue(base.0.isEmpty);XCTAssertEqual(base.1.count,12);XCTAssertTrue(target.0.isEmpty)
        let stale=try art(alternate,geometry:street),bad=try await renderer.measurement(stale,reference:base.1)
        XCTAssertFalse(bad.0.isEmpty,"copying old screen positions must not pass a new camera")
        var lit=street;lit.sun=try JSONDecoder().decode(ArtStudio.Street.Sun.self,from:Data(##"{"drift":18,"drop":130,"near":{"from":15,"to":83,"height":90,"reach":6,"shade":"#755748"},"middle":{"from":14,"to":84,"height":90,"reach":6,"shade":"#786355"}}"##.utf8))
        var src=original;src.street=lit;src.proof=lit.route
        let anchor=try await renderer.measurement(art(src,geometry:lit))
        XCTAssertTrue(anchor.0.isEmpty);XCTAssertEqual(anchor.1.count,24)
        for shot in [ArtStudio.StreetAngle.high,.low] {
            let plan=try lit.cameraPlan(from:src,right:shot == .high,angle:shot),geometry=try XCTUnwrap(plan.street)
            let correct=try await renderer.measurement(art(plan,geometry:geometry),reference:anchor.1)
            XCTAssertTrue(correct.0.isEmpty)
            let missing=try await renderer.measurement(art(plan,geometry:geometry,omitShadow:true),reference:anchor.1)
            XCTAssertTrue(missing.0.contains(56),"an unpainted projected shadow cannot pass")
        }
    }
    func testLakeTerrainAndReflectionUseActualNativeStack() async throws {try await lakeRenderCases(windMode:false)}
    func testWindLakeMaterialSamplesUseNativeComposites() async throws {try await lakeRenderCases(windMode:true)}
    private func lakeRenderCases(windMode:Bool) async throws {
        var lake=try JSONDecoder().decode(ArtStudio.Lake.self,from:Data(##"{"camera":{"eye":16,"focal":750,"center":800,"horizon":340},"haze":"#C9DCE0","far":{"part":"far","z":500,"xs":[-270,-210,-130,-62,-12],"ys":[0,48,103,55,0],"lit":"#A7C1C4","shade":"#9DB5BA"},"middle":{"part":"middle","z":260,"xs":[12,43,84,128,162],"ys":[0,30,63,33,0],"lit":"#789C8B","shade":"#52776C"},"bank":{"part":"bank","z":130,"xs":[-130,-119,-100,-89,-77],"ys":[0,23,43,22,0],"lit":"#798851","shade":"#354936"},"water":{"left":-290,"right":290,"near":24,"far":620,"color":"#284855","mix":32}}"##.utf8))
        if windMode {lake.wind = .init(reach:30,rock:.init(x:-111,y:9,lit:"#AD906C",shade:"#57463D"),crown:.init(x:-96,y:9,lit:"#ABC378",shade:"#344D43"))}
        let parts=lake.sets.map{ArtStudio.Part(id:$0.part,name:$0.part,direction:"terrain",x:50,y:50)}
        var plan=ArtStudio.Plan(name:"Lake",look:"haze",palette:[lake.haze,lake.water.color],parts:parts)
        plan.lake=lake;plan.proof=lake.route;try lake.validate(plan)
        func fill(_ poly:[Vec2],_ color:String)->[String:Any] {
            let path="M "+poly.map{String(format:"%.2f %.2f",locale:Locale(identifier:"en_US_POSIX"),$0.x,$0.y)}.joined(separator:" L ")+" Z"
            return ["path":path,"fill":color]
        }
        func clip(_ poly:[Vec2],axis:Int,bound:Double,above:Bool)->[Vec2] {
            guard var a=poly.last else{return []};var out=[Vec2]()
            func value(_ p:Vec2)->Double {axis==0 ? p.x:p.y}
            func inside(_ p:Vec2)->Bool {above ? value(p)>=bound:value(p)<=bound}
            for b in poly {
                if inside(a) != inside(b) {let t=(bound-value(a))/(value(b)-value(a));out.append(a+(b-a)*t)}
                if inside(b) {out.append(b)};a=b
            };return out
        }
        func master(_ reflection:Bool,windPaint:Bool=true,hardLeaf:Bool=false)throws->ArtStudio.Draft {
            var d=try ArtStudio.Draft(kind:.environment,brief:"test",plan:plan,scope:UUID(),model:"offline",review:true,staged:true)
            func ridge(_ a:ArtStudio.Lake.Ridge,_ mirror:Bool)->[[String:Any]] {
                let v=lake.line(a,mirror),o=lake.project(Double(a.xs[2]),0,a.z)
                return [fill([v[0],v[1],v[2],o],mirror ? lake.tone(a.lit):a.lit),fill([v[2],v[3],v[4],o],mirror ? lake.tone(a.shade):a.shade)]
            }
            func add(_ index:Int,_ marks:[[String:Any]])throws {
                let p=parts[index],bytes=try JSONSerialization.data(withJSONObject:["id":p.id,"name":p.name,"marks":marks])
                try d.accept(NativeArtMaster.decodeBlock(bytes),part:p,replacing:false)
            }
            let rect=[Vec2(0,0),Vec2(1600,0),Vec2(1600,900),Vec2(0,900)]
            try add(0,[fill(rect,lake.haze)]+ridge(lake.far,false));try add(1,ridge(lake.middle,false))
            let w=lake.water
            let surface=[lake.project(Double(w.left),0,w.far),lake.project(Double(w.right),0,w.far),lake.project(Double(w.right),0,w.near),lake.project(Double(w.left),0,w.near)]
            let lands=[lake.line(lake.far),lake.line(lake.middle)]
            let cuts=([0.0,1600.0]+lands.flatMap{[$0[0].x,$0[4].x]}).sorted()
            var water=[[String:Any]]()
            for (a,b) in zip(cuts,cuts.dropFirst()) {
                let x=(a+b)/2,y=lands.filter{($0[0].x...$0[4].x).contains(x)}.map{$0[0].y}.max() ?? 0
                var strip=clip(clip(surface,axis:0,bound:a,above:true),axis:0,bound:b,above:false)
                strip=clip(clip(strip,axis:1,bound:y,above:true),axis:1,bound:900,above:false)
                if strip.count>=3 {water.append(fill(strip,w.color))}
            }
            if reflection {water+=ridge(lake.far,true)+ridge(lake.middle,true)}
            var near=water+ridge(lake.bank,false)
            if let w=lake.wind,windPaint {
                for (i,p) in lake.windCenters().enumerated() {
                    let dx=Double(w.reach)*(i==0 ? 1.0 : -1.0)
                    let band=[p+Vec2(0,-13),p+Vec2(dx,-6),p+Vec2(dx,6),p+Vec2(0,13)]
                    near.append(fill(band,lake.tone(i==0 ? lake.middle.lit:lake.middle.shade)))
                }
                let s=lake.accentCenter(w.rock)
                func rock(_ y:Double)->[Vec2] {[-30.0,30].map{s+Vec2($0,-0.45*$0+y)}}
                near.append(fill(rock(-25)+Array(rock(25).reversed()),w.rock.lit))
                near.append(fill(rock(-6)+Array(rock(6).reversed()),w.rock.shade))
                let c=lake.accentCenter(w.crown)
                for (lo,hi) in [(-20.0,-6.0),(-6.0,6.0),(6.0,20.0)] {
                    let y=(lo+hi)/2,bow=5*(1-y*y/144)-y*0.25
                    let rect=[c+Vec2(bow-32,lo),c+Vec2(bow+32,lo),c+Vec2(bow+32,hi),c+Vec2(bow-32,hi)]
                    var wash=fill(rect,w.crown.lit)
                    let a=hardLeaf ? 0.49:0.1875,b=hardLeaf ? 0.51:0.8125
                    wash["gradient"]=["kind":"linear","from":[0.0,0.5],"to":[1.0,0.5],"stops":[["at":0.0,"color":w.crown.lit],["at":a,"color":w.crown.lit],["at":b,"color":w.crown.shade],["at":1.0,"color":w.crown.shade]]] as [String:Any]
                    near.append(wash)
                }
            }
            try add(2,near);return d
        }
        let worker=ArtStudioRender(),good=try await worker.measurement(master(true)),missing=try await worker.measurement(master(false))
        XCTAssertTrue(good.0.isEmpty,"native lake fixture should pass all actual layer comparisons")
        let i=try XCTUnwrap(lake.probes.firstIndex(where:{$0.key=="1mp1"}))
        XCTAssertTrue(missing.0.contains(i+3));XCTAssertEqual(lake.finding(i+3)?.target,lake.bank.part)
        if windMode {
            let still=try await worker.measurement(master(true,windPaint:false)),split=try await worker.measurement(master(true,hardLeaf:true))
            let k=try XCTUnwrap(lake.probes.firstIndex(where:{$0.key=="gust012"}))
            XCTAssertTrue(still.0.contains(k+3),"straight reflection must not be accepted as wind")
            XCTAssertTrue(split.0.contains(where:{id in id>=3 && lake.probes[id-3].key.hasPrefix("crown")}))
            var approved=try master(true)
            approved.study = .init(style:"");approved.study?.reviews=1;approved.refinementCursor=6
            approved.needsVisualPass=false;approved.publishedDocument="fixture"
            for hour in ArtStudio.Lake.Hour.allCases {
                let result=try await worker.colorScript(approved,hour:hour)
                XCTAssertTrue(result.name.contains(hour.title))
                XCTAssertEqual(result.layers.map(\.id),try approved.master.project().layers.map(\.id))
            }
        }
    }
    func testNativeMetalFogPreservesTransparentFirstStopAndMarkOpacity() throws {
        let json=##"{"id":"mist","name":"Fog","marks":[{"path":"M 0 0 L 256 0 L 256 256 L 0 256 Z","opacity":0.5,"gradient":{"kind":"linear","from":[0,0],"to":[1,0],"stops":[{"at":0,"color":"#AABBCC00"},{"at":1,"color":"#AABBCCFF"}]}}]}"##
        var art=try NativeArtMaster(name:"Fog test",width:256,height:256)
        try art.apply(NativeArtMaster.decodeBlock(Data(json.utf8)),expectedID:"mist",replacing:false)
        let project=try art.project(),renderer=try XCTUnwrap(Renderer.make())
        renderer.prepare(project:project)
        let px=try XCTUnwrap(renderer.renderBGRA(project:project,time:0,width:256,height:256))
        func alpha(_ x:Int)->Int {Int(px[(128*256+x)*4+3])}
        XCTAssertLessThan(alpha(12),17);XCTAssertTrue((48...80).contains(alpha(128)))
        XCTAssertTrue((105...139).contains(alpha(242)))
    }

}
