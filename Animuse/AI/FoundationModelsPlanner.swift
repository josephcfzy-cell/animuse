import Foundation
import os

#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, *)
@Generable
struct GeneratedAction {
    @Guide(description: "Start offset in seconds within this edit")
    var start: Double
    @Guide(description: "Exact preset identifier from the instructions. Never submit an unlisted ID, file path or script.")
    var preset: String
    @Guide(description: "Bone or layer name to animate (for example arm_l_fore, head, hips, mouth, eyes); empty lets the app choose")
    var target: String
    @Guide(description: "Duration in seconds, 0.2 to 8")
    var duration: Double
    @Guide(description: "How many times to repeat, 1 to 8")
    var repeatCount: Int
    @Guide(description: "Use the preset contract first: cloth_bake damping 0…20 or spring_bake gain 0.01…3. Otherwise 1 for editor tools, 0.3 subtle to 2 exaggerated for motion.")
    var intensity: Double
    @Guide(description: "For track_motion with explicit 范围A到B帧 use frames:A:B, appending |r:4/12+auto only for explicit ordered 半径4/12+自动. Otherwise empty. For sided motions use left, right, or empty.")
    var side: String
    @Guide(description: "Extra hint such as look direction: left, right, up, down")
    var hint: String
    @Guide(description: "Other exact name, list, channel or mask per tool. Omit if unused.")
    var switchTo: String?
    @Guide(description: "raw rotation delta in degrees, or neutral output for smartbone")
    var rotate: Double
    @Guide(description: "raw or camera_move horizontal delta in pixels, or smartbone peak output")
    var moveX: Double
    @Guide(description: "raw or camera_move vertical movement in pixels, positive is down")
    var moveY: Double
    @Guide(description: "raw, camera_move, rack_focus or follow_path or source-key easing name: linear, easeIn, easeOut, easeInOut; bezier only where the tool supports an explicit four-value curve")
    var ease: String
    @Guide(description: "Use the preset contract first: cloth_bake stitch count or cage_key hold flag. For raw motion, seconds to hold the pose.")
    var hold: Double
    @Guide(description: "For a cubic Bézier edit only: first handle x from 0 to 1. Omit when unused.")
    var cp1x: Double?
    @Guide(description: "For a cubic Bézier edit only: first handle y as explicitly requested. Omit when unused.")
    var cp1y: Double?
    @Guide(description: "For a cubic Bézier edit only: second handle x from 0 to 1. Omit when unused.")
    var cp2x: Double?
    @Guide(description: "For a cubic Bézier edit only: second handle y as explicitly requested. Omit when unused.")
    var cp2y: Double?
    @Guide(description: "Optional raw opacity between 0 and 1")
    var opacity: Double?
    @Guide(description: "Optional raw or transform horizontal scale multiplier")
    var scaleX: Double?
    @Guide(description: "Optional raw vertical scale multiplier")
    var scaleY: Double?
    @Guide(description: "Optional spring stiffness for dynamics or cloth")
    var stiffness: Double?
    @Guide(description: "Text content, action name, rig_duplicate group name, or tag list")
    var text: String
    @Guide(description: "Tool variant from native tool description or scene kind: prop star/heart/arrow/bubble/cloud/bolt/sparkle/dot/ring/drop/snowflake/flower/moon/note/leaf/petal/crate, particles rain/snow/stars/confetti/bubbles/hearts/fireflies/leaves/petals, effect shadow/glow/outline/blur")
    var shape: String
    @Guide(description: "Native or scene colour as hex like #FF9F0A")
    var color: String
    @Guide(description: "Scene presets only: second colour (accent or gradient end)")
    var color2: String
    @Guide(description: "Studio x argument or scene x position in pixels, 0 for default")
    var x: Double
    @Guide(description: "Studio y argument or scene y position in pixels, 0 for default")
    var y: Double
    @Guide(description: "Studio size argument or scene size in pixels or character height, 0 for default")
    var size: Double
    @Guide(description: "Damping, retime speed, camera_move zoom, signed frame delay, plane depth or focus metres, or lens setting; 0 if unused")
    var value: Double
    @Guide(description: "Tool-specific start, frame number or index. Use 0 if unused.")
    var from: Double
    @Guide(description: "Tool-specific end, count or index. Use 0 if unused.")
    var to: Double
    @Guide(description: "Dynamics: wind strength, 0 for none")
    var wind: Double
    @Guide(description: "Dynamics: ground y in pixels, 0 for none")
    var floorY: Double
    @Guide(description: "Text italic slant; omit unless explicitly requested")
    var italic: Bool?
    @Guide(description: "Text font family name; empty resets to the system font; omit unless requested")
    var fontFamily: String?
    @Guide(description: "Text letter spacing in em, -0.05 to 0.3; omit unless requested")
    var tracking: Double?
    @Guide(description: "Text outline width in em, 0 to 1; omit unless requested")
    var strokeWidth: Double?
    @Guide(description: "Text wrap width in points, 0 for no wrap up to 1200; omit unless requested")
    var boxWidth: Double?
}

@available(iOS 26.0, *)
@Generable
struct GeneratedPlan {
    @Guide(description: "Short title of the animation")
    var title: String
    @Guide(description: "Whether existing animation should be cleared first")
    var clearFirst: Bool
    @Guide(description: "Zero to eight actions that together perform the request; empty if clarification is needed")
    var actions: [GeneratedAction]
    @Guide(description: "Brief clarification or proposed action, not a completed operation")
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
        try Task.checkCancellation()
        let scope: StudioToolScope?
        switch StudioToolScope.parse(prompt) {
        case .invalid: return StudioToolScope.reply(StudioToolScope.usage)
        case .selected(let selected): scope = selected
        case .ordinary: scope = nil
        }
        if let lookup = StudioDiscovery.localPlan(prompt) { return lookup }
        if let qc = StudioPictureQC.natural(prompt) { return qc }
        if let manual = StudioActions.manualWorkflow(prompt) { return manual }
        // Canonical editor grammar needs no model call; the same validator,
        // transaction and confirmation still apply. This also handles long
        // point lists without silently truncating a target or a coordinate.
        if let exact = StudioPhrases.plan(prompt), !exact.actions.isEmpty,
           exact.actions.allSatisfy({ StudioWork.presets.contains($0.preset) }) { return exact }
        guard Self.isAvailable else { throw PlannerError.unavailable }
        guard let brief = StudioDeviceBrief.make(prompt:prompt,context:context,taskContext:context.taskContext) else {
            var short = PlanSpec()
            short.reply = "请把这条端侧指令拆成更短的步骤。为避免误改，没有截断或执行。"
            return short
        }
        let instructions = brief.instructions
        let request = brief.request
        let session = LanguageModelSession(instructions: Instructions(instructions))
        let result = try await session.respond(to: request, generating: GeneratedPlan.self).content
        try Task.checkCancellation()
        guard result.actions.count <= 8 else { throw PlannerError.parse("too many actions") }
        var plan = PlanSpec()
        plan.title = result.title
        plan.clearFirst = result.clearFirst
        plan.reply = result.reply
        for g in result.actions {
            var a = ActionSpec()
            a.start = max(0, g.start); a.preset = g.preset; a.target = g.target
            a.duration = max(0.1, g.duration); a.repeatCount = max(1, min(12, g.repeatCount))
            a.intensity = max(0.2, min(2.5, g.intensity)); a.side = g.side; a.hint = g.hint
            if StudioActions.setupPresets.contains(a.preset) {
                // Let the shared validator reject bad times instead of silently moving a cut.
                a.start = g.start; a.duration = g.duration; a.intensity = g.intensity; a.repeatCount = g.repeatCount
            }
            a.rotate = g.rotate; a.moveX = g.moveX; a.moveY = g.moveY; a.hold = max(0, g.hold)
            a.text = g.text; a.shape = g.shape; a.color = g.color; a.color2 = g.color2
            a.x = g.x; a.y = g.y; a.size = g.size; a.value = g.value; a.from = g.from; a.to = g.to
            a.wind = g.wind; a.floorY = g.floorY
            a.italic = g.italic ?? false
            a.fontFamily = g.fontFamily ?? ""
            if let v = g.tracking, v.isFinite { a.tracking = min(0.3, max(-0.05, v)) }
            if let v = g.strokeWidth, v.isFinite { a.strokeWidth = min(1, max(0, v)) }
            if let v = g.boxWidth, v.isFinite { a.boxWidth = min(1200, max(0, v)) }
            a.switchTo = g.switchTo ?? ""; a.stiffness = g.stiffness ?? 0
            a.opacity = min(1, max(-1, g.opacity ?? -1)); a.scaleX = min(10, max(0.01, g.scaleX ?? 1))
            a.scaleY = min(10, max(0.01, g.scaleY ?? 1))
            if StudioProfessional.edits.contains(a.preset) {
                // Do not turn reflected artwork into a tiny positive scale.
                a.scaleX = g.scaleX ?? 1; a.scaleY = g.scaleY ?? 1
            }
            if StudioSuite.edits.contains(a.preset) {
                // Legacy generable fields are mandatory even for non-motion
                // tools. Discard their irrelevant timing metadata, never a
                // meaningful value or an out-of-bounds transform.
                a.duration = 1; a.intensity = StudioDeviceBrief.editorIntensity(a.preset,generated:g.intensity)
                a.hold = g.hold; a.opacity = g.opacity ?? -1
            }
            guard StudioDeviceBrief.mapGeneratedCurve(&a,ease:g.ease,
                                                        cp1x:g.cp1x,cp1y:g.cp1y,cp2x:g.cp2x,cp2y:g.cp2y) else {
                var no = PlanSpec()
                no.reply = "缓动曲线参数不完整，或该工具不接受贝塞尔控制柄。未修改工程。"
                return no
            }
            plan.actions.append(a)
        }
        if let scope { return scope.checked(plan) }
        return StudioActions.checkedModelPlan(plan, prompt: prompt)
    }
}
#endif

enum OnDevicePlannerSupport {
    /// True when the binary contains the iOS 26 Foundation Models planner and the device can run it.
    /// Asking the system re-reads its eligibility file on every call, and
    /// view bodies ask on every interface update (including each played
    /// frame), so an answer is reused for a few seconds.
    static var available: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = answer.withLock({ $0 }), now - cached.at < 3 { return cached.value }
        let fresh = probe()
        answer.withLock { $0 = (at: now, value: fresh) }
        return fresh
    }

    private static func probe() -> Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return FoundationModelsPlanner.isAvailable }
        #endif
        return false
    }

    private static let answer = OSAllocatedUnfairLock<(at: Double, value: Bool)?>(initialState: nil)
}

/// Returns the iOS 26 on-device planner when the binary and device support it.
func makeOnDevicePlanner() -> (any Planner)? {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) { return FoundationModelsPlanner() }
    #endif
    return nil
}
