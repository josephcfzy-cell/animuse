import Foundation

public enum SampleProject {
    public static func make(preset: CharacterSpec.Preset = .blob) -> Project {
        var p = Project(name: "Demo · \(CharacterSpec.defaults(preset).name)")
        p.canvasWidth = 1080
        p.canvasHeight = 1920
        p.fps = 30
        p.duration = 5
        p.transparentBackground = false
        p.backgroundHex = "#1C1C1E"
        CharacterFactory.insert(CharacterSpec(preset: preset, position: Vec2(540, 1500)), into: &p)
        var plan = PlanSpec()
        plan.title = "Demo"
        var blink = ActionSpec(); blink.preset = "blink"; blink.target = "eyes"; blink.start = 0.4; blink.duration = 5; blink.repeatCount = 3
        var wave = ActionSpec(); wave.preset = "wave"; wave.target = "arm_l_fore"; wave.start = 0.3; wave.duration = 1.6; wave.repeatCount = 3; wave.side = "left"
        var tilt = ActionSpec(); tilt.preset = "tilt"; tilt.start = 2.3; tilt.duration = 1.2
        var jump = ActionSpec(); jump.preset = "jump"; jump.start = 3.5; jump.duration = 1.1
        plan.actions = [blink, wave, tilt, jump]
        _ = ActionApplier.apply(plan, to: &p, at: 0, extendDuration: false)
        p.camera.zoom.setKey(time: 0, value: 1.0, easing: .easeInOut)
        p.camera.zoom.setKey(time: p.duration, value: 1.08, easing: .easeInOut)
        return p
    }

    public static func blank(width: Double = 1080, height: Double = 1920) -> Project {
        var p = Project(name: "Untitled")
        p.canvasWidth = width
        p.canvasHeight = height
        p.transparentBackground = true
        p.duration = 4
        return p
    }

    public static func character(_ preset: CharacterSpec.Preset, name: String? = nil) -> Project {
        var p = blank()
        p.name = name ?? CharacterSpec.defaults(preset).name
        CharacterFactory.insert(CharacterSpec(preset: preset, position: Vec2(p.canvasWidth / 2, p.canvasHeight * 0.78)), into: &p)
        return p
    }
}
