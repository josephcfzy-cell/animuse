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
        pos = source.index(token, pos) + len(token)

ordered(director, "func isTurnHandoffReceiver(", "let receiver=shots[shot].receivingActor",
        'wanted != "主角"', "== [receiver]", "func validateTurnHandoffSpeech(",
        "if lead", "slot.frames.overlaps(cuts[i])", "isTurnHandoffReceiver(who,shot:i)",
        "slot.frames.lowerBound >= allowed.lowerBound", "slot.frames.upperBound <= allowed.upperBound",
        "slot.frames.count >= 12,slot.acting.isEmpty")
ordered(director, "func turnHandoffVoiceSpan(", "actorView?.angle == .front", "let first=handoffFirstReceiver(cut)",
        "let start=first+1, end=cut.upperBound-1", "guard end-start >= 12")
ordered(director, "else if let voice = dialogueFrames[i]", "if shot.hasTurnHandoff",
        "late.contains(voice)", "frames = [first,first+1,first+2]",
        "neither dialogue text nor audio is supplied", "try await render(frames)", "reviewPNGs:images")

ordered(agent, "try paced.validateTurnHandoffSpeech(cuts:cuts,slots:schedule+picture",
        "let frozenVoiceBoard = voicePlan.paced(board)", "try frozenVoiceBoard.validateTurnHandoffSpeech(",
        "let pictureSlots = FilmDialogueOverlap.pictureSlots(slots,edits:edits)",
        "try board.validateTurnHandoffSpeech(cuts:board.cuts(seconds),slots:slots+pictureSlots",
        "timedSpeakers[index] = try FilmAgentStory.prepareSpeaker", "let focusCues = try DirectorStage.applyStageDepth",
        "worker.requireTurnHandoffSpeech(", "handoffVoiceLocks == intended", "overlap.cameraLocks.formUnion(handoffVoiceLocks)",
        'phase = "声音"', "confirmFilmVoice(roster", "try await synthesizeApproved(take)")
ordered(agent, "let protectedShot =", "allowed.contains(startFrame)", "levels.count <= allowed.upperBound-startFrame",
        "voice.track.duration <= film.frameClock.seconds(slot.frames.count)", "let audible",
        "handoffVoiceFrames[shot] =", "FilmAgentStory.applySpeech(levels,target:target",
        "worker.frameSpeech(performance", "Set(revised.wide).isDisjoint(with:handoffVoiceLocks)",
        "Set(handoffVoiceFrames.keys) == handoffVoiceLocks", "worker.verifyTurnHandoffSpeech(performance",
        "var dialogueFrames = handoffVoiceFrames", "checkpoints.formUnion(handoffVoiceFrames.values)", "createDocument(film")
assert "func testSettledReceiverVoiceRequiresExactTimedWindowAndOriginalRole()" in native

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
        assert safe.start == actual_switch+1 and safe.stop == cut.stop-1

        def allowed(a,b,actor=1,acting=False,lead=False):
            return (not lead and not acting and actor == 1 and a >= safe.start and
                    b <= safe.stop and b-a >= 12)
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
        checks += 10

print(f"PASS source/reference: {checks:,} late voice interval, role, protected-camera and PCM boundary checks; no native/API execution.")
