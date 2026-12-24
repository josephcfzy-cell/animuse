"""Independent clock/gesture bounds and source wiring. No Swift, models or builds."""
from math import pi, sin, cos, isclose
from pathlib import Path
import re

repo_root = Path(__file__).resolve().parents[1]


def wired(path, *needles):
    text = (repo_root / path).read_text(encoding="utf-8")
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
      "try board.requirePerformanceArt(i,parts:try $0.checked().parts,checkTurn:true,trial:trial)", "requireArm(needArm,in:parts)",
      "try board.requirePerformanceArt(i,parts:try $0.parts(),checkTurn:true,trial:trial)",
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
agent = (repo_root / "Animuse/App/AppModel+FilmAgent.swift").read_text()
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
wired("Animuse/App/AppModel+FilmAgent.swift", "let walkExchanges = try FilmWalkMatch.exchanges",
      "samples = exchange.frames(in:cut)", "samples = try DirectorVisualReview.actingFrames",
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


# A drawing with all landmarks can still be short of reach. Verify the
# production paths and independently exercise the two-circle geometry.
wired("Animuse/App/DirectorStage.swift", "struct SupportTrial", "Motion.bodyFrames(",
      "Motion.stepFrames(", "0...((cut.count-1)*2)", "Motion.bodySample(",
      "leg.hip.rotated(by:body.lean*Angle.deg2rad)", "Motion.footSample(",
      "DirectorStage.plantedDrop(", "abs(leg.upper-leg.lower)", "leg.upper+leg.lower",
      "DirectorStage.plantedEnvelope(", "if adjustsBody || !allowsPelvisAdjustment(routeBrief)")
wired("Animuse/App/AppModel+FilmAgent.swift", "SupportTrial(cuts:voicePlan.paced(board).cuts(seconds)",
      "original:.drawing(reused),trial:trial", "checkTurn:true,trial:trial", "checkTurn:true,trial:trial",
      "omittingUnsupportedPerformances(actor: i, parts: parts, trial: trial)",
      "动作试摆", "original:revisedSources[i]", "trial:DirectorStage.SupportTrial(cuts:board.cuts(seconds)")
wired("Animuse/UI/DirectorSheet.swift", "try lock?.validate(checked,trial:",
      "SupportTrial(cuts:b.cuts(seconds)", "b.requirePerformanceArt(i,parts:$0,trial:trial)",
      "b.requirePerformanceArt(i,parts:$0.parts(),trial:trial)", "original:revisedSources[i],trial:trial")


def smooth(t):
    u = max(0, min(1, t))
    return u*u*(3-2*u)


def reach_margin(t, stride, knee, dip, leg):
    # 121 frames, stance at +/-25, a 100-pixel hip-to-ankle rest distance.
    f = t/2
    a, b = ((14, 46) if leg == 0 else (74, 106))
    u = max(0, min(1, (f-a)/(b-a)))
    ankle = complex(stride*smooth(u), 100-20*sin(pi*u)**2)
    root = complex(stride*(smooth(f/60)+smooth((f-60)/60))/2,
                   dip*smooth(1-abs(f-60)/60))
    return 2*abs(complex(knee, 50))-abs(ankle-root)


samples = 0
for stride in [-38.4, 38.4]:
    for leg in [0, 1]:
        for knee, dip, passes in [(0, 20, True), (0, 0, False), (15, 0, True)]:
            margins = [reach_margin(t, stride, knee, dip, leg) for t in range(241)]
            assert margins[0] >= -1e-6 and margins[-1] >= -1e-6
            assert (min(margins) >= -1e-6) == passes
            samples += len(margins)

# Straight legs cannot reach a four-pixel rise with both ankles fixed.
# A gentle bend can. The permitted pelvis drop can cover 4 but never 9.
assert 100 < 104 < 2*abs(complex(15, 50))
assert 104-8 < 100 < 109-8
print(f"PASS source/geometry only: {samples} leg samples across 12 signed step and posture cases")


# A short native walk derives both swing targets from one signed displacement.
# Check the model boundary, preflight, native track writes and post-speech audit.
wired("Animuse/App/ProductionAgent.swift", "struct Stride:Codable", "var automaticWalk:Bool",
      "func strideFrames(", "shortest >= 10", "guard !automaticWalk", "result.stride=stride",
      "if automaticWalk { _ = try strideFrames(cut) }", "var needsAutomaticWalk:Bool",
      "Prefer native steps", "extension DirectorBoard.OriginalPerformance",
      "if !box.contains(.curves), travel != nil, body == nil, steps == nil",
      "if performance.automaticWalk", "window.start+window.plant", "window.resume+window.end",
      "window.plant+window.resume")
wired("Animuse/App/DirectorStage.swift", "private static func automaticStep(",
      "alternateCadence:(nearX-farX)*travel > 0", "let native = stride.map",
      "candidate.layers[rig.shadow].anim.x.setKey", "step.armSwing", "private func checkStride(",
      "DirectorStage.drawnReachInterval", "return try checkStride(", "static func strideNotes(",
      "pose.boneHead(bone)", "pose.boneTail(bone)", "if motion.automaticWalk",
      "shutter:true,stride:window", "try applyOriginalPerformance(motion", "try strideNotes(board")
wired("Animuse/App/AppModel+FilmAgent.swift", "board.needsPalm || board.needsAutomaticWalk",
      "try await worker.frameSpeech", "board.needsPalm || board.needsAutomaticWalk",
      "try DirectorStage.strideNotes(board")
wired("NativeTests/ProductionAgentTests.swift", "testTravelOnlyWalkDecodingClockAndReview",
      "testAutomaticWalkHoldsBothFeetAndRecoversAuthoredHeadOnReopen", "ProjectFile.decode",
      "XCTAssertThrowsError(try DirectorStage.strideNotes")

# Compute in world space, independently of the native local offsets and IK.
# Enumerate every legal shot length with 0%, 20% and asymmetric pauses.
walk_clocks = 0
walk_samples = 0
for length in range(24, 241):
    for percentages in [(0, 50, 50, 100), (10, 40, 60, 90), (6, 45, 52, 85)]:
        start, plant, resume, end = [((length-1)*p+50)//100 for p in percentages]
        for n in range(1, 6):
            shortest = min(plant-start, end-resume)
            swing_seconds = max(2.25*n*19.2/180, 1.5*pi*25*min(1,n*19.2/72)/200)
            if shortest < 10 or shortest/24 < swing_seconds or resume-plant == 1:
                continue
            walk_clocks += 1
            # Use integer, half-frame and interior shutter phases on both
            # sides of every contact, for either travel direction.
            probes = {0, length-1, (start+plant)/2, (plant+resume)/2, (resume+end)/2}
            for event in [start, plant, resume, end]:
                probes.update(event+d for d in [-.5, -.17, 0, .17, .5] if 0 <= event+d <= length-1)
            for sign in [-1, 1]:
                delta = sign*n*19.2
                previous = 0
                for f in sorted(probes):
                    a = smooth((f-start)/(plant-start))
                    b = smooth((f-resume)/(end-resume))
                    root = delta*(a+b)/2
                    assert previous <= abs(root)+1e-8 <= abs(delta)+1e-7
                    previous = abs(root)
                    lead, trail = delta*smooth(a), delta*smooth(b)
                    lift = [25*min(1, abs(delta)/72)*sin(pi*t)**2 for t in (a,b)]
                    assert min(lift) < 1e-8 and (lead-trail)*sign >= -1e-8
                    if plant <= f <= resume:
                        assert isclose(root, delta/2) and isclose(lead, delta) and trail == 0
                        assert max(lift) < 1e-8
                    if f <= start:
                        assert lead == trail == root == 0
                    if f >= end:
                        assert lead == trail == root == delta
                    walk_samples += 1
print(f"PASS auto stride arithmetic: {walk_clocks} clocks, {walk_samples} signed position samples")

# Check the named-pair path from the story through the saved take.
wired("Animuse/App/FilmActionMatch.swift", "func requestsPair(", "func openingMarks(",
      "seats(beats[1]) == 2", "[24,54] : [46,76]", "func pairHeading(",
      "NSRegularExpression.escapedPattern", "两人|二人|他们|她们", "func minimumGap(",
      "let disc = b*b-3*a*c", "minimumGap(runs[0],runs[1])", "gap >= 18*19.2")
wired("Animuse/App/FilmSceneContinuity.swift", "FilmWalkMatch.openingMarks", "current = opening")
wired("Animuse/App/ProductionAgent.swift", "func validateContinuousWalk(", "let holders = try propHolders()",
      "actors == Array(cast.indices)", "holders[$0].isEmpty", "func requirePairLegs(", "abs(toe.y)")
wired("Animuse/App/DirectorStage.swift", "abs(sx) == 1", "direction*sx*step.armSwing",
      "func pairedWalkNotes(", "for seam in left.times", "drawnWalkSampleTimes((seam-2)",
      "pose.isVisible(layer)", "matrix.apply(pose.boneTail(bone))", "board.validateContinuousWalk(",
      "try DirectorBoard.requirePairLegs(parts)", "pairedProfile:passage.count == 2",
      "shutter:true,continuous:walk", "try pairedWalkNotes(board")
wired("Animuse/App/AppModel+FilmAgent.swift", "requirePairLegs(reused)", "walkArtInstruction(brief)",
      "requirePairLegs(parts)", "requirePairLegs(parts)", "worker.handshakeNotes(board,brief:brief",
      "worker.handshakeNotes(board,brief:brief", "DirectorStage.pairedWalkNotes(")
wired("NativeTests/ProductionAgentTests.swift", "testNamedPairWalkKeepsGaitAcrossCutAndDetectsShift",
      "ProjectFile.decode", "XCTAssertThrowsError(try DirectorStage.pairedWalkNotes(", "testPairGapCanDipBetweenValidMarks")

# Exercise the production phrase patterns on basic Han and Latin names.
# Python re lacks ICU scripts, so restrict Han here to the basic CJK block.
source = (repo_root / "Animuse/App/FilmActionMatch.swift").read_text()
def literal(field):
    return re.search('let '+field+' = #"(.*?)"#', source).group(1)


name_pattern = literal("name").replace(r"\p{Han}", "\u4e00-\u9fff")
intro = literal("start")+name_pattern+"[和与及跟]"+name_pattern+r"(?:一起|一同|并肩|并排)"+literal("walk")
continuation = literal("follow")+literal("walk")
for who in ["林舟和阿宁", "【站台】阿宁与林舟", "Ann跟Bo"]:
    for direction in ["向右", "往左", "朝右"]:
        assert re.fullmatch(intro, who+"并肩"+direction+"走")
        for subject in ["两人", "他们", "她们"]:
            assert re.fullmatch(continuation, subject+"继续"+direction+"侧身走")
for unrelated in ["“两人继续向右走”", "她们向右走", "【桥边】两人继续向右走", "两人继续向右走了又停"]:
    assert not re.fullmatch(continuation, unrelated)
wired("Animuse/App/FilmActionMatch.swift", "func continuityBeats(", "original.count-(hold ? 1 : 0)",
      "FilmAgentStory.walkingDirection(stripped[i]) == d", "func runs(",
      "beats = continuityBeats(FilmAgentStory.storyBeats(body))")

# Use Bezier control polygons as an independent evaluation of two paths.
# At equal start/end gaps an unequal exit velocity can still pinch the pair.
def bezier(p, t):
    while len(p) > 1:
        p = [(1-t)*a+t*b for a, b in zip(p, p[1:])]
    return p[0]


pair_samples = 0
for sign in [-1, 1]:
    for span in [24, 48, 73, 96]:
        for speed_difference in [-1, 0, 0.5, 1]:
            gap = 18*19.2
            paths = []
            for x, speed in [(740, 2), (740+gap, 2+speed_difference)]:
                end = x+sign*span*2.5
                paths.append([x, x, end-sign*span*speed/3, end])
            distances = []
            for n in range(193):
                left, right = (bezier(p, n/192) for p in paths)
                distances.append(right-left)
                pair_samples += 1
            assert all(isclose(distances[i], gap) for i in [0, -1])
            expected = gap-max(0, sign*span*speed_difference)*4/27
            assert isclose(min(distances), expected, abs_tol=1e-8)
            if sign*speed_difference > 0:
                assert distances[128] < gap-1
print(f"PASS pair spacing arithmetic: {pair_samples} signed subframe samples")

# A head signal overlaps the edit, while the reply always starts after it.
# Cross-check the native sine envelope with the double-angle identity.
wired("Animuse/App/FilmActionMatch.swift", "func headClause(", "func movementBeats(",
      "b.reply, a.name != b.name", "struct Exchange", "sin(2*phase)*envelope",
      "func exchanges(", "board.cast[1-actor].name == b.name", "seam+(timing?.delay ?? 4)")
wired("Animuse/App/DirectorStage.swift", "func pairedWalkNotes(", "gestureNotesChannels(",
      "try verify(face.anim.rotation", "try verify(face.anim.x", "let walkExchanges =",
      "let offset = cue.offset(frame)", "baseAngle+offset.rotation", "value:offset.x")
wired("Animuse/App/ProductionAgent.swift", "struct WalkExchange:", "var walkExchange:",
      "try FilmWalkMatch.exchanges(self", "repaired.union(reserved)", "exchange.frames(in:cuts[i],voice:")
wired("Animuse/UI/DirectorSheet.swift", "exchange:exchanges.first", "private func exchangeValue(",
      "private var exchangeControls", "恢复自动回应节奏")
wired("NativeTests/ProductionAgentTests.swift", "testWalkingExchangeUsesStoryRolesAndFinalClock",
      "FilmAgentStory.prepareSpeaker", "ProjectFile.decode", "XCTAssertThrowsError(try DirectorStage.pairedWalkNotes")

windows = 0
for n in range(24, 1441):
    for delay in range(2, 9):
        duration = min(24, n-delay-1)
        assert duration >= 15 and delay+duration < n
        radius = min(12, n//3)
        assert 0 < delay <= radius and 2*radius <= n
        for length in [duration, 2*radius]:
            phase = [j*pi/length for j in range(length+1)]
            nod = [(1-cos(2*u))/2 for u in phase]
            shake = [(sin(2*u)/2-sin(4*u)/4) for u in phase]
            assert nod[0] == nod[-1] == 0 and max(nod) > .98
            assert max(shake) > .60 and min(shake) < -.60
            assert all(isclose(a, -b, abs_tol=1e-12) for a,b in zip(shake,reversed(shake)))
        windows += 1
print(f"PASS walking signal and reply arithmetic: {windows} timing combinations")

# Keep the costume model, visual reviewer and actual armature in agreement.
art_source = (repo_root / "Animuse/App/DirectorArt.swift").read_text(encoding="utf-8")
layout = art_source.split("enum DirectorPartLayout {", 1)[1].split("static let names", 1)[0]
base_labels = re.findall(r'"([^"]+)"', layout.split("static let groups", 1)[0])
pairs = [(name, owner) for owner, names in re.findall(r'\("([^"]+)",\[(.*?)\]\)', layout)
         for name in re.findall(r'"([^"]+)"', names)]
owners = dict(pairs)
assert len(owners) == len(pairs) == 15 and len(set(base_labels) | set(owners)) == 24
assert all(owner in base_labels for owner in owners.values())
assert owners["近袖口"] == "近臂" and owners["远裤腿"] == "远腿" and owners["前发"] == "头"
reviewer = (repo_root / "Animuse/App/ProductionAgent.swift").read_text(encoding="utf-8")
codes = reviewer.split("enum Detail:String,", 1)[1].split("var joint:String", 1)[0]
assert set(re.findall(r'= "([^"]+)"', codes)) == set(owners)
wired("Animuse/App/DirectorArt.swift", "try DirectorPartLayout.check(merged)",
      "DirectorPartLayout.accepts(pieces.map", "DirectorPartLayout.check(result)",
      "joints = DirectorPartLayout.names", "DirectorPartLayout.check(parts)")
wired("Animuse/App/DirectorStage.swift", "try DirectorPartLayout.check(parts)",
      "let anatomy = parts.filter", "for part in anatomy", "func syncDetails(",
      "track.keys[i].id = UUID()", "func detailNotes(", "actual == expected",
      "layer.pivot = driver.pivot", "bind?.ids[driver.joint]",
      "limb.weights(at:point,from:driver.pivot)", "try lockDrawnWalk(rigs[walk.actor]",
      "try syncDetails(rig,in:&p)", "try detailNotes(parts", "try syncDetails(rig,in:&planted)",
      "try angleBridge(", "try detailNotes(drawing")
wired("Animuse/App/AppModel+FilmAgent.swift", "try DirectorStage.detailNotes(", "guard createDocument(film")

# Two hinges, both facing directions and both rigid end regions. A cuff
# uses its own grid but must sample the same weights as the arm at any seam.
def costume_gate(x, center, radius):
    f = min(1, max(0, .5 + (x-center)/(2*radius)))
    return f*f*(3-2*f)


def costume_weights(x, direction, segments):
    along = (x - 35*direction)*direction
    arm = costume_gate(along, 64, 16)
    hand = costume_gate(along, 128, 8) if segments == 3 else 0
    return 1-arm, arm*(1-hand), arm*hand


samples = 0
for segments in (2, 3):
    for step in range(641):
        x = 35 + step/4
        row = costume_weights(x, 1, segments)
        assert row == costume_weights(-x, -1, segments)
        assert isclose(sum(row), 1) and min(row) >= 0
        if step <= 192:
            assert row == (1, 0, 0)
        if 320 <= step <= 480:
            assert row == (0, 1, 0)
        if step >= 544:
            assert row == ((0, 0, 1) if segments == 3 else (0, 1, 0))
        samples += 1
print(f"PASS wardrobe source contract: {len(owners)} detail codes, {samples} mirrored weight pairs")

# Wardrobe secondary motion uses the evaluated actor, never camera velocity.
wired("Animuse/App/DirectorStage.swift", "try syncDetails(rig,in:&p)",
      "try bakeDrapes(rig,actor:actor,cuts:visible,joining:Set(joins)",
      "try installActorAngles(", "try drapeNotes(in:p)", "static func nodChannels(",
      "if copy == source", "for row in nodChannels(head:nod.head",
      "try bakeDrapes(rig,actor:actor,cuts:holds", "struct Drape {",
      "frames <= 240_000/points.count", "let force = Vec2(0,1100)-next*9-acceleration*0.64",
      "ceil(dt*120)", "typealias Capsule = LiveCloth.Capsule", "static func clearance(", "if start == 0",
      "gain = min(gain,Self.clearance(", "hold:end == 0", "func drapeSpans(",
      "prior.upperBound == cut.lowerBound", "let pose = Pose.unprojected(project:local",
      "pose.skinMatrix(forBone:id)", "LiveCloth.colliders(local.layers", "try panel.track.validate(",
      "pointAnimation = panel.track", "static func drapeNotes(", "first || key.hold || u == 0")
wired("Animuse/App/AppModel+FilmAgent.swift", "DirectorStage.nodChannels(",
      "let drapeNotes = try DirectorStage.drapeNotes(in:film)", "try await worker.frameSpeech",
      "for original in drapeLayers", "final.pointAnimation == original.pointAnimation")
wired("Animuse/UI/DirectorSheet.swift", "try DirectorStage.drapeNotes(in:film)")
wired("NativeTests/DrawnVoiceFixture.swift", "func testDrapesFollowActorAcrossWalk",
      "try DirectorStage.bakeDrapes(", "try ProjectFile.decode(", "func testDrapeContactAndReflection()")

# Compare the tangent constraint with direct Euclidean distances at interior
# points of the accepted path. Axis direction and origin vary independently.
from random import Random
rng_drape = Random(119)
hits = 0
for k in range(5000):
    origin = complex(rng_drape.uniform(-100, 100), rng_drape.uniform(-160, -100))
    angle = rng_drape.uniform(-pi, pi)
    axis = complex(cos(angle), sin(angle))
    length = rng_drape.uniform(8, 92)
    radius = rng_drape.uniform(2, 30)
    start = complex(rng_drape.uniform(-100, 100), rng_drape.uniform(-180, 0))
    delta = complex(rng_drape.uniform(-150, 150), rng_drape.uniform(-150, 150))
    foot = min(length, max(0, ((start-origin)/axis).real))
    normal = start-origin-axis*foot
    if abs(normal) < radius:
        continue  # intentional overlap in the rigid drawing
    gain = min(1, -start.imag/delta.imag) if delta.imag > 0 else 1
    inward = -(delta*normal.conjugate()).real
    if inward > 0:
        gain = min(gain, (abs(normal)-radius)*abs(normal)/inward)
    assert 0 <= gain <= 1
    if gain < 1:
        hits += 1
    for t in (0, .25, .5, .75, 1):
        q = start+t*delta*gain
        local = (q-origin)/axis
        axial_gap = max(0, -local.real, local.real-length)
        assert q.imag <= 1e-7 and axial_gap**2 + local.imag**2 >= radius**2-1e-6
assert hits > 1000


def drape_response(freq, sign):
    speed = [0., 0.]
    lag = [0., 0.]
    result = []
    for frame in range(144):
        target = sign*26 if frame in range(1, 25) else 0.
        for _ in range(5):
            for j, (omega, damping) in enumerate([(freq*1.35, 1.55), (freq, 1.18)]):
                drive = target if j == 0 else lag[0]
                speed[j] += (omega**2*(drive-lag[j])-damping*omega*speed[j])/120
                lag[j] += speed[j]/120
        result.append(max(-26., min(26., lag[1])))
    return result


curves = [drape_response(freq, 1) for freq in (14, 18, 22)]
for freq, curve in zip((14, 18, 22), curves):
    reflected = drape_response(freq, -1)
    assert all(isclose(a, -b) for a, b in zip(curve, reflected))
    assert curve[0] == 0 and 15 < max(curve) <= 26 and abs(curve[-1]) < 1e-8
assert curves[0][2] < curves[1][2] < curves[2][2]
print(f"PASS drape arithmetic: 5000 paths, {hits} limited, 3 damped responses")


# Shared native draw path, shot solver, turn occlusion and attachment guard.
wired("Animuse/Core/VectorPointAnimation.swift", "struct VectorPointPose",
      "LiveCloth.evaluate(layer:layer,authored:keyed,pose:pose)", "enum LiveCloth",
      "func edge(", "static func selfLimit(", "distanceToSegment", "func surfaceLimit(",
      "body.edge(", "func colliders(", "pose.boneTail(bone)", "func ripple(",
      "keys[start-1].hold", "func evaluate(", "colliders(pose.project.layers,pose:pose)",
      "surfaceLimit(base,attempt")
wired("Animuse/Render/RenderInputs.swift", "static func pointFrame(", "VectorPointPose(")
wired("Animuse/UI/LayersPanel.swift", "LiveCloth.enabled", "LiveCloth.paused", "layer.liveCloth")
wired("Animuse/App/DirectorArt.swift", "func dressed(", "func intervals(", "func underpaint(",
      "veiled(p)", "prior.ink == band.ink", "func stack(", "let patch = underpaint(",
      "forKey:.underpaint", "func hiddenArt(", "hiddenInk = Self.hiddenArt(",
      "Wardrobe registration:", "func validateAngle(", "Self.checkAttachments(reading,now)",
      "func checkOtherView(", "checkAttachments(checked(other),checked(proposed))")
wired("Animuse/App/DirectorStage.swift", "DirectorPartLayout.stack(parts,angle:angle)",
      "LiveCloth.anatomy+piece.name", "let skull = LiveCloth.colliders(",
      'scores["head:', "angle:view.angle", "guard sourceNames == targetNames",
      "allowOcclusion:!source.fills.isEmpty", "LiveCloth.surfaceLimit(", "LiveCloth.enabled")
wired("NativeTests/DrawnVoiceFixture.swift", "testClothEdgesCannotCrossEachOther",
      "testLiveDrapeIsSeekable", "testOcclusionCompletesOnly", "testViewRegistrationRejects")

# The relative-velocity limit must preserve strictly positive separation
# across an entire sweep, including endpoints that move in opposite ways.
def point_gap(q, a, b):
    if a == b:
        return abs(q-a)
    return abs(q-(a+max(0, min(1, ((q-a)/(b-a)).real))*(b-a)))


def edge_gap(a, b, c, d):
    def side(p, q, r):
        return ((q-p).conjugate()*(r-p)).imag
    if side(a,b,c)*side(a,b,d) < 0 and side(c,d,a)*side(c,d,b) < 0:
        return 0.
    return min(point_gap(a,c,d), point_gap(b,c,d), point_gap(c,a,b), point_gap(d,a,b))


rng_cloth = Random(711)
limited = 0
for case in range(2400):
    gap = rng_cloth.uniform(.1, 24)
    ends = [-31+0j, 30+0j, -22+gap*1j, 43+gap*1j]
    travel = .01 if case % 10 == 0 else 40
    delta = [complex(rng_cloth.uniform(-travel, travel), rng_cloth.uniform(-travel, travel)) for _ in ends]
    speed = max(abs(x-y) for x in delta[:2] for y in delta[2:])
    keep = min(1.5, gap*.25)
    gain = min(1., (gap-keep)/speed)
    limited += gain < 1
    for j in range(9):
        pts = [p+v*(j/8)*gain for p,v in zip(ends,delta)]
        assert edge_gap(*pts) >= keep-1e-8
assert 2000 < limited < 2250


# A moving long edge hits an obstacle even if both vertices stay clear.
for width in range(8, 110):
    for r in range(1, 6):
        center = 6+r
        approach = 24
        gain = (center-r)/approach
        assert abs(complex(width, 0)) > r
        assert abs(point_gap(complex(0,center), complex(-width,approach*gain),
                             complex(width,approach*gain))-r) < 1e-8
print(f"PASS live cloth: 2400 swept edge pairs ({limited} limited), 510 interior contacts")


# Monotone scanline gaps must have continuous same-ink support on both
# sides. A cover on the wrong side or a missing edge cannot authorize fill.
def allow_gap(ends, cover, ink, height=200):
    hi, lo = ends
    return 2 <= lo-hi <= min(128,height*.55) and cover[0] <= hi and cover[1] >= lo and ink[0] == ink[1]


for y in range(-480,-150,5):
    for dy in (2,7,12,35,64,90):
        assert allow_gap((y,y+dy),(y-1,y+dy+1),("red","red"))
        assert not allow_gap((y,y+dy),(y+1,y+dy+1),("red","red"))
        assert not allow_gap((y,y+dy),(y-1,y+dy-1),("red","red"))
        assert not allow_gap((y,y+dy),(y-1,y+dy+1),("red","blue"))
print("PASS covered gaps: 396 supported and 1188 rejected examples")

# Independent derivative checks for the native timing handles. These
# exercise the mathematical limits and wiring, not the Swift runtime.
wired("Animuse/App/ProductionAgent.swift", "enum Phrasing:", "func motion(_ cut:",
      "guard phrasing != .precise", "phrasing == .accented", "points.count == 3",
      "joint.segment-1", "15-speed", "sqrt(a*b)", "points[i].outgoing = CubicBezier",
      "func sample(_ field:KeyPath<BodyKey,Int>)", "velocity(left)-t*velocity(right)",
      "curve.replacingKeys(", "try curve.motion(cut)", 'optional "phrasing" per joint',
      "secondary.formUnion", "let accents=interior(secondary)")
wired("Animuse/App/DirectorStage.swift", "static func applyOriginalPerformance(",
      "let keys=try curve.motion(cut)", "cp1:handles?.cp1,cp2:handles?.cp2",
      "a.outgoing?.value(x:u)", "abs(observed-expected)", "director:joint-phrasing:",
      "p=candidate", "try applyOriginalPerformance(motion")

def handles(speed, left_speed, right_speed, skew):
    left, right = 1/3+skew, 1/3-skew
    a, b = left*(15-left_speed), right*(15-right_speed)
    factor = min(1, (15-speed)/(a+b-(a*b)**0.5))
    x, z = factor*left, factor*right
    return x, 1-z, x*left_speed/speed, 1-z*right_speed/speed

def derivative_range(a, b, c):
    # Extrema of the derivative, in the polynomial basis, for a cubic
    # with controls (0, a, b, c). Includes sub-frame interior extrema.
    q, r, s = 3*(3*a-3*b+c), 6*(b-2*a), 3*a
    values = [s, q+r+s]
    if q and 0 < -r/(2*q) < 1:
        values.append(s-r*r/(4*q))
    return min(values), max(values)

tested = 0
for speed in (0.001, 0.25, 1, 5, 9.9, 10, 12, 14, 14.99, 14.99999):
    for skew in (-0.1, 0, 0.1):
        for i in range(12):
            for j in range(12):
                a, b = min(speed*i/10, 14.999999), min(speed*j/10, 14.999999)
                x1, x2, y1, y2 = handles(speed, a, b, skew)
                assert 0 < x1 < x2 < 1 and 0 <= y1 <= y2 <= 1
                assert isclose(speed*y1, x1*a, abs_tol=1e-10)
                assert isclose(speed*(1-y2), (1-x2)*b, abs_tol=1e-10)
                assert derivative_range(15*x1-speed*y1, 15*x2-speed*y2, 15-speed)[0] >= -1e-10
                tested += 1
for i in range(101):
    for j in range(101):
        lo, hi = derivative_range(i/300, 1-j/300, 1)
        assert lo >= -1e-10 and hi <= 1.5+1e-10
print(f"PASS source and derivative bounds: {tested} joint and 10201 body curves")

# Travelling jumps. Check the feet via forward kinematics from a separate
# triangle construction. Sample the launch and landing as well as exposure
# offsets, including a reflected root and nonzero shot origin.
wired("Animuse/App/DirectorStage.swift", "struct LeapEnvelope",
      "func progress(_ time:", "func cushion(", "func tuck(", "func swing(",
      "static func lockDrawnCrouch", "flight.events", "abs(base.anim.x.value(at:last)-x-travel)",
      "let shortening=drop+swing.y", "leg.ankle-Vec2(shift+swing.x,0)", "goal-Vec2(0,shortening)",
      "shadow.x.value(at:t)-x-offset", "let target=leg.goal+Vec2(offset,-height)-Vec2(mirror*swing.x,swing.y)",
      "distance(to:target)", "p=candidate", "let swingPose =", "let jumpers =",
      "let leapClock =", "jumpClock?.progress(", "jumpClock:jumpClock",
      "try lockDrawnCrouch(rigs[i],cut:cut,in:&p,leap:true,travel:distance)",
      "director:ballistic-leap:", "flight:leapClock")
wired("Animuse/App/ProductionAgent.swift", "For a jumping biped", "跳跃角色需要两条完整腿链",
      "For a clear two-footed jump", "static func cutReferenceEligible", '!shot.moves.contains("扑跃")',
      "static func interactionFrames", "flight.loaded,flight.apex,flight.absorbed")

def jump_check():
    from math import acos, atan2, hypot
    def ramp(x, a, b):
        u = max(0, min(1, (x-a)/(b-a)))
        return u*u*(3-2*u)

    checks = 0
    for frames in range(24, 1441):
        duration = (frames-1)/24
        air = min(1.2, duration*.52)
        lift = (duration-air)*.45
        land = lift+air
        load, brake = lift-min(.115,lift*.48), land+min(.14,(duration-land)*.46)
        start, done = max(0,load-.28), min(duration,brake+.36)
        assert 0 <= start < load < lift < land < brake < done <= duration
        assert brake+.07 < done
        review = [round(v*24) for v in (load, lift+air/2, brake)]
        assert 0 < review[0] < review[1] < review[2] < frames-1
        for span, fraction in ((lift-load,.85),(brake-land,1)):
            for depth in (6, 22, 40, 48):
                rate = min(3,475*air*span/(depth*fraction))
                # Hermite derivative in normalized time, using Bezier controls.
                low, high = derivative_range(rate/3, 1, 1)
                assert low >= -1e-9 and high <= 3+1e-9
        if frames not in (24, 31, 49, 86, 145, 240, 481):
            continue
        times = {0, start, load, lift, lift+air/2, land, brake, done, duration}
        times.update(max(0,min(duration,(i+dt)/24)) for i in range(frames)
                     for dt in (-.1875,-.0625,0,.0625,.1875,.5))
        for t in sorted(times):
            phase = max(0,min(1,(t-lift)/air))
            height = 475*air**2*phase*(1-phase)
            if t <= load:
                squat = .85*ramp(t,start,load)
            elif t >= brake:
                squat = 1-ramp(t,brake,done)
            elif lift <= t <= land:
                squat = 0
            else:
                span, dist, amount = (lift-load,lift-t,.85) if t < lift else (brake-land,t-land,1)
                u = dist/span
                r = min(3,475*air*span/(amount*36))
                squat = amount*((r-2)*u**3+(3-2*r)*u**2+r*u)
            assert 0 <= squat <= 1.0000001
            for near in (True, False):
                tuck = (29.52*ramp(phase,0,.4)*(1-ramp(phase,.61,1)) if near else
                        20.88*ramp(phase,.06,.49)*(1-ramp(phase,.53,.94)))
                # Rest ankle at (6,180), different bend directions, horizontal toe.
                dx, dy = 6, 180-36*squat-tuck
                d = hypot(dx,dy)
                assert abs(99-90) < d < 99+90
                alpha = acos((99**2+d*d-90**2)/(2*99*d))
                beta = acos((90**2+d*d-99**2)/(2*90*d))
                side = 1 if near else -1
                thigh = atan2(dy,dx)+side*alpha
                shin = atan2(dy,dx)-side*beta
                foot_x = 99*cos(thigh)+90*cos(shin)+22
                foot_y = 36*squat-height+99*sin(thigh)+90*sin(shin)
                for shift,mirror in ((0,1),(-192,-1),(192,1),(-96,1)):
                    x = 711+shift*phase+mirror*foot_x
                    assert abs(x-(711+shift*phase+mirror*28)) < 1e-8
                    assert abs(foot_y-(180-height-tuck)) < 1e-8
                    if t <= lift or t >= land:
                        assert abs(x-(711+mirror*28+(shift if t>=land else 0))) < 1e-8
                        assert abs(foot_y-180) < 1e-8
                    checks += 1
    return checks

print(f"PASS reference leap: 1417 shot lengths, {jump_check()} foot position checks")

# Sprint: independent contact list and analytical root integration. Check
# left/right anchor placement at held and airborne times on a 24 fps clock.
wired("Animuse/App/DirectorStage.swift", "struct SprintClock", "var effectiveTime:",
      "func progress(_ time:", "var events:", "var witnesses:", "let parity=near==nearFirst",
      "let leave=previous<0", "let arrive=next>steps", "sprint.events.map",
      "sprint?.sample(time-first", "sprint.progress(time-first)", "running.nearArm",
      "let target = running.map", "running?.bodyRise", "distance(to:marks[i][j])",
      "toe.distance(to:anchor)>1e-4", "airborne.insert(mid)", "bounds.maxY-marks[i][j].y",
      "airborne.count==sprint.steps,stanceAnchors.count==sprint.steps+1",
      "let runningDirections=sprintFacings", "sprintClocks=shot.moves.map",
      "sprint?.progress(localTime)", "pelvisPreference:0,sprint:sprint",
      "director:sprint:", "let fromSprint=board.turnsAfterSprint", "a.distance(to:b)<1e-4",
      "let attempts = run != nil || fromSprint ? [true]", "if bridge == nil,run != nil || fromSprint")
wired("Animuse/App/ProductionAgent.swift", "func turnsAfterSprint", "joined || turnsAfterSprint",
      'static func isSprint(', "s.moves.contains(where:Self.isSprint)", "Set(s.moves.filter(Self.isSprint))",
      "func validateGestures(", "let run=DirectorStage.SprintClock(", "run.accepts(Double(delta)*19.2)",
      "static func cutReferenceEligible", "!shot.moves.contains(where:DirectorBoard.isSprint)",
      "sprint.witnesses.map")
wired("Animuse/App/AppModel+FilmAgent.swift", "director:sprint:", "使用简化动作，脚底锁定未通过验证")

def sprint_check():
    from math import floor
    clocks = anchors = flights = 0
    for kind in ("normal","stop","jump"):
        for count in range(42 if kind=="jump" else 24,1441):
            end = min(3.5,(count-1)/24)
            if kind=="jump":
                span = min(1.5,end*.56)
                run = end-span+span*.48*.45
                finish = run+span*.52
                brake = 0
            else:
                run = finish = end-min(.32,.2*end)
                brake = min(.15 if kind=="stop" else .46,.32*run)
            ramp = min(.32,.28*run)
            cruise = finish-ramp-brake
            area = cruise+(ramp+brake)/2
            steps = max(3,floor(run/.26+.5))
            period = run/steps
            def x(t):
                a = min(ramp,max(0,t))
                b = min(cruise,max(0,t-ramp))
                c = min(brake,max(0,t-ramp-cruise))
                return (a*a/(2*ramp)+b+(c-c*c/(2*brake) if brake else 0))/area
            assert cruise>0 and x(0)==0 and abs(x(end)-1)<1e-10
            assert period*.34*24 > 1
            if kind=="jump":
                assert abs(x(run+.01)+x(run-.01)-2*x(run))<1e-10
                observers = [1.5*period,(run+finish)/2,finish+min(.14,(end-finish)*.46)]
            else:
                observers = [period,(steps//2+.5)*period,finish+.32*(end-finish)]
            frames = [floor(t*24+.5) for t in observers]
            assert 0<frames[0]<frames[1]<frames[2]<count-1
            clocks += 1
            if count>85 and count!=1440:
                continue
            distance = min(440*area,480)
            curves = [[i for i in range(steps+1) if i%2==foot or i in (0,steps)] for foot in [0,1]]
            def sample(u, foot):
                marks = curves[foot]
                prev = max(i for i in marks if i<=u)
                nxt = min((i for i in marks if i>u),default=steps)
                release = prev+(.33 if prev%2==foot else 0)
                strike = nxt-(.33 if nxt%2==foot else 0)
                f = 0 if prev==steps else min(1,max(0,(u-release)/(strike-release)))
                before,after = distance*x(prev*period),distance*x(nxt*period)
                return before+(after-before)*f*f*(3-2*f), min(36,.46*(after-before))*sin(pi*f)**2
            for i in range(steps):
                for offset in (0,.125,.25,.33):
                    world,lift = sample(i+offset,i%2)
                    assert abs(world-distance*x(i*period))<1e-7 and abs(lift)<1e-7
                    for sign in [-1,1]:
                        root=860+sign*distance*x((i+offset)*period)
                        local=world-distance*x((i+offset)*period)
                        assert abs(root+sign*local-(860+sign*distance*x(i*period)))<1e-7
                        anchors+=1
                for offset in (.42,.5,.58):
                    assert min(sample(i+offset,j)[1] for j in (0,1))>0
                    flights+=1
    return clocks,anchors,flights

print("PASS reference sprint: %d clocks, %d stance anchors, %d airborne pairs" % sprint_check())

# Seated recovery is a distinct shot. Check the authored clock and a
# separate two-link construction against world-space ankle and seat goals.
wired("Animuse/App/ProductionAgent.swift", "var fallAndRise:Bool?", "struct Recovery",
      "func guardWeight", "func recoil", "let falling=duel.fallAndRise==true",
      "falling ? 72", "hit.recovery=Duel.Recovery", "next.continues", "func seatedRecovery",
      "Self.seatedRecovery(direction ?? visual", "[lead.peak,recovery.seated,recovery.push]")
wired("Animuse/App/DirectorStage.swift", "struct DuelStance", "func compression",
      "let recovery=duel?.recovery", "maximum=floorY-ink.canvas.bounds.maxY",
      "let depthAtSeat=seatedDepth ?? maximum", "allowSeated:recovery != nil", "candidate.layers[rig.base].anim.x.setKey",
      "abs(ink.canvas.bounds.maxY-floorY)<=3", "distance(to:target)", "p=candidate",
      "func poseDuel", "let ready = beat.guardWeight", "let cover =", "let brace =",
      "func stageHit", "strikeContact(", "lockDrawnCrouch(rigs[victim]", "strikeContact(",
      "director:seated-rise:", "func stageDuel", "director:duel-support:", "try stageHit", "project=p")


def seated_geometry():
    from math import hypot, radians, sqrt

    def ramp(f, a, b):
        u = max(0, min(1, (f-a)/(b-a)))
        return u*u*(3-2*u)

    count = 0
    for length in range(72, 241):
        peak, release, start, end = 17, 19, 22, length-1
        seat = start+min(14, (end-start)//3)
        push = end-min(24, (end-start)*42//100)
        gather = push-min(10, (end-start)//6)
        assert peak < release < start < release+10 < seat < gather < push < end
        previous = {}
        for tick in range(4*peak, 4*end+1):
            f = tick/4
            fall, rock, rise = ramp(f, start, seat), ramp(f, gather, push), ramp(f, push, end)
            down = fall*(1-.26*rock-.74*rise)
            recoil = ramp(f, release, start)*(1-ramp(f, start, start+7))
            lean = radians(-14*recoil-42*fall+62*rock-20*rise)
            if f <= release or f == end:
                assert down == recoil == lean == 0
            for side, width, thigh, shin in [(1, 50, 52, 54), (-1, 22, 53, 51)]:
                limit = 120-width*abs(sin(lean))
                depth = 120-width*sin(radians(42)) if f >= seat else limit
                drop = min(limit, depth*down+20*.58*recoil*(1-down))
                if f > seat:
                    assert drop <= previous[side]+1e-8
                previous[side] = drop
                if seat <= f <= gather:
                    assert abs(drop+width*abs(sin(lean))-120) < 1e-8
                # Reconstruct knee from the intersection of two circles.
                hx, hy = -side*68*down, -120+drop
                dx, dy = -hx, -20-hy
                d = hypot(dx, dy)
                assert abs(thigh-shin) < d < thigh+shin
                a = (thigh**2-shin**2+d*d)/(2*d)
                b = side*sqrt(thigh**2-a*a)
                kx, ky = hx+(a*dx+b*dy)/d, hy+(a*dy-b*dx)/d
                assert abs(hypot(kx-hx, ky-hy)-thigh) < 1e-7
                assert abs(hypot(kx, ky+20)-shin) < 1e-7 and ky < 0
                count += 1
    print(f"PASS seated timing and independent 2D leg geometry: {count} samples")


seated_geometry()

# Independent rigid-chain check: keep a flat palm on the floor while the
# shoulder is translated and rotated by the loaded pelvis and upper body.
wired("Animuse/App/ProductionAgent.swift", "var handPlant:Bool?", "var plant:Int", "var lift:Int",
      "let transfer=handPlant ?", "handPlant:duel.handPlant==true",
      "let supported=Self.seatedRecovery", "attack.handPlant != true || supported",
      "return [lead.peak,recovery.gather,recovery.push]")
wired("Animuse/App/DirectorStage.swift", "spread:0.38*open,pressure:0.55*load",
      "struct PlantSample", "let softness=reach*", "IK.solve(root:shoulder", "func plantRecoveryHand",
      "target.y += floorY-ink.bounds.maxY", "tip.distance(to:target)", "wrist.distance(to:target-direction",
      "palmTouchesFloor(art", "director:palm-plant:", "p=draft", "func lockDrawnCrouch",
      "try plantRecoveryHand(rig,hold", "for leg in legs", "distance(to:target)", "p=candidate")


def planted_recovery_check():
    import cmath
    from math import exp, radians, sqrt

    def smooth(f, a, b):
        u = max(0, min(1, (f-a)/(b-a)))
        return u*u*(3-2*u)

    def shoulder(f, side):
        rock = smooth(f, gather+1, push)
        transfer = .08*smooth(f, gather, lift)+.18*rock
        lean = radians(side*(-42+62*rock))
        hip = -side*68*(1-transfer) + 1j*(-120+(120-50*sin(radians(42)))*(1-transfer))
        return hip+(-45*side-170j)*cmath.exp(1j*lean)

    checked = 0
    for count in range(72, 241):
        end, start, seat = count-1, 22, 36
        push = end-min(24, (end-start)*42//100)
        gather = push-min(10, (end-start)//6)
        plant = max(seat+3, gather-10)
        lift = gather+min(3, (push-gather)//3)
        assert start < plant-10 < plant < gather < lift < push < lift+10 < end
        assert 6 <= lift-plant <= 13
        for side in [-1, 1]:
            a = shoulder(plant, side)
            assert abs(shoulder(lift, side)-a) > 5
            for upper, lower, palm in [(95, 95, 25), (102, 86, 19), (98, 103, 28)]:
                wrist = complex(a.real-side*(upper+lower)*.18, -7)
                tip = wrist-side*palm
                for tick in range(8*plant, 8*lift+1):
                    s = shoulder(tick/8, side)
                    d = abs(wrist-s)
                    assert abs(upper-lower) < d < upper+lower
                    assert d > 50+45  # a shorter arm must be rejected
                    along = (upper*upper-lower*lower+d*d)/(2*d)
                    across = sqrt(upper**2-along**2)
                    hinge = s+(wrist-s)*(along-1j*side*across)/d
                    assert hinge.imag < -7
                    head = s+upper*cmath.exp(1j*cmath.phase(hinge-s))
                    read = head+lower*cmath.exp(1j*cmath.phase(wrist-hinge))
                    assert abs(read-wrist) < 1e-8 and abs(read-side*palm-tip) < 1e-8
                    checked += 1
    # The free-swing radius saturates smoothly, including at the blend edge.
    for amount in (.1, .5, .95, .99):
        softness = 190*.11*min(1, 8*(1-amount))
        edge = 190-softness
        def radius(x):
            return x if x <= edge else edge+softness*(1-exp(-(x-edge)/softness))
        assert isclose((radius(edge+1e-5)-radius(edge))/1e-5, 1, rel_tol=1e-4)
        assert all(radius(edge+i/10) <= radius(edge+(i+1)/10) <= 190 for i in range(300))
    print(f"PASS one-hand support, independent wrist/palm constraints: {checked} samples")


planted_recovery_check()

# Read both arms at the same time against the same moving hip. These
# references are in stage coordinates, independent of Swift's local keys.
wired("Animuse/App/ProductionAgent.swift", "var bothHands:Bool?", "bothHands != true || handPlant==true",
      "func hold(near:", "(plant-2)...(gather+1)", "bothHands:duel.bothHands==true",
      "let plural=", "let both=Self.seatedRecovery", "both != (s.duel?.bothHands==true)",
      "if let far=recovery.hold(near:false)")
wired("Animuse/App/DirectorStage.swift", "let hold=hit.recovery?.hold(near:near)",
      "struct FloorAnchor", "func compatible(", "DirectorStage.armSegmentDistance",
      "partner.tip.x-wristX", "partner.compatible(with:pose", "director:dual-plant:",
      "Set(near).isDisjoint(with:far)", "plantRecoveryHand(rig,other,near:false",
      "plantRecoveryHand(rig,hold,near:true,partner:farAnchor", "p=candidate")


def paired_plant_check():
    import cmath
    from math import radians, sqrt

    def solve(s, wrist, side, upper, lower):
        d = abs(wrist-s)
        if not abs(upper-lower) < d < upper+lower:
            return None
        u = (upper**2-lower**2+d*d)/(2*d)
        return s+(wrist-s)*(u-1j*side*sqrt(upper**2-u*u))/d

    def point_gap(p, a, b):
        f = ((p-a)/(b-a)).real
        return abs(p-a-(b-a)*max(0, min(1, f)))

    def clearance(a, b, c, d):
        if (((c-a)/(b-a)).imag*((d-a)/(b-a)).imag < 0 and
                ((a-c)/(d-c)).imag*((b-c)/(d-c)).imag < 0):
            return 0
        return min(point_gap(a, c, d), point_gap(b, c, d), point_gap(c, a, b), point_gap(d, a, b))

    assert clearance(0j, 3+3j, 3j, 3+0j) == 0
    assert solve(0j, 180j, 1, 60, 70) is None
    checked = 0
    for n in range(72, 241):
        span = n-23
        push = n-1-min(24, span*42//100)
        gather = push-min(10, span//6)
        near_start = max(39, gather-10)
        near_end = gather+min(3, (push-gather)//3)
        far_start, far_end = near_start-2, gather+1
        assert 36 < far_start < near_start < gather < far_end < near_end < push
        for side in (-1, 1):
            for scale in (.75, 1, 1.3):
                rot = cmath.exp(-1j*side*radians(42))
                depth = 120-50*sin(radians(42))
                def hip(t):
                    f = max(0, (t-gather)/(near_end-gather))
                    down = 1-.08*f*f*(3-2*f)
                    return scale*(-68*side*down+1j*(depth*down-120))
                # Near and far wrists have different offsets and lengths.
                arms = [(-45, 95, 95, 25, .18), (25, 97, 93, 22, .06)]
                for tick in range(8*near_start, 8*far_end+1):
                    anchors = []
                    for x, upper, lower, palm, offset in arms:
                        shoulder = scale*rot*(side*x-170j)
                        wrist = hip(near_start).real+shoulder.real-scale*(side*(upper+lower)*offset+7j)
                        s = hip(tick/8)+shoulder
                        e = solve(s, wrist, side, scale*upper, scale*lower)
                        assert e is not None
                        read = s+scale*upper*cmath.exp(1j*cmath.phase(e-s))
                        read += scale*lower*cmath.exp(1j*cmath.phase(wrist-e))
                        assert abs(read-wrist) < 1e-7
                        anchors.append((e, read, read-scale*side*palm))
                    (a, b, c), (d, e, f) = anchors
                    assert side*(f.real-b.real) >= 8
                    assert min(clearance(a, b, d, e), clearance(a, b, e, f), clearance(b, c, d, e)) >= 6
                    checked += 1
    print(f"PASS paired support, staggered hand release and forearm clearance: {checked} samples")


paired_plant_check()

wired("Animuse/App/ProductionAgent.swift", "func forwardCatchRequested(", "Self.catchEvidence(source,dive:s.airborneCatch)",
      'moves:["前扑撑起"]', "shot.catchClock(cut)==nil", "if shot.forwardCatch {",
      "plan.accepts(Double(y-x)*19.2)", "catchClock.contact,catchClock.absorbed,catchClock.release")
wired("Animuse/App/DirectorStage.swift", "struct ForwardCatch", "func stageForwardCatch(",
      "lockDrawnCrouch(rig,cut:clock.cut", "flex(clock.absorbed)>max(", "let rearOffsets=forward",
      "shift=phase.shift*legHeight", "desired=phase.drop*legHeight", "let facing=forward==nil ? side : -side",
      "ink.canvas.bounds.maxY<=floorY-6", "try stageForwardCatch(", "director:forward-catch:")
wired("Animuse/App/AppModel+FilmAgent.swift", "director:forward-catch:", "双掌接地")


def forward_catch_check():
    import cmath
    from math import acos, radians, degrees

    def ease(t):
        u = max(0, min(1, t))
        return u*u*(3-2*u)

    samples = 0
    for length in range(52, 121):
        start = (length-52)//3
        push = 25+min(14, start)
        stop = push+7
        assert start+stop+18 < length

        def pose(t):
            fall = ease((t-2)/16)-ease((t-stop)/18)
            bend = ease((t-16)/5)-ease((t-push)/6)
            hip = 44*fall+8*bend+1j*(-120+38*fall+12*bend)
            tilt = radians(69*fall+8*bend)
            return hip, cmath.exp(1j*tilt)

        assert pose(0) == pose(stop+18)
        for tick in range((length-start-1)*8+1):
            t = tick/8
            hip, rot = pose(t)
            assert (hip+50*rot).imag <= -6
            assert abs(hip+20j) < 2*abs(10+50j)
        for scale in (.8, 1.0, 1.25):
            elbows = {}
            for tick in range(17*8, (stop-1)*8+1):
                t = tick/8
                hip, rot = pose(t)
                wrists = []
                angles = []
                for x, contact, distance in [(-25, 17, .41), (25, 16, .06)]:
                    at, axis = pose(contact)
                    shoulder = scale*(hip+(x-170j)*rot)
                    wrist = scale*((at+(x-170j)*axis).real+190*distance-7j)
                    gap = abs(wrist-shoulder)
                    assert gap < 190*scale
                    angle = acos(gap/(190*scale))
                    heading = cmath.phase(wrist-shoulder)
                    elbow = shoulder+95*scale*cmath.exp(1j*(heading+angle))
                    read = elbow+95*scale*cmath.exp(1j*(heading-angle))
                    assert abs(read-wrist)<1e-7 and elbow.imag < -6
                    wrists.append(read)
                    angles.append(degrees(2*angle))
                assert (wrists[0]-wrists[1]).real-scale*25 >= 8
                elbows[t] = angles
                samples += 1
            for i in range(2):
                assert elbows[21][i] > max(elbows[17][i], elbows[stop-1][i])+4
    print(f"PASS forward catch, bend and press with fixed wrists: {samples} samples")


forward_catch_check()

wired("Animuse/App/ProductionAgent.swift", "struct CatchPerformance:", "func read(_ clause:",
      "var catchPerformance:", "performance:catchPerformance", "func withCatchTiming(",
      "CatchPerformance.read(String(line[finish]))", "Self.catchEvidence(source,dive:s.airborneCatch)?.timing",
      "ForwardCatch.minimumFrames(", "amended = board.withCatchTiming(brief:brief)",
      "return [attempt,attempt+6,catchClock.release-1]", "partial press at")
wired("Animuse/App/DirectorStage.swift", "func minimumFrames(", "span.pause+span.attempt",
      "func compression(", "ease(attempt-5,attempt)-ease(attempt,attempt+6)",
      "let recovery=ease(release,stand)", "let cushion=compression(frame)",
      "clock.headTurn(Double(frame)", "min(flex(attempt-5),flex(attempt+6))>flex(attempt)+2")
wired("Animuse/App/AppModel+FilmAgent.swift", "saved.board.withCatchTiming", "resume.board.withCatchTiming",
      "shot.catchClock(proofCuts[k])", "低位支撑")


def recovery_rhythm_check():
    """Check clocks and reconstruct two fixed wrists through the second press."""
    import cmath
    from math import acos, radians, degrees

    def ease(t):
        u = max(0, min(1, t))
        return u*u*(3-2*u)

    clocks = samples = 0
    for dive in (False, True):
        for mode, wait, press, rise in [("normal",4,7,18), ("quick",2,6,15),
                                        ("slow",8,11,24), ("retry",8,11,24)]:
            retry = 12 if mode == "retry" else 0
            for pause in (None, 12, 24, 36, 48):
                hold = pause or wait
                minimum = max(52, 23+hold+retry+press+rise)+12*dive
                maximum = 120 if mode == "normal" and not pause else 144
                assert minimum <= maximum
                for frames in range(minimum, maximum+1):
                    spare = (frames-minimum)//3
                    contact = 8*dive+spare+17
                    low = contact+4
                    push = low+hold+retry+(0 if pause or mode == "quick" else min(14,spare))
                    release = push+press
                    assert contact < low < push < release and release+rise < frames
                    if pause or mode == "quick":
                        assert push-low-retry == hold
                    if retry:
                        assert low < push-12 < push-7 < push-1 < release-1
                    clocks += 1

    # Canonical body in stage pixels, hip height 120. Both arms are
    # 95+95, with shoulder offsets on opposite sides of the chest.
    for pause in (8,12,24,36,48):
        push = 21+pause+12
        release = push+11

        def body(t):
            falling = ease((t-2)/16)-ease((t-release)/24)
            early = ease((t-push+12)/5)-ease((t-push+7)/6)
            load = ease((t-16)/5)-ease((t-push)/10)-.58*early
            hip = 44*falling+8*load+1j*(-120+38*falling+12*load)
            return hip, cmath.rect(1, radians(69*falling+8*load))

        for x, start, reach in [(-25,17,.41), (25,16,.06)]:
            def shoulder(t):
                hip, axis = body(t)
                return hip+(x-170j)*axis

            wrist = shoulder(start).real+190*reach-7j
            elbows = {}
            for tick in range(8*start,8*(release-(17-start))+1):
                t = tick/8
                delta = wrist-shoulder(t)
                assert 0 < abs(delta) < 190
                alpha = acos(abs(delta)/190)
                elbow = shoulder(t)+cmath.rect(95,cmath.phase(delta)+alpha)
                actual = elbow+cmath.rect(95,cmath.phase(delta)-alpha)
                assert abs(actual-wrist) < 1e-7 and elbow.imag < -6
                elbows[t] = degrees(2*alpha)
                samples += 1
            assert min(elbows[push-12],elbows[push-1]) > elbows[push-7]+2
            assert elbows[push-7] > elbows[release-1]+1
            # Once the arm is free of IK it must clear the floor while
            # the torso is still rising. Test the painted edge, not only
            # the point at the wrist.
            for tick in range(8*(release+10),8*(release+24)+1):
                t = tick/8
                w = 1-ease((t-release-1)/21)
                a,b,c = [radians(90-angle*w) for angle in (38,58,66)]
                wrist_free = shoulder(t)+cmath.rect(95,a)+cmath.rect(95,b)
                tip = wrist_free+cmath.rect(25,c)
                assert max(wrist_free.imag+7*abs(cos(b)),tip.imag+7*abs(cos(c))) <= 2
                samples += 1
    print(f"PASS recovery timing: {clocks} cut plans, {samples} retry and release samples")


recovery_rhythm_check()

wired("Animuse/App/ProductionAgent.swift", "Each knee needs a filled rounded contour",
      "PointEditing.points(in:leg.art)", "var knees:Bool?", "let knees=clause.range(",
      "knees:knees != nil ? true : nil", "guard line[plant].range(",
      "if let hold=catchClock.kneeHold", "Both knees settle at F")
wired("Animuse/App/DirectorStage.swift", "var kneeHold:", "func kneeLoad(", "kneel ? 6 : 0",
      "kneel ? 4 : 0", "shift += (0.52-shift)*load", "drop += (kneeDrop-drop)*load",
      "static func kneeContact(", "paint(knee)", "func poseLegs(", "for step in 0...40",
      "guard poseLegs(time", "kneeContact(ink.canvas", "kneeDrop=fraction",
      "forward.sample(t*24,kneeDrop:kneeDrop)", "guard poseLegs(t,", "try plantRecoveryHand(",
      "joint.distance(to:fixed.joint)<1e-4", "anchor:fixed.patch", "guard kneeSamples>=kneeHold.count",
      "director:knee-support:", "p=candidate")
wired("Animuse/App/AppModel+FilmAgent.swift", "director:knee-support:", "双膝轮廓与支点复核")


def knee_support_check():
    """Analytic leg/arm checks independent of the Swift mesh evaluator."""
    import cmath
    from math import acos, hypot, radians, degrees

    source = (repo_root / "Animuse/App/ProductionAgent.swift").read_text()
    knees = re.search(r'let knees=clause.range\(of:#"(.*?)"#',source)[1]
    for clause in ("双膝着地","两膝随后落地","两个膝盖同时触地","双膝缓缓跪下"):
        assert re.search(knees,clause)
    for clause in ("单膝跪地","双膝没有落地","膝盖疼","两膝微屈"):
        assert not re.search(knees,clause)

    def ease(t):
        u = max(0,min(1,t))
        return u*u*(3-2*u)

    def knee(hip):
        delta = -20j-hip
        length = hypot(10,50)
        assert abs(delta)<2*length
        return hip+cmath.rect(length,cmath.phase(delta)-acos(abs(delta)/(2*length)))

    # The optical contact search is bounded and requires one depth at
    # which BOTH contours meet the floor. Same foot height alone fails.
    def fit(radii):
        for step in range(41):
            depth = 51+.5*step
            y = knee(52+1j*(depth-120)).imag
            if all(-1.5 <= y+radius <= 2 for radius in radii):
                return depth
        return None

    assert fit((5,14)) is None
    clocks = samples = 0
    for dive in (False,True):
        for press, recovery, retry in [(6,15,0),(7,18,0),(11,24,0),(11,24,12)]:
            for wait in (2,4,8,12,24,36,48):
                minimum = max(52,23+wait+retry+press+recovery)+12*dive+10
                assert minimum <= 144
                for frames in range(minimum,145):
                    start = 8*dive+(frames-minimum)//3
                    down = start+27
                    push = down+wait+retry
                    release = push+4+press
                    assert start+17 < start+20 < down < push < push+4 < release-1
                    assert release+recovery < frames and push-retry-down == wait
                    clocks += 1

    for radius in ((8,8),(9,10),(12,11)):
        depth = fit(radius)
        assert 51 < depth < 66
        for sign in (-1,1):
            for wait in (2,12,24,48):
                push = 27+wait+12
                release = push+15
                anchor = None
                elbows = {}
                for tick in range(17*8,release*8):
                    t = tick/8
                    load = ease((t-21)/6)-ease((t-push)/4)
                    trial = ease((t-push+12)/5)-ease((t-push+7)/6)
                    cushion = ease((t-16)/5)-ease((t-push-4)/10)-.58*trial
                    falling = ease((t-2)/16)
                    tilt = radians(69*falling+8*cushion-2*load)
                    hip = (1-load)*(44*falling+8*cushion+1j*(38*falling+12*cushion-120))+load*(52+1j*(depth-120))
                    joint = knee(hip)
                    assert abs(abs(joint+20j)-hypot(10,50)) < 1e-7
                    positions = [650+sign*(x+joint.real)+1j*joint.imag for x in (-25,25)]
                    if 27 <= t <= push:
                        anchor = anchor or positions
                        assert all(abs(a-b)<1e-7 for a,b in zip(positions,anchor))
                        assert abs(positions[1]-positions[0])>6
                    if t in (17,release-1):
                        assert joint.imag < -max(radius)-4
                    elbows[t] = []
                    for x,at,reach in [(-25,17,77.9),(25,16,11.4)]:
                        fall, bend = ease((at-2)/16), ease((at-16)/5)
                        shoulder = hip+(x-170j)*cmath.rect(1,tilt)
                        wrist = (44*fall+8*bend+reach-7j+
                                 ((x-170j)*cmath.rect(1,radians(69*fall+8*bend))).real)
                        delta = wrist-shoulder
                        alpha = acos(abs(delta)/190)
                        assert degrees(2*alpha)<150
                        elbows[t].append(degrees(2*alpha))
                        point = shoulder+sum(cmath.rect(95,cmath.phase(delta)+a) for a in (alpha,-alpha))
                        assert abs(point-wrist)<1e-7
                    samples += 1
                for arm in (0,1):
                    assert elbows[push-1][arm] > elbows[push-7][arm]+2
                    assert elbows[push-7][arm] > elbows[release-1][arm]+1
    print(f"PASS knee support: {clocks} cuts, {samples} subframe poses")


knee_support_check()

# An aerial dive needs independent targets for the travelling hip and
# trailing feet; both hands accept the load before the toes come down.
wired("Animuse/App/ProductionAgent.swift", "let forward=shots.contains { $0.forwardCatch }",
      "var airborneCatch:", "let launch=", "dive == (line.range",
      'moves:["腾空前扑"]', "plan.accepts(Double(y-x)*19.2)", "catchClock.apex,catchClock.contact",
      "feet are deliberately off the ground")
wired("Animuse/App/DirectorStage.swift", "var takeoff:Int", "var feetDown:Int", "func progress(_ frame:",
      "func lift(_ frame:", "func tuck(_ frame:", "guard clock.accepts(travel)",
      "func displacement(", "func poseLegs(", "let shortening=drop+swing.y",
      "let height=airborneHeight(t)", "abs(drop-desired)>0.01", "guard poseLegs(t,shift:shift,drop:drop,in:&candidate)",
      "try plantRecoveryHand(rig,hold", "let target=leg.goal+Vec2(offset,-height)-Vec2(mirror*swing.x,swing.y)",
      "catchClock?.progress(Double(frame))", "try stageForwardCatch(", "director:dive:")
wired("Animuse/App/FilmSceneContinuity.swift", "shot.airborneCatch")
wired("Animuse/App/AppModel+FilmAgent.swift", "director:dive:", "双脚落稳")


def dive_check():
    import cmath
    from math import acos

    def smooth(t):
        u = max(0, min(t, 1))
        return u*u*(3-2*u)

    def progress(t):
        t = min(13, max(0, t))
        return (t*t/4 if t < 2 else t-1 if t <= 11 else 11-(13-t)**2/4)/11

    def height(t):
        if not 0 < t < 12:
            return 0
        if t <= 10:
            return 1.68*t/12*(1-t/12)
        s = (t-10)/2
        return 7/30*(1-s)**2*(1+1.2*s)

    for f, seams in [(progress, [0, 2, 11, 13]), (height, [10, 12])]:
        for t in seams:
            assert abs(f(t+.0001)-2*f(t)+f(t-.0001)) < 1e-8
    for length in range(64, 121):
        extra = (length-64)//3
        launch = 8+extra+4
        release = launch+28+min(14, extra)
        assert launch-10 > 0 and release+18 < length

    checks = 0
    for travel in (*range(-10, -4), *range(5, 11)):
        sign = 1 if travel > 0 else -1
        for h in (75, 100, 130, 160):
            for near in (False, True):
                last_x = 0
                for tick in range(-80, 193):
                    t = tick/8
                    advance = 19.2*travel*progress(t)
                    if t < 0:
                        drop = .22*smooth((t+10)/6)*(1-max(0, (t+4)/4)**2)
                    elif t < 12:
                        drop = .38*smooth(14/16)*t/12
                    else:
                        drop = .38*smooth((t+2)/16)+.12*smooth((t-12)/5)
                    shift = .44*smooth(t/14)+.08*smooth((t-12)/5)
                    hip = advance+h*complex(sign*shift, drop-height(t)-1.2)
                    pan = 960+19.2*travel*(progress(t)-.5)
                    radius = 960-9.6*abs(travel)
                    assert radius <= pan+1e-8 and pan+radius <= 1920+1e-8
                    assert abs((advance-pan)-(9.6*travel-960)) < 1e-7
                    land = 15 if near else 16
                    tuck = smooth(t/8)*(1-smooth((t-12)/(land-12)))
                    trail = (.12 if near else .17)*tuck
                    fold = (.17 if near else .21)*tuck
                    ankle = advance-h*complex(sign*trail, height(t)+fold+.2)
                    link = abs(.5+.1j)*h
                    a = cmath.phase(ankle-hip)-sign*acos(abs(ankle-hip)/(2*link))
                    knee = hip+cmath.rect(link, a)
                    foot = knee+cmath.rect(link, cmath.phase(ankle-knee))+.2j*h
                    assert abs(foot-(ankle+.2j*h)) < 1e-7
                    assert sign*(foot.real-last_x) >= -1e-7 and foot.imag <= 1e-7
                    last_x = foot.real
                    if t <= 0:
                        assert abs(foot) < 1e-7
                    elif t >= land:
                        assert abs(foot-19.2*travel) < 1e-7
                    else:
                        assert foot.imag < 0
                    if 5 <= t <= 13:
                        assert foot.imag < -8
                    checks += 1
    print(f"PASS airborne dive, takeoff and staggered landings: {checks} foot samples")


dive_check()

wired("Animuse/App/ProductionAgent.swift", "func forwardCatchSource(", "let side=", "let launch=",
      'sign=line[hit].contains("左")', "Self.forwardCatchRequested(source,dive:true,direction:y<x ? -1 : 1)")
wired("Animuse/App/DirectorStage.swift", "DirectorBoard.isSprint(move) || shot.airborneCatch",
      "contains(abs(travel))", "parity*Angle.difference(s.a,rotation)", "parity*elbow", "parity*flex",
      "abs(m.a*m.d-m.b*m.c-parity)", "let mirror:Double = diving && travel<0", "guard sx==mirror",
      "value:x+offset+shift*mirror", "value:x+offset+shift*mirror*0.5", "let facing=forward==nil ? side : -side*mirror",
      "guard abs(root.scaleX.value(at:t)-mirror)", "inFrame(ink.canvas.bounds)", "Vec2(mirror*swing.x,swing.y)",
      "sprintFacing:runningDirections[k]?[i]", "cx=960+pan*(clock.progress(Double(frame))-0.5)")


def dive_verb_check():
    # Reuse the source patterns; only test the shared regex subset here.
    source = (repo_root / "Animuse/App/ProductionAgent.swift").read_text()
    body = source.split("static func forwardCatchRequested(",1)[1].split("static func seatedRecovery(",1)[0]
    raw = dict(re.findall(r'let (\w+)=#"(.*?)"#',body))
    pattern = re.search(r'let launch="(.*?)"',body)[1]
    for name in ("jump", "side"):
        pattern = pattern.replace("\\("+name+")",raw[name])
    for action, sign in [("向左飞扑",-1), ("朝左前方飞扑",-1), ("纵身向左扑去",-1),
                         ("向左腾空前扑",-1), ("向左纵身一扑",-1), ("飞扑向左",-1),
                         ("向左看，随即向右飞扑",1), ("镜头向左横移，林舟飞扑",1),
                         ("纵身向前扑去",1), ("跃起向前扑",1)]:
        match = re.search(pattern,action)
        assert match and (-1 if "左" in match[0] else 1) == sign, action
        assert re.search(pattern+raw["brace"]+raw["rise"],action+"，双手先撑住地面，再重新站起。")
    for ordinary in ("向左扑倒", "向前扑倒", "向左看", "镜头向左横移"):
        assert not re.search(pattern,ordinary)
    print("PASS dive launch patterns: 14 direction and non-flight cases")
    wired("Animuse/App/FilmAgentStory.swift", "func storyBeats(", "DirectorBoard.catchPhrase(sentence)",
          "before+phrase+after")
    rules = source.split("struct CatchPerformance:",1)[1].split("struct Shot:",1)[0]
    duration = re.search(r'let duration=#"(.*?)"#', rules)[1]
    retry = re.search(r'let retry=recovery.range\(of:#"(.*?)"#',rules)[1]
    for pause in ("半秒","一秒","一秒半","两秒","0.5秒","1.5秒"):
        action = "林舟向左飞扑，双手撑地，停了"+pause+"，撑到一半又落下，然后缓缓站起来，随后离开"
        plant = re.search(pattern+raw["brace"],action)
        finish = re.match(raw["rise"],action[plant.end():])
        clause = finish[0]
        assert re.search(duration,clause)[1] == pause and re.search(retry,clause)
        assert "然后" in clause and "随后" not in clause
    print("PASS palm-to-rise pause and retry patterns: 6 clauses")


dive_verb_check()


def reflected_palm_check():
    """Solve at a world anchor, reconstruct through the reflected local rig."""
    import cmath
    from math import acos

    def wrap(angle):
        return (angle+pi) % (2*pi)-pi

    checks = 0
    for offset, reach in [(-25, 78), (25, 18)]:
        for tilt in (0, 15, 28):
            for tick in range(97):
                u = sin(pi*tick/96)**2
                lean = (69+8*u)*pi/180
                local_shoulder = complex(offset, -135)*cmath.exp(1j*lean)
                base = complex(offset, -135)*cmath.exp(1j*69*pi/180)
                bind = (1.48, .19, -.23)
                for sign in (1, -1):
                    origin = 650+sign*153.6
                    shoulder = origin+sign*(48+8*u+local_shoulder.real)+1j*(778+12*u+local_shoulder.imag)
                    target = origin+sign*(48+base.real+reach+25*cos(tilt*pi/180))+865j
                    yaw = tilt*pi/180 if sign==1 else pi-tilt*pi/180
                    wrist = target-cmath.rect(25, yaw)
                    gap = wrist-shoulder
                    assert 0 < abs(gap) < 190
                    alpha = acos(abs(gap)/190)
                    upper = cmath.phase(gap)+sign*alpha
                    lower = upper-sign*2*alpha
                    rotation = lean if sign==1 else pi-lean
                    angles = (upper-rotation, lower-upper, yaw-lower)
                    channels = [wrap(sign*wrap(a)-b) for a, b in zip(angles, bind)]
                    if sign == 1:
                        reference = channels
                    else:
                        assert all(abs(wrap(a-b)) < 1e-8 for a,b in zip(channels,reference))
                    point = shoulder
                    for j, (length, rest, value) in enumerate(zip((95,95,25), bind, channels)):
                        rotation += sign*(rest+value)
                        point += cmath.rect(length, rotation)
                        if j == 1:
                            assert abs(point-wrist) < 1e-7
                    assert abs(point-target) < 1e-7
                    checks += 1
    print(f"PASS reflected dive hand IK: {checks} palm samples")


reflected_palm_check()

# The new inter-island model is a source/numeric check, never invoke Swift here.
import runpy
runpy.run_path(str(repo_root / "FilmAgentTests/cloth_lobe_contract.py"))
runpy.run_path(str(repo_root / "FilmAgentTests/wardrobe_retake_contract.py"))

# Face timing reference. Validate independently on the final integer cut,
# including the two-frame pupil lead on short shots and paired review edges.
wired("Animuse/App/ProductionAgent.swift","struct FaceBeat:", "func landmarks(",
      "if let face=s.faceBeat", "shot.faceBeat == nil", "marks.peak,marks.settle")
wired("Animuse/App/FilmAgentStory.swift",'open.tags.contains("film-face-phrase")',
      'rounded.curveWindow=key.curveWindow','private static func keyMouth(',
      "phrase.mouthFrames", "struct FacePhrase", "let directed=DrawnMood(cue)",
      "weights(frame,lead:1)", "weights(frame,lead:2)", "let gaze=phrase.sample(",
      "cues[k] = slot.acting", "if refined", "phrase.sample(frame,facing:facing)", "measuredHead?.art==ink",
      "try keyMouth(owner,cuts:cuts")
wired("Animuse/App/DirectorStage.swift","Vec2(dx*pose.gaze,dy*pose.gazeY)",
      "if let reflection", "shutter.exposed(point", "glance.y*scale+angle+lift",
      "FilmAgentStory.FacePhrase(", "gazeY:pose.gaze.y")
wired("Animuse/App/AppModel+FilmAgent.swift","func stageFaces(",
      "refined:board.originalLook != nil", 'measuredHead:parts.first { $0.joint=="头" }',
      "look:board.originalLook", "let reviewVersion = 18",
      "saved?.faceReviewVersion == reviewVersion",
      "try stageFaces([:],in:&posed)", "progress?.faceReviewVersion = reviewVersion",
      "try stageFaces(prepared,in:&film)",
      "try FilmAgentStory.voiceJaw([.init(target:speaker", "performance.append(.init(target:target",
      "try FilmAgentStory.voiceJaw(performance,actors:timedSpeakers")
clock_count=0
for duration in range(12,1441):
    end=duration-1
    for percent in range(20,51):
        peak,hold,settle=[(end*p+50)//100 for p in (percent,percent+10,78)]
        review=(peak//2,peak,settle)
        assert 0<review[0]<review[1]<review[2]<end
        for lead in (0,1,2):
            hit=max(1,peak-lead)
            stop=max(hold-lead,hit+1)
            release=max(settle-lead,stop+1)
            assert 0<hit<stop<release<end
            if lead:
                assert hit<=peak and stop<=hold and release<=settle
            clock_count+=1

# Derive the retimed gaze windows independently. A partner fixation
# must not depend on the amplitude of a second facial expression.
wired("Animuse/App/ProductionAgent.swift","func gazeSide(in shot:Shot)",
      "shot.end[actor] != shot.end[partner]","face.gazeSide(in:s)==nil",
      "face.gazeSide(in:shot) != nil")
wired("Animuse/App/FilmAgentStory.swift","beat?.gazeSide(in:shot)","beat?.blink==true,cut.count>=24",
      "min(start+3,arrival)","min(release+3,landing)","max(resolved,end-3)",
      'if cue.contains("抬眼")',"else if let gazeSide","mirrored ? -gazeSide : gazeSide",
      "root?.anim.scaleX.value(at:time)","glances.append(gaze)","gaze*travel.radius,easing:.linear")
wired("Animuse/App/DirectorStage.swift","let reflected=body.anim.scaleX","mirrored:reflected")
fixations=blinks=0
for duration in range(12,1441):
    last=duration-1
    for percent in range(20,51):
        peak,hold,settle=(int(last*p/100+.5) for p in (percent,percent+10,78))
        hit=max(1,peak-2)
        release=max(hit+1,hold-2)
        landing=min(release+3,max(release+1,settle-2))
        leave=max(landing,last-3)
        assert 1<=min(3,hit)<release<landing<=leave<last
        assert landing-release<=3 and last-leave<=3
        if duration>=24:
            center=min(hold+2,settle-3)
            assert peak<=center-2<center<center+3<=settle
            blinks+=1
        fixations+=1

def gaze_keys(duration,peak,hold,settle,strength,side,mirror):
    last=duration-1
    hit=max(1,peak-2)
    release=max(hit+1,hold-2)
    landing=min(release+3,max(release+1,settle-2))
    def ramp(f,a,b):
        v=max(0,min(1,(f-a)/(b-a)))
        return v*v*(3-2*v)
    def sample(f):
        t=ramp(f,release,landing)
        first=ramp(f,0,min(3,hit))*(1-t)
        second=t*strength*(1-ramp(f,max(landing,last-3),last))
        return mirror*side*.76*min(1,first+second/strength)
    all_frames=[sample(f) for f in range(duration)]
    keys=[i for i,g in enumerate(all_frames) if i in (0,last) or
          all_frames[i-1]!=g or all_frames[i+1]!=g]
    assert len(keys)<=14 and all_frames[0]==all_frames[-1]==0
    for a,b in zip(keys,keys[1:]):
        for f in range(a,b+1):
            g=all_frames[a]+(all_frames[b]-all_frames[a])*(f-a)/(b-a)
            assert abs(g-all_frames[f])<1e-10 and abs(g)<=.760001
            if 3<=f<=last-3:
                assert abs(mirror*g-side*.76)<1e-10
for duration in (12,13,23,24,25,48,101,1440):
    for percent in (20,32,50):
        marks=[((duration-1)*p+50)//100 for p in (percent,percent+10,78)]
        for strength in (.68,.88):
            for side in (-1,1):
                for mirror in (-1,1):
                    gaze_keys(duration,*marks,strength,side,mirror)
print(f"PASS partner gaze: {fixations} timings, {blinks} protected blink windows, 192 mirror/key reconstructions")

# Each pose is a convex combination of two authored expressions and rest.
# A common lower-triangular transform protects winding across vowel switches.
from itertools import product
expressions=[(1,1,0,0,0),(1.15,.92,.17,.42,-.32),(.86,.95,-.19,-.45,.84),
             (.64,1.26,0,.65,-.68),(.94,.74,-.12,1,0)]
face_samples=0
for first,second,mirror in product(expressions,expressions,(-1,1)):
    for step in range(101):
        u=step/100
        t=u*u*(3-2*u)
        strength=.68 if first==second else .88
        for x,y in [(t,0),(1-t,strength*t),(0,strength*(1-t))]:
            assert x>=0 and y>=0 and x+y<=1+1e-12
            sx,sy,shear,gx,gy=[rest*(1-x-y)+a*x+b*y for rest,a,b in zip(expressions[0],first,second)]
            assert sx*sy>0 and (mirror*gx)**2+gy**2<=1+1e-12
            for blink in (.08,.55,1,1.25):
                assert gx*gx+(gy*blink/blink)**2<=1+1e-12
            for px,py in product((-1,1),repeat=2):
                assert abs(sx*px)<=1.15+1e-12 and abs(sy*py+mirror*shear*px)<=1.26+1e-12
            face_samples+=1
print(f"PASS facial animation reference: {clock_count} retimed channel clocks, {face_samples} bounded expression blends")

# Refined mouth corners and brief facial accents share the retimed cut.
wired("Animuse/App/FilmAgentStory.swift","struct MouthPose","bend*u*u*(0.86-0.14*facing*u)",
      r"arts.map(\.shapes)==rest", "drawings?.from[level][i] ?? a.apply(q,in:lip)",
      "drawings?.to[level][i] ?? b.apply(q,in:lip)",
      "phrase.first.transform(mouth:lip,in:space,facing:facing,curved:true)",
      "silent:!spoken.contains(k)", "sample.apply(points,level:level,in:lip)", "let tilt = curved ? 0",
      "room-y*mouth.height/2","private func freeGaze","private func accent",
      "pulse(frame-onset-1)","let aim=freeGaze","base-0.10*gaze.y+detail.lid",
      "else if let blinkFrame","tension-0.055*gaze.y+detail.rise")
wired("Animuse/App/AppModel+FilmAgent.swift","FilmAgentStory.applySpeech(levels,target:target",
      "edits[i] == nil,protectedShot == nil","levels.count<=proofCuts[k].count",
      "FilmAgentStory.FacePhrase(actor:index","FilmAgentStory.followSpeech(",
      "voice.motion.source != .energy","FilmAgentStory.shapeSpeechTransitions(","performance.append(")
wired("Animuse/App/FilmAgentStory.swift","static func shapeSpeechTransitions",
      "for level in 1...3","f>0 && f+1<levels.count","before==4 || after==4",
      "before==0 && after==0","changes[f-1]==nil","changes[f+1]==nil",
      "write(width,to:&cel.anim.scaleX)","write(height,to:&cel.anim.scaleY)")

accents=0
for n,percent in product(range(12,1441),range(20,51)):
    p,h,s=[((n-1)*v+50)//100 for v in (percent,percent+10,78)]
    if p>=13:
        assert 3<=p-10<p-2<p<=h
    for blink in [None,h,min(h+2,s-3) if n>=24 else None]:
        onset=max(p,h-2,blink+2 if blink else p)
        if s-onset<7:
            continue
        assert p<onset+2<onset+3<onset+6<s
        if blink:
            assert blink+3<=onset+1
        accents+=1
for (_,_,_,gx,gy),side in product(expressions,(-1,1)):
    aim=complex(gx*side,gy)
    offset=complex(.18*side,.68) if gx<0 else complex(.24*side,.23)
    for t in range(9):
        gaze=aim+.09*min(1,t/2,(8-t)/2)*(offset-aim)
        assert abs(gaze)<=1 and abs(gaze-aim)<.1

corners=0
for (sx,sy,slope,_,_),side,w,h,above,below in product(
        expressions,(-1,1),(8,45,160),(5,30,51),(0,.01,9),(0,.8,20)):
    top,bottom=h/2+above,h/2+below
    sy=min(sy,2*min(top,bottom)/h)
    available=(top if slope>0 else bottom)-sy*h/2
    bend=min(max(0,available),.17*h,abs(slope)*w/2)*(-1 if slope>0 else 1)
    for step in range(-40,41):
        u=step/40
        delta=bend*u*u*(.86-.14*side*u)
        upper,lower=delta-sy*h/2,delta+sy*h/2
        assert -top-1e-9<=upper<lower<=bottom+1e-9
        assert isclose(lower-upper,sy*h)
        if step==0: assert delta==0
        if abs(step)==40 and slope: assert delta*slope<0
        corners+=1

# Check all short vowel neighbourhoods, including silent runs, starts,
# and terminal round vowels. Each edited run needs a neutral guard key.
for line in product(range(5),repeat=6):
    for level in (1,2,3):
        changes=set()
        for f in range(1,len(line)-1):
            if line[f]!=level:
                continue
            pair=(line[f-1],line[f+1])
            if 4 in pair or (0 in pair and pair!=(0,0)) or (level==3 and 1 in pair and pair!=(0,0)):
                changes.add(f)
        if changes:
            guards={f+d for f in changes for d in (-1,1)}-changes
            assert 0<=min(guards)<min(changes)<=max(changes)<max(guards)<len(line)
            assert all(line[i] not in (0,4) for i in changes)
print(f"PASS face details: {accents} accent windows, {corners} lip samples, {5**6} vowel sequences")

# Two-eye registration, independent of paint order and stage reflection.
wired("Animuse/App/ProductionAgent.swift","var permitsFaceView:Bool","view.angle == .front",
      "view.actor==faceBeat?.actor","turnIntoView != true","s.permitsFaceView",
      "shot.permitsFaceView","both visible eyes track together","two disjoint eyeGroups")
wired("Animuse/App/FilmAgentStory.swift","struct LidMotion","let blink=min(compression,0.92*closure)",
      "frontDrawing:Bool=false","frontDrawing && shot.permitsFaceView","height=height*(1-shut)+0.08*shut",
      "let opening=(initial.opening*eye+settled.opening*other)*(1-shut)*direction",
      "if refined,phrases[k]==nil","eye.anim.y.setKey","pose.lids.offset(scale:scale,height:e.height)")
wired("Animuse/App/DirectorStage.swift","if groups.count==2,board.originalLook != nil",
      "radius=travel?.radius ?? 0","min(share.x,radius/eye.width)","min(share.y,radius/eye.height)",
      "sockets.map { $0.eye.center.x }.sorted()","paired:Double","pose.height+paired*pose.lids.opening",
      "pose.lids.offset","dx*pose.gaze","dy*pose.gazeY","glance.x -=","glance.y -=",
      "let closure=inkBlink ? pose.lids.closure : 0","shutter.exposed(point","glance.y*scale+angle+lift",
      "eye.center.y+shift+closedY-openY","pose.lift+paired*pose.lids.rise",
      "pose.tilt+paired*pose.lids.angle","frontDrawing:board.shots[i].actorView?.angle == .front",
      "lids:pose.lids","refined:board.originalLook != nil")

paired_checks=lid_checks=0
for a,b in product([(40,30,5),(48,18,1),(31,27,0),(16,12,3)],repeat=2):
    horizontal=min(w[2]/w[0] for w in [a,b])
    vertical=min(w[2]/w[1] for w in [a,b])
    for step,mirror in product(range(97),(-1,1)):
        theta=2*pi*step/96
        offsets=[]
        for w,h,r in (a,b):
            x=mirror*cos(theta)*min(r,horizontal*w)
            y=sin(theta)*min(r,vertical*h)
            assert x*x+y*y<=r*r+1e-10
            if not a[2] or not b[2]: assert x==0 and y==0
            offsets.append((x/w,y/h))
        assert all(abs(x-y)<1e-10 for x,y in zip(*offsets))
        paired_checks+=1

for (base,bias,split),direction,limit in product(
        [(.52,-.12,-.035),(.79,.08,.038),(.66,.14,-.04),(1.25,0,.025),(1,0,0)],
        (-1,1),(1,1.1,1.35)):
    for j in range(101):
        shut=j/100
        scales=[]
        for side in (-1,1):
            scale=min(limit,max(.08,(base+side*direction*split)*(1-shut)+.08*shut))
            scales.append(scale)
            lost=max(0,1-scale)
            blink=min(lost,.92*shut)
            delta=(lost-blink)*bias+.15*blink
            top,bottom=delta-scale/2,delta+scale/2
            assert -limit/2-1e-9<=top<bottom<=limit/2+1e-9
            assert isclose(bottom-top,scale)
            if shut==1:
                assert isclose(scale,.08) and isclose(delta,.138)
                assert top+.5>.5-bottom
            if shut==0 and bias<0: assert top+.5<.5-bottom
            lid_checks+=1
        assert abs(scales[0]-scales[1])<=2*abs(split)*(1-shut)+1e-9
print(f"PASS paired eyes: {paired_checks} gaze positions, {lid_checks} lid bounds")

# Only approved profile art enters the overlay pass, after mouth bounds
# include all emotional drawings. Timed speech follows actual switch keys.
wired("Animuse/App/DirectorArt.swift","private let expressionInk:","struct Accent:Codable",
      "DirectorIdentityAnchor.area(shape)>=0.75","static let channels=","var validAccents",
      "VectorArt.transformed(ink.commands,by:matrix)","for key in Guide.channels",
      "DirectorDrawing.spelled(path)","DirectorDrawing.usableContour(shifted)",
      "func supportsExpression","base.shapes.indices.reversed()","if lo<=hi { return false }",
      "plane.contains(eye.center,includeEdge:false)","plane.contains(lip.center,includeEdge:false)")
wired("Animuse/App/FilmAgentStory.swift","emphasis=opening == planned ? beat?.detail : nil",
      "func emphasisWeight(","let stress=emphasisWeight(frame)","height=height*(1-shut)+0.08*shut",
      "func accentPose(","guard phrase.emphasis==","phrase.sample(frame,facing:facing).lids.closure",
      "func installAccents(","guide.validAccents","occupied.allSatisfy","DirectorDrawing.supportsExpression",
      "DirectorStage.inheritDrawnHeadBinding","layer.anim.opacity.setKey","occupied.append(sweep)",
      "func followSpeech(","0.25*jaw(f-1)+0.60*jaw(f)+0.15*jaw(f+1)",
      "try keyMouth(owner","try installAccents(guide","actor.mouths != nil,guide.validAccents")
wired("Animuse/App/AppModel+FilmAgent.swift","guide:guide?.transformed(by:mirror)",
      "DirectorDrawing.Speaking.expressionInstructions","FilmAgentStory.performDrawing",
      "FilmAgentStory.applySpeech(levels,target:target","FilmAgentStory.followSpeech(")
wired("Animuse/App/ProductionAgent.swift",'mood=="担心" && ["含泪","落泪","强忍"].contains(detail)',
      'mood=="生气" && detail=="爆发"',"faceBeat.detail","DirectorDrawing.Speaking.expressionInstructions",
      "poses:fitted.mouths,transform:fitted.transform")

# Envelope boundaries at every accepted retiming. Peak stress cannot be
# applied to the review exit and cannot lift a closed eyelid.
beats_checked=0
for n,pct in product(range(12,1441),range(20,51)):
    peak,hold,settle=(((n-1)*v+50)//100 for v in (pct,pct+10,78))
    a,b=max(0,peak-5),min(settle,hold+4)
    assert 0<=a<peak<b<=settle<n-1
    for f,want in ((0,0),(peak,1),(settle,0),(n-1,0)):
        t=max(0,min(1,(f-a)/(peak-a),(b-f)/(b-peak)))
        assert t*t*(3-2*t)==want
    beats_checked+=1

# Check opacity, travel margins and a smoothed speech overlay for every
# three-exposure neighbourhood, both facing directions and rare accents.
envelope_count=0
levels=(0,.24,.57,1,.57)
for mood,following,sign in product(((1,.22,-.2,0,0),(.18,.28,-.3,1,0),
        (.38,.8,-.16,0,1),(.10,.46,.44,0,0)),(-.3,0,.44),(-1,1)):
    for step in range(21):
        u=step/20
        for first,second in [(u,0),(1-u,.88*u)]:
            lift=min(1,mood[0]*first+second+.42*mood[3]+.30*mood[4])
            flare=min(1,mood[1]*first+.8*second+.28*mood[3]+.30*mood[4])
            chin=mood[2]*first+following*second-.25*mood[3]+.45*mood[4]
            assert abs(-.36*sign*lift)<=.36 and 0<=lift<=1
            assert 1<=1+.18*flare<=1.18 and -.30<=-.30*flare<=0
            for prev,now,nxt in product(levels,repeat=3):
                openness=.25*prev+.60*now+.15*nxt
                y=chin+(1-chin)*.72*openness
                assert -.55-1e-9<=chin<=y<=1
                assert 0<=max(.46*(first+second),.52*openness)<=1
                if prev==now==nxt==0: assert y==chin
                envelope_count+=1
print(f"PASS profile acting: {beats_checked} beats, {envelope_count} combined speech and expression samples")

# Dry voice, not the music bed. Untimed takes may accent the brow but may
# not invent rounded vowels or rewrite a closure on the mouth switch.
wired("Animuse/App/AppModel+FilmAgent.swift", "if generated,paragraph,board.originalLook != nil",
      "edits[i] == nil,protectedShot == nil", "FilmAgentStory.FacePhrase.eligible",
      "if voice.motion.source != .energy", "FilmAgentStory.shapeSpeechTransitions(",
      "FilmAgentStory.accentSpeech(levels,rms:voice.rms", "performance.append(",
      "let rms = envelope.rms(smoothing:false)", "raw:rms,energy:levels", "motion:motion,rms:rms")
wired("Animuse/App/FilmAgentStory.swift", "static func shapeSpeechTransitions",
      'owner.tags.contains("film-drawn-dialogue")', "static func speechPeak(",
      "levels.count==rms.count", "min(rms[f-1],rms[f+1])>=0.32*center",
      "contrast>=0.22", "static func accentSpeech(", 'mouth.tags.contains("film-drawn-dialogue")',
      "phrase.mouthFrames.contains", "abs(center-blink)<=7", "abs(scale-1)<1e-8",
      "attack:3,release:5", "attack:2,release:4", "p.layers[browIndex].anim.y=lift",
      "p.layers[eyeIndex].anim.scaleY=lid", 'if !spoken.isEmpty { p.layers[owner].tags.append("film-drawn-dialogue") }')

def accent_pulse(d, attack, release):
    t = max(0, 1 - abs(d) / (attack if d < 0 else release))
    return t*t*(3-2*t)

# Check motion bounds on subframes for every possible signed distance to
# the selected peak. End frames are exactly the original authored values.
speech_samples = 0
for gain, aperture, clearance in product((.319,.55,.92,1),(.50,.67,1,1.35),(.015,.04,.095,.25)):
    lift = [gain*min(.095,clearance)*accent_pulse(d+1,3,5) for d in range(-4,5)]
    squeeze = [gain*.058*accent_pulse(d,2,4) for d in range(-4,5)]
    assert lift.index(max(lift))==3 and squeeze.index(max(squeeze))==4
    assert lift[0]==lift[-1]==squeeze[0]==squeeze[-1]==0
    for j, t in product(range(8),(0,.25,.5,.75,1)):
        raise_by = lift[j]*(1-t)+lift[j+1]*t
        scale = aperture*(1-squeeze[j]*(1-t)-squeeze[j+1]*t)
        assert 0<=raise_by<=clearance+1e-9 and .47<=scale<=aperture+1e-9
        speech_samples+=1
for n in range(12,1441):
    for f in (5,n-6):
        assert 0<f-4 and f+4<n-1
print(f"PASS dry voice eye accents: {speech_samples} interpolated lid and brow samples")

wired("Animuse/App/FilmAgentStory.swift", "private static func fallingTear(",
      '$0.emphasis=="落泪" && $0.cut.count>=24', "span.maxY<lip.center.y", "guard frames>=8",
      'kind=="strain",pose.opacity>0', "private struct JawMesh", "WarpCage(bounds:box,columns:6,rows:3)",
      "mesh.validatePose(controls,from:mesh.rest)", "MeshBuilder.triangle", "func bakeJaw(",
      "360_000/rest.count", "positions:hair?.positions", "try track.validate(for:art)",
      'tags.append("film-jaw-mesh")', "func followSpeech(", "mesh.apply(open,to:&track.keys[index])",
      "try bakeJaw(guide", "if let ids=guide.jawInk", "Set(ids).isDisjoint(with:slots)")
# A unit-height cage at maximum drop bounds all lesser amplitudes.
# Check both triangles in each cell, including reflected profile poses.
triangles = 0
for step,sign in product(range(101),(-1,1)):
    grid = {}
    for row,col in product(range(4),range(7)):
        x,y=(col-3)/3,row/3
        dy=.15*(step/100)*(1-x*x)**2*y*y*(3-2*y)
        if row==0 or col in (0,6): assert dy==0
        grid[row,col]=(sign*x,y+dy)
    for i,j in product(range(3),range(6)):
        a,b,c,d=grid[i,j],grid[i,j+1],grid[i+1,j],grid[i+1,j+1]
        for u,v,w in ((a,b,c),(b,d,c)):
            assert sign*((v[0]-u[0])*(w[1]-u[1])-(v[1]-u[1])*(w[0]-u[0]))>0
            triangles+=1
tear_windows = 0
for n,percent in product(range(24,1441),range(20,51)):
    peak,hold,settle=[((n-1)*v+50)//100 for v in (percent,percent+10,78)]
    blink=min(hold+2,settle-3)
    for start in (peak,hold+1,blink+1 if blink>=peak+2 else peak):
        frames=min(18,n-2-start)
        if frames<8: continue
        assert 0<start<start+frames<n-1
        tear_windows+=1
for frames in range(8,19):
    alpha=[min(1,j/3,(frames-j)/4) for j in range(frames+1)]
    assert alpha[0]==alpha[-1]==0 and max(alpha)==1 and min(alpha)==0
print(f"PASS jaw cage: {triangles} triangle orientations, {tear_windows} fenced tear windows")
