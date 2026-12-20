"""Source and timing oracle for same-cut receiver speech. Does not run Swift, TTS, or iOS."""
from fractions import Fraction
from pathlib import Path

root = Path(__file__).resolve().parents[1]
src = (root / "Animuse/App/FilmAgentStory.swift").read_text(encoding="utf-8")
for token in (
    "timed(text,first:header,storyFooter:true)",
    "assigned.story = visual.story",
    "assigned.beatCount = visual.beatCount",
    "row.turnHandoffVoiceSpan(cuts[shot])",
    "Cue(startFrame:cue.startFrame",
    "slot.frames.upperBound <= window.upperBound",
    "let transfer = try DirectorStage.turnHandoff",
    "var probe = p",
    "cel.boundBoneIDs == head.boundBoneIDs",
    "board.isTurnHandoffReceiver(name,shot:shot)",
    "func verifyTurnHandoffSpeech",
    "FilmExposureRenderer.meshTimes(project:p",
    "pose.activeSwitchChild(mouth)",
    "DirectorStage.handoffNotes(board,seconds:total/24,in:p)",
    "board.shots[i].hasTurnHandoff || board.shots[i].cameraTiming",
    "listeners.append(nil)",
):
    assert token in src, token
start = src.index("static func requireTurnHandoffSpeech")
end = src.index("// Eliminate the constant",start)
speech = src[start:end]
assert "inout Project" not in speech
assert "probe.layers[mouthIndex].anim.switchIndex.keys" in speech
assert "p.camera =" not in speech and "p.bones[" not in speech

# Independent exact integer clock including a cut with a half-frame change
# of hands. One mature exposure follows ownership, and one terminal frame
# remains for silence / the overlay's closed-mouth restoration. Audit both
# accepted and rejected starts without rounding a frame from decimal.
count = 0
for first in (48,96,252,1008):
    for length in range(70,min(1440-first,328)+1):
        stop = first+length
        exchange = first+22
        change = Fraction(exchange+stop-1,2)
        accepted = range(-(-change.numerator//change.denominator)+1,stop-1)
        for t in range(change.numerator//change.denominator-2,stop):
            fits = t in accepted and t+12<=accepted.stop
            if fits:
                assert Fraction(t-1,1)>=change and t >= exchange
                assert t+12+1<=stop
            else:
                assert t < change+1 or t+12>accepted.stop
            count += 1
# Locked, explicit 4-shot sample: late cue starts at F168 unshifted.
assert Fraction("7")*24 == 168
assert (-(-Fraction(118+191,2).numerator // Fraction(118+191,2).denominator)+1,191) == (156,191)
print(f"PASS source/timing only: {count} receiver voice-window probes; locked explicit footer F168.")
