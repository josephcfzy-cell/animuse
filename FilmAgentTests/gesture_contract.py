"""Independent clock/gesture bounds and source wiring. No Swift, models or builds."""
from math import pi, sin, cos, isclose
from pathlib import Path

root = Path(__file__).resolve().parents[1]


def wired(path, *needles):
    text = (root / path).read_text(encoding="utf-8")
    i = 0
    for needle in needles:
        i = text.index(needle, i) + len(needle)


wired("Animuse/App/ProductionAgent.swift", "struct GestureTiming:", "end-start >= 25",
      "result.upperBound-result.lowerBound >= 8", "min(96,length)", "var gestureTiming:[GestureTiming]? = nil",
      "Set(cues.map(\\.actor)).count == cues.count", "GestureTiming.moves.contains",
      'optional shot "gestureTiming"', "func validateGestures(", "!imported.contains(cue.actor)",
      "staging[i].start[cue.actor] == staging[i].end[cue.actor]", "cue.window(clock[i])")
wired("Animuse/App/AppModel+FilmAgent.swift", "try voicePlan.paced(board).validateGestures",
      "try paced.validateAngleStaging(cuts:cuts,staging:staging,places:places,walks:walks)",
      "client.reviewedBoard(system:instruction", "let needArm = board.needsTimedArm(i)",
      "try board.requirePerformanceArt(i,parts:try $0.checked().parts,checkTurn:true)", "requireArm(needArm,in:parts)",
      "try board.requirePerformanceArt(i,parts:try $0.parts(),checkTurn:true)",
      "let board = voicePlan.paced(script.board)", "worker.compile(script",
      "let gestureNotes = try DirectorStage.gestureNotes", "try await worker.frameSpeech",
      "guard try DirectorStage.gestureNotes", "guard createDocument(film")
wired("Animuse/App/DirectorStage.swift", "static func gestureNotes", "head.anim.rotation.keys.isEmpty",
      "director:limb:upper", "key.motion == nil", "try verify(part.anim.x)",
      "try verify(root.anim.rotation)", "static func compile", "try board.validateGestures",
      "for frame in cue.samples(cut)", "gestureGain:cue.gain", "let steps = exactProfile",
      "actingSlots.contains(i)", "if shot.cameraTiming != nil { continue }", "hold(&a.rotation)",
      "_ = try gestureNotes(board")
wired("Animuse/UI/DirectorSheet.swift", "try checked.validateGestures", "try b.validateGestures",
      "try DirectorDrawing.requireArm", "for note in try DirectorStage.gestureNotes",
      "private func gestureControls", "cue.window(frames)", "gestureControls(i)")
wired("FilmAgentTests/BoardChecks.swift", "private static func timedGestureChecks",
      "FilmFixture.reset(boards:[bad,board])", "requiresModelAPI:true", "F26→F37", "F37→F48",
      "migrated == notes", "try await timedGestureChecks()")

# Both the one-click preflight and engine should admit the same moving
# view. A blanket stationary test in the agent would bypass this contract.
agent = (root / "Animuse/App/AppModel+FilmAgent.swift").read_text()
angles = agent.split("if !paced.actorViews.isEmpty {", 1)[1].split("let expected = Set(", 1)[0]
assert "staging[i].start == staging[i].end" not in angles
wired("Animuse/App/ProductionAgent.swift", "if checkTurn { try requireTurnLegArt(",
      "func validateAngleStaging(", 'let walking = turning && shot.moves[actor] == "前行"',
      "let moving = walking && j == actor", "places[i-1] == places[i]",
      "func drawActorAngle(", "try board.requireTurnLegArt(view.actor,view:view")
wired("Animuse/App/DirectorStage.swift", "try board.validateAngleStaging(",
      "try installActorAngles(", "try matchTurnFeet(")

# All legal shot lengths and percentage pairs. Compute ties independently
# using remainder comparison. Only local phase changes, never the cut length.
valid = short = 0
lengths = set()
for count in range(12, 1441):
    addresses = []
    for percent in range(101):
        q, r = divmod((count - 1) * percent, 100)
        addresses.append(q + (r >= 50))
    for a in range(76):
        for b in range(a + 25, 101):
            lo, hi = addresses[a], addresses[b]
            assert 0 <= lo < hi <= count - 1
            if hi - lo < 8:
                short += 1
                continue
            lengths.add(hi - lo)
            valid += 1
assert valid + short == 4_181_254 and short > 0
assert lengths == set(range(8, 1440))

# Every reachable active duration, with the extremes of the proposed gain.
# Even the shortest gesture must have a visible nonzero peak, settle to
# neutral, and leave room for both hold keys under the bounded sample budget.
samples = 0
for length in sorted(lengths):
    n = min(length, 96)
    frames = [length * j // n for j in range(n + 1)]
    assert frames[0] == 0 and frames[-1] == length
    assert sorted(set(frames)) == frames and len(frames) + 2 <= 99
    for gain in (.4, 1.):
        maxes = [0.] * 4
        for f in frames:
            x = pi * f / length
            s = sin(x)
            a = s * s * gain
            angles = [-3*s + a*(8 - 7*cos(4*x)), -3*s + a*sin(6*x)*13,
                      9*s - gain*min(1, s*s*2.5)*(119 + 17*sin(6*x)), 24*a]
            if f in (0, length):
                assert all(isclose(v, 0, abs_tol=1e-7) for v in angles)
            maxes = [max(m, abs(v)) for m, v in zip(maxes, angles)]
            samples += 1
        assert min(maxes) > .5 and max(maxes) <= 136
print(f"PASS source only: {valid} actor windows, {short} too short, "
      f"{samples} phase/gain samples over {len(lengths)} distinct spans")


# Local acting evidence and the optional cloud reviewer must use the same
# role, final clock and phase. The checkpoint stores only frame numbers.
wired("Animuse/App/ProductionAgent.swift", "func partnerAccent(", "gesture.accent(",
      "func reactionWindow(", "cut.count >= 24", "remaining >= 8",
      "b-a >= 3, c-b >= 2, d-c >= 3", "shots[i].listenerReaction.map",
      "gestures.allSatisfy({ $0.actor == cue.toward })",
      "performances.allSatisfy({ $0.actor == cue.toward",
      "staging[i].start == staging[i].end", "shot.reactionWindow(clock[i])",
      "shot.listenerReaction == nil &&", "static func reactionFrames(",
      "window.hold", "shot.partnerAccent(cut)", "frames.count < 3",
      "static func actingFrames(", "performance.revised(",
      "return try shots.indices.map", "plan.frames = try actingFrames(")
wired("Animuse/App/DirectorStage.swift", "func gestureNotes(", "keys.count == cut.count",
      "scale < 0 ? -toward : toward", "abs(key.value-expected) < 0.04",
      "static func compile(", "let window = shot.reactionWindow(cut)",
      "rootScale.value(at:time) < 0 ? -toward : toward", "sign*window.tilt(f)")
wired("Animuse/App/AppModel+FilmAgent.swift", "let samples = try DirectorVisualReview.actingFrames",
      "actingSamples.append(samples)", "guard try DirectorStage.gestureNotes",
      "actingFrames:actingSamples", "var checkpoints = Set(actingSamples.flatMap",
      "checkpoints.formUnion(frames)", "checkpoints.sorted().enumerated()",
      "deliveryReference[frame] = try FilmAgentMedia.previewThumbnail(png)",
      "previewFrames:deliveryReference.keys.sorted()", "preview:deliveryReference",
      "previewFrames.count <= 24*6", "preview:preview")
wired("Animuse/Core/Project.swift", "var reviewLandmarks:", "values.count <= 3",
      "frames.contains($0)", "return Set(values).sorted()")
wired("Animuse/UI/ChatView.swift", "ForEach(shot.reviewLandmarks", "vm.scrub(")

# Independent integer-clock reference. Sweep every allowed cut length and
# partner accent. Late peaks that cannot fit a visible response fail closed.
duets = late = 0
for span in range(23, 1440):
    for accent in range(1, span):
        budget = span - accent
        if budget < 8:
            late += 1
            continue
        start = min(span - 8, accent + max(1, span // 25))
        rise = min(max(3, span * 14 // 100), (span - start - 2) // 2)
        hold = min(max(2, span // 10), span - start - 2 * rise)
        peak = start + rise
        end = peak + hold + rise
        assert start >= accent and rise >= 3 and hold >= 2
        frames = [accent, peak + hold // 2, end]
        assert 0 <= start < peak < peak + hold < end <= span
        assert frames == sorted(set(frames))
        duets += 1
    # Bound the idle-head interpolation error before comparing authored keys.
    steps = min(24, span)
    for j in range(steps):
        first, last = span * j // steps, span * (j + 1) // steps
        assert 3 * (pi * (last - first) / span) ** 2 / 8 < .04
assert duets and late
print(f"PASS listener timing reference: {duets} valid, {late} late, 24–1440 frames")
