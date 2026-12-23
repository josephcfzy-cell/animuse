#if ANIMUSE_CONTROLLER_HOST
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension StudioChatTests {
    @MainActor static func deskController(session:URLSession) async throws {
        let before = total
        for inChat in [true,false] {
            let vm = AppModel()
            defer { vm.deskStore.defaults.removePersistentDomain(forName:vm.deskSuite) }
            vm.plannerKind = .cloud; vm.cloudAPIKey = "fixture"; vm.showAdvanced = !inChat
            vm.project = MannequinFixture.project()
            vm.project.duration = 4; vm.project.fps = 24
            let original = vm.project
            func send(_ text:String) async { await vm.generateAnimation(text,inChat:inChat) }
            func proposal(_ text:String) async -> StudioHandoff? {
                await send(text)
                guard let pending = vm.pendingStudioHandoff, case .desk = pending.kind else {
                    check(false,"missing desk review: " + text); return nil
                }
                return pending
            }
            func apply(_ text:String) async {
                guard let gate = await proposal(text) else { return }
                let old = vm.deskBook.generation
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.deskBook.generation == old + 1, "desk committed: " + text)
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.deskBook.generation == old + 1, "desk replay ignored")
            }
            await send("打开快捷键")
            if let q = vm.pendingStudioHandoff, case .tool(.desk) = q.kind {
                vm.finishStudioHandoff(q,confirm:false)
            } else { check(false,"desk settings route") }
            let set = "设置快捷键 下一关键帧 cmd+shift+r"
            if let gate = await proposal(set) {
                check(vm.deskBook == EditorDesk.Book() && vm.deskStore.defaults.data(forKey:EditorDesk.Store.key) == nil, "preview is read only")
                vm.finishStudioHandoff(gate,confirm:false)
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.deskBook.generation == 0,"cancel and replay")
            }
            await apply(set)
            await send("设置快捷键 上一关键帧 cmd+shift+r")
            check(vm.pendingStudioHandoff == nil && vm.deskBook.generation == 1,"collision rejected before confirmation")
            await apply("工作区布局 left bones ik 380 270")
            await apply("工作区显示 tools off")
            await apply("工作区色标 blue")
            await apply("工作区面板顺序 timeline,layers,props,bones,ai,export")
            await apply("工作区工具顺序 ik,rotate,pan,draw,points,weight,move,scatter")
            await apply("保存工作区 蓝标绑定")
            let saved = vm.deskBook.current.active
            await apply("切换工作区 剪辑")
            check(vm.panel == .timeline && vm.tool == .pan && vm.deskLayout.height == 360,"built-in restored")
            await apply("切换工作区 蓝标绑定")
            check(vm.deskBook.current.active == saved && vm.panel == .bones && vm.tool == .ik && !vm.deskLayout.showTools,"restores custom mapping + live layout")
            await apply("取消快捷键 下一关键帧")
            check(vm.deskBook.current.active.shortcuts["nextKey"] == nil,"unbound")
            await apply("撤销工作区设置")
            check(vm.deskBook.current.active == saved,"prefs undo")
            await apply("重做工作区设置")
            check(vm.deskBook.current.active.shortcuts["nextKey"] == nil,"prefs redo")
            await apply("切换工作区 蓝标绑定")
            await apply("删除工作区 蓝标绑定")
            check(vm.deskBook.current.presets.isEmpty && vm.deskBook.current.active == saved,"remove preserves current")
            await apply("重置工作区设置")
            await apply("撤销工作区设置")
            await send("检查工作区")
            if let q = vm.pendingStudioHandoff, case let .inspection(text) = q.kind {
                check(text.contains("下一关键帧 (nextKey) · ⇧⌘R") && text.contains("侧宽 380"),"live readback")
                vm.finishStudioHandoff(q,confirm:false)
            } else { check(false,"no desk readback") }
            let reopened = try EditorDesk.Store(UserDefaults(suiteName:vm.deskSuite)!).load()
            check(reopened == vm.deskBook && reopened.current.active == saved,"native settings reopen")
            if let gate = await proposal("工作区色标 red") {
                vm.panelHeight += 10
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.deskBook == reopened,"live change invalidates review")
                vm.panelHeight -= 10
            }
            if let gate = await proposal("工作区色标 red") {
                vm.revision += 1
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.deskBook == reopened,"revision blocks changes")
            }
            if let gate = await proposal("工作区色标 red") {
                let other = try EditorDesk.prepare(.color(.green),in:reopened,live:vm.currentDeskLayout)
                let external = try vm.deskStore.commit(other,live:vm.currentDeskLayout)
                vm.finishStudioHandoff(gate,confirm:true)
                let actual = try vm.deskStore.load()
                check(actual == external && actual.current.active.layout.colorJump == .green,"cross-window stale proposal ignored")
                vm.loadDesk(restoreLayout:false)
                check(vm.deskLayout.colorJump == .blue && vm.deskBook == external,"cross-window sync keeps local viewport")
                vm.loadDesk(restoreLayout:true)
                check(vm.deskLayout.colorJump == .green,"restart restored default")
            }
            for t in ["不要设置快捷键 下一关键帧 cmd+r","设置快捷键 下一关键帧 cmd+shift+3","取消快捷键 下一关键帧 cmd+s","工作区布局 left bones ik 316 700","删除工作区 ../link","设置快捷键 下一关键帧 cmd+shift+r；导出 GIF"] {
                await send(t)
                check(vm.pendingStudioHandoff == nil && vm.exportRequests.isEmpty,"malformed, reserved or mixed local request refused")
            }
            check(vm.lookupCount == 0 && vm.project == original && !vm.history.canUndo,"desk operations have no project/provider effects")
            vm.showAdvanced = true
            var track = Track()
            track.keys = [0.125,0.75,0.751,1.251].map { Keyframe(time:$0,value:10,easing:.linear) }
            track.keys[0].editorialLabel = .red; track.keys[2].editorialLabel = .blue; track.keys[3].editorialLabel = .green
            vm.project = Project(); vm.project.duration = 3; vm.project.fps = 24
            vm.project.bones = [Bone(name:"主",head:.zero,length:40)]
            vm.project.bones[0].anim.rotation = track
            vm.currentTime = 0.125
            let key = EditorDesk.Chord("r",shift:true)
            vm.runDeskChord(key,expecting:.nextKey,typing:true)
            vm.runDeskChord(key,expecting:.prevKey)
            vm.inputActive = true; vm.runDeskChord(key,expecting:.nextKey); vm.inputActive = false
            check(vm.currentTime == 0.125,"ignores typing, stale mapping and gestures")
            vm.runDeskChord(key,expecting:.nextKey)
            check(vm.currentTime == 0.75,"actual keyboard dispatcher next key")
            vm.runDeskChord(key,expecting:.nextKey)
            check(vm.currentTime == 0.751,"exact subframe navigation")
            vm.runDeskChord(.init("l",option:true),expecting:.nextColor)
            check(vm.currentTime == 1.251,"selected green color jump")
            vm.deskLayout.colorJump = .red
            vm.runDeskChord(.init("j",option:true),expecting:.prevColor)
            check(vm.currentTime == 0.125,"previous red key")
            vm.dispatchDesk(.hidePanel)
            vm.dispatchDesk(.points); vm.dispatchDesk(.timeline)
            check(vm.panel == .timeline && vm.deskLayout.showPanel && vm.tool == .points && vm.pointMode == .move,"actual tool and panel routing")
            vm.selection = .bone(vm.project.bones[0].id)
            vm.runDeskChord(.init("c"),expecting:.copy)
            vm.runDeskChord(.init("v"),expecting:.paste)
            check(vm.project.bones.count == 2 && vm.project.layers.isEmpty && vm.selection.boneID == vm.project.bones.last!.id,"bone-only paste selects clone")
            try ProjectFile.validate(vm.project)
            let clip = vm.clipboard
            vm.selection = .none; vm.runDeskChord(.init("d"),expecting:.duplicate)
            check(vm.project.bones.count == 2 && vm.clipboard == clip && vm.history.undoStack.count == 1,"no stale clipboard duplicate or phantom undo")
            vm.runDeskChord(.init("z"),expecting:.undo)
            check(vm.project.bones.count == 1 && vm.deskBook.generation > 0,"project undo independent of settings")
            vm.project = original
            vm.selection = .layer(original.layers.first!.id)
            vm.runDeskChord(.init("d"),expecting:.duplicate)
            check(vm.project.layers.count > original.layers.count && vm.clipboard == clip,"duplicate layer does not erase pasteboard")
            try ProjectFile.validate(vm.project)
            for cmd in EditorDesk.tools + EditorDesk.panels {
                vm.dispatchDesk(cmd)
                if EditorDesk.tools.contains(cmd) { check(vm.tool.rawValue == cmd.rawValue,"dispatch " + cmd.title) }
                else { check(vm.panel.rawValue == cmd.rawValue,"dispatch " + cmd.title) }
            }
            check(Set(Tool.allCases.map(\.rawValue)) == Set(EditorDesk.tools.map(\.rawValue)) && Set(Panel.allCases.map(\.rawValue)) == Set(EditorDesk.panels.map(\.rawValue)),"complete editor surfaces")
        }
        let query = "请把工作区的下一关键帧快捷键改成 cmd+shift+r"
        let ctx = PlannerContext(project:Project())
        check(PlannerPrompts.shared(ctx).contains("editor_desk:") && StudioDeviceBrief.make(prompt:query,context:ctx)?.instructions.contains("editor_desk:") == true,"both model adapters include preferences contract")
        for provider in [CloudProvider.openAI,.anthropic] {
            let planner = CloudPlanner(baseURL:"https://example.invalid/desk-bind/v1",apiKey:"fixture",model:"unit",provider:provider,session:session)
            let plan = try await planner.plan(prompt:query, context:ctx)
            let accepted = PreparedPlan.baked(plan, project: Project(), at: 0)
            check(accepted.effects.first?.preset == StudioDesk.id && accepted.effects.count == 1 && accepted.editedProject == nil,"model protocol proposes typed, non-project change")
            let vm = AppModel()
            defer { vm.deskStore.defaults.removePersistentDomain(forName:vm.deskSuite) }
            _ = vm.performChatEffects(accepted.effects,inChat:true)
            if let gate = vm.pendingStudioHandoff, case .desk = gate.kind {
                check(vm.deskBook.generation == 0, "cloud result cannot auto-apply")
                vm.finishStudioHandoff(gate,confirm:true)
                check(vm.deskBook.current.active.shortcuts["nextKey"] == .init("r",shift:true),"cloud proposal committed as reviewed")
            } else { check(false,"missing cloud review") }
            let attack = try await planner.plan(prompt:"让角色挥手",context:ctx)
            check(attack.actions.isEmpty,"no unrelated preference injection")
        }
        print("EditorDesk: \(total-before) controller, dispatcher, navigation and mock wire checks")
    }
}
#endif
