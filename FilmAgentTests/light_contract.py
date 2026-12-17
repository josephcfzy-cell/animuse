"""Independent clock/colour arithmetic + source links only, not Swift or a render."""
from itertools import product
from pathlib import Path
from math import isclose

root = Path(__file__).resolve().parents[1]


def ordered(path, *tokens):
    text = (root / path).read_text(encoding="utf-8")
    pos = 0
    for token in tokens:
        pos = text.index(token, pos) + len(token)


ordered("Animuse/App/ProductionAgent.swift", "case amber, cool, neutral",
        "let visual = FilmAgentStory.routingBrief(brief)", "FilmAgentStory.storyBody(visual) ?? visual",
        "static func lightInstructions", "guard lightRequested(brief)", "func validateLight",
        "$0.lightCue == .amber || $0.lightCue == .cool", "else if shots.contains(where:{ $0.lightCue != nil })",
        "var lightCue:LightCue? = nil", "try validateLight(brief)", "try await validate(value)")
ordered("Animuse/App/DirectorStage.swift", "private static func lightProgram",
        "try board.validateClock(seconds)", "let cuts = board.cuts(seconds)",
        "CinemaLighting.ramp", "Shapes.rect(gate)", "layer.anim.scaleX.setKey(time:0,value:4",
        "layer.anim.scaleY.setKey(time:0,value:4", "Track(defaultValue:0)",
        "cuts[i].upperBound-1", "board.shots[i].lightCue ?? previous",
        "previous == hues[j] ? 0.12 : 0", "target == hues[j] ? 0.12 : 0",
        "time:Double(start)/24,value:a,easing:.easeInOut", "time:Double(end)/24,value:b,easing:.linear",
        "previous = target", "static func lightNotes", "try board.validateLight(brief)",
        "p.markersList.map", "try matchIDs(&expected.anim.opacity", "guard layer == expected",
        "static func compile", "try board.checked(brief:brief)", "p.layers.append(contentsOf:light.layers)",
        "try ProjectFile.validate(p)", "_ = try lightNotes", "try checkFraming")
ordered("Animuse/App/AppModel+FilmAgent.swift", "!usesCloud && DirectorBoard.lightRequested(brief)",
        "DirectorBoard.lightInstructions(brief)", "try board.checked(brief:brief)",
        "client.ask(DirectorBoard.self", "let board = voicePlan.paced(script.board)", "worker.compile(script",
        "let lightNotes = try DirectorStage.lightNotes", "filmAgent.steps.append(contentsOf:lightNotes)",
        "try await worker.frameSpeech", "guard try DirectorStage.lightNotes", "guard createDocument(film")
ordered("Animuse/UI/DirectorSheet.swift", "lightEnabled:DirectorBoard.lightRequested",
        "DirectorBoard.lightInstructions(clean)", "client.ask(DirectorBoard.self",
        "try b.checked(brief:visualBrief)", "for note in try DirectorStage.lightNotes",
        'Picker("光色接力",selection:$shot.lightCue)', "DirectorBoard.LightCue.allCases")
ordered("NativeTests/ProductionAgentTests.swift", "testColourRelayIsOptIn", "剧情成片：光色接力",
        "Pose(project:p,time:f/24)", "pose.effectiveOpacity", "muted = true", "damaged.markers?")
ordered("FilmAgentTests/BoardChecks.swift", "func colourRelayChecks",
        "CloudProvider.openAI,.anthropic", "FilmFixture.reset(boards:[.legend,board])",
        "F49→F71", "reject hidden flash", "provider cannot opt in", "try await colourRelayChecks()")

# Derive cut boundaries independently from DirectorBoard.legend's weights.
weights = (4,3,3,2,3,5)
starts = [i*12 + (6*24 - 12*6)*sum(weights[:i])//sum(weights) for i in range(7)]
assert starts == [0,26,49,72,91,114,144]
# Every six-shot combination, including omitted targets at both ends.
states = {"amber":(0.12,0.), "cool":(0.,0.12), "neutral":(0.,0.)}
plans = changes = 0
for cues in product([None, *states], repeat=6):
    hue = "neutral"
    keys = {}
    for start, stop, cue in zip(starts, starts[1:], cues):
        keys[start] = states[hue]
        if cue and hue != cue:
            changes += 1
            hue = cue
        keys[stop-1] = states[hue]
    assert len(keys) == 12 and keys[0] == (0.,0.)
    assert all(keys[cut-1] == keys[cut] for cut in starts[1:-1])
    plans += 1

# All permitted durations, transition pairs, and 1/4-frame increments on the
# shortest cuts. Longer cuts use exact endpoints and representative phases.
samples = 0
for length in range(12,1441):
    end = 4*(length-1)
    positions = range(end+1) if length <= 60 else (0,1,end//4,end//2,end*3//4,end-1,end)
    for start, stop in product(states.values(), repeat=2):
        last = start
        for j in positions:
            f = j/end
            # Symmetric cubic, expressed with the reflected distance to an end.
            d = 4 * min(f,1-f)**3
            g = d if f <= .5 else 1-d
            a, b = (x+(y-x)*g for x,y in zip(start,stop))
            assert min(a,b) >= 0 and a+b <= .12000000001
            assert 0 <= a+b-a*b <= .12000000001
            for old, new, x, y in zip(last,(a,b),start,stop):
                assert (new-old)*(y-x) >= -1e-13
            if j == 0 or j == end:
                expected = start if j == 0 else stop
                assert all(isclose(x,y,abs_tol=1e-12) for x,y in zip((a,b),expected))
            last = a,b
            samples += 1
print(f"PASS source + independent arithmetic: {plans} cue plans, {changes} changes, {samples} blend samples")
