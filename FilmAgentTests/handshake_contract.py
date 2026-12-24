"""No build: source wiring plus independent 24 fps contact arithmetic, not a Swift test."""
from cmath import phase, rect
from math import acos, pi, sin
from pathlib import Path

root = Path(__file__).resolve().parents[1]


def linked(path, *tokens):
    src = (root / path).read_text(encoding="utf-8")
    cursor = 0
    for token in tokens:
        cursor = src.index(token, cursor) + len(token)


linked("Animuse/App/ProductionAgent.swift", "var handshakeBeat:Int? = nil",
       'private func checkHandshakeRequest(', 'requested.append(2)', 'shots.compactMap(\\.handshakeBeat) == requested',
       '(1...2).contains(beat),s.moves == ["握手","握手"]',
       "FilmAgentStory.requestsHandshake(brief)", "try checkHandshakeRequest(brief)", 'optional shot "handshakeBeat":1',
       "func validateGestures(", "beat == 1 ? 48 : 72", "imported.isEmpty",
       "staging[i].start == staging[i].end", "clock[i].count >= required")
linked("Animuse/App/DirectorStage.swift", "static func requireHandshakeArm",
       "$0.limb?.end != nil", "static func handshakeY", "return -stroke * wave * wave * wave",
       "handshakeBeat:Int? = nil", "sharedProp == nil,!moving,!pushPull,seam == nil",
       "pushPull || handshakeBeat != nil", "min(16,target.stroke)",
       "displacement = Vec2(0,handshakeY", "IK.solve", "candidate.bones[index].anim.rotation.setKey",
       "measured[0].distance(to:measured[1])", "p = candidate", "static func handshakeNotes(",
       "let keys = track.keys.filter", "let pose = Pose(project:p,time:time)",
       "m.apply(pose.boneTail", "peaks.allSatisfy", "static func compile(",
       "handshakeBeat:shot.handshakeBeat", "_ = try handshakeNotes(board")
linked("Animuse/App/AppModel+FilmAgent.swift", "try voicePlan.paced(board).validateGestures",
       "client.reviewedBoard(system:instruction", "DirectorStage.handshakeArmInstruction",
       "DirectorDrawing.Speaking.self", "DirectorStage.requireHandshakeArm(",
       "client.ask(DirectorDrawing.self", "DirectorStage.requireHandshakeArm(",
       "worker.compile(script", "worker.handshakeNotes(", "worker.frameSpeech(",
       "worker.handshakeNotes(", "guard createDocument(film")
linked("Animuse/UI/DirectorSheet.swift", "b.validateGestures(", "DirectorStage.handshakeArmInstruction",
       "DirectorStage.requireHandshakeArm", 'Picker("握手节奏",selection:$shot.handshakeBeat)')
linked("FilmAgentTests/BoardChecks.swift", "private static func handshakeBeatChecks", "FilmFixture.reset(boards:[bad,board])",
       "requiresModelAPI:true", "handshakeNotes(board", "hands[0].distance", "try await handshakeBeatChecks()")
linked("FilmAgentTests/main.swift", 'func piece(', 'if let limb { row["limb"] = limb.enumerated().map',
       'i.isMultiple(of:2) ? v*sign : v', 'body.contains("For handshakeBeat draw")',
       'art["pieces"] = parts + [piece("近臂",0,-265,', '[0,-165,0,-65,0,-45])]')


def offset(u, count):
    if not 0.35 < u < 0.65:
        return 0
    return -16 * sin(2 * pi * count * (u - .35) / .30)**3


# Every direction change must be visible in whole frames (not just on
# shutter subframes). Sample the nearest integer to each analytical crest.
clocks = peaks = 0
minimum = 16
for count, shortest in [(1, 48), (2, 72)]:
    for length in range(shortest, 1441):
        clocks += 1
        for j in range(2 * count):
            ideal = (length - 1) * (.35 + .30 * (j + .5) / (2 * count))
            peak = offset(round(ideal) / (length - 1), count) * (-1 if j % 2 == 0 else 1)
            assert 12 <= peak <= 16
            minimum = min(minimum, peak)
            peaks += 1
        assert not any(offset(u, count) for u in (0, .1, .35, .65, .75, 1))

# Reconstruct the deferred provider fixture analytically from two equal
# 100-unit segments and a 20-unit palm; use complex-number FK rather than
# relying on any production IK/animation code. Test both cadence limits.
rays = [(acos(1 - 2 * (i + .5) / 4) / pi - .5) * .5 for i in range(4)]
samples = 0
worst = 0
for count, length in [(1, 48), (2, 72), (2, 84)]:
    for f in range(length):
        for sub in [0, .5] + rays:
            u = (f + sub) / (length - 1)
            if not .35 <= u <= .65:
                continue
            target = complex(960, 609.5 + offset(u, count))
            palms = []
            for side in [1, -1]:
                shoulder = complex(960 - side * 172.8, 609.5 - side * 5.5)
                wrist = target - side * 20 - shoulder
                assert 0 < abs(wrist) < 200
                elbow = acos(abs(wrist) / 200)
                arm = rect(100, phase(wrist)+side*elbow) + rect(100, phase(wrist)-side*elbow)
                palms.append(shoulder + arm + side*20)
            worst = max(worst, abs(palms[0]-palms[1]), *(abs(v-target) for v in palms))
            samples += 1
assert worst < 1e-8
print(f"PASS source/arithmetic only: {clocks} shot clocks, {peaks} peaks "
      f"(minimum {minimum:.3f}px), {samples} paired contact samples, max FK error {worst:.3g}px")


# Direct offers share the palm solver but must not enter the throw/flight path.
linked("Animuse/App/ProductionAgent.swift", "enum Handoff:", "case give, withdraw",
       "self == .withdraw ? 0.38", "private func checkHandoffRequest(", "func propHolders(",
       "let receiver=shot.receivingActor", "owners[key]=receiver", "var handoff:Handoff?",
       "var finalHolder:", "s.end[1]-s.end[0] == 18", "try checkHandoffRequest(brief)",
       "func validateGestures(", "if shot.handoff != nil", "shot.handoffSpan(clock[i]).count >= 48",
       "if shot.handoff != nil { return [at(30),at(50),at(85)] }")
linked("Animuse/App/DirectorStage.swift", "handoff:(giver:Int,mode:DirectorBoard.Handoff)?",
       "mode.reach(phase", "gap > 16", "gap < 1e-5", "let receiver = shot.receivingActor",
       "handoff:(giver,handoff)", "try handoffNotes(board", "static func handoffNotes(",
       "pivot.distance(to:expected)", "placement.inverted.apply(b)", "guard excursion >= 40",
       "if let receiver = cue.receiver, cue.handoff == nil", "if let action = cue.handoff",
       "time >= (first+last)/2", "grip(owner)?.point", "let transferStart", "let transferEnd",
       "try contact(takes.source", "try contact(takes.settled", "try contact(takes.receiver",
       "report.contacts.append(try contact(layer,frames,contactPose))")
linked("Animuse/App/AppModel+FilmAgent.swift", "DirectorStage.handoffArmInstruction",
       "try DirectorStage.handoffNotes(board")
linked("Animuse/App/DirectorStage.swift","static func handoffNotes(","static func handoffCarryPlan(",
       "places[i-1].utf8.elementsEqual(places[i].utf8)","staging[i].recalled == nil",
       "owners[i-1][key] == actor,owners[i][key] == actor","evaluations<=6_000_000",
       "private static func bakeHandoffCarry(","item.anim.x.keys.removeAll","let pose=stageCarryPose(",
       "FilmPerformanceAudit.point(record.owner,in:pose)","verifyHandoffCarry(record,in:draft)",
       "static func verifyHandoffCarry(","matrix.apply(prop.pivot).distance(to:palm)<1e-4",
       "previous.distance(to:next)<=0.25","turnExposureSamples(outgoing..<(outgoing+1)",
       "turnExposureSamples(record.following","record.following.dropLast()")
linked("Animuse/App/DirectorStage.swift", "handoffRetreatMark(board,shot:k,actor:i", "continue",
       "private static func parseHandoffRetreat(", "range(of:actor,options:[.anchored,.literal])",
       "String(action[..<hold.lowerBound]).range(of:", "throughVerb.range(of:other,options:.literal)",
       "cue.keeps(key)", "(1...5).contains(away)", "if claim,walk==nil { throw heldWalkFailure }",
       "director:drawn-foot-lock:\\(i+1):shutter", "private struct HandoffDeparture",
       "let q=smooth(base)+(smooth(base+1)-smooth(base))*mix", "point.distance(to:plant)<=0.25",
       "DirectorStage.ProfileStep(distance:abs(travel),progress:q)", "expected+ankleOffsets[i]",
       "(toe.x-ankle.x)*outward <= -8", "try departure?.verify(pose,stamp:stamp)", "previous.distance(to:next)<=0.25")
linked("Animuse/App/DirectorStage.swift","static func preserveInstalledHandoffCarry(","record.preceding==cut", "updated.shots[index].handoffCarry==record",
       "verifyHandoffCarry(record,in:before)","verifyHandoffCarry(record,in:after)",
       "DirectorStage.preserveInstalledHandoffCarry(cut:cut,before:original,after:candidate)",
       "DirectorStage.preserveInstalledHandoffCarry(cut:cut,before:project,after:candidate)")
linked("Animuse/App/AppModel+FilmAgent.swift","let carriedProps = try await worker.handoffCarryNotes(","let carry=carryByStart[cut.lowerBound]",
       "contacts:contacts","handoffCarry:carry","try stage(film,seed,cast)")

# A recipient close-up turns on native holding independently of projected crop.
linked("Animuse/App/DirectorStage.swift", "static func authoredHandoffGripShots(", "FilmAgentStory.routingBrief(brief)",
       "quotes.matches(in:body", "replacingOccurrences(of:closeUpGripCue,with:",
       "FilmAgentStory.shotBeatAlignment", "beat.components(separatedBy:CharacterSet(charactersIn:",
       "== closeUpGripCue")
linked("Animuse/App/DirectorStage.swift","private static func handoffCarryPlan(",
       "let gripShots=authoredHandoffGripShots(brief)", "board.shots[i-1].handoff == .give",
       "board.shots[i-1].receivingActor==actor", "DirectorBoard.focusIndex(shot.lens,count:board.cast.count)==actor",
       "closeUp ||", "let reaction:HandoffCarry.CloseUp?", "staging[i-1].end==staging[i].start",
       "staging[i].start==staging[i].end", "reaction=gripShots.contains(i) ? .gripInFrame : .stageOnly",
       "closeUp:reaction", "guard gripShots==validatedGripShots", "projectedFrames<=480")
linked("Animuse/App/DirectorStage.swift","private static func requireCloseUpGrip(",
       "stamp.pose(in:p)", "projected.depthPlanes==nil", "EvaluatedFraming.bounds(prop.id,pose:projected)",
       "FilmPerformanceAudit.point(record.owner,in:projected)", "min(box.minX,palm.x)", "max(box.maxY,palm.y)")
linked("Animuse/App/DirectorStage.swift","static func verifyHandoffCarry(", "reactionBasis=basis",
       "let pose=stageCarryPose(stamp,in:p)", "m.apply(root.pivot).distance(to:basis.apply(root.pivot))<=1e-4",
       "record.closeUp == .gripInFrame { try requireCloseUpGrip(", "previous.distance(to:next)<=0.25")
linked("Animuse/App/AppModel+FilmAgent.swift","let authoredGripShots = DirectorStage.authoredHandoffGripShots(originalBrief)",
       "authoredGripShots.isEmpty", "DirectorStage.authoredHandoffGripShots(brief)==authoredGripShots",
       "case .some(.stageOnly)", "case .some(.gripInFrame)", "handoffCarry:carry")
linked("Animuse/Core/Project.swift","enum CloseUp: String, Codable, Hashable", "case stageOnly, gripInFrame", "var closeUp:CloseUp? = nil")

linked("Animuse/App/FilmAgentStory.swift", "let receiver = shot.finalHolder")
linked("NativeTests/ProductionAgentTests.swift", "testDirectTransferChecksDirectionPriorOwnerAndFinalClock",
       "testDirectTransferAndWithdrawalReopenAndRetainTheCorrectGrip", "ProjectFile.decode",
       "FilmSeriesContinuity.knownHolders", "try FilmPerformanceAudit.preserves")

# Both retake proofs must include the ownership switch even at 48 frames.
for span in range(47, 1440):
    start, end = (span*45+99)//100, span*58//100
    assert start <= span//2 <= (span+1)//2 <= end and end-start+1 >= 6


def offer_palm(side, giving, give, u):
    begin, peak, release, end = (0, .30, .58, .90) if giving else (.18, .45, .68, 1)
    t = max(0, min(1, (u-begin)/(peak-begin), (end-u)/(end-release)))
    reach = t*t*(3-2*t) * (1 if giving or give else .38)
    shoulder = complex(960-side*172.8, 609.5-side*5.5)
    wrist = (1-reach)*200j + reach*(complex(960, 609.5)-shoulder-side*20)
    assert 0 < abs(wrist) <= 200
    angle = acos(abs(wrist)/200)
    yaw = pi/2*(1-side*reach)
    arm = rect(100, phase(wrist)+side*angle) + rect(100, phase(wrist)-side*angle)
    return shoulder + arm + rect(20, yaw)


samples = 0
for length in [48, 49, 72, 120]:
    times = sorted({(f+sub)/(length-1) for f in range(length) for sub in [0, .5]+rays
                    if 0 <= f+sub <= length-1})
    for giver in [0, 1]:
        for give in [True, False]:
            owner = giver
            rest = [offer_palm(side, i == giver, give, 0) for i, side in enumerate([1, -1])]
            for u in times:
                hands = [offer_palm(side, i == giver, give, u) for i, side in enumerate([1, -1])]
                gap = abs(hands[0]-hands[1])
                if not give:
                    assert gap > 64.5
                elif .45 <= u <= .58:
                    assert gap < 1e-6
                if give and u >= .5 and owner == giver:
                    assert gap < 1e-6
                    owner = 1-giver
                if u == 1:
                    assert abs(hands[owner]-rest[1-giver if give else giver]) < 1e-6
                samples += 1
print(f"PASS direct offers: {samples} two-arm samples, both directions, transfer and withdrawal")
