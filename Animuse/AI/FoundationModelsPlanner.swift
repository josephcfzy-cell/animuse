import Foundation

#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, *)
@Generable
struct GeneratedAction {
    @Guide(description: "Start time in seconds from the beginning of the clip")
    var start: Double
    @Guide(description: "Either a motion preset, or a chat-level preset when the user asks to export, save or open a project, import a file, undo, change clip length / looping / speed, move / resize / flip, or change colours: export (shape mp4|gif|apng|webp|png|psd), project (text new|save|open), import (shape image|psd|video|audio), undo, redo, help, clip (to = seconds, value = fps, hint loop|once), speed (value = factor), again, transform (moveX, moveY, scaleX, rotate, hint flip|center), recolor (color, color2), say (text = the reply), speak (text = the words to say, start = when, hint = soft | shout | slow | fast | high | low), gesture (hint = point | fist | hold | open, side), scene (text = one of rain_night, sunset_beach, forest, classroom, space, snow_scape, cyberpunk, living_room, stage, candy, city_day, night_roof; shape = weather or none), dressup (hint = hair=…;hairColor=…;outfit=…;hat=…;glasses=…). For character, hint carries hair=long|short|ponytail|bun|twintails|spiky|curly;hairColor=…;outfit=school|sailor|hoodie|suit|dress|scarf|bowtie|tshirt;outfitColor=…;hat=cap|beanie|crown|bow|witch|headband;glasses=round|square|sun;pos=left|center|right. Motion presets: wave, nod, shake, tilt, jump, walk, run, dance, bounce, spin, point, clap, breathe, squash, surprise, think, tailwag, enter, exit, talk, blink, look, or raw")
    var preset: String
    @Guide(description: "Bone or layer name to animate (for example arm_l_fore, head, hips, mouth, eyes); empty lets the app choose")
    var target: String
    @Guide(description: "Duration in seconds, 0.2 to 8")
    var duration: Double
    @Guide(description: "How many times to repeat, 1 to 8")
    var repeatCount: Int
    @Guide(description: "Intensity: 0.3 subtle to 2 exaggerated")
    var intensity: Double
    @Guide(description: "left, right, or empty")
    var side: String
    @Guide(description: "Extra hint such as look direction: left, right, up, down")
    var hint: String
    @Guide(description: "raw only: rotation delta in degrees")
    var rotate: Double
    @Guide(description: "raw only: horizontal movement in pixels")
    var moveX: Double
    @Guide(description: "raw only: vertical movement in pixels, positive is down")
    var moveY: Double
    @Guide(description: "raw only: easing name such as easeOut or easeInOut")
    var ease: String
    @Guide(description: "raw only: hold the pose this many seconds before returning")
    var hold: Double
    @Guide(description: "Scene presets only: text content, action name, or tag list")
    var text: String
    @Guide(description: "Scene presets only: kind – character blob/robot/cat, prop star/heart/arrow/bubble/cloud/bolt/sparkle/dot/ring/drop/snowflake/flower/moon/note, particles rain/snow/stars/confetti/bubbles/hearts/fireflies, effect shadow/glow/outline/blur")
    var shape: String
    @Guide(description: "Scene presets only: main colour as hex like #FF9F0A")
    var color: String
    @Guide(description: "Scene presets only: second colour (accent or gradient end)")
    var color2: String
    @Guide(description: "Scene presets only: x position in pixels, 0 for default")
    var x: Double
    @Guide(description: "Scene presets only: y position in pixels, 0 for default")
    var y: Double
    @Guide(description: "Scene presets only: size in pixels or character height, 0 for default")
    var size: Double
    @Guide(description: "Scene presets only: generic number (damping, gradient angle)")
    var value: Double
    @Guide(description: "Scene presets only: range start (smart bone input angle)")
    var from: Double
    @Guide(description: "Scene presets only: range end (smart bone input angle)")
    var to: Double
    @Guide(description: "Dynamics: wind strength, 0 for none")
    var wind: Double
    @Guide(description: "Dynamics: ground y in pixels, 0 for none")
    var floorY: Double
}

@available(iOS 26.0, *)
@Generable
struct GeneratedPlan {
    @Guide(description: "Short title of the animation")
    var title: String
    @Guide(description: "Whether existing animation should be cleared first")
    var clearFirst: Bool
    @Guide(description: "Two to eight actions that together perform the request")
    var actions: [GeneratedAction]
    @Guide(description: "One short sentence in the user's language saying what was done")
    var reply: String
}

@available(iOS 26.0, *)
public final class FoundationModelsPlanner: Planner {
    public let name = "On-device"
    public init() {}

    public static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    public func plan(prompt: String, context: PlannerContext) async throws -> PlanSpec {
        guard Self.isAvailable else { throw PlannerError.unavailable }
        let instructions = PlannerPrompts.shared(context)
            + "\n\nScene presets (content & look): character (shape blob/robot/cat, color, color2, x, y, size), text (text, size, color), prop (shape, color, x, y, size), particles (shape rain/snow/stars/confetti/bubbles/hearts/fireflies), effect (shape shadow/glow/outline/blur, target layer or empty), gradient (color, color2), camera_push / camera_shake / camera_follow, dynamics (target tag like tail, stiffness, value = damping), smartbone (target bone, switchTo layer, from/to angles, rotate/moveX output), save_action / apply_action (text = name), cycle (repeatCount), bind (auto-rig target layer), remove (target).\n"
            let request = "User request: \(prompt)\n"
            + "The user never edits by hand: for exporting, projects, imports, undo, clip length, colours, size or position use the chat-level presets"
            + " (export, project, import, undo, redo, help, clip, speed, again, transform, recolor). Prefer presets. Keep actions inside the clip length."
        let session = LanguageModelSession(instructions: Instructions(instructions))
        let result = try await session.respond(to: request, generating: GeneratedPlan.self).content
        var plan = PlanSpec()
        plan.title = result.title
        plan.clearFirst = result.clearFirst
        plan.reply = result.reply
        plan.actions = result.actions.map { g in
            var a = ActionSpec()
            a.start = max(0, g.start); a.preset = g.preset; a.target = g.target
            a.duration = max(0.1, g.duration); a.repeatCount = max(1, min(12, g.repeatCount))
            a.intensity = max(0.2, min(2.5, g.intensity)); a.side = g.side; a.hint = g.hint
            a.rotate = g.rotate; a.moveX = g.moveX; a.moveY = g.moveY; a.ease = g.ease; a.hold = max(0, g.hold)
            a.text = g.text; a.shape = g.shape; a.color = g.color; a.color2 = g.color2
            a.x = g.x; a.y = g.y; a.size = g.size; a.value = g.value; a.from = g.from; a.to = g.to
            a.wind = g.wind; a.floorY = g.floorY
            return a
        }
        return plan
    }
}
#endif

enum OnDevicePlannerSupport {
    /// True when the binary contains the iOS 26 Foundation Models planner and the device can run it.
    static var available: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return FoundationModelsPlanner.isAvailable }
        #endif
        return false
    }
}

/// Returns the iOS 26 on-device planner when the binary and device support it.
func makeOnDevicePlanner() -> (any Planner)? {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) { return FoundationModelsPlanner() }
    #endif
    return nil
}
