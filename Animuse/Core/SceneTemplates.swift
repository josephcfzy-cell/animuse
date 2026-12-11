import Foundation

/// Starter scenes: layered backgrounds, characters, props and a ready-made animation, all plain data.
public enum SceneTemplates {
    public struct Template: Identifiable {
        public var id: String
        public var name: String
        public var summary: String
        public var build: () -> Project
    }

    public static func all() -> [Template] {
        [
            Template(id: "night_stage", name: "夜空舞台", summary: "渐变夜空 + 星星 + Blob 角色：挥手、跳跃、镜头推近", build: nightStage),
            Template(id: "sunny_field", name: "晴空草地", summary: "蓝天渐变、云朵、Cat 角色：走路、摇尾巴、萤火", build: sunnyField),
            Template(id: "robot_lab", name: "机器人实验室", summary: "深色背景、Robot 角色：说话、拍手、惊讶、镜头晃动", build: robotLab),
            Template(id: "title_card", name: "标题卡", summary: "大标题弹出 + 星星散布 + 彩纸", build: titleCard),
            Template(id: "cloth_flag", name: "斗篷/布料演示", summary: "布料网格骨 + 风 + 碰撞的斗篷", build: clothDemo),
            Template(id: "psd_stage", name: "空白 16:9 舞台", summary: "1920×1080 透明画布，适合导入 PSD / 序列", build: wideBlank),
        ] + SceneComposer.themes.map(themeTemplate)
    }

    static func singlePlan(_ a: ActionSpec) -> PlanSpec { var pl = PlanSpec(); pl.actions = [a]; return pl }

    /// One template per place: the scenery, a character standing in it, and a small opening animation.
    static func themeTemplate(_ theme: SceneTheme) -> Template {
        Template(id: "scene_" + theme.id, name: theme.name, summary: theme.summary, build: {
            var p = base(1080, 1920, name: theme.name, duration: 5)
            let preset: CharacterSpec.Preset = (theme.id == "space" || theme.id == "cyberpunk") ? .robot : .blob
            addCharacter(&p, preset)
            SceneComposer.build(theme, into: &p)
            var plan = PlanSpec()
            var w = ActionSpec(); w.preset = "wave"; w.start = 0.3; w.repeatCount = 3; w.side = "left"
            var t = ActionSpec(); t.preset = "tilt"; t.start = 2.3; t.duration = 1.2
            plan.actions = [w, t]
            _ = ActionApplier.apply(plan, to: &p, at: 0, extendDuration: false)
            return p
        })
    }

    static func base(_ w: Double, _ h: Double, name: String, duration: Double) -> Project {
        var p = Project(name: name)
        p.canvasWidth = w; p.canvasHeight = h; p.duration = duration
        p.transparentBackground = false
        return p
    }

    static func addCharacter(_ p: inout Project, _ preset: CharacterSpec.Preset, x: Double? = nil, y: Double? = nil, scale: Double = 1) {
        CharacterFactory.insert(CharacterSpec(preset: preset, scale: scale, position: Vec2(x ?? p.canvasWidth / 2, y ?? p.canvasHeight * 0.78)), into: &p)
    }

    static func nightStage() -> Project {
        var p = base(1080, 1920, name: "夜空舞台", duration: 5)
        p.backgroundGradient = .night
        addCharacter(&p, .blob)
        var a = ActionSpec(); a.preset = "particles"; a.shape = "stars"; a.repeatCount = 50
        _ = ActionApplier.apply(singlePlan(a), to: &p, at: 0)
        var plan = PlanSpec()
        var w = ActionSpec(); w.preset = "wave"; w.start = 0.3; w.repeatCount = 3; w.side = "left"
        var t = ActionSpec(); t.preset = "text"; t.text = "Animuse"; t.size = 150; t.y = 420; t.start = 0.1; t.duration = 1
        var j = ActionSpec(); j.preset = "jump"; j.start = 2.6
        var c = ActionSpec(); c.preset = "camera_push"; c.start = 3.8; c.duration = 1.2
        plan.actions = [t, w, j, c]
        _ = ActionApplier.apply(plan, to: &p, at: 0)
        return p
    }

    static func sunnyField() -> Project {
        var p = base(1080, 1920, name: "晴空草地", duration: 5)
        p.backgroundGradient = .sky
        addCharacter(&p, .cat)
        var plan = PlanSpec()
        var cl = ActionSpec(); cl.preset = "prop"; cl.shape = "cloud"; cl.x = 260; cl.y = 300; cl.size = 360; cl.hint = "static"
        var cl2 = ActionSpec(); cl2.preset = "prop"; cl2.shape = "cloud"; cl2.x = 820; cl2.y = 420; cl2.size = 260; cl2.hint = "static"
        var ff = ActionSpec(); ff.preset = "particles"; ff.shape = "fireflies"; ff.repeatCount = 30
        var wk = ActionSpec(); wk.preset = "walk"; wk.start = 0.3; wk.duration = 2.5
        var tw = ActionSpec(); tw.preset = "tailwag"; tw.start = 3.0; tw.duration = 1.8
        var dy = ActionSpec(); dy.preset = "dynamics"; dy.target = "尾巴"
        plan.actions = [cl, cl2, ff, dy, wk, tw]
        _ = ActionApplier.apply(plan, to: &p, at: 0)
        return p
    }

    static func robotLab() -> Project {
        var p = base(1080, 1920, name: "机器人实验室", duration: 5)
        p.backgroundHex = "#0E1B2C"
        addCharacter(&p, .robot)
        var plan = PlanSpec()
        var g = ActionSpec(); g.preset = "effect"; g.shape = "glow"; g.color = "#5AC8FA"
        var tk = ActionSpec(); tk.preset = "talk"; tk.start = 0.3; tk.duration = 1.6
        var cp = ActionSpec(); cp.preset = "clap"; cp.start = 2.2; cp.repeatCount = 3
        var sp = ActionSpec(); sp.preset = "surprise"; sp.start = 3.4; sp.duration = 1
        var sh = ActionSpec(); sh.preset = "camera_shake"; sh.start = 3.4; sh.duration = 1
        plan.actions = [g, tk, cp, sp, sh]
        _ = ActionApplier.apply(plan, to: &p, at: 0)
        return p
    }

    static func titleCard() -> Project {
        var p = base(1080, 1920, name: "标题卡", duration: 4)
        p.backgroundGradient = .sunset
        var plan = PlanSpec()
        var t = ActionSpec(); t.preset = "text"; t.text = "开场标题"; t.size = 180; t.y = 880; t.start = 0.2; t.duration = 1.2
        var s = ActionSpec(); s.preset = "scatter"; s.shape = "star"; s.repeatCount = 24; s.x = 540; s.y = 880; s.size = 700
        var cf = ActionSpec(); cf.preset = "particles"; cf.shape = "confetti"; cf.repeatCount = 60
        plan.actions = [s, cf, t]
        _ = ActionApplier.apply(plan, to: &p, at: 0)
        return p
    }

    static func clothDemo() -> Project {
        var p = base(1080, 1920, name: "布料演示", duration: 4)
        p.backgroundHex = "#15151A"
        addCharacter(&p, .blob)
        let art = PropFactory.art("cloud", colorHex: "#E8395B")
        let flag = PropFactory.makeLayer(name: "cape", art: art, position: Vec2(p.canvasWidth / 2 - 60, p.canvasHeight * 0.42), size: 420, order: 5, tags: ["cape"])
        p.layers.append(flag)
        if let spine = p.bones.first(where: { $0.name == "spine" }) {
            let r = ClothRigger.makeGrid(layer: flag, parent: spine.id, into: &p, columns: 3, rows: 3, stiffness: 60, damping: 5, wind: 5)
            _ = r
        }
        var plan = PlanSpec()
        var w = ActionSpec(); w.preset = "walk"; w.start = 0.2; w.duration = 3
        plan.actions = [w]
        _ = ActionApplier.apply(plan, to: &p, at: 0)
        // Bake after the walk keys exist so the cape reacts to the body motion.
        _ = PhysicsBaker.bake(project: &p, fps: p.fps)
        return p
    }

    static func wideBlank() -> Project {
        var p = base(1920, 1080, name: "16:9 舞台", duration: 4)
        p.transparentBackground = true
        return p
    }

    @discardableResult
    public static func instantiate(_ id: String, into project: inout Project) -> Bool {
        guard let t = all().first(where: { $0.id == id }) else { return false }
        project = t.build()
        return true
    }
}
