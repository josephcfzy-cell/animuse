import Foundation

/// Host checks for the Moho-parity additions: bone-dynamics gravity and
/// weight, the raised per-layer curver capacity and text italic/font family.
extension StudioChatTests {
    static func parityChecks() {
        // ---- Bone dynamics: gravity pulls the tip down; weight slows the response.
        func swung(gravity: Double, weight: Double, seconds: Double = 1.0) -> (Double, [Double]) {
            var p = Project(name: "gravity")
            p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = seconds
            p.bones = [Bone(name: "tip", head: Vec2(100, 100), length: 80, restAngle: 0,
                            tags: ["tail"], dynamics: BoneDynamics(stiffness: 140, damping: 11, gravity: gravity, weight: weight))]
            let n = PhysicsBaker.bake(project: &p, fps: 24)
            return (Double(n), p.bones[0].anim.rotation.keys.map(\.value))
        }
        let (baked, down) = swung(gravity: 600, weight: 1)
        check(baked == 1 && down.count > 10, "gravity dynamics bakes keys")
        check((down.last ?? 0) > 5 && down.allSatisfy { $0.isFinite }, "gravity turns the bone tip toward +y (down)")
        let (_, none) = swung(gravity: 0, weight: 1)
        check(none.allSatisfy { abs($0) < 1e-6 }, "zero gravity leaves the rest pose unchanged")
        let (_, heavy) = swung(gravity: 600, weight: 4)
        let early = down.count > 2 && heavy.count > 2 ? (abs(down[2]), abs(heavy[2])) : (0, 0)
        check(early.1 < early.0 && early.0 > 0, "heavier weight responds more slowly to the same gravity")
        // Old projects without the new keys decode with neutral values.
        let legacy = #"{"stiffness":90,"damping":4,"wind":0.5,"collide":true,"radius":10,"clothCoupling":0,"selfCollide":false,"tearDistance":0,"torn":false}"#
        if let d = try? JSONDecoder().decode(BoneDynamics.self, from: Data(legacy.utf8)) {
            check(d.stiffness == 90 && d.damping == 4 && d.wind == 0.5 && d.gravity == 0 && d.weight == 1,
                  "older dynamics JSON decodes with neutral gravity and weight")
        } else { check(false, "older dynamics JSON must decode") }
        let round = BoneDynamics(stiffness: 120, damping: 9, gravity: 240, weight: 2.5)
        let encoded = (try? JSONEncoder().encode(round)).flatMap { try? JSONDecoder().decode(BoneDynamics.self, from: $0) }
        check(encoded == round, "gravity and weight survive a JSON round trip")
        // The dynamics action accepts the new dials and keeps the old defaults.
        if let plan = try? PlanParser.parse(#"[{"preset":"dynamics","target":"tail","stiffness":100,"value":8,"wind":1,"gravity":300,"weight":2}]"#) {
            var p = Project(); p.fps = 24; p.duration = 1
            p.bones = [Bone(name: "tail", head: Vec2(100, 100), length: 60, restAngle: 0, tags: ["tail"])]
            let r = ActionApplier.applyScene(plan.actions[0], project: &p, at: 0)
            check(r?.status.hasPrefix("physics 1") == true && p.bones[0].dynamics?.gravity == 300 && p.bones[0].dynamics?.weight == 2,
                  "dynamics action forwards gravity and weight")
        } else { check(false, "dynamics action must decode gravity and weight") }
        if let legacyPlan = try? PlanParser.parse(#"[{"preset":"dynamics","target":"tail"}]"#), let a = legacyPlan.actions.first {
            var p = Project(); p.fps = 24; p.duration = 1
            p.bones = [Bone(name: "tail", head: Vec2(100, 100), length: 60, restAngle: 0, tags: ["tail"])]
            _ = ActionApplier.applyScene(a, project: &p, at: 0)
            check(p.bones[0].dynamics?.gravity == 0 && p.bones[0].dynamics?.weight == 1, "legacy dynamics action keeps neutral gravity and weight")
        }

        // ---- Curvers: a layer may carry up to 16 bendable curves.
        check(CurverTrack.capacity == 16, "curver capacity raised to 16 per layer")

        // ---- Text: italic and font family round-trip, and old text decodes upright.
        var spec = TextSpec(text: "标题", fontSize: 72, colorHex: "#FFFFFF", bold: true, alignment: "center")
        check(spec.italic == false && spec.fontFamily.isEmpty, "text defaults stay upright system font")
        spec.italic = true; spec.fontFamily = "Georgia"
        let back = (try? JSONEncoder().encode(spec)).flatMap { try? JSONDecoder().decode(TextSpec.self, from: $0) }
        check(back == spec, "italic and font family survive a JSON round trip")
        let oldText = ##"{"text":"旧标题","fontSize":96,"colorHex":"#FFFFFF","bold":true,"alignment":"center","tracking":0,"strokeWidth":0.06,"boxWidth":0}"##
        if let old = try? JSONDecoder().decode(TextSpec.self, from: Data(oldText.utf8)) {
            check(old.text == "旧标题" && old.italic == false && old.fontFamily.isEmpty, "older text JSON decodes as the system upright font")
        } else { check(false, "older text JSON must decode") }
        var layer = Layer(name: "标题", kind: .text, order: 1, text: spec)
        layer.bounds = Rect(center: Vec2(100, 60), size: Vec2(200, 80))
        let markup = HTMExport.textMarkup(layer)
        check(markup.contains("font-style=\"italic\"") && markup.contains("font-family=\"Georgia\""), "HTML/SVG text keeps italic and font family")
        var injected = spec; injected.fontFamily = "\"><script>alert(1)</script>"
        layer.text = injected
        let safe = HTMExport.textMarkup(layer)
        check(!safe.contains("<script") && !safe.contains("\"<") && safe.contains("font-family="), "font family cannot inject markup")
        var plain = spec; plain.italic = false; plain.fontFamily = ""
        layer.text = plain
        check(!HTMExport.textMarkup(layer).contains("font-style") && HTMExport.textMarkup(layer).contains("font-family=\"-apple-system"),
              "plain text keeps the system font without italic")
        // The text scene action forwards italic and fontFamily to the new TextSpec.
        if let textPlan = try? PlanParser.parse(#"[{"preset":"text","text":"标题","italic":true,"fontFamily":" Georgia ","tracking":0.1,"strokeWidth":0.12,"boxWidth":160,"hint":"static"}]"#) {
            var p = Project(); p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 1
            let r = ActionApplier.applyScene(textPlan.actions[0], project: &p, at: 0)
            let layer = p.layers.first(where: { $0.kind == .text })
            let t = layer?.text
            let expected = TextFactory.estimateBounds(text: "标题", fontSize: 120, boxWidth: 160, tracking: 0.1)
            check(r?.status == "text" && t?.italic == true && t?.fontFamily == "Georgia" &&
                  t?.tracking == 0.1 && t?.strokeWidth == 0.12 && t?.boxWidth == 160 &&
                  abs((layer?.bounds.size.y ?? 0) - expected.size.y) < 1e-6,
                  "text action forwards italic, font family, tracking, outline width and wrap width")
        } else { check(false, "text action must decode italic and fontFamily") }
        if let oldPlan = try? PlanParser.parse(#"[{"preset":"text","text":"旧","hint":"static"}]"#), let a = oldPlan.actions.first {
            var p = Project(); p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 1
            _ = ActionApplier.applyScene(a, project: &p, at: 0)
            let t = p.layers.first(where: { $0.kind == .text })?.text
            check(t?.italic == false && t?.fontFamily == "", "legacy text action keeps the upright system font")
        }
        // ---- Text styling action edits an existing text layer in place.
        check(StudioBridge.scene["text_style"] != nil && StudioBridge.documentIDs.contains("text_style"),
              "text_style is registered as a scene contract")
        if let createPlan = try? PlanParser.parse(#"[{"preset":"text","text":"标题","size":120,"hint":"static"}]"#),
           let stylePlan = try? PlanParser.parse(##"[{"preset":"text_style","target":"标题","text":"新标题","italic":true,"fontFamily":" Georgia ","size":80,"color":"#FF0000","color2":"#00FF00","tracking":0.12,"strokeWidth":0.1,"boxWidth":240,"hint":"bold left"}]"##),
           let resetPlan = try? PlanParser.parse(#"[{"preset":"text_style","hint":"upright regular right nostroke nowrap"}]"#) {
            var p = Project(); p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 1
            _ = ActionApplier.applyScene(createPlan.actions[0], project: &p, at: 0)
            let r1 = ActionApplier.applyScene(stylePlan.actions[0], project: &p, at: 0)
            let l1 = p.layers.first(where: { $0.kind == .text })
            let t1 = l1?.text
            let expected = TextFactory.estimateBounds(text: "新标题", fontSize: 80, boxWidth: 240, tracking: 0.12)
            check(r1?.status == "text style" && t1?.text == "新标题" && t1?.italic == true && t1?.fontFamily == "Georgia" &&
                  t1?.fontSize == 80 && t1?.colorHex == "#FF0000" && t1?.strokeHex == "#00FF00" &&
                  t1?.tracking == 0.12 && t1?.strokeWidth == 0.1 && t1?.boxWidth == 240 &&
                  t1?.bold == true && t1?.alignment == "leading" &&
                  abs((l1?.bounds.size.x ?? 0) - expected.size.x) < 1e-6 && abs((l1?.bounds.size.y ?? 0) - expected.size.y) < 1e-6,
                  "text_style edits content, style, metrics, alignment and recomputes bounds")
            let r2 = ActionApplier.applyScene(resetPlan.actions[0], project: &p, at: 0)
            let t2 = p.layers.first(where: { $0.kind == .text })?.text
            // Style tokens must not wipe the family; only fontFamily "system" does.
            check(r2?.status == "text style" && t2?.italic == false && t2?.bold == false && t2?.alignment == "trailing" &&
                  t2?.strokeHex == nil && t2?.fontFamily == "Georgia" && t2?.boxWidth == 0,
                  "text_style hint tokens reset italic, bold, alignment, stroke and wrapping")
            var none = ActionSpec(); none.preset = "text_style"; none.target = "不存在"
            check(ActionApplier.applyScene(none, project: &p, at: 0)?.status == "no text layer", "text_style refuses an unknown target")
        } else { check(false, "text_style action must decode") }
        if let resetFamily = try? PlanParser.parse(#"[{"preset":"text_style","fontFamily":"system"}]"#), let a = resetFamily.actions.first {
            var p = Project(); p.canvasWidth = 640; p.canvasHeight = 360; p.fps = 24; p.duration = 1
            let layer = Layer(name: "字幕", kind: .text, order: 1, pivot: Vec2(320, 180), text: TextSpec(text: "字幕", italic: true, fontFamily: "Georgia"))
            p.layers = [layer]
            _ = ActionApplier.applyScene(a, project: &p, at: 0)
            let t = p.layers[0].text
            check(t?.fontFamily == "" && t?.italic == true, "text_style system font resets only the family on a unique text layer")
        }
        let styled = ScenePlanner.matches(original: "把标题改成斜体", lower: "把标题改成斜体", layerNames: ["标题"])
        check(styled.contains { $0.spec.preset == "text_style" && $0.spec.target == "标题" && $0.spec.italic } &&
              !styled.contains { $0.spec.preset == "text" }, "planner routes a text style edit to text_style without creating a new text layer")
        let fontPlan = ScenePlanner.matches(original: "把标题字体改成 Georgia 字号 96", lower: "把标题字体改成 georgia 字号 96", layerNames: ["标题"])
        check(fontPlan.contains { $0.spec.preset == "text_style" && $0.spec.fontFamily == "Georgia" && $0.spec.size == 96 },
              "planner extracts font family and font size for text_style")
        let created = ScenePlanner.matches(original: "加个标题「你好」", lower: "加个标题「你好」", layerNames: [])
        check(created.contains { $0.spec.preset == "text" && $0.spec.text == "你好" } && !created.contains { $0.spec.preset == "text_style" },
              "adding a quoted title still creates text")
        let trackingPlan = ScenePlanner.matches(original: "把标题字距改成 0.12", lower: "把标题字距改成 0.12", layerNames: ["标题"])
        check(trackingPlan.contains { $0.spec.preset == "text_style" && abs($0.spec.tracking - 0.12) < 1e-9 },
              "planner extracts tracking for text_style")
        let outlinePlan = ScenePlanner.matches(original: "把标题描边宽度设为 0.1", lower: "把标题描边宽度设为 0.1", layerNames: ["标题"])
        check(outlinePlan.contains { $0.spec.preset == "text_style" && abs($0.spec.strokeWidth - 0.1) < 1e-9 },
              "planner extracts outline width for text_style")
        let wrapPlan = ScenePlanner.matches(original: "把标题文本框宽度改为 320", lower: "把标题文本框宽度改为 320", layerNames: ["标题"])
        check(wrapPlan.contains { $0.spec.preset == "text_style" && abs($0.spec.boxWidth - 320) < 1e-9 },
              "planner extracts text box width for text_style")
        let nowrapPlan = ScenePlanner.matches(original: "把标题改成不换行", lower: "把标题改成不换行", layerNames: ["标题"])
        check(nowrapPlan.contains { $0.spec.preset == "text_style" && $0.spec.boxWidth == 0 },
              "planner maps 不换行 to a zero wrap width")
        let createdMetrics = ScenePlanner.matches(original: "加个标题「你好」字距 0.1", lower: "加个标题「你好」字距 0.1", layerNames: [])
        check(createdMetrics.contains { $0.spec.preset == "text" && abs($0.spec.tracking - 0.1) < 1e-9 },
              "planner applies tracking when creating text")
    }
}
