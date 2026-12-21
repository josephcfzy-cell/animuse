"""Independent timing and authorization wiring; no Swift, provider, or renderer."""
from pathlib import Path
from random import Random

root = Path(__file__).resolve().parents[1]
director = (root / "Animuse/App/ProductionAgent.swift").read_text()
agent = (root / "Animuse/App/AppModel+FilmAgent.swift").read_text()
native = (root / "NativeTests/ProductionAgentTests.swift").read_text()

def ordered(source, *tokens):
    pos = 0
    for token in tokens:
        assert token in source[pos:], f"missing or out of order: {token}"
        pos = source.index(token, pos) + len(token)

ordered(director, "func turnHandoffNamedActor(", 'wanted != "主角"', "actors.count == 1",
        "func isTurnHandoffReceiver(", "receivingActor == role", "func turnHandoffVoicing(",
        "turnHandoffVoiceSpan(cut,actor:role)", "func validateTurnHandoffSpeech(",
        "if lead", "$0.frames.overlaps(cuts[i])", "zip(ordered,ordered.dropFirst())",
        "turnHandoffVoicing(who,shot:i,cut:cuts[i])?.span",
        "slot.frames.lowerBound >= allowed.lowerBound", "slot.frames.upperBound <= allowed.upperBound",
        "slot.frames.count >= 12,slot.acting.isEmpty")
ordered(director, "func turnHandoffVoiceSpan(", "actorView?.angle == .front", "let first=handoffFirstReceiver(cut)",
        "let start=first+1, end=cut.upperBound-1", "guard end-start >= 12",
        "func turnHandoffGiverVoiceSpan(", "let changes=handoffFirstReceiver(cut)",
        "handoffSpan(cut).lowerBound+1, end=changes-1", "func turnHandoffVoiceSpan(_ cut:Range<Int>,actor:Int)")
ordered(director, "static func handoffSpeechImages(", "witnesses.allSatisfy",
        "[first,seam,last]", "not a dialogue sample", "witnesses.count == 1",
        "actor", "else if let voice = dialogueFrames[i]", "if shot.hasTurnHandoff",
        "witnesses.values.contains(voice)", "frames=shown.frames", "try await render(frames)", "reviewPNGs:images")
ordered(director, "func drawActorAngle(", "speaking:Bool = false", "if speaking",
        "view.angle == .front", "drawing.checkedFrontAngleParts()", "requireFrontMouths(true",
        "DirectorDrawing.Speaking.frontAngleMouthInstructions")
ordered(agent, "try paced.validateTurnHandoffSpeech(cuts:cuts,slots:schedule+picture",
        "let frozenVoiceBoard = voicePlan.paced(board)", "try frozenVoiceBoard.validateTurnHandoffSpeech(",
        "let frontSpeakingViews", "frontSpeakingIndices.contains($0.key)", "let speaksFromFront",
        "requireFrontMouths(speaksFromFront", "speaking:speaksFromFront", "let pictureSlots = FilmDialogueOverlap.pictureSlots(slots,edits:edits)",
        "try board.validateTurnHandoffSpeech(cuts:board.cuts(seconds),slots:slots+pictureSlots",
        "timedSpeakers[index] = try FilmAgentStory.prepareSpeaker", "slotMouths[i] = try FilmAgentStory.turnHandoffGiverMouth",
        "Set(timedSpeakers.values).isDisjoint(with:slotMouths.values)", "let focusCues = try DirectorStage.applyStageDepth",
        "worker.requireTurnHandoffSpeech(", "handoffVoiceLocks == intended", "overlap.cameraLocks.formUnion(handoffVoiceLocks)",
        'phase = "声音"', "confirmFilmVoice(roster", "try await synthesizeApproved(take)")
ordered(agent, "let protectedShot =", "startFrame == slot.frames.lowerBound", "turnHandoffVoiceSpan(proofCuts[shot],actor:role)",
        "allowed.contains(startFrame)", "levels.count <= allowed.upperBound-startFrame",
        "voice.track.duration <= film.frameClock.seconds(slot.frames.count)", "let audible",
        "slotMouths[i] ?? timedSpeakers[index]", "FilmAgentStory.applySpeech(levels,target:target",
        "handoffVoiceFrames[witness.shot,default:[:]][witness.role]", "worker.frameSpeech(performance",
        "Set(revised.wide).isDisjoint(with:handoffVoiceLocks)", "handoffVoiceFrames.mapValues({ Set($0.keys) }) == intendedHandoffRoles",
        "worker.verifyTurnHandoffSpeech(performance", "var dialogueFrames = handoffVoiceFrames",
        "handoffVoiceFrames:handoffVoiceFrames", "checkpoints.formUnion(witnesses.values)", "createDocument(film")
assert "func testSettledReceiverVoiceRequiresExactTimedWindowAndOriginalRole()" in native
assert "func testTimedGiverAndReceiverUseDisjointSettledMouthWindowsAndOneVisualRequest()" in native

# Independent 24fps/48k clock. Select every legal duration over 90 different
# absolute clock positions, and hit both off-by-one boundaries in each.
rng = Random(114)
checks = 0
for _ in range(90):
    start = rng.randrange(0,480)
    for length in range(48,240):
        cut = range(start,start+length)
        handoff = range(start+22,cut.stop)
        if len(handoff) < 48:
            continue
        actual_switch = next(frame for frame in handoff
                             if (frame-handoff.start)/(len(handoff)-1) >= 0.5-1e-9)
        safe = range(handoff.start+len(handoff)//2+1,cut.stop-1)
        giver = range(handoff.start+1,actual_switch-1)
        assert safe.start == actual_switch+1 and safe.stop == cut.stop-1
        assert giver.start > handoff.start and giver.stop+1 == actual_switch and len(giver) >= 12
        assert giver.stop < safe.start

        def allowed(a,b,actor=1,acting=False,lead=False):
            if actor not in (0,1):
                return False
            lane=giver if actor==0 else safe
            return (not lead and not acting and a >= lane.start and b <= lane.stop and b-a >= 12)
        end = safe.stop
        assert allowed(safe.start,end)
        assert not allowed(safe.start-1,end)
        assert not allowed(safe.start,end+1)
        assert not allowed(safe.start,safe.start+11)
        assert not allowed(safe.start,end,actor=0)
        assert not allowed(safe.start,end,acting=True)
        assert not allowed(safe.start,end,lead=True)
        assert safe.start*2000 > actual_switch*2000
        max_pcm_count = (end-safe.start)*2000
        assert safe.start*2000+max_pcm_count == (cut.stop-1)*2000
        for center in {safe.start,safe.stop-1,(safe.start+safe.stop)//2}:
            first = min(max(safe.start,center-1),safe.stop-3)
            assert all(frame in safe for frame in range(first,first+3))
        assert allowed(giver.start,giver.stop,actor=0)
        assert not allowed(giver.start-1,giver.stop,actor=0)
        assert not allowed(giver.start,giver.stop+1,actor=0)
        assert not allowed(giver.start,giver.stop,actor=1)
        assert not allowed(giver.start,safe.stop,actor=0)
        assert not allowed(giver.start,safe.stop,actor=1)
        exact_duet = [giver[len(giver)//2],actual_switch,safe[len(safe)//2]]
        assert len(exact_duet) == 3 and exact_duet == sorted(set(exact_duet))
        assert all(f in cut for f in exact_duet)
        assert exact_duet[1] not in giver and exact_duet[1] not in safe
        checks += 19

print(f"PASS source/reference: {checks:,} late voice interval, role, protected-camera and PCM boundary checks; no native/API execution.")
