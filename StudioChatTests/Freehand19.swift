import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    static let freehand19Wire = #"""
    {"actions":[{"preset":"vector_brush","target":"潮线","hint":"new","shape":"freehand","size":40,"color":"#457AFC","text":"40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35"}]}
    """#
    #if ANIMUSE_CONTROLLER_HOST
    @MainActor static func freehand19(session:URLSession) async throws {
        let before = total, initial = failures.count
        var p = Project(name:"慢潮 · 压感校准")
        p.canvasWidth = 512; p.canvasHeight = 384; p.duration = 2; p.fps = 24; p.transparentBackground = true
        let points = [Vec2(40,110),Vec2(132,110),Vec2(226,110),Vec2(324,110),Vec2(420,110)]
        let forces = [0.2,0.2,1,0.35,0.35]
        let original = try VectorBrush.freehand(points,pressure:forces,width:40,color:"#457AFC",smooth:true,closed:false)
        let phrase = "新建矢量画笔 潮线 压感线 宽40 #457AFC 40,110,0.2 132,110,0.2 226,110,1 324,110,0.35 420,110,0.35"
        let local = try await builtin(phrase,p)
        let expected = try PlanParser.parse(freehand19Wire)
        check(local.actions == expected.actions && StudioWork.valid(expected.actions[0]),"D08 registered exact pressure samples")
        for provider in [CloudProvider.openAI,.anthropic] {
            let cloud = CloudPlanner(baseURL:"https://example.invalid/pressure19/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
            let plan = try await cloud.plan(prompt:phrase,context:PlannerContext(project:p))
            check(plan.actions == expected.actions,"D08 mock \(provider) preserves pressures")
            let prep = await PreparedPlan.prepareForEditor(plan,project:p,at:0)
            check(prep.editedProject?.layers.first?.art?.shapes.first == original,"D08 mock exact editable pressure output")
        }
        for isChat in [true,false] {
            let vm = AppModel(); vm.project = p
            func send() async {
                if isChat { await vm.sendChat(phrase) } else { await vm.generateAnimation(phrase,inChat:false) }
            }
            await send()
            guard let cancel = vm.pendingStudioReview else { check(false,"D08 no first proposal \(vm.notices)"); continue }
            check(vm.project == p && !vm.history.canUndo,"D08 model does not draw until approval")
            vm.finishStudioReview(cancel,apply:false)
            check(vm.project == p && !vm.history.canUndo,"D08 cancellation")
            await send()
            guard let review = vm.pendingStudioReview else { check(false,"D08 no proposal on repeat"); continue }
            vm.finishStudioReview(review,apply:true)
            let project = vm.project
            check(project.layers.count == 1 && project.layers.first?.art?.shapes.first == original &&
                  vm.lastStudioReceipt?.tools == ["vector_brush"] && vm.history.undoStack.count == 1,"D08 actual gesture-equivalent stroke via chat/advanced")
            if let root = ProcessInfo.processInfo.environment["ANIMUSE_STAGE11_EVIDENCE"] {
                let folder = URL(fileURLWithPath:root,isDirectory:true).appendingPathComponent("D08-Pressure")
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let name = isChat ? "Chat" : "Panel"
                let pack = folder.appendingPathComponent("\(name).animuse-pack")
                try ProjectPack.save(project,audioURL:nil,to:pack)
                let saved = try ProjectPack.load(Data(contentsOf:pack)).0
                check(saved.layers[0].art?.shapes.first == original && saved == project,"D08 source widths reopen before rendering")
                try HTMExport.encode(project:saved,audio:nil,options:.init(fps:24)).write(to:folder.appendingPathComponent("\(name).html"),atomically:true,encoding:.utf8)
                try StandaloneSVG.encode(saved,time:0).write(to:folder.appendingPathComponent("\(name).svg"))
                if let receipt = vm.lastStudioReceipt {
                    try Data(receipt.json.utf8).write(to:folder.appendingPathComponent("\(name).receipt.json"))
                }
                try phrase.write(to:folder.appendingPathComponent("命令.txt"),atomically:true,encoding:.utf8)
            }
            vm.undo(); check(vm.project == p && !vm.history.canUndo,"D08 atomic undo")
        }
        if failures.count == initial { print("PASS D08 AI: \(total-before) direct chat/advanced and two mock transports; preview, cancel, commit, project reopen and undo.") }
    }
    #endif
}
