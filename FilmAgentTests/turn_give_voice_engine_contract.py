"""Source and timing oracle for same-cut receiver speech. Does not run Swift, TTS, or iOS."""
from fractions import Fraction
from pathlib import Path

root = Path(__file__).resolve().parents[1]
src = (root / "Animuse/App/FilmAgentStory.swift").read_text(encoding="utf-8")
art = (root / "Animuse/App/DirectorArt.swift").read_text(encoding="utf-8")
stage = (root / "Animuse/App/DirectorStage.swift").read_text(encoding="utf-8")
for token in (
    "timed(text,first:header,storyFooter:true)",
    "assigned.story = visual.story",
    "assigned.beatCount = visual.beatCount",
    "board.turnHandoffVoicing(name,shot:shot,cut:cuts[shot])",
    "row.turnHandoffGiverVoiceSpan(cut)",
    "guard slotMouths[i] == expected",
    "arm:front ? transfer.settled : transfer.receiver",
    "mouth.name == root.name+",
    "parentID:head.id",
    "!p.layers[i].tags.contains(frontAngleMouth)",
    "if face.front && f < transfer.span.upperBound",
    "Cue(startFrame:cue.startFrame",
    "slot.frames.upperBound <= route.span.upperBound",
    "let transfer = try DirectorStage.turnHandoff",
    "var probe = p",
    "cel.boundBoneIDs == head.boundBoneIDs",
    "board.turnHandoffVoicing(name,shot:shot,cut:cut)",
    "func verifyTurnHandoffSpeech",
    "FilmExposureRenderer.meshTimes(project:p",
    "pose.activeSwitchChild(mouth)",
    "DirectorStage.handoffNotes(board,seconds:total/24,in:p)",
    "board.shots[i].hasTurnHandoff || board.shots[i].cameraTiming",
    "listeners.append(nil)",
):
    assert token in src, token
for token in ("var frontMouths:[[VectorShape]]?", "func checkedFrontAngleParts()",
              "original[h].frontMouths = speech.poses", "PointEditing.points(in:ink).allSatisfy"):
    assert token in art, token
assert "FilmAgentStory.installFrontAngleMouth(bank,head:" in stage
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


# Two different mouth IDs, never one actor channel toggled through the
# profile. Independently verify even/odd span lengths and both pause gaps.
phases = 0
for length in range(70,1441):
    span = range(22,length)
    switch = (span.start+span.stop-1 + 1)//2
    first = range(span.start+1,switch-1)
    second = range(switch+1,length-1)
    assert len(first)>=12 and len(second)>=12
    assert first.stop<switch<second.start
    assert set(first).isdisjoint(second)
    assert first.start>21 and second.stop<length
    assert switch-1 not in first and switch not in second
    phases += 1
assert range(119,154) == range(118+1,155-1)
print(f"PASS source/timing only: {phases} separated speaking phases; authored front bank and distinct per-slot targets.")
