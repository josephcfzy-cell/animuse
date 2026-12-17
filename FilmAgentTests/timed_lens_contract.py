"""Source order + independent interval/viewport oracle. Does not execute Swift or any model."""
from pathlib import Path
from itertools import combinations_with_replacement

root = Path(__file__).resolve().parents[1]

def ordered(path, *needles):
    source = (root / path).read_text(encoding="utf-8")
    cursor = 0
    for token in needles:
        cursor = source.index(token, cursor) + len(token)

ordered("Animuse/App/ProductionAgent.swift", "struct CameraTiming", "end-start >= 25",
        "((cut.count-1)*percent+50)/100", "var cameraTiming:CameraTiming? = nil",
        'timing.valid, ["推进","拉远"].contains(s.lens)', "staging[$0].matchCamera",
        'optional "cameraTiming"', "let placement = board.spacingForGeneration()", "try await validate(value)")
ordered("Animuse/App/DirectorStage.swift", "timing.window(cut)", "camera.zoom.setKey(time:time",
        "close:pulling,ease:timing.curve", "close:!pulling,ease:.segmentStep",
        "static func timedLensNotes", "track.modifier == nil", "key.motion == nil",
        "static func compile", "let steps = exactProfile", "act(rigs[i],shot.moves[i]",
        "if shot.cameraTiming != nil { continue }", "try timedLens(timing",
        "hold(&p.camera.zoom)", "_ = try timedLensNotes(board", "try checkFraming")
ordered("Animuse/App/AppModel+FilmAgent.swift", "var instruction = DirectorBoard.instructions",
        "try board.checked(brief:brief)", "client.ask(DirectorBoard.self,system:instruction",
        "let board = voicePlan.paced(script.board)", "worker.compile(script",
        "overlap.timedLensLocks", "let cameraNotes = try DirectorStage.timedLensNotes",
        "try await worker.frameSpeech", "guard try DirectorStage.timedLensNotes",
        "guard createDocument(film")
ordered("Animuse/App/FilmAgentStory.swift", "cropped.isDisjoint(with:overlap.timedLensLocks)",
        "board.shots[i].cameraTiming != nil || protected.contains")
ordered("Animuse/UI/DirectorSheet.swift", "for note in try DirectorStage.timedLensNotes",
        "private var timingControls", "timing.window(frames)", "CameraTiming.allowed", "timingControls }")
ordered("FilmAgentTests/BoardChecks.swift", "func timedLensChecks", "FilmFixture.reset(boards:[bad,board])",
        "F5→F20", "F121→F143", "reject concealed key", "try await timedLensChecks()")

# All supported exposures and start/end percentages: project boundaries never
# change local rounding or drop a hold key on top of a moving segment.
windows = 0
for count in range(12,1441):
    last = count-1
    frame = [(last*p+50)//100 for p in range(101)]
    for p, f in enumerate(frame):
        assert 0 <= f <= last and -50 <= last*p-f*100 < 50
    for start in range(76):
        for end in range(start+25,101):
            a, b = frame[start], frame[end]
            assert b - a >= 2
            assert 1440-count + b <= 1439
            windows += 1

# Continuous safe limits: the half-field is smallest at the close end,
# and the aiming centre stays in the interval certified there. Test a
# subframe grid for both left/right aims & all allowed native ramp shapes.
samples = 0
for left,right in combinations_with_replacement(range(12,89),2):
    lo,hi = left*19.2,right*19.2
    tight = min(1.24,960/(max(960-lo,hi-960)+168))
    half = 960/tight
    lower, upper = max(half,hi+168-half), min(1920-half,lo-168+half)
    assert 1 < tight <= 1.24 and lower-1e-7 <= 960 <= upper+1e-7
    aim = min(upper,max(lower,(lo+hi)/2))
    for step in range(33):
        t = step/32
        for u in (t,t**3,1-(1-t)**3,4*t**3 if t < .5 else 1-4*(1-t)**3):
            for phase in (u,1-u):
                x = 960+(aim-960)*phase
                r = 960/(1+(tight-1)*phase)
                assert x-r >= -1e-7 and x+r <= 1920+1e-7
                assert x-r <= lo-168+1e-7 and x+r >= hi+168-1e-7
                samples += 1
assert (25*20+50)//100 == 5 and (25*80+50)//100 == 20
assert 114 + (29*25+50)//100 == 121
print(f"PASS source only: {windows} timing windows, {samples} push/pull ramp samples")
