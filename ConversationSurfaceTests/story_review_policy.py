"""Source-only invariants for the stops seen on a phone on 2026-12-18.

1. A long tale was refused for what a short film cannot carry. The story review
   now separates another story from a compressed adaptation: the first is still
   refused, the second goes ahead and the production record carries the
   reservations.
2. A scene never arrived: GLM spent the whole output limit on reasoning. The
   field that turns reasoning off is sent only for GLM drawings, a cut-off
   answer is reported as that, and an endpoint that refuses the field is asked
   again without it.
3. `kick` demanded a shin under the thigh, which the auto-rigger never builds,
   so no drawn character could kick.
No Swift, device or model call.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
app = ROOT / "Animuse"


def read(path):
    return (app / path).read_text(encoding="utf-8")


def ordered(section, *needles):
    start = 0
    for needle in needles:
        pos = section.find(needle, start)
        if pos == -1:
            raise AssertionError(f"missing or out of order: {needle}")
        start = pos + len(needle)


def between(code, start, end):
    return code.split(start, 1)[1].split(end, 1)[0]


service = read("App/ProductionAgent.swift")
wire = read("AI/CloudWire.swift")
planner = read("App/AppModel+FilmPlanner.swift")
chat = read("App/AppModel+Chat.swift")
movie = read("App/AppModel+FilmAgent.swift")
sheet = read("UI/DirectorSheet.swift")
actions = read("AI/Planner.swift")
prepared = read("AI/PreparedPlan.swift")
motion = read("Character/MotionLibrary.swift")

# --- 1. The story review ---------------------------------------------------
review = between(service, "struct DirectorStoryReview: Decodable {", "\n}\n")
assert "var unrelated: Bool? = nil" in review
assert "return isAnotherStory ? .anotherStory : .withReservations" in review
for phrase in ("This is a short film: judge whether the storyboard is a faithful adaptation of the story for its length",
               "Compression is faithful",
               '"unrelated":true only when the board tells a different story than the user\'s',
               "Do not approve a substituted stock actor, object or unrelated story"):
    assert phrase in review, phrase
request = between(service, "func reviewedBoard(", "\n    }\n")
ordered(request, "amended.nameFirstLocation()", "let first = try await ask(DirectorBoard.self", "let firstReview = try await review(first)",
        "let secondReview = try await review(revision)", "switch secondReview.outcome", "case .anotherStory:",
        "case .withReservations:", "await storyReservations?(secondReview)", "return revision")
assert "返修后仍未通过语义审查" not in service, "a compressed adaptation is no longer refused"
# Both routes report reservations, and the conversation route does not also call them a pass.
for source in (movie, sheet):
    assert "storyReservations:{ review in" in source
    assert "DirectorStoryReview.summary(review)" in source
ordered(movie, "var reservations = false", "storyReservations:{ review in", "reservations = true",
        "分镜语义审查有保留 · ", "client.reviewedBoard(system:instruction", 'if !reservations { filmAgent.steps.append("分镜语义审查通过')

# Independent oracle for the summary the production record shows.
LABELS = dict(cast="角色", eventOrder="事件次序", omittedEvent="省略事件", setting="场景", prop="道具",
              action="动作主体", tone="基调", ending="结局")


def summary(issues, shot_issues):
    placed = {code for row in (shot_issues or []) for code in row["issues"]}
    parts = [f"第 {row['shot']} 镜 " + "、".join(LABELS[c] for c in row["issues"]) for row in (shot_issues or [])]
    whole = [c for c in issues if c not in placed]
    if whole:
        parts.append("全片 " + "、".join(LABELS[c] for c in whole))
    return " / ".join(parts)


assert summary([], None) == ""
assert summary(["ending", "omittedEvent", "tone"], [{"shot": 5, "issues": ["ending"]}]) == "第 5 镜 结局 / 全片 省略事件、基调"
assert summary(["cast", "eventOrder", "setting", "ending"], None) == "全片 角色、事件次序、场景、结局"


def verdict(issues, shot_issues, unrelated):
    if not issues and not (shot_issues or []):
        return "approved"
    return "anotherStory" if unrelated is True else "withReservations"


assert verdict([], [], None) == "approved" and verdict([], [], False) == "approved"
assert verdict(["ending"], [{"shot": 5, "issues": ["ending"]}], False) == "withReservations"
assert verdict(["omittedEvent"], None, None) == "withReservations", "a legacy answer is the same story"
assert verdict(["cast"], None, True) == "anotherStory"

# --- 2. Reasoning ahead of a drawing ----------------------------------------
assert 'model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("glm")' in wire
assert 'body["thinking"] = ["type": thinking ? "enabled" : "disabled"]' in wire
assert wire.count('body["thinking"]') == 1, "the field is written in exactly one place"
ordered(wire, "if let thinking = input.thinking {", 'body["thinking"] =')
asked = between(service, "func ask<T:Decodable>(", "\n    }\n")
ordered(asked, "request.maxTokens = artwork ? (actor && CloudWire.reasonsBeforeAnswering(model) ? 16384 : 8192) : 4096",
        "if artwork, CloudWire.reasonsBeforeAnswering(model) { request.thinking = false }", "FilmCloudPlanner.text(request")
text = between(planner, "static func text(_ input: CloudWire.ChatInput", "\n    }\n")
ordered(text, "data = try await transfer(request)", "where input.thinking != nil && [400, 422].contains(code)",
        "plain.thinking = nil", "CloudWire.chatRequest(plain)", "data = try await transfer(again)",
        "CloudWire.stoppedAtLimit(provider: input.provider, data: data)", "!CloudWire.carriesObject(content)",
        "throw FilmRequestError.cutOff")
assert "case .cutOff: return" in planner and "case busy, noModel, notConfigured, unavailable, timeout, failed, stale, tooLarge, badResponse, cutOff, status(Int)" in planner
assert 'if case .cutOff = issue {' in service

# --- 3. A drawn character can kick -----------------------------------------
kick = between(motion, 'case "kick":', 'case "punch":')
assert 'let shin = project.children(of: thigh.id).first else { return 0 }' not in kick, "a shin is no longer required"
assert 'if let shin = project.children(of: thigh.id).first {' in kick
assert motion.count("children(of:") >= 1
ordered(actions, "public var correction: String {", 'status.hasPrefix("no bone (") || status.hasPrefix("no layer (")', "Leave \\(name) out of the plan")
assert "context.feedback = prepared.report.items.map(\\.correction)" in chat
assert 'context.feedback = prepared.report.items.map { "\\($0.action.preset): \\($0.status)" }' not in chat
assert prepared.count('status.hasPrefix("no bone (") || status.hasPrefix("no layer (")') == 1

# --- 4. A grade of quality is not a film -----------------------------------
assert '"影视级","视频"' not in service and '"cinematic"' not in service
assert 'let video = ["短片","电影","动画","视频","分镜","short film"' in service
# --- 5. Two more optional extras never cost the film ------------------------
# Replaying the fixed route with the same model found the next two walls: a scene
# refused because a foreground band began at y = 898, and a storyboard refused
# because an actor's marks did not match the walk its curves imply.
art = read("App/DirectorArt.swift")
scenery = between(art, "struct DirectorScenery: Codable, Sendable {", "\n}\n")
assert "func settled() -> (scene: DirectorScenery, report: String)" in scenery
assert "placed < 2 && (bounds.maxX <= 400 || bounds.minX >= 1520 || bounds.minY >= 900)" in scenery
assert "settled.foreground = nil; foreground.append(index + 1)" in scenery
assert 'let invalid = DirectionFailure(' not in scenery, "every refusal says which rule it broke"
for phrase in ("标了 foreground，但前景只能窄贴画面一侧", "\\(which)第 \\(contour + 1) 条轮廓不合规", "pieces 需要 3–16 层"):
    assert phrase in scenery, phrase
ordered(scenery, "guard Self.usableContour(path) else { continue }", "retainedIndices[oldIndex] = paths.count",
        "let path = retainedIndices[light.path]", "lightsKept = Array(validLights.prefix(8))",
        "names.insert(name)", "settled.foreground = nil; foreground.append(index + 1)")
ordered(scenery, "if requiresFocusForeground, !result.contains(where: Self.visibleForeground)", "return result")
ordered(asked, "scenery.settled()", "场景 · 本机清理 · ", "try await validate(value)")
omit = between(service, "mutating func omitUnusablePerformances(", "\n    }\n")
assert "FilmSceneContinuity.initial(cast.count) : shots[i - 1].end" in omit
assert "shots[i].end[performance.actor] - previous[performance.actor] == (performance.travel ?? 0)" in omit
assert "原创动作的位移必须精确等于相邻镜头站位差" not in service
# --- 6. An actor drawing is settled, not refused, over its details -----------
# Replaying again found the walls behind those: an actor refused for a joint two
# units under an ornament, a trail written as a bare array, a toe past the foot,
# one contour that did not parse; and three of six actor drawings longer than the
# 4096 tokens the route allowed them.
drawing = between(art, "func parts() throws -> [DirectorPart] {", "\n    }\n")
assert "static let jointTolerance = 48.0" in art and "static let mostContours = 72" in art
# A crown above the top of the stage moves the whole drawing down; it is not cut off.
ordered(art, "static func stageOffset(_ contours:[String]) -> Int", "high-low <= 520", "return max(0,-520-low)-max(0,high)",
        "static func moved(_ path:String, by dy:Int) -> String")
assert "func contourAsWritten(_ value: String) -> String" in art
ordered(drawing, "let paths = piece.paths.map(contourAsWritten)", "let standing = Self.onStage(read, by: Self.stageOffset(read.flatMap(\\.paths)))",
        "let paths = piece.paths.filter(Self.usableContour)", "(14...Self.mostContours).contains(n)",
        "Self.attached(Vec2(Double(p.x), Double(p.y)), to: bounds, tolerance: Self.jointTolerance)",
        "Self.optionalPieces.contains(p.part)", "Self.chain(coordinates, from: part.pivot, in: bounds)")
assert "throw badChain" not in drawing and "肘膝、腕踝" not in drawing, "a limb the model got wrong is rigid, not a refusal"
chain = between(art, "private static func chain(_ coordinates: [Int]", "\n    }\n")
ordered(chain, "tolerance: chainTolerance", "if let whole = limb(points.count) { return whole }", "return points.count == 3 ? limb(2) : nil")
piece = between(art, "    struct Piece:Decodable {", "\n    }\n")
ordered(piece, "x = try box.whole(.x)", "limb = box.whole(.limb)", 'trail = box.whole(.trail).map { Trail(points: $0, flex: 60) }')
# An answer cut off at the output limit gets the one correction a rule gets, and
# acting that needs an articulated arm earns the drawing one correction, no more.
ordered(asked, "case .cutOff = failure, attempt == 1", "Your previous answer was cut off at the output limit",
        "try await validate(value)", "if attempt == 1, let firstAttemptOnly { try await firstAttemptOnly(value) }")
assert "var idle: TimeInterval { self == .artwork ? 180 : 45 }" in planner
assert "var total: TimeInterval { self == .artwork ? 300 : 60 }" in planner
support = between(service, "func omittingUnsupportedPerformances(actor: Int, parts: [DirectorPart])", "\n    }\n")
ordered(support, "probe.shots = [candidate]", "probe.requirePerformanceArt(actor, parts: parts)", "rest.originalPerformance = (rest.originalPerformance ?? []).filter { $0.actor != actor }",
        "rest.originalPerformance == nil || !supported(rest)", "rest.avoidActorOverlap = nil")
assert movie.count("requirePerformanceArt(i,parts:") == 2, "the rule is asked for once per drawing, in the first attempt only"
assert movie.count("firstAttemptOnly:{ try board.requirePerformanceArt(i,parts:") == 2
ordered(movie, "var staged = board", "staged.omittingUnsupportedPerformances(actor: i, parts: parts)", "staged = settled.board",
        "script = .init(board:staged,sources:sources")
assert "performancesOmitted:{ shots in" in movie and "await performancesOmitted?(omitted)" in service
print("PASS source-only: story review verdict, GLM drawing requests, kick on drawn characters, style is not a film, "
      "foreground, mark and drawing details demote instead of refusing")
