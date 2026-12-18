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
linked("FilmAgentTests/main.swift", 'body.contains("For handshakeBeat draw")', '"limb":[0,-165,0,-65,0,-45]')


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
