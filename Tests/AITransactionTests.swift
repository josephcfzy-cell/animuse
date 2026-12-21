import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Pure Swift checks: no network requests or provider credentials.
func aiTransactionRegressionChecks() {
    for (input, preset, shape) in [("添加叶子","prop","leaf"),("添加花瓣","prop","petal"),
                                   ("加一个箱子","prop","crate"),("落叶","particles","leaves"),
                                   ("花瓣","particles","petals")] {
        let matches = ScenePlanner.matches(original:input,lower:input,layerNames:[]).map(\.spec)
        check(matches.count == 1 && matches.first?.preset == preset && matches.first?.shape == shape,
              "AI: distinguish a single prop from a particle field for \(input)")
    }
    check((MotionLibrary.names + PropFactory.names + ["leaves","petals"]).allSatisfy { PlanSchema.description.contains($0) },
          "AI: expose the registered motion and prop names to the planner")
    let request = "导出 ProRes 4444 视频"
    let chat = ChatPlanner.matches(original: request, lower: request.lowercased(), layerNames: [], duration: 5, hasMotion: false)
    let exactProRes = ChatPlanner.matches(original: "导出无声 ProRes", lower: "导出无声 prores", layerNames: [], duration: 5, hasMotion: false)
    check(chat.first { $0.preset == "export" }?.shape != "mp4" &&
          exactProRes.first?.preset == "studio_tool" && exactProRes.first?.shape == "prores_movie",
          "AI: explicit ProRes asks for audio choice instead of falling back to MP4")
    do {
        let one = try PlanParser.parse(#"[{"preset":"wave"}]"#)
        let pair = try PlanParser.parse(#"[{"preset":"wave"},{"preset":"nod"}]"#)
        check(one.actions.map(\.preset) == ["wave"] && pair.actions.map(\.preset) == ["wave", "nod"],
              "AI: bare arrays retain one or multiple actions")
        let answer = try PlanParser.parse(#"{"reply":"哪只手？","actions":[]}"#)
        check(answer.reply == "哪只手？" && answer.actions.isEmpty, "AI: reply-only plan stays reply-only")
        let text = try CloudWire.extractText(provider: .openAI, data: Data(#"{"choices":[{"text":"ok"}]}"#.utf8))
        check(text == "ok", "AI: legacy text-only completion")
    } catch {
        check(false, "AI: JSON parsing \(error)")
    }
    let models = CloudWire.parseModels(data: Data(#"[" chat-a ",{"id":"chat-a"},{"name":"chat-b"},""]"#.utf8))
    check(models == ["chat-a", "chat-b"], "AI: normalize and deduplicate model names")
    check(CloudWire.pickModel(["tts-1", "text-embedding-3-small"]) == nil,
          "AI: no automatic generation with a speech-only or embedding model")
    let anthropic = CloudWire.modelsRequest(provider: .anthropic, baseURL: "https://example.invalid", apiKey: "fixture")
    let openAI = CloudWire.modelsRequest(provider: .openAI, baseURL: "https://example.invalid", apiKey: "fixture")
    check(anthropic?.value(forHTTPHeaderField: "Authorization") == nil &&
          anthropic?.value(forHTTPHeaderField: "x-api-key") != nil &&
          openAI?.value(forHTTPHeaderField: "x-api-key") == nil &&
          openAI?.value(forHTTPHeaderField: "Authorization") != nil,
          "AI: model discovery sends only the selected protocol headers")

    var original = Project()
    original.camera.x.setKey(time: 1, value: 40)
    var text = ActionSpec(); text.preset = "text"; text.text = "标题"
    var missing = ActionSpec(); missing.preset = "raw"; missing.target = "missing"; missing.rotate = 10
    var export = ActionSpec(); export.preset = "export"; export.shape = "mp4"
    var plan = PlanSpec(); plan.clearFirst = true; plan.actions = [text, missing, export]
    let failed = PreparedPlan(plan, project: original, at: 0)
    check(failed.failure != nil && failed.editedProject == nil && failed.effects.isEmpty,
          "AI: failed clearFirst edit never commits partial changes or export")
    plan.actions = [text, export]
    let corrected = PreparedPlan(plan, project: original, at: 0)
    check(corrected.editedProject?.layers.count == 1 && corrected.editedProject?.camera.x.keys.isEmpty == true &&
          corrected.effects == [export] && original.layers.isEmpty && original.camera.x.keys.count == 1,
          "AI: one complete corrected plan, one effect, untouched input")
    var cutout = ActionSpec(); cutout.preset = "cutout"
    plan.actions = [cutout]
    let appOnly = PreparedPlan(plan, project: original, at: 0)
    check(appOnly.editedProject == nil && appOnly.effects == [cutout], "AI: defer cutout to the owning app window")
    var unsupported = ActionSpec(); unsupported.preset = "unknown-action"; unsupported.target = "head"
    plan.actions = [unsupported]
    check(PreparedPlan(plan, project: Project(), at: 0).failure != nil,
          "AI: unknown action is not a successful raw pose")

    var clip = ActionSpec(); clip.preset = "clip"; clip.value = 1e30
    plan.clearFirst = false; plan.actions = [clip]
    check(PreparedPlan(plan, project: original, at: 0).editedProject?.fps == 120, "AI: clip fps bounded before Int conversion")
    var retime = ActionSpec(); retime.preset = "retime"; retime.to = 2; retime.value = 0.5
    original.camera.x.setKey(time: 2, value: 70)
    original.camera.x.setKey(time: 3, value: 90)
    original.camera.y.setKey(time: 3.5, value: 20)
    plan.actions = [retime]
    let slowed = PreparedPlan(plan, project: original, at: 0).editedProject
    check(slowed?.camera.x.keys.map(\.time) == [2, 4, 5] && slowed?.camera.y.keys.map(\.time) == [5.5] &&
          slowed?.camera.x.keys.map(\.id) == original.camera.x.keys.map(\.id) && (slowed?.duration ?? 0) >= 5.5,
          "AI: slowdown keeps later keys ordered, synchronized and visible")
    retime.value = 30
    plan.actions = [retime]
    check(PreparedPlan(plan, project: original, at: 0).failure != nil, "AI: invalid speed is not reported as applied")
}
