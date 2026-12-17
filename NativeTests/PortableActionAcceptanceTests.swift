import XCTest
@testable import Animuse

/// No software rasterizer or model endpoint: the app's native placement
/// controller, reviewed local commands, stored project and Metal only.
final class PortableActionAcceptanceTests: XCTestCase {
    @MainActor func testOneMohoProjectActionIsAnIndependentRetargetableCopy() throws {
        let donor = Bone(name:"原臂",head:Vec2(160,120),length:40,restAngle:12)
        func move(_ dx:Double) -> BoneAnimation {
            var keys = BoneAnimation()
            keys.x = Track(keys:[Keyframe(time:0,value:0,easing:.linear),
                                 Keyframe(time:1,value:dx,easing:.linear)])
            keys.rotation = Track(keys:[Keyframe(time:0,value:0,easing:.linear),
                                        Keyframe(time:1,value:-28,easing:.linear)])
            return keys
        }
        var source = Project(name:"private donor project")
        source.canvasWidth = 320; source.canvasHeight = 240; source.fps = 24
        source.bones = [donor]
        source.actions = [ActionClip(name:"挥手",duration:1,bones:[donor.id:move(10)],layers:[:]),
                          ActionClip(name:"另一动作",duration:1,bones:[donor.id:move(-20)],layers:[:])]
        let bytes = try MohoExchange.encode(source).bytes
        let library = try MohoActionShelf(bytes)
        XCTAssertEqual(library.entries.count,2)
        let entry = try XCTUnwrap(library.entries.first { $0.name == "挥手" })
        let chosen = try library.pick(entry.id)
        let packet = try PortableAction.export(chosen.clip,from:chosen.project)
        let body = String(decoding:packet,as:UTF8.self)
        XCTAssertFalse(body.contains("另一动作"))
        XCTAssertFalse(body.contains("private donor project"))
        XCTAssertFalse(body.contains(donor.id.uuidString))
        let receiver = Bone(name:"新臂",head:Vec2(80,100),length:80,restAngle:-17)
        var current = Project(name:"手绘片")
        current.bones = [receiver]; current.fps = 30
        let app = AppModel(); app.project = current
        XCTAssertThrowsError(try PortableAction.prepare(packet,in:current,scaleTranslations:true))
        var mapping = PortableAction.Mapping()
        mapping.bones[["原臂"]] = receiver.id
        let preview = try PortableAction.prepare(packet,in:current,scaleTranslations:true,mapping:mapping)
        XCTAssertEqual(app.project,current)
        XCTAssertFalse(app.history.canUndo)
        let motion = try XCTUnwrap(preview.action.bones[receiver.id])
        XCTAssertEqual(motion.x.value(at:1),20,accuracy:0.00001)
        XCTAssertEqual(motion.rotation.value(at:1),-28,accuracy:0.00001)
        var changed = current
        changed.bones[0].length = 88
        let before = changed
        XCTAssertThrowsError(try PortableAction.install(preview,name:"待审",in:&changed))
        XCTAssertEqual(changed,before)
        try app.installPortableAction(preview,name:"本地挥手")
        let installed = app.project
        XCTAssertEqual(installed.actionList.map(\.name),["本地挥手"])
        XCTAssertNil(installed.mohoOrigin)
        XCTAssertEqual(installed.bones,current.bones)
        XCTAssertTrue(installed.actionInstanceList.isEmpty)
        XCTAssertThrowsError(try app.installPortableAction(preview,name:"不应重复加入"))
        XCTAssertEqual(app.project,installed)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
        defer { try? FileManager.default.removeItem(at:file) }
        try ProjectPack.save(installed,audioURL:nil,to:file)
        XCTAssertEqual(try ProjectPack.load(Data(contentsOf:file)).0, installed)
        app.undo(); XCTAssertEqual(app.project,current)
        app.redo(); XCTAssertEqual(app.project,installed)
    }

    @MainActor func testMappedSwitchRetargetCopyAndSourceEditMetal() async throws {
        func mouth(_ from:Bool) -> [Layer] {
            var sw = Layer(name:from ? "原嘴" : "侧嘴",kind:.switchLayer,order:from ? 0 : 4,visible:!from)
            let sizes = [Vec2(48,8),Vec2(20,26),Vec2(52,36)]
            let names = from ? ["闭口","圆口","张口"] : ["抿唇","圆唇","大喊"]
            let children = names.enumerated().map { index,name -> Layer in
                let path = Shapes.ellipse(center:Vec2(48,48),rx:sizes[index].x/2,ry:sizes[index].y/2)
                let color = ["#0000FF","#00FF00","#FF0000"][index]
                let art = VectorArt(shapes:[VectorShape(fillHex:color,commands:path)])
                return Layer(name:name,kind:.vector,parentID:sw.id,order:sw.order+index+1,art:art,bounds:art.bounds)
            }
            sw.childIDs = from ? [children[2].id,children[0].id,children[1].id] : children.map(\.id)
            if from {
                sw.anim.switchIndex.keys = [Keyframe(time:0.5,value:1),Keyframe(time:0.7,value:2),Keyframe(time:1,value:1)]
            }
            return [sw] + children
        }
        var project = Project(name:"Switch retarget")
        project.fps = 30; project.duration = 6; project.canvasWidth = 96; project.canvasHeight = 96
        project.transparentBackground = true
        project.layers = mouth(true) + mouth(false)
        let app = AppModel(); app.project = project
        try app.applyActionPlacement(.capture(name:"呼喊",from:0,to:1))

        func approve(_ prompt:String, _ expected:[String], in p:Project) async throws -> Project {
            let plan = try await BuiltInPlannerService().plan(prompt:prompt,context:PlannerContext(project:p))
            XCTAssertEqual(plan.actions.map(\.preset),expected)
            let stage = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
            let epoch = UUID()
            let review = try XCTUnwrap(StudioReview(stage,original:p,epoch:epoch,revision:1,request:prompt,
                                                     at:0,inChat:true,wasPlaying:false))
            var history = History()
            let approved = try XCTUnwrap(review.accept(current:p,time:0,epoch:epoch,revision:1,history:&history))
            XCTAssertEqual(history.undo(current:approved,time:0)?.0,p)
            XCTAssertEqual(history.redo(current:p,time:0)?.0,approved)
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animuse-pack")
            defer { try? FileManager.default.removeItem(at:output) }
            try ProjectPack.save(approved,audioURL:nil,to:output)
            let restored = try ProjectPack.load(Data(contentsOf:output)).0
            XCTAssertEqual(restored,approved)
            return restored
        }
        let place = "重定向动作 呼喊 图层 原嘴 到 侧嘴 为 侧喊 保留位移，映射 张口=大喊、闭口=抿唇、圆口=圆唇；第2秒引用动作 侧喊 为 第一声，持续1秒；第4秒复制动作 侧喊"
        let base = try await approve(place,["retarget_action","link_action","apply_action"],in:app.project)
        let changed = try await approve("动作源键 侧喊 图层 侧嘴 换图 0.5秒 设为画稿 圆唇",["source_key"],in:base)
        XCTAssertEqual(base.layers[4].anim.switchIndex.keys.map(\.value),[2,0,1,0])
        XCTAssertEqual(changed.layers[4].anim.switchIndex,base.layers[4].anim.switchIndex)
        let renderer = try XCTUnwrap(Renderer.make())
        var references = [[UInt8]]()
        for (revision,p) in [base,changed].enumerated() {
            renderer.prepare(project:p)
            for f in 0...30 {
                let linked = try XCTUnwrap(renderer.renderBGRA(project:p,time:p.frameClock.seconds(60+f),width:96,height:96))
                let copied = try XCTUnwrap(renderer.renderBGRA(project:p,time:p.frameClock.seconds(120+f),width:96,height:96))
                let changedHere = revision == 1 && (15..<21).contains(f)
                let channel = f < 15 ? 2 : ((21..<30).contains(f) ? 1 : 0)
                let center = 4*(96*48+48)
                XCTAssertGreaterThan(copied[center+channel],245,"copied \(f)")
                XCTAssertGreaterThan(linked[center+(changedHere ? 1 : channel)],245,"linked \(f)")
                XCTAssertEqual(linked == copied,!changedHere,"frame \(f)")
                if revision == 0 { references.append(copied) }
                else { XCTAssertTrue(copied == references[f],"independent frame \(f) changed") }
            }
        }
    }
}
